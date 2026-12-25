import Foundation

public class DuplicateEntitiesResolver {
    
    private let persistentStorage: PersistentStorage
    
    init(persistentStorage: PersistentStorage) {
        self.persistentStorage = persistentStorage
    }
    
    /// Once per app start, in the background
    public func start() {
        persistentStorage.persistentContainer.performBackgroundTask { context in
            let library = LibraryStorage(context: context)
            func resolve(_ entityName: String, with resolveDuplicates: ([LibraryDuplicateInfo]) -> Void) {
                resolveDuplicates(library.findDuplicates(for: entityName).filter { !$0.id.isEmpty })
                library.saveContext()
            }
            resolve(Artist.typeName, with: library.resolveArtistsDuplicates)
            resolve(Album.typeName, with: library.resolveAlbumsDuplicates)
            resolve(Song.typeName, with: library.resolveSongsDuplicates)
            resolve(Playlist.typeName, with: library.resolvePlaylistsDuplicates)
        }
    }
    
}
