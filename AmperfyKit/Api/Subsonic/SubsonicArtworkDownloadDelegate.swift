import Foundation
import CoreData
import UIKit
import os.log

class SubsonicArtworkDownloadDelegate: DownloadManagerDelegate {
        
    private let subsonicServerApi: SubsonicServerApi

    init(subsonicServerApi: SubsonicServerApi) {
        self.subsonicServerApi = subsonicServerApi
    }
    
    var requestPredicate: NSPredicate {
        return DownloadMO.onlyArtworksPredicate
    }
    
    var parallelDownloadsCount: Int {
        return 2
    }

    func connectToServer() -> ServerAnswer {
        return subsonicServerApi.connect()
    }

    func prepareDownload(download: Download, reservedBytes: Int64, context: NSManagedObjectContext) throws -> URL {
        guard let artwork = download.element as? Artwork else { throw DownloadError.fetchFailed }
        guard Reachability.isConnectedToNetwork() else { throw DownloadError.noConnectivity }
        guard let url = subsonicServerApi.generateUrl(forArtwork: artwork) else { throw DownloadError.urlInvalid }
        return url
    }
    
    func validateDownloadedFile(at fileURL: URL) -> ResponseError? {
        guard let data = try? Data(contentsOf: fileURL) else {
            return ResponseError(statusCode: 0, message: "Invalid download")
        }
        return subsonicServerApi.checkForErrorResponse(inData: data)
    }
    
    func completedDownload(download: Download, fileURL: URL, context: NSManagedObjectContext) throws {
        guard let artwork = download.element as? Artwork else { throw DownloadError.fetchFailed }
        let data = try Data(contentsOf: fileURL)
        guard let imageData = WebPImageDecoder.displayableImageData(from: data) else {
            // Undecodable WebP: keep it retryable instead of marking a blank image as done
            artwork.status = .FetchError
            return
        }
        artwork.status = .CustomImage
        artwork.setImage(fromData: imageData)
    }
    
    func failedDownload(download: Download, context: NSManagedObjectContext) {
        (download.element as? Artwork)?.status = .FetchError
    }

}
