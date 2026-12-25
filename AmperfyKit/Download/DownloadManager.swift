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
    /// Covers: many don't exist, so the first "not found" counts. A song must be there: try again before giving up.
    var isMissingFileNormal = false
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
    
    static let maxAttempts = 5
    /// Doubles with every attempt: 30 s, 1, 2 and 4 minutes
    private static let firstRetryDelay: TimeInterval = 30
    private static let maxPause: TimeInterval = 60
    /// So many different songs in a row point to the server, even when it answers: its music disk may be missing
    static let serverTroubleSongCount = 5
    /// The server converts these while it sends them: don't ask for hundreds at once
    private static let maxTranscodeCount = 50
    
    private let persistentStorage: PersistentStorage
    let downloadDelegate: DownloadManagerDelegate
    private let notificationHandler: EventNotificationHandler
    private let eventLogger: EventLogger
    private let networkMonitor = NWPathMonitor()
    private var context: NSManagedObjectContext { return requestManager.context }
    
    private var isRunning = false
    private var transferLimit: Int
    private var isConnecting = false
    private var isServerReached = false
    private var isStorageWarningShown = false
    private var isLoginWarningShown = false
    /// Lets an interrupted transfer go on where it stopped; the partial file itself is kept by iOS
    var resumeData = [NSManagedObjectID: Data]()
    private var taskIdentifiers = [NSManagedObjectID: Int]()
    private var failedAttempts = [NSManagedObjectID: Int]()
    private var failedSinceLastSuccess = Set<NSManagedObjectID>()
    /// Failed transfers, until the server says whether it is the song or the server itself
    private var suspects = [NSManagedObjectID: DownloadError]()
    /// Failed downloads wait here while the others go on
    private var retryDates = [NSManagedObjectID: Date]()
    private var retriedAtStart = Set<NSManagedObjectID>()
    private var unreportedFailureCount = 0
    private var pausedUntil = Date.distantPast
    private var pausesInARow = 0
    
    private let activityLock = NSLock()
    private var lockedActivity = DownloadActivity()
    var activity: DownloadActivity {
        activityLock.lock()
        defer { activityLock.unlock() }
        return lockedActivity
    }
    
    func updateActivity(_ change: (inout DownloadActivity) -> Void) {
        activityLock.lock()
        defer { activityLock.unlock() }
        change(&lockedActivity)
    }
    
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
            self.failedAttempts.removeAll()
            self.failedSinceLastSuccess.removeAll()
            self.retryDates.removeAll()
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
                    if !self.isMissingFileNormal {
                        self.retriedAtStart = Set(self.requestManager.resetFailedDownloads(isCanceledIncluded: false))
                    }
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
            forgetAllTransfers()
            context.reset()
        }
        cancelTransfers()
    }
    
    func cancelDownloads() {
        perform {
            self.requestManager.cancelDownloads()
            self.forgetAllTransfers()
            self.cancelTransfers()
        }
    }
    
    func cancelDownloads(for objects: [Downloadable]) {
        let objectIDs = objects.map { $0.objectID }
        perform {
            let canceledDownloads = self.requestManager.cancelDownloads(objectIDs: objectIDs)
            canceledDownloads.forEach { self.forgetTransfer(of: $0.managedObject.objectID) }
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
            if isInForeground { self.pausedUntil = .distantPast }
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
        let activePlayables = requestManager.activeDownloads.map { $0.element as? AbstractPlayable }
        var freeSlots = transferLimit - activePlayables.count
        var transcodeCount = activePlayables.filter { $0?.isOriginalFilePlayable == false }.count
        var reservedBytes = activePlayables.reduce(Int64(0)) { $0 + Int64($1?.expectedDownloadSize ?? 0) }
        while freeSlots > 0, let download = nextDueDownload(isTranscodeAllowed: transcodeCount < Self.maxTranscodeCount) {
            let playable = download.element as? AbstractPlayable
            do {
                let url = try downloadDelegate.prepareDownload(download: download, reservedBytes: reservedBytes, context: context)
                let objectID = download.managedObject.objectID
                let task: URLSessionDownloadTask
                if let data = resumeData.removeValue(forKey: objectID) {
                    task = urlSession.downloadTask(withResumeData: data)
                } else {
                    task = urlSession.downloadTask(with: url)
                }
                task.taskDescription = DownloadRequestManager.identifier(of: download)
                let expectedBytes = Int64(playable?.expectedDownloadSize ?? 0)
                if expectedBytes > 0 { task.countOfBytesClientExpectsToReceive = expectedBytes }
                download.isDownloading = true
                guard library.saveContext() else {
                    task.cancel()
                    return
                }
                os_log("Fetching %s ...", log: log, type: .info, download.title)
                taskIdentifiers[objectID] = task.taskIdentifier
                task.resume()
                freeSlots -= 1
                reservedBytes += expectedBytes
                if playable?.isOriginalFilePlayable == false { transcodeCount += 1 }
                isStorageWarningShown = false
                updateActivity { $0.state = .running }
            } catch DownloadError.alreadyDownloaded {
                download.progress = 1.0
                download.finishDate = Date()
                guard library.saveContext() else { return }
            } catch DownloadError.noConnectivity {
                updateActivity { $0.state = .noConnection }
                return // the network monitor goes on
            } catch DownloadError.notEnoughStorage {
                // Maybe only the running transfers need the space: look again when one of them ends
                guard requestManager.activeDownloadCount == 0 else { return }
                updateActivity { $0.state = .storageFull }
                warnAboutStorage()
                return // goes on with the next start, added download or change to the foreground
            } catch {
                fail(download: download, error: error as? DownloadError ?? .fetchFailed)
                // Not even the error could be saved: the same download would come up again and again
                if download.errorDate == nil { return }
            }
        }
        if requestManager.activeDownloadCount == 0, let retryDate = retryDates.values.filter({ $0 > Date() }).min() {
            updateActivity { $0.state = .retryingFailed(retryDate: retryDate) }
        }
        reportFailuresAtTheEnd()
    }
    
    func nextDueDownload(isTranscodeAllowed: Bool = true) -> Download? {
        let now = Date()
        return requestManager.nextDownload(excluding: Set(retryDates.filter { $0.value > now }.keys), isTranscodeAllowed: isTranscodeAllowed)
    }
    
    /// One message for the whole queue, not one per song
    private func reportFailuresAtTheEnd() {
        guard unreportedFailureCount > 0, requestManager.activeDownloadCount == 0, requestManager.nextDownload() == nil else { return }
        let songs = unreportedFailureCount == 1 ? "1 song" : "\(unreportedFailureCount) songs"
        unreportedFailureCount = 0
        eventLogger.error(topic: "Download Error", statusCode: .downloadError, message: "\(songs) could not be downloaded. The Downloads screen shows why.", displayPopup: true)
    }
    
    private func connect() {
        guard !isConnecting, !suspects.isEmpty || nextDueDownload() != nil else { return }
        isConnecting = true
        DispatchQueue.global().async {
            let answer = self.downloadDelegate.connectToServer()
            self.perform {
                self.isConnecting = false
                self.handle(answer)
                self.startNextDownloads()
            }
        }
    }
    
    func handle(_ answer: ServerAnswer) {
        let failedTransfers = suspects
        suspects.removeAll()
        isServerReached = answer == .reached
        switch answer {
        case .reached:
            pausesInARow = 0
            isLoginWarningShown = false
            updateActivity { $0.state = .running }
            // The server is fine, so it is about these songs
            failedTransfers.forEach { countFailedAttempt(of: $0.key, error: $0.value) }
        case .unreachable:
            pause()
        case .loginRefused:
            // Until the app is opened again, the network changes or the user asks for a retry
            pausedUntil = .distantFuture
            updateActivity { $0.state = .loginRefused }
            guard !isLoginWarningShown, isFailWithPopupError else { return }
            isLoginWarningShown = true
            eventLogger.error(topic: "Download Error", statusCode: .downloadError, message: "Downloads are paused: the server refused the user name or password.", displayPopup: true)
        }
    }
    
    private func countFailedAttempt(of objectID: NSManagedObjectID, error: DownloadError) {
        guard let download = requestManager.download(withObjectID: objectID), download.isWaiting else { return }
        failedSinceLastSuccess.insert(objectID)
        var attempts = (failedAttempts[objectID] ?? 0) + 1
        if attempts >= Self.maxAttempts {
            guard failedSinceLastSuccess.count >= Self.serverTroubleSongCount else {
                fail(download: download, error: error)
                return
            }
            attempts = Self.maxAttempts - 1
        }
        failedAttempts[objectID] = attempts
        let delay = Self.firstRetryDelay * pow(2, Double(attempts - 1))
        retryDates[objectID] = Date() + delay
        startNextDownloads(after: delay)
    }
    
    private func startNextDownloads(after delay: TimeInterval) {
        DispatchQueue.global().asyncAfter(deadline: .now() + delay + 0.5) { [weak self] in
            self?.perform { self?.startNextDownloads() }
        }
    }
    
    private func warnAboutStorage() {
        guard !isStorageWarningShown else { return }
        isStorageWarningShown = true
        eventLogger.error(topic: "Download Error", statusCode: .downloadError, message: "Downloads are paused: \(DownloadError.notEnoughStorage.description).", displayPopup: isFailWithPopupError)
    }
    
    /// True when the file is stored
    func finish(download: Download, fileURL: URL) -> Bool {
        if let responseError = downloadDelegate.validateDownloadedFile(at: fileURL) {
            os_log("Fetching %s API-ERROR StatusCode: %d, Message: %s", log: log, type: .error, download.title, responseError.statusCode, responseError.message)
            handleFailure(of: download, error: .apiErrorResponse)
            return false
        }
        do {
            try downloadDelegate.completedDownload(download: download, fileURL: fileURL, context: context)
        } catch {
            os_log("Storing %s FAILED: %{public}s", log: log, type: .error, download.title, error.localizedDescription)
            fail(download: download, error: .fetchFailed)
            return false
        }
        download.error = nil
        download.progress = 1.0
        download.finishDate = Date()
        guard LibraryStorage(context: context).saveContext() else {
            fail(download: download, error: .notEnoughStorage)
            return false
        }
        os_log("Fetching %s SUCCESS", log: log, type: .info, download.title)
        failedSinceLastSuccess.removeAll()
        forgetTransfer(of: download.managedObject.objectID)
        return true
    }
    
    /// After a successful finish(), once the next transfers are running
    func processStored(download: Download) {
        let elementID = download.element?.uniqueID
        downloadDelegate.processStoredDownload(download: download, context: context)
        LibraryStorage(context: context).saveContext()
        guard let id = elementID else { return }
        // Observers update views: on the main thread, after the main context has merged the save
        persistentStorage.context.perform {
            self.notificationHandler.post(name: .downloadFinishedSuccess, object: self, userInfo: DownloadNotification(id: id).asNotificationUserInfo)
        }
    }
    
    func handleFailure(of download: Download, error: DownloadError, resumeData data: Data? = nil) {
        if isMissingFileNormal, error.isAboutFile {
            fail(download: download, error: error)
        } else {
            retryLater(download: download, error: error, resumeData: data)
        }
    }
    
    /// Back into the queue. The next start asks the server first: when it has a problem, no download loses an attempt.
    func retryLater(download: Download, error: DownloadError, resumeData data: Data? = nil) {
        os_log("Fetching %s failed, again later: %s", log: log, type: .info, download.title, error.description)
        let objectID = download.managedObject.objectID
        resumeData[objectID] = data
        download.reset()
        LibraryStorage(context: context).saveContext()
        // During a pause the server is known to be away
        if Date() >= pausedUntil { suspects[objectID] = error }
        isServerReached = false
    }
    
    /// A download can be queued again while iOS still reports the end of its previous transfer
    func isOutdated(task: URLSessionTask, of download: Download) -> Bool {
        guard let currentIdentifier = taskIdentifiers[download.managedObject.objectID] else { return false }
        return currentIdentifier != task.taskIdentifier
    }
    
    private func forgetTransfer(of objectID: NSManagedObjectID) {
        failedAttempts[objectID] = nil
        failedSinceLastSuccess.remove(objectID)
        suspects[objectID] = nil
        retryDates[objectID] = nil
        resumeData[objectID] = nil
        taskIdentifiers[objectID] = nil
    }
    
    private func forgetAllTransfers() {
        failedAttempts.removeAll()
        failedSinceLastSuccess.removeAll()
        suspects.removeAll()
        retryDates.removeAll()
        resumeData.removeAll()
        unreportedFailureCount = 0
    }
    
    private func pause() {
        guard Date() >= pausedUntil else { return }
        let pause = min(5 * pow(2, Double(pausesInARow)), Self.maxPause)
        pausesInARow += 1
        pausedUntil = Date() + pause
        os_log("Paused for %d seconds", log: log, type: .info, Int(pause))
        let retryDate = pausedUntil
        updateActivity { $0.state = .serverUnreachable(retryDate: retryDate) }
        startNextDownloads(after: pause)
    }
    
    func fail(download: Download, error: DownloadError) {
        let objectID = download.managedObject.objectID
        forgetTransfer(of: objectID)
        // Failed again after the automatic retry: the user already knows
        if retriedAtStart.remove(objectID) == nil, isFailWithPopupError { unreportedFailureCount += 1 }
        download.error = error
        download.finishDate = Date()
        os_log("Fetching %s FAILED: %s", log: log, type: .info, download.title, error.description)
        downloadDelegate.failedDownload(download: download, context: context)
        LibraryStorage(context: context).saveContext()
    }
    
}
