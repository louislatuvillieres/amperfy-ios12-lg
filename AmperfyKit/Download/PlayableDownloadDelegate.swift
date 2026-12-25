import Foundation
import CoreData
import UIKit

class PlayableDownloadDelegate: DownloadManagerDelegate {

    private let backendApi: BackendApi
    private let artworkExtractor: EmbeddedArtworkExtractor

    init(backendApi: BackendApi, artworkExtractor: EmbeddedArtworkExtractor) {
        self.backendApi = backendApi
        self.artworkExtractor = artworkExtractor
    }
    
    var requestPredicate: NSPredicate {
        return DownloadMO.onlyPlayablesPredicate
    }
    
    private static let minFreeStorageInByte: Int64 = 200 * 1024 * 1024
    /// API errors are a few hundred bytes of XML: anything bigger is the requested file
    private static let maxErrorResponseSizeInByte = 64 * 1024
    
    var parallelDownloadsCount: Int {
        return 4
    }

    func connectToServer() -> ServerAnswer {
        return backendApi.connect()
    }

    func prepareDownload(download: Download, reservedBytes: Int64, context: NSManagedObjectContext) throws -> URL {
        guard let playable = download.element as? AbstractPlayable else {
            throw DownloadError.fetchFailed
        }
        guard !playable.isCached else {
            throw DownloadError.alreadyDownloaded 
        }
        // Keep room for the database and the system
        let neededBytes = Self.minFreeStorageInByte + reservedBytes + Int64(playable.expectedDownloadSize)
        if let freeBytes = UIDevice.availableDiskCapacityInByte, freeBytes < neededBytes {
            throw DownloadError.notEnoughStorage
        }
        guard Reachability.isConnectedToNetwork() else {
            throw DownloadError.noConnectivity
        }
        guard let url = backendApi.generateUrl(forDownloadingPlayable: playable) else {
            throw DownloadError.urlInvalid
        }
        return url
    }
    
    func validateDownloadedFile(at fileURL: URL) -> ResponseError? {
        guard let size = fileURL.fileSizeInByte, size <= Self.maxErrorResponseSizeInByte,
              let data = try? Data(contentsOf: fileURL)
        else { return nil }
        return backendApi.checkForErrorResponse(inData: data)
    }

    func completedDownload(download: Download, fileURL: URL, context: NSManagedObjectContext) throws {
        guard let playable = download.element as? AbstractPlayable else {
            throw DownloadError.fetchFailed
        }
        _ = try PlayableFileStore.store(fileAt: fileURL, forId: playable.id)
        let library = LibraryStorage(context: context)
        if !playable.isCached {
            library.createPlayableFile().info = playable
        }
    }
    
    func processStoredDownload(download: Download, context: NSManagedObjectContext) {
        guard let playable = download.element as? AbstractPlayable, let fileURL = PlayableFileStore.url(forId: playable.id) else { return }
        artworkExtractor.extractEmbeddedArtwork(library: LibraryStorage(context: context), playable: playable, fileURL: fileURL)
    }
    
    func failedDownload(download: Download, context: NSManagedObjectContext) {
        // The file may be in place already when saving the database failed
        if let playable = download.element as? AbstractPlayable, !playable.isCached {
            PlayableFileStore.delete(forId: playable.id)
        }
    }
    
}
