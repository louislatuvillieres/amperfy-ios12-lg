import Foundation
import CoreData

public typealias CompleteHandlerBlock = () -> ()

/// What the queue does right now, for the Downloads screen
public struct DownloadActivity {
    public enum State: Equatable {
        case running
        case noConnection
        case serverUnreachable(retryDate: Date)
        /// Only songs that failed before are left
        case retryingFailed(retryDate: Date)
        case loginRefused
        case storageFull
    }
    public var state = State.running
    /// Since the app started
    public var receivedBytes: Int64 = 0
}

public protocol DownloadManageable {
    /// Can be read from any thread
    var activity: DownloadActivity { get }
    var backgroundFetchCompletionHandler: CompleteHandlerBlock? { get set }
    /// Something on screen or about to be played: goes ahead of the bulk downloads
    func download(object: Downloadable)
    func download(objects: [Downloadable])
    func removeFinishedDownload(for objects: [Downloadable])
    func clearFinishedDownloads()
    func resetFailedDownloads()
    func cancelDownloads()
    /// Finished downloads stay
    func cancelDownloads(for objects: [Downloadable])
    func start()
    /// Stops the transfers but keeps the queue: start() goes on with it
    func suspend()
    /// Stops the transfers and cancels the queue
    func stopAndWait()
}

/// Every call comes from the queue of the given context (never the main thread); the manager saves the context
public protocol DownloadManagerDelegate {
    var requestPredicate: NSPredicate { get }
    var parallelDownloadsCount: Int { get }
    /// The one call that may wait for the server, so it never comes from the context's queue
    func connectToServer() -> ServerAnswer
    /// reservedBytes: what the running transfers will still store.
    /// .noConnectivity and .notEnoughStorage pause the whole queue, any other error fails this download only
    func prepareDownload(download: Download, reservedBytes: Int64, context: NSManagedObjectContext) throws -> URL
    func validateDownloadedFile(at fileURL: URL) -> ResponseError?
    /// The file is deleted by the system afterwards: move it or read it
    func completedDownload(download: Download, fileURL: URL, context: NSManagedObjectContext) throws
    /// Slow work on the stored file: the next transfers are already running
    func processStoredDownload(download: Download, context: NSManagedObjectContext)
    func failedDownload(download: Download, context: NSManagedObjectContext)
}

extension DownloadManagerDelegate {
    public func processStoredDownload(download: Download, context: NSManagedObjectContext) { }
}

public protocol Downloadable: CustomEquatable {
    var objectID: NSManagedObjectID { get }
    var isCached: Bool { get }
    var displayString: String { get }
}

extension Downloadable {
    public var uniqueID: String { return objectID.uriRepresentation().absoluteString }
}
