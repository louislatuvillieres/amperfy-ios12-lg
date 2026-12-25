import Foundation
import CoreData

/// The download queue in the database. It has its own context, so the main thread is never involved:
/// call everything from within context.perform or context.performAndWait.
class DownloadRequestManager {

    let context: NSManagedObjectContext
    private let downloadDelegate: DownloadManagerDelegate
    private var library: LibraryStorage { return LibraryStorage(context: context) }
    
    init(persistentStorage: PersistentStorage, downloadDelegate: DownloadManagerDelegate) {
        self.context = persistentStorage.persistentContainer.newBackgroundContext()
        self.downloadDelegate = downloadDelegate
    }
    
    // MARK: - Add and remove
    
    func add(objectIDs: [NSManagedObjectID], isUrgent: Bool) {
        for (n, objectID) in objectIDs.enumerated() {
            guard let element = try? context.existingObject(with: objectID) else { continue }
            add(element: element, isUrgent: isUrgent)
            if n % 500 == 499 {
                library.saveContext()
            }
        }
        library.saveContext()
    }
    
    // The queue is sorted by creation date: dates in January 1970 come first and keep their own order
    private static let urgentDateLimit = Date(timeIntervalSince1970: 60 * 60 * 24 * 365)
    private static var urgentDate: Date { return Date(timeIntervalSince1970: Date().timeIntervalSince1970 / 1000) }
    
    private func add(element: NSManagedObject, isUrgent: Bool) {
        let playableMO = element as? AbstractPlayableMO
        let artworkMO = element as? ArtworkMO
        let download: Download
        if let existingMO = playableMO?.download ?? artworkMO?.download {
            download = Download(managedObject: existingMO)
            // Finished, but the file was deleted or never made it to the storage
            let isFileMissing = download.isFinishedSuccessfully && playableMO != nil && playableMO?.file == nil
            if download.errorDate != nil || isFileMissing {
                download.reset()
            }
        } else {
            download = library.createDownload()
            download.id = element.objectID.uriRepresentation().absoluteString
            download.managedObject.playable = playableMO
            download.managedObject.artwork = artworkMO
        }
        if isUrgent, download.isWaiting, let creationDate = download.creationDate, creationDate > Self.urgentDateLimit {
            download.creationDate = Self.urgentDate
        }
    }
    
    func removeFinishedDownloads(objectIDs: [NSManagedObjectID]) {
        for objectID in objectIDs {
            let element = try? context.existingObject(with: objectID)
            guard let downloadMO = (element as? AbstractPlayableMO)?.download ?? (element as? ArtworkMO)?.download,
                  downloadMO.finishDate != nil
            else { continue }
            context.delete(downloadMO)
        }
        library.saveContext()
    }
    
    func clearFinishedDownloads() {
        fetch(Self.finishedPredicate).forEach { library.deleteDownload($0) }
        library.saveContext()
    }
    
    func clearAllDownloadsIfAllHaveFinished() {
        guard fetch(NSPredicate(format: "%K == nil", #keyPath(DownloadMO.startDate))).isEmpty else { return }
        fetch(nil).forEach { library.deleteDownload($0) }
        library.saveContext()
    }
    
    // MARK: - Work through the queue
    
    private static let finishedPredicate = NSCompoundPredicate(orPredicateWithSubpredicates: [
        NSPredicate(format: "%K != nil", #keyPath(DownloadMO.finishDate)),
        NSPredicate(format: "%K != nil", #keyPath(DownloadMO.errorDate))
    ])
    private static let unfinishedPredicate = NSCompoundPredicate(notPredicateWithSubpredicate: finishedPredicate)
    private static let waitingPredicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
        unfinishedPredicate,
        NSPredicate(format: "%K == nil", #keyPath(DownloadMO.startDate))
    ])
    private static let originalFilePredicate = NSPredicate(format: "%K IN %@", #keyPath(DownloadMO.playable.contentType), AbstractPlayable.nativeContentTypes as NSSet)
    private static let activePredicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
        unfinishedPredicate,
        NSPredicate(format: "%K != nil", #keyPath(DownloadMO.startDate))
    ])
    
    var activeDownloads: [Download] {
        let fetchRequest = request(Self.activePredicate)
        fetchRequest.relationshipKeyPathsForPrefetching = [#keyPath(DownloadMO.playable)]
        return ((try? context.fetch(fetchRequest)) ?? []).map { Download(managedObject: $0) }
    }
    
    var activeDownloadCount: Int {
        return (try? context.count(for: request(Self.activePredicate))) ?? 0
    }
    
    /// Save a started download before asking for the next one: the fetch limit applies to the stored state
    func nextDownload(excluding excludedIDs: Set<NSManagedObjectID> = [], isTranscodeAllowed: Bool = true) -> Download? {
        let predicate = isTranscodeAllowed ? Self.waitingPredicate : NSCompoundPredicate(andPredicateWithSubpredicates: [Self.waitingPredicate, Self.originalFilePredicate])
        return fetch(predicate, limit: excludedIDs.count + 1).first { !excludedIDs.contains($0.managedObject.objectID) }
    }
    
    /// The identifier a transfer carries as its taskDescription: it survives a relaunch of the app
    static func identifier(of download: Download) -> String {
        return download.managedObject.objectID.uriRepresentation().absoluteString
    }
    
    func download(withIdentifier identifier: String?) -> Download? {
        guard let identifier = identifier, let uri = URL(string: identifier),
              let objectID = context.persistentStoreCoordinator?.managedObjectID(forURIRepresentation: uri),
              let downloadMO = try? context.existingObject(with: objectID) as? DownloadMO
        else { return nil }
        return Download(managedObject: downloadMO)
    }
    
    func download(withObjectID objectID: NSManagedObjectID) -> Download? {
        return (try? context.existingObject(with: objectID) as? DownloadMO).map { Download(managedObject: $0) }
    }
    
    /// Back into the queue: started downloads whose transfer is gone (crash, app killed)
    func requeueActiveDownloads(exceptIdentifiers runningIdentifiers: Set<String> = []) {
        for download in fetch(Self.activePredicate) where !runningIdentifiers.contains(Self.identifier(of: download)) {
            download.reset()
        }
        library.saveContext()
    }
    
    /// Removed, not marked as failed: "Retry failed downloads" must not bring them back
    func cancelDownloads() {
        fetch(Self.unfinishedPredicate).forEach { library.deleteDownload($0) }
        library.saveContext()
    }
    
    /// Returns the canceled downloads, finished ones are kept
    func cancelDownloads(objectIDs: [NSManagedObjectID]) -> [Download] {
        let canceledDownloads: [Download] = objectIDs.compactMap { objectID in
            let element = try? context.existingObject(with: objectID)
            guard let downloadMO = (element as? AbstractPlayableMO)?.download ?? (element as? ArtworkMO)?.download,
                  downloadMO.finishDate == nil, downloadMO.errorDate == nil
            else { return nil }
            return Download(managedObject: downloadMO)
        }
        canceledDownloads.forEach { library.deleteDownload($0) }
        library.saveContext()
        return canceledDownloads
    }
    
    /// Returns the downloads that are back in the queue
    @discardableResult
    func resetFailedDownloads(isCanceledIncluded: Bool = true) -> [NSManagedObjectID] {
        let failedDownloads = fetch(NSPredicate(format: "%K != nil", #keyPath(DownloadMO.errorDate))).filter { isCanceledIncluded || !$0.isCanceled }
        failedDownloads.forEach { $0.reset() }
        library.saveContext()
        return failedDownloads.map { $0.managedObject.objectID }
    }
    
    private func request(_ predicate: NSPredicate?) -> NSFetchRequest<DownloadMO> {
        let fetchRequest = DownloadMO.creationDateSortedFetchRequest
        fetchRequest.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [downloadDelegate.requestPredicate, predicate].compactMap { $0 })
        return fetchRequest
    }
    
    private func fetch(_ predicate: NSPredicate?, limit: Int = 0) -> [Download] {
        let fetchRequest = request(predicate)
        fetchRequest.fetchLimit = limit
        return ((try? context.fetch(fetchRequest)) ?? []).map { Download(managedObject: $0) }
    }

}
