import XCTest
import CoreData
@testable import AmperfyKit

private class DownloadDelegateStub: DownloadManagerDelegate {
    var prepareError: DownloadError?
    var completionError: DownloadError?
    var onPrepare: (() -> Void)?
    var onConnect: (() -> Void)?
    
    var requestPredicate: NSPredicate { return DownloadMO.onlyPlayablesPredicate }
    var parallelDownloadsCount: Int { return 1 }
    var isServerReachable = true
    func connectToServer() -> Bool {
        onConnect?()
        return isServerReachable
    }
    func prepareDownload(download: Download, context: NSManagedObjectContext) throws -> URL {
        onPrepare?()
        throw prepareError ?? DownloadError.urlInvalid
    }
    func validateDownloadedFile(at fileURL: URL) -> ResponseError? { return nil }
    func completedDownload(download: Download, fileURL: URL, context: NSManagedObjectContext) throws {
        if let error = completionError { throw error }
    }
    func failedDownload(download: Download, context: NSManagedObjectContext) {}
}

class DownloadTest: XCTestCase {
    
    var cdHelper: CoreDataHelper!
    var library: LibraryStorage!
    var storage: PersistentStorage!
    private var delegate: DownloadDelegateStub!
    var queue: DownloadRequestManager!
    var songs: [Song]!

    override func setUp() {
        cdHelper = CoreDataHelper()
        library = cdHelper.createSeededStorage()
        storage = PersistentStorage()
        storage.persistentContainer = cdHelper.persistentContainer
        delegate = DownloadDelegateStub()
        queue = DownloadRequestManager(persistentStorage: storage, downloadDelegate: delegate)
        songs = library.getSongs().filter { !$0.isCached }
    }

    override func tearDown() {
        PlayableFileStore.deleteAll()
    }
    
    private func add(_ song: Song, isUrgent: Bool = false) {
        queue.add(objectIDs: [song.objectID], isUrgent: isUrgent)
    }
    
    private func startNext() -> Download? {
        let download = queue.nextDownload()
        download?.isDownloading = true
        try? queue.context.save()
        return download
    }
    
    private func storedDownloads(in context: NSManagedObjectContext) -> [Download] {
        return ((try? context.fetch(DownloadMO.creationDateSortedFetchRequest)) ?? []).map { Download(managedObject: $0) }
    }
    
    private func createManager() -> DownloadManager {
        let manager = DownloadManager(name: "Test", persistentStorage: storage, requestManager: queue, downloadDelegate: delegate, notificationHandler: EventNotificationHandler(), eventLogger: EventLogger(persistentContainer: cdHelper.persistentContainer))
        manager.urlSession = URLSession(configuration: .ephemeral, delegate: manager, delegateQueue: nil)
        return manager
    }
    
    // MARK: - Queue
    
    func testInterruptedDownloadIsQueuedAgain() {
        queue.context.performAndWait {
            add(songs[0])
            guard let download = startNext() else { XCTFail(); return }
            XCTAssertNil(queue.nextDownload())
            XCTAssertEqual(queue.activeDownloadCount, 1)
            
            queue.requeueActiveDownloads(exceptIdentifiers: [DownloadRequestManager.identifier(of: download)])
            XCTAssertNil(queue.nextDownload(), "iOS still transfers it")
            
            queue.requeueActiveDownloads()
            XCTAssertNotNil(queue.nextDownload())
            XCTAssertEqual(queue.activeDownloadCount, 0)
        }
    }
    
    func testFinishedDownloadWithoutFileCanBeDownloadedAgain() {
        queue.context.performAndWait {
            add(songs[0])
            startNext()?.finishDate = Date()
            try? queue.context.save()
            XCTAssertNil(queue.nextDownload())
            
            add(songs[0])
            XCTAssertNotNil(queue.nextDownload())
        }
    }
    
    func testCanceledDownloadCanBeDownloadedAgain() {
        queue.context.performAndWait {
            add(songs[0])
            queue.cancelDownloads()
            XCTAssertNil(queue.nextDownload())
            add(songs[0])
            XCTAssertNotNil(queue.nextDownload())
        }
    }
    
    func testCancelingSongsKeepsOtherAndFinishedDownloads() {
        let manager = createManager()
        queue.context.performAndWait {
            add(songs[0])
            startNext()?.finishDate = Date()
            queue.add(objectIDs: songs[1...3].map { $0.objectID }, isUrgent: false)
            XCTAssertEqual(startNext()?.element?.objectID, songs[1].objectID)
        }
        manager.cancelDownloads(for: Array(songs[0...2]))
        queue.context.performAndWait {
            XCTAssertEqual(queue.activeDownloadCount, 0)
            let downloads = storedDownloads(in: queue.context)
            XCTAssertEqual(Set(downloads.compactMap { $0.element?.objectID }), [songs[0].objectID, songs[3].objectID])
            queue.resetFailedDownloads()
            XCTAssertEqual(startNext()?.element?.objectID, songs[3].objectID)
            XCTAssertNil(startNext(), "Canceled songs don't come back")
        }
    }
    
    func testUrgentDownloadsGoFirstInTheirOrder() {
        queue.context.performAndWait {
            queue.add(objectIDs: songs[0...3].map { $0.objectID }, isUrgent: false)
            add(songs[3], isUrgent: true)
            Thread.sleep(forTimeInterval: 0.05)
            add(songs[2], isUrgent: true)
            let order = (0..<3).map { _ in startNext()?.element?.objectID }
            XCTAssertEqual(order, [songs[3].objectID, songs[2].objectID, songs[0].objectID])
        }
    }
    
    // MARK: - Manager
    
    func testLostConnectionDoesNotFailTheQueue() {
        delegate.prepareError = .noConnectivity
        let prepared = expectation(description: "prepared")
        prepared.assertForOverFulfill = false
        delegate.onPrepare = { prepared.fulfill() }
        let manager = createManager()
        manager.start()
        manager.download(objects: [songs[0], songs[1]])
        wait(for: [prepared], timeout: 5)
        queue.context.performAndWait {
            XCTAssertNotNil(startNext())
            XCTAssertNotNil(startNext())
        }
    }
    
    func testSilentServerDoesNotBlockStopping() {
        // The server never answers while the test runs
        let isTestDone = DispatchSemaphore(value: 0)
        defer { isTestDone.signal() }
        delegate.isServerReachable = false
        let connecting = expectation(description: "connecting")
        delegate.onConnect = {
            connecting.fulfill()
            isTestDone.wait()
        }
        let manager = createManager()
        manager.start()
        manager.download(objects: [songs[0]])
        wait(for: [connecting], timeout: 5)
        
        let stopped = expectation(description: "stopped")
        DispatchQueue.global().async {
            manager.stopAndWait()
            stopped.fulfill()
        }
        wait(for: [stopped], timeout: 2)
    }
    
    func testServerProblemIsRetriedBeforeItFails() {
        let manager = createManager()
        queue.context.performAndWait {
            add(songs[0])
            for _ in 1...2 {
                guard let download = startNext() else { XCTFail(); return }
                manager.retryLater(download: download)
                XCTAssertNil(download.error)
            }
            guard let download = startNext() else { XCTFail(); return }
            manager.retryLater(download: download)
            XCTAssertEqual(download.error, .fetchFailed)
            XCTAssertNil(queue.nextDownload())
        }
    }
    
    func testDownloadThatCanNotBeStoredIsNotFinishedSuccessfully() {
        let manager = createManager()
        delegate.completionError = .notEnoughStorage
        queue.context.performAndWait {
            add(songs[0])
            guard let download = startNext() else { XCTFail(); return }
            manager.finish(download: download, fileURL: URL(fileURLWithPath: "/dev/null"))
            XCTAssertFalse(download.isFinishedSuccessfully)
            XCTAssertNotNil(download.error)
        }
    }
    
    // MARK: - Files
    
    func testStoredFileKeepsItsFormatAndReplacesTheOldOne() throws {
        let padding = [UInt8](repeating: 0, count: 20)
        let flacURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(Array("fLaC".utf8) + padding).write(to: flacURL)
        let storedURL = try PlayableFileStore.store(fileAt: flacURL, forId: "a/b")
        XCTAssertEqual(storedURL.pathExtension, "flac")
        XCTAssertEqual(PlayableFileStore.url(forId: "a/b"), storedURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: flacURL.path))
        XCTAssertEqual(PlayableFileStore.sizeInByte, 24)
        
        let mp3URL = try PlayableFileStore.store(data: Data(Array("ID3".utf8) + padding), forId: "a/b")
        XCTAssertEqual(mp3URL.pathExtension, "mp3")
        XCTAssertFalse(FileManager.default.fileExists(atPath: storedURL.path))
        
        PlayableFileStore.delete(forId: "a/b")
        XCTAssertNil(PlayableFileStore.url(forId: "a/b"))
    }
    
    func testDeletedSongCacheCanBeDownloadedAgain() {
        queue.context.performAndWait {
            add(songs[0])
            startNext()?.finishDate = Date()
            try? queue.context.save()
        }
        library.deleteCompleteSongCache()
        XCTAssertEqual(library.cachedSongCount, 0)
        queue.context.performAndWait {
            queue.context.reset()
            add(songs[0])
            XCTAssertNotNil(queue.nextDownload())
        }
    }

    func testSongsOfOlderVersionsMoveOutOfTheDatabase() {
        guard let song = library.getSongs().first(where: { $0.isCached }) else { XCTFail(); return }
        let updater = LibraryUpdater(persistentStorage: storage, backendApi: MOCK_BackendApi())
        let context = cdHelper.persistentContainer.newBackgroundContext()
        updater.moveNextPlayableFile(context: context)
        let request: NSFetchRequest<PlayableFileMO> = PlayableFileMO.fetchRequest()
        request.predicate = NSPredicate(format: "%K != nil", #keyPath(PlayableFileMO.data))
        let isMoved = NSPredicate { _, _ in
            var remaining = -1
            context.performAndWait { remaining = (try? context.count(for: request)) ?? -1 }
            return remaining == 0
        }
        wait(for: [expectation(for: isMoved, evaluatedWith: nil)], timeout: 10)
        XCTAssertNotNil(PlayableFileStore.url(forId: song.id))
        XCTAssertTrue(song.isCached)
    }

}
