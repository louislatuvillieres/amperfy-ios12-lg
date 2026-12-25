import Foundation
import CoreData

public class AutoDownloadLibrarySyncer {
    
    private let settings: PersistentStorage.Settings
    private let backendApi: BackendApi
    private let playableDownloadManager: DownloadManageable
    
    public init(settings: PersistentStorage.Settings, backendApi: BackendApi, playableDownloadManager: DownloadManageable) {
        self.settings = settings
        self.backendApi = backendApi
        self.playableDownloadManager = playableDownloadManager
    }
    
    public func syncLatestLibraryElements(context: NSManagedObjectContext) {
        let library = LibraryStorage(context: context)
        let syncer = self.backendApi.createLibrarySyncer()
        let oldRecentSongs = Set(library.getRecentSongs())
        syncer.syncLatestLibraryElements(library: library)
        if settings.isAutoDownloadLatestSongsActive {
            let updatedRecentSongs = Set(library.getRecentSongs())
            let newAddedRecentSongs = updatedRecentSongs.subtracting(oldRecentSongs)
            playableDownloadManager.download(objects: Array(newAddedRecentSongs))
        }
    }
    
}
