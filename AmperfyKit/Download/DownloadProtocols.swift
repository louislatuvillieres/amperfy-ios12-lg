import Foundation
import CoreData

public typealias CompleteHandlerBlock = () -> ()

public protocol DownloadManageable {
    var backgroundFetchCompletionHandler: CompleteHandlerBlock? { get set }
    /// Something on screen or about to be played: goes ahead of the bulk downloads
    func download(object: Downloadable)
    func download(objects: [Downloadable])
    func removeFinishedDownload(for object: Downloadable)
    func removeFinishedDownload(for objects: [Downloadable])
    func clearFinishedDownloads()
    func resetFailedDownloads()
    func cancelDownloads()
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
    /// .noConnectivity and .notEnoughStorage pause the whole queue, any other error fails this download only
    func prepareDownload(download: Download, context: NSManagedObjectContext) throws -> URL
    func validateDownloadedFile(at fileURL: URL) -> ResponseError?
    /// The file is deleted by the system afterwards: move it or read it
    func completedDownload(download: Download, fileURL: URL, context: NSManagedObjectContext) throws
    func failedDownload(download: Download, context: NSManagedObjectContext)
}

public protocol Downloadable: CustomEquatable {
    var objectID: NSManagedObjectID { get }
    var isCached: Bool { get }
    var displayString: String { get }
}

extension Downloadable {
    public var uniqueID: String { return objectID.uriRepresentation().absoluteString }
}
