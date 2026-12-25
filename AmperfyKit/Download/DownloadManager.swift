import Foundation
import CoreData
import Network
import UIKit
import os.log

/// Hands the queued downloads over to iOS, a few at a time. Nothing polls: the queue moves on when a download is added
/// or ends, the network comes back, or the app changes between foreground and background.
/// All state below is only touched on the queue of the request manager's context.
class DownloadManager: NSObject, DownloadManageable {
    
    let requestManager: DownloadRequestManager
    let log: OSLog
    var urlSession: URLSession!
    var isFailWithPopupError: Bool = true
    var preDownloadIsValidCheck: ((_ object: Downloadable) -> Bool)?
    /// For a background session: transfers handed over when the app leaves the foreground. iOS works through them
    /// while the app is suspended and can't start new ones.
    var backgroundTransferCount: Int?
    /// Main thread only
    var backgroundFetchCompletionHandler: CompleteHandlerBlock? {
        didSet {
            // iOS woke the app up in the background to handle finished transfers
            if backgroundFetchCompletionHandler != nil { changeTransferLimit(isInForeground: false) }
        }
    }
    /// Last progress written to the database by task identifier (only touched on the session's delegate queue)
    var reportedProgress = [Int: Float]()
    
    private static let maxAttempts = 3
    private static let maxPause: TimeInterval = 10 * 60
    
    private let persistentStorage: PersistentStorage
    let downloadDelegate: DownloadManagerDelegate
    private let notificationHandler: EventNotificationHandler
    private let eventLogger: EventLogger
    private let networkMonitor = NWPathMonitor()
    private var context: NSManagedObjectContext { return requestManager.context }
    
    private var isRunning = false
    private var transferLimit: Int
    private var isConnecting = false
    var isServerReached = false
    private var isStorageWarningShown = false
    /// Lets an interrupted transfer go on where it stopped; the partial file itself is kept by iOS
    private var resumeData = [NSManagedObjectID: Data]()
    private var taskIdentifiers = [NSManagedObjectID: Int]()
    private var failedAttempts = [NSManagedObjectID: Int]()
    private var pausedUntil = Date.distantPast
    private var pausesInARow = 0
    
    init(name: String, persistentStorage: PersistentStorage, requestManager: DownloadRequestManager, downloadDelegate: DownloadManagerDelegate, notificationHandler: EventNotificationHandler, eventLogger: EventLogger) {
        log = OSLog(subsystem: "Amperfy", category: name)
        self.persistentStorage = persistentStorage
        self.requestManager = requestManager
        self.downloadDelegate = downloadDelegate
        self.notificationHandler = notificationHandler
        self.eventLogger = eventLogger
        self.transferLimit = downloadDelegate.parallelDownloadsCount
        super.init()
        
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        networkMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            // Reachability, asked before each download, can lag behind this message
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                self?.perform {
                    self?.pausedUntil = .distantPast
                    self?.startNextDownloads()
                }
            }
        }
        networkMonitor.start(queue: DispatchQueue.global(qos: .utility))
    }
    
    deinit {
        networkMonitor.cancel()
    }
    
    /// Runs the work on the context's queue and lets go of the loaded objects afterwards
    func perform(_ work: @escaping () -> Void) {
        context.perform {
            work()
            self.context.reset()
        }
    }
    
    // MARK: - DownloadManageable
    
    func download(object: Downloadable) {
        add(objects: [object], isUrgent: true)
    }
    
    func download(objects: [Downloadable]) {
        add(objects: objects, isUrgent: false)
    }
    
    private func add(objects: [Downloadable], isUrgent: Bool) {
        guard persistentStorage.settings.isOnlineMode else { return }
        let objectIDs = objects.filter { !$0.isCached && (preDownloadIsValidCheck?($0) ?? true) }.map { $0.objectID }
        guard !objectIDs.isEmpty else { return }
        perform {
            self.requestManager.add(objectIDs: objectIDs, isUrgent: isUrgent)
            self.startNextDownloads()
        }
    }
    
    func removeFinishedDownload(for object: Downloadable) {
        removeFinishedDownload(for: [object])
    }
    
    func removeFinishedDownload(for objects: [Downloadable]) {
        let objectIDs = objects.map { $0.objectID }
        perform { self.requestManager.removeFinishedDownloads(objectIDs: objectIDs) }
    }
    
    func clearFinishedDownloads() {
        perform { self.requestManager.clearFinishedDownloads() }
    }
    
    func resetFailedDownloads() {
        perform {
            self.requestManager.resetFailedDownloads()
            self.pausedUntil = .distantPast
            self.startNextDownloads()
        }
    }
    
    func start() {
        urlSession.getAllTasks { tasks in
            self.perform {
                if !self.isRunning {
                    self.isRunning = true
                    // Downloads of an earlier run: keep those iOS still transfers, queue the interrupted ones again
                    self.requestManager.requeueActiveDownloads(exceptIdentifiers: Set(tasks.compactMap { $0.taskDescription }))
                    tasks.filter { self.requestManager.download(withIdentifier: $0.taskDescription)?.isDownloading != true }.forEach { $0.cancel() }
                }
                self.pausedUntil = .distantPast
                self.startNextDownloads()
            }
        }
    }
    
    func suspend() {
        perform {
            self.isRunning = false
            self.requestManager.requeueActiveDownloads()
            self.pauseTransfers()
        }
    }
    
    func stopAndWait() {
        context.performAndWait {
            isRunning = false
            requestManager.cancelDownloads()
            resumeData.removeAll()
            context.reset()
        }
        cancelTransfers()
    }
    
    func cancelDownloads() {
        perform {
            self.requestManager.cancelDownloads()
            self.resumeData.removeAll()
            self.cancelTransfers()
        }
    }
    
    func cancelDownloads(for objects: [Downloadable]) {
        let objectIDs = objects.map { $0.objectID }
        perform {
            let canceledDownloads = self.requestManager.cancelDownloads(objectIDs: objectIDs)
            canceledDownloads.forEach { self.forgetTransfer(of: $0) }
            let identifiers = Set(canceledDownloads.map { DownloadRequestManager.identifier(of: $0) })
            self.cancelTransfers { identifiers.contains($0.taskDescription ?? "") }
            self.startNextDownloads()
        }
    }
    
    private func cancelTransfers(where isCanceled: @escaping (URLSessionTask) -> Bool = { _ in true }) {
        urlSession.getAllTasks { tasks in
            tasks.filter(isCanceled).forEach { $0.cancel() }
        }
    }
    
    private func pauseTransfers() {
        urlSession.getAllTasks { tasks in
            for task in tasks {
                guard let downloadTask = task as? URLSessionDownloadTask else { continue }
                downloadTask.cancel(byProducingResumeData: { data in
                    self.perform {
                        guard let data = data, let download = self.requestManager.download(withIdentifier: downloadTask.taskDescription),
                              download.isWaiting
                        else { return }
                        self.resumeData[download.managedObject.objectID] = data
                    }
                })
            }
        }
    }
    
    // MARK: - Foreground and background
    
    @objc private func appDidBecomeActive() {
        changeTransferLimit(isInForeground: true)
    }
    
    @objc private func appWillResignActive() {
        // Transfers started now still count as started in the foreground: iOS doesn't delay them.
        // The activity keeps the app from being suspended before they are handed over.
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Hand over downloads") { isExpired in
            guard !isExpired else { return }
            self.changeTransferLimit(isInForeground: false)
            self.context.performAndWait { }
        }
    }
    
    private func changeTransferLimit(isInForeground: Bool) {
        perform {
            let parallelDownloadsCount = self.downloadDelegate.parallelDownloadsCount
            self.transferLimit = isInForeground ? parallelDownloadsCount : self.backgroundTransferCount ?? parallelDownloadsCount
            self.startNextDownloads()
        }
    }
    
    // MARK: - Work through the queue (context queue only)
    
    func startNextDownloads() {
        guard isRunning, persistentStorage.settings.isOnlineMode, Date() >= pausedUntil else { return }
        guard isServerReached else {
            connect()
            return
        }
        let library = LibraryStorage(context: context)
        var freeSlots = transferLimit - requestManager.activeDownloadCount
        while freeSlots > 0, let download = requestManager.nextDownload() {
            do {
                let url = try downloadDelegate.prepareDownload(download: download, context: context)
                let objectID = download.managedObject.objectID
                let task: URLSessionDownloadTask
                if let data = resumeData.removeValue(forKey: objectID) {
                    task = urlSession.downloadTask(withResumeData: data)
                } else {
                    task = urlSession.downloadTask(with: url)
                }
                task.taskDescription = DownloadRequestManager.identifier(of: download)
                if let playable = download.element as? AbstractPlayable, playable.expectedDownloadSize > 0 {
                    task.countOfBytesClientExpectsToReceive = Int64(playable.expectedDownloadSize)
                }
                download.isDownloading = true
                guard library.saveContext() else {
                    task.cancel()
                    return
                }
                os_log("Fetching %s ...", log: log, type: .info, download.title)
                taskIdentifiers[objectID] = task.taskIdentifier
                task.resume()
                freeSlots -= 1
                isStorageWarningShown = false
            } catch DownloadError.noConnectivity {
                return // the network monitor goes on
            } catch DownloadError.notEnoughStorage {
                warnAboutStorage()
                return // goes on with the next start, added download or change to the foreground
            } catch {
                fail(download: download, error: error as? DownloadError ?? .fetchFailed)
                // Not even the error could be saved: the same download would come up again and again
                if download.errorDate == nil { return }
            }
        }
    }
    
    private func connect() {
        guard !isConnecting, requestManager.nextDownload() != nil else { return }
        isConnecting = true
        DispatchQueue.global().async {
            let isReached = self.downloadDelegate.connectToServer()
            self.perform {
                self.isConnecting = false
                if isReached {
                    self.isServerReached = true
                    self.startNextDownloads()
                } else {
                    self.pause()
                }
            }
        }
    }
    
    private func warnAboutStorage() {
        guard !isStorageWarningShown else { return }
        isStorageWarningShown = true
        eventLogger.error(topic: "Download Error", statusCode: .downloadError, message: "Downloads are paused: \(DownloadError.notEnoughStorage.description).", displayPopup: isFailWithPopupError)
    }
    
    func finish(download: Download, fileURL: URL) {
        if let responseError = downloadDelegate.validateDownloadedFile(at: fileURL) {
            os_log("Fetching %s API-ERROR StatusCode: %d, Message: %s", log: log, type: .error, download.title, responseError.statusCode, responseError.message)
            eventLogger.report(error: responseError, displayPopup: isFailWithPopupError)
            fail(download: download, error: .apiErrorResponse)
            return
        }
        do {
            try downloadDelegate.completedDownload(download: download, fileURL: fileURL, context: context)
        } catch {
            os_log("Storing %s FAILED: %s", log: log, type: .error, download.title, error.localizedDescription)
            fail(download: download, error: .fetchFailed)
            return
        }
        download.error = nil
        download.progress = 1.0
        download.finishDate = Date()
        let elementID = download.element?.uniqueID
        guard LibraryStorage(context: context).saveContext() else {
            fail(download: download, error: .notEnoughStorage)
            return
        }
        os_log("Fetching %s SUCCESS", log: log, type: .info, download.title)
        forgetTransfer(of: download)
        pausesInARow = 0
        guard let id = elementID else { return }
        // Observers update views: on the main thread, after the main context has merged the save
        persistentStorage.context.perform {
            self.notificationHandler.post(name: .downloadFinishedSuccess, object: self, userInfo: DownloadNotification(id: id).asNotificationUserInfo)
        }
    }
    
    /// The server or the network has a problem: pause the queue and try again, instead of failing one download after the other
    func retryLater(download: Download, resumeData data: Data? = nil) {
        let objectID = download.managedObject.objectID
        let attempts = (failedAttempts[objectID] ?? 0) + 1
        if attempts < Self.maxAttempts {
            failedAttempts[objectID] = attempts
            resumeData[objectID] = data
            download.reset()
            LibraryStorage(context: context).saveContext()
        } else {
            fail(download: download, error: .fetchFailed)
        }
        pause()
    }
    
    /// A download can be queued again while iOS still reports the end of its previous transfer
    func isOutdated(task: URLSessionTask, of download: Download) -> Bool {
        guard let currentIdentifier = taskIdentifiers[download.managedObject.objectID] else { return false }
        return currentIdentifier != task.taskIdentifier
    }
    
    private func forgetTransfer(of download: Download) {
        let objectID = download.managedObject.objectID
        failedAttempts[objectID] = nil
        resumeData[objectID] = nil
        taskIdentifiers[objectID] = nil
    }
    
    private func pause() {
        guard Date() >= pausedUntil else { return }
        let pause = min(10 * pow(2, Double(pausesInARow)), Self.maxPause)
        pausesInARow += 1
        pausedUntil = Date() + pause
        os_log("Paused for %d seconds", log: log, type: .info, Int(pause))
        DispatchQueue.global().asyncAfter(deadline: .now() + pause + 0.5) {
            self.perform { self.startNextDownloads() }
        }
    }
    
    func fail(download: Download, error: DownloadError) {
        forgetTransfer(of: download)
        download.error = error
        download.finishDate = Date()
        if error != .apiErrorResponse {
            os_log("Fetching %s FAILED: %s", log: log, type: .info, download.title, error.description)
            eventLogger.error(topic: "Download Error", statusCode: .downloadError, message: "Error \"\(error.description)\" occured while downloading object \"\(download.title)\".", displayPopup: isFailWithPopupError)
        }
        downloadDelegate.failedDownload(download: download, context: context)
        LibraryStorage(context: context).saveContext()
    }
    
}
