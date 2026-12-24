import Foundation
import CoreData
import os.log

public class LibraryUpdater {
    
    private let log = OSLog(subsystem: "Amperfy", category: "BackgroundSyncer")
    private let persistentStorage : PersistentStorage
    private let backendApi: BackendApi

    init(persistentStorage: PersistentStorage, backendApi: BackendApi) {
        self.persistentStorage = persistentStorage
        self.backendApi = backendApi
    }
    
    public func performBlockingLibraryUpdatesIfNeeded() {
        if persistentStorage.librarySyncVersion < .v9 {
            os_log("Perform blocking library update (START): Artwork ids", log: log, type: .info)
            updateArtworkIdStructure()
            os_log("Perform blocking library update (DONE): Artwork ids", log: log, type: .info)
        }
    }
    
    /// Older versions stored the audio in the database: move it to files, one song at a time
    public func movePlayableFilesOutOfDatabaseInBackground() {
        moveNextPlayableFile(context: persistentStorage.persistentContainer.newBackgroundContext())
    }
    
    func moveNextPlayableFile(context: NSManagedObjectContext) {
        context.perform {
            let fetchRequest: NSFetchRequest<PlayableFileMO> = PlayableFileMO.fetchRequest()
            fetchRequest.predicate = NSPredicate(format: "%K != nil", #keyPath(PlayableFileMO.data))
            fetchRequest.fetchLimit = 1
            guard let file = (try? context.fetch(fetchRequest))?.first, let data = file.data else { return }
            do {
                if data.prefix(4).elementsEqual("OggS".utf8) || file.info == nil {
                    // Opus and OGG were stored untranscoded, iOS can't play them: allow a new download
                    context.delete(file)
                } else if let playable = file.info {
                    if PlayableFileStore.url(forId: playable.id) == nil {
                        _ = try PlayableFileStore.store(data: data, forId: playable.id)
                    }
                    file.data = nil
                }
            } catch {
                // Typically a full device: the song stays playable from the database, the next app start tries again
                os_log("Moving a downloaded song failed: %s", log: self.log, type: .error, error.localizedDescription)
                return
            }
            guard LibraryStorage(context: context).saveContext() else { return }
            context.reset()
            self.moveNextPlayableFile(context: context)
        }
    }
    
    private func updateArtworkIdStructure() {
        // Extract artwork info from URL
        let library = LibraryStorage(context: persistentStorage.context)
        var artworks = library.getArtworks()
        for artwork in artworks {
            if let artworkUrlInfo = self.backendApi.extractArtworkInfoFromURL(urlString: artwork.url) {
                artwork.type = artworkUrlInfo.type
                artwork.id = artworkUrlInfo.id
            } else {
                library.deleteArtwork(artwork: artwork)
            }
        }
        library.saveContext()

        // Delete duplicate artworks
        artworks = library.getArtworks()
        var uniqueArtworks: [String: Artwork] = [:]
        for artwork in artworks {
            if let existingArtwork = uniqueArtworks[artwork.uniqueID] {
                artwork.owners.forEach{ $0.artwork = existingArtwork }
                library.deleteArtwork(artwork: artwork)
            } else {
                uniqueArtworks[artwork.uniqueID] = artwork
            }
        }
        library.saveContext()
    }
    
}
