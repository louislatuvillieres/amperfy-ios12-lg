import Foundation
import CoreData
import os.log

class SubsonicLibrarySyncer: LibrarySyncer {

    private let subsonicServerApi: SubsonicServerApi
    private let log = OSLog(subsystem: "Amperfy", category: "SubsonicLibSyncer")
    
    public private(set) var artistCount: Int = 0
    public private(set) var albumCount: Int = 1
    public private(set) var songCount: Int = 1
    public private(set) var genreCount: Int = 1
    public private(set) var playlistCount: Int = 1
    public private(set) var podcastCount: Int = 1
    
    var isSyncAllowed: Bool {
        return Reachability.isConnectedToNetwork()
    }
    
    init(subsonicServerApi: SubsonicServerApi) {
        self.subsonicServerApi = subsonicServerApi
    }
    
    func sync(currentContext: NSManagedObjectContext, persistentContainer: NSPersistentContainer, statusNotifyier: SyncCallbacks?) -> Bool {
        let taskGroup = ConcurrentTaskGroup(taskSlotsCount: 5)
        let syncLibrary = LibraryStorage(context: currentContext)

        let syncWave = syncLibrary.createSyncWave()
        syncWave.setMetaData(fromLibraryChangeDates: LibraryChangeDates())
        syncLibrary.saveContext()

        statusNotifyier?.notifySyncStarted(ofType: .genre)
        let genreParser = SsGenreParserDelegate(library: syncLibrary, syncWave: syncWave, parseNotifier: statusNotifyier)
        subsonicServerApi.requestGenres(parserDelegate: genreParser)
        syncLibrary.saveContext()
        
        statusNotifyier?.notifySyncStarted(ofType: .artist)
        let artistParser = SsArtistParserDelegate(library: syncLibrary, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi, parseNotifier: statusNotifyier)
        subsonicServerApi.requestArtists(parserDelegate: artistParser)
        syncLibrary.saveContext()
        guard artistParser.isValidResponse else { return false }
         
        let artists = syncLibrary.getArtists().filter{ !$0.id.isEmpty }
        albumCount = artists.count
        statusNotifyier?.notifySyncStarted(ofType: .album)
        let failureLock = NSLock()
        var failureCount = 0
        let artistBatches = artists.chunked(intoSubarrayCount: taskGroup.maxTaskSlots)
        for artistBatch in artistBatches {
            taskGroup.waitForSlot()
            persistentContainer.performBackgroundTask() { (context) in
                let batchLibrary = LibraryStorage(context: context)
                for artist in artistBatch {
                    failureLock.lock()
                    let isServerGone = failureCount >= taskGroup.maxTaskSlots
                    failureLock.unlock()
                    guard !isServerGone else { break }
                    let artistMO = try! context.existingObject(with: artist.managedObject.objectID) as! ArtistMO
                    let artistContext = Artist(managedObject: artistMO)
                    let syncWaveMO = try! context.existingObject(with: syncWave.managedObject.objectID) as! SyncWaveMO
                    let syncWaveContext = SyncWave(managedObject: syncWaveMO)
                    let albumDelegate = SsAlbumParserDelegate(library: batchLibrary, syncWave: syncWaveContext, subsonicUrlCreator: self.subsonicServerApi, parseNotifier: statusNotifyier)
                    albumDelegate.guessedArtist = artistContext
                    self.subsonicServerApi.requestArtist(parserDelegate: albumDelegate, id: artistContext.id)
                    if !albumDelegate.isServerAnswer {
                        failureLock.lock()
                        failureCount += 1
                        failureLock.unlock()
                    }
                    statusNotifyier?.notifyParsedObject(ofType: .album)
                }
                batchLibrary.saveContext()
                taskGroup.taskFinished()
            }
        }
        taskGroup.waitTillAllTasksFinished()
        // Delete duplicated artists due to concurrence
        let allArtists = syncLibrary.getArtists()
        var uniqueArtists: [String: Artist] = [:]
        for artist in allArtists {
            if uniqueArtists[artist.id] != nil {
                let artistAlbums = artist.albums
                artistAlbums.forEach{ $0.artist = uniqueArtists[artist.id] }
                os_log("Delete multiple Artist <%s> with id %s", log: log, type: .info, artist.name, artist.id)
                syncLibrary.deleteArtist(artist: artist)
            } else {
                uniqueArtists[artist.id] = artist
            }
        }
        // Delete duplicated albums due to concurrence
        let albums = syncLibrary.getAlbums()
        var uniqueAlbums: [String: Album] = [:]
        for album in albums {
            if uniqueAlbums[album.id] != nil {
                syncLibrary.deleteAlbum(album: album)
            } else {
                uniqueAlbums[album.id] = album
            }
        }
        
        statusNotifyier?.notifySyncStarted(ofType: .playlist)
        let playlistParser = SsPlaylistParserDelegate(library: syncLibrary)
        subsonicServerApi.requestPlaylists(parserDelegate: playlistParser)
        syncLibrary.saveContext()
        
        syncWave.syncState = .Done
        syncLibrary.saveContext()
        return failureCount == 0 && genreParser.isServerAnswer && playlistParser.isServerAnswer
    }
    
    func sync(genre: Genre, library: LibraryStorage) {
        for album in genre.albums {
            sync(album: album, library: library)
        }
        library.saveContext()
    }
    
    func sync(artist: Artist, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave(), !artist.id.isEmpty else { return }
        let artistParser = SsArtistParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestArtist(parserDelegate: artistParser, id: artist.id)
        if let error = artistParser.error?.asSubsonicError, !error.isRemoteAvailable {
            os_log("Artist <%s> is remote deleted", log: log, type: .info, artist.name)
            artist.remoteStatus = .deleted
        }
        for album in artist.albums {
            sync(album: album, library: library)
        }
        library.saveContext()
    }
    
    func sync(album: Album, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        let oldSongs = Set(album.songs)
        let albumParser = SsAlbumParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        let songParser = SsSongParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestAlbum(parserDelegates: [albumParser, songParser], id: album.id)
        if let error = albumParser.error?.asSubsonicError, !error.isRemoteAvailable {
            os_log("Album <%s> is remote deleted", log: log, type: .info, album.name)
            album.remoteStatus = .deleted
            album.songs.forEach{
                os_log("Song <%s> is remote deleted", log: log, type: .info, $0.displayString)
                $0.remoteStatus = .deleted
            }
        } else if songParser.isValidResponse {
            let removedSongs = oldSongs.subtracting(songParser.parsedSongs)
            removedSongs.lazy.compactMap{$0.asSong}.forEach{
                os_log("Song <%s> is remote deleted", log: log, type: .info, $0.displayString)
                $0.remoteStatus = .deleted
                album.managedObject.removeFromSongs($0.managedObject)
            }
            album.isSongsMetaDataSynced = true
        }
        library.saveContext()
    }
    
    func sync(song: Song, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = song.syncInfo ?? library.getLatestSyncWave() else { return }
        let songParser = SsSongParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestSong(parserDelegate: songParser, id: song.id)
        library.saveContext()
    }
    
    func syncLatestLibraryElements(library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        let oldRecentSongs = Set(library.getRecentSongs())
        
        os_log("Sync newest albums", log: log, type: .info)
        let albumDelegate = SsAlbumParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestLatestAlbums(parserDelegate: albumDelegate)
        library.saveContext()
        guard albumDelegate.isValidResponse else { return }
        os_log("Sync songs of newest albums", log: log, type: .info)

        var recentlyAddedSongs: Set<Song> = Set()
        var areAllAlbumsSynced = true
        for album in albumDelegate.parsedAlbums {
            let songParser = SsSongParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
            subsonicServerApi.requestAlbum(parserDelegate: songParser, id: album.id)
            guard songParser.isValidResponse else {
                areAllAlbumsSynced = false
                continue
            }
            album.isSongsMetaDataSynced = true
            recentlyAddedSongs = recentlyAddedSongs.union(Set(songParser.parsedSongs))
        }
        os_log("%i newest Albums synced", log: log, type: .info, albumDelegate.parsedAlbums.count)
        if areAllAlbumsSynced {
            let notRecentSongsAnymore = oldRecentSongs.subtracting(recentlyAddedSongs)
            notRecentSongsAnymore.forEach { $0.isRecentlyAdded = false }
        }
        recentlyAddedSongs.forEach { $0.isRecentlyAdded = true }
        library.saveContext()
    }
    
    func syncFavoriteLibraryElements(library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        os_log("Sync favorite artists/albums/songs", log: log, type: .info)
        let oldFavoriteArtists = Set(library.getFavoriteArtists())
        let oldFavoriteAlbums = Set(library.getFavoriteAlbums())
        let oldFavoriteSongs = Set(library.getFavoriteSongs())

        guard let favoritesData = subsonicServerApi.requestFavoriteElements() else { return }

        os_log("Parse favorite artists", log: log, type: .info)
        let artistParser = SsArtistParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        let artistXmlParser = XMLParser(data: favoritesData)
        artistXmlParser.delegate = artistParser
        artistXmlParser.parse()
        // Albums and songs are parsed from the same data, so one check covers all three
        guard artistParser.isValidResponse else { return }
        let notFavoriteArtistsAnymore = oldFavoriteArtists.subtracting(artistParser.parsedArtists)
        notFavoriteArtistsAnymore.forEach { $0.isFavorite = false }

        os_log("Parse favorite albums", log: log, type: .info)
        let albumParser = SsAlbumParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        let albumXmlParser = XMLParser(data: favoritesData)
        albumXmlParser.delegate = albumParser
        albumXmlParser.parse()
        let notFavoriteAlbumsAnymore = oldFavoriteAlbums.subtracting(albumParser.parsedAlbums)
        notFavoriteAlbumsAnymore.forEach { $0.isFavorite = false }
        
        os_log("Parse favorite songs", log: log, type: .info)
        let songParser = SsSongParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        let songXmlParser = XMLParser(data: favoritesData)
        songXmlParser.delegate = songParser
        songXmlParser.parse()
        let notFavoriteSongsAnymore = oldFavoriteSongs.subtracting(songParser.parsedSongs)
        notFavoriteSongsAnymore.forEach { $0.isFavorite = false }
        library.saveContext()
    }

    func syncMusicFolders(library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        let musicFolderParser = SsMusicFolderParserDelegate(library: library, syncWave: syncWave)
        subsonicServerApi.requestMusicFolders(parserDelegate: musicFolderParser)
        library.saveContext()
    }
    
    func syncIndexes(musicFolder: MusicFolder, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        let musicDirectoryParser = SsDirectoryParserDelegate(musicFolder: musicFolder, library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestIndexes(parserDelegate: musicDirectoryParser, musicFolderId: musicFolder.id)
        library.saveContext()
    }
    
    func sync(directory: Directory, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        let musicDirectoryParser = SsDirectoryParserDelegate(directory: directory, library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestMusicDirectory(parserDelegate: musicDirectoryParser, id: directory.id)
        library.saveContext()
    }
    
    func requestRandomSongs(playlist: Playlist, count: Int, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        let songParser = SsSongParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestRandomSongs(parserDelegate: songParser, count: count)
        playlist.append(playables: songParser.parsedSongs)
        library.saveContext()
    }
    
    func requestPodcastEpisodeDelete(podcastEpisode: PodcastEpisode) {
        guard isSyncAllowed else { return }
        let songParser = SsXmlParser()
        subsonicServerApi.requestPodcastEpisodeDelete(parserDelegate: songParser, id: podcastEpisode.id)
    }
    
    func syncDownPlaylistsWithoutSongs(library: LibraryStorage) {
        guard isSyncAllowed else { return }
        let playlistParser = SsPlaylistParserDelegate(library: library)
        subsonicServerApi.requestPlaylists(parserDelegate: playlistParser)
        library.saveContext()
    }
    
    func syncDown(playlist: Playlist, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        os_log("Download playlist \"%s\" from server", log: log, type: .info, playlist.name)
        guard playlist.id != "" else { return }
        os_log("Sync songs of playlist \"%s\"", log: log, type: .info, playlist.name)
        let parser = SsPlaylistSongsParserDelegate(playlist: playlist, library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestPlaylistSongs(parserDelegate: parser, id: playlist.id)
        playlist.ensureConsistentItemOrder()
        library.saveContext()
    }
    
    func syncUpload(playlistToUpdateName playlist: Playlist, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        os_log("Upload name on playlist to: \"%s\"", log: log, type: .info, playlist.name)
        if playlist.id == "" {
            createPlaylistRemote(playlist: playlist, library: library, syncWave: syncWave)
        }
        guard playlist.id != "" else {
            os_log("Playlist id could not be obtained", log: log, type: .info)
            return
        }
        let updateResponseParser = SsPingParserDelegate()
        subsonicServerApi.requestPlaylistUpdate(parserDelegate: updateResponseParser, playlist: playlist, songIndicesToRemove: [], songIdsToAdd: [])
    }
    
    func syncUpload(playlistToAddSongs playlist: Playlist, songs: [Song], library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave() else { return }
        os_log("Upload SongsAdded on playlist \"%s\"", log: log, type: .info, playlist.name)
        if playlist.id == "" {
            createPlaylistRemote(playlist: playlist, library: library, syncWave: syncWave)
        }
        guard playlist.id != "" else {
            os_log("Playlist id could not be obtained", log: log, type: .info)
            return
        }
        
        // Chunked for the same URL length reason as playlistToUpdateOrder
        for songIdsChunk in songs.compactMap({ $0.id }).chunked(intoSubarraySize: 50) {
            guard uploadPlaylistUpdate(playlist: playlist, songIndicesToRemove: [], songIdsToAdd: songIdsChunk) else { return }
        }
    }
    
    func syncUpload(playlistToDeleteSong playlist: Playlist, index: Int, library: LibraryStorage) {
        guard isSyncAllowed else { return }
        os_log("Upload SongDelete on playlist \"%s\"", log: log, type: .info, playlist.name)
        let updateResponseParser = SsPingParserDelegate()
        subsonicServerApi.requestPlaylistUpdate(parserDelegate: updateResponseParser, playlist: playlist, songIndicesToRemove: [index], songIdsToAdd: [])
    }
    
    /// songIds: every song of the playlist in its new order, taken when the user made the change
    func syncUpload(playlistToUpdateOrder playlist: Playlist, songIds: [String], library: LibraryStorage) {
        guard isSyncAllowed else { return }
        os_log("Upload OrderChange on playlist \"%s\"", log: log, type: .info, playlist.name)
        // A single call with every song overflows the reverse proxy URL limit (HTTP 414) on big playlists, so send chunks.
        // The entries to drop are counted from the front: with other songs on the server that would remove the wrong ones
        let serverSongs = SsPlaylistSongIdsParserDelegate()
        subsonicServerApi.requestPlaylistSongs(parserDelegate: serverSongs, id: playlist.id)
        guard serverSongs.isValidResponse else { return }
        guard serverSongs.songIds.sorted() == songIds.sorted() else {
            subsonicServerApi.reportPlaylistChangedOnServer(playlist: playlist)
            syncDown(playlist: playlist, library: library)
            return
        }
        // Append the new order first, then drop the old entries from the front:
        // an interrupted upload leaves duplicates on the server, never an emptied playlist.
        let chunkSize = 50
        for songIdsChunk in songIds.chunked(intoSubarraySize: chunkSize) {
            guard uploadPlaylistUpdate(playlist: playlist, songIndicesToRemove: [], songIdsToAdd: songIdsChunk) else { return }
        }
        var songsLeftToRemove = songIds.count
        while songsLeftToRemove > 0 {
            let removeCount = min(chunkSize, songsLeftToRemove)
            guard uploadPlaylistUpdate(playlist: playlist, songIndicesToRemove: Array(0..<removeCount), songIdsToAdd: []) else { return }
            songsLeftToRemove -= removeCount
        }
    }
    
    private func uploadPlaylistUpdate(playlist: Playlist, songIndicesToRemove: [Int], songIdsToAdd: [String]) -> Bool {
        let updateResponseParser = SsPingParserDelegate()
        subsonicServerApi.requestPlaylistUpdate(parserDelegate: updateResponseParser, playlist: playlist, songIndicesToRemove: songIndicesToRemove, songIdsToAdd: songIdsToAdd)
        return updateResponseParser.isValidResponse
    }
    
    func syncUpload(playlistToDelete playlist: Playlist) {
        guard isSyncAllowed else { return }
        os_log("Upload Delete playlist \"%s\"", log: log, type: .info, playlist.name)
        let updateResponseParser = SsPingParserDelegate()
        subsonicServerApi.requestPlaylistDelete(parserDelegate: updateResponseParser, playlist: playlist)
    }
    
    func syncDownPodcastsWithoutEpisodes(library: LibraryStorage) {
        guard isSyncAllowed, subsonicServerApi.isPodcastSupported, let syncWave = library.getLatestSyncWave() else { return }
        let oldPodcasts = Set(library.getRemoteAvailablePodcasts())
        
        let podcastParser = SsPodcastParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestPodcasts(parserDelegate: podcastParser)
        library.saveContext()
        guard podcastParser.isValidResponse else { return }

        let deletedPodcasts = oldPodcasts.subtracting(podcastParser.parsedPodcasts)
        deletedPodcasts.forEach { $0.remoteStatus = .deleted }
        library.saveContext()
    }
    
    func sync(podcast: Podcast, library: LibraryStorage) {
        guard isSyncAllowed, subsonicServerApi.isPodcastSupported, let syncWave = library.getLatestSyncWave() else { return }
        let oldEpisodes = Set(podcast.episodes)
        
        let podcastEpisodeParser = SsPodcastEpisodeParserDelegate(podcast: podcast, library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestPodcastEpisodes(parserDelegate: podcastEpisodeParser, id: podcast.id)
        library.saveContext()
        guard podcastEpisodeParser.isValidResponse else { return }

        let deletedEpisodes = oldEpisodes.subtracting(podcastEpisodeParser.parsedEpisodes)
        deletedEpisodes.forEach { $0.podcastStatus = .deleted }
        library.saveContext()
    }
    
    func scrobble(song: Song, date: Date?) -> Bool {
        guard isSyncAllowed else { return false }
        if let date = date {
            os_log("Scrobbled at %s: %s", log: log, type: .info, date.description, song.displayString)
        } else {
            os_log("Scrobble now: %s", log: log, type: .info, song.displayString)
        }
        let parser = SsXmlParser()
        subsonicServerApi.requestRecordSongPlay(parserDelegate: parser, id: song.id, date: date)
        // A Subsonic error (e.g. song deleted on the server) will never succeed: don't retry it forever
        return parser.isValidResponse || parser.error != nil
    }
    
    func setRating(song: Song, rating: Int) {
        guard isSyncAllowed, rating >= 0 && rating <= 5 else { return }
        os_log("Rate %i stars: %s", log: log, type: .info, rating, song.displayString)
        let parser = SsXmlParser()
        subsonicServerApi.requestRating(parserDelegate: parser, id: song.id, rating: rating)
    }
    
    func setRating(album: Album, rating: Int) {
        guard isSyncAllowed, rating >= 0 && rating <= 5 else { return }
        os_log("Rate %i stars: %s", log: log, type: .info, rating, album.name)
        let parser = SsXmlParser()
        subsonicServerApi.requestRating(parserDelegate: parser, id: album.id, rating: rating)
    }
    
    func setRating(artist: Artist, rating: Int) {
        guard isSyncAllowed, rating >= 0 && rating <= 5 else { return }
        os_log("Rate %i stars: %s", log: log, type: .info, rating, artist.name)
        let parser = SsXmlParser()
        subsonicServerApi.requestRating(parserDelegate: parser, id: artist.id, rating: rating)
    }
    
    func setFavorite(song: Song, isFavorite: Bool) {
        guard isSyncAllowed else { return }
        os_log("Set Favorite %s: %s", log: log, type: .info, isFavorite ? "TRUE" : "FALSE", song.displayString)
        let parser = SsXmlParser()
        subsonicServerApi.requestSetFavorite(parserDelegate: parser, songId: song.id, isFavorite: isFavorite)
    }
    
    func setFavorite(album: Album, isFavorite: Bool) {
        guard isSyncAllowed else { return }
        os_log("Set Favorite %s: %s", log: log, type: .info, isFavorite ? "TRUE" : "FALSE", album.name)
        let parser = SsXmlParser()
        subsonicServerApi.requestSetFavorite(parserDelegate: parser, albumId: album.id, isFavorite: isFavorite)
    }
    
    func setFavorite(artist: Artist, isFavorite: Bool) {
        guard isSyncAllowed else { return }
        os_log("Set Favorite %s: %s", log: log, type: .info, isFavorite ? "TRUE" : "FALSE", artist.name)
        let parser = SsXmlParser()
        subsonicServerApi.requestSetFavorite(parserDelegate: parser, artistId: artist.id, isFavorite: isFavorite)
    }
    
    private static let searchResultCount = 40
    
    func searchArtists(searchText: String, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave(), searchText.count > 0 else { return }
        os_log("Search artists via API: \"%s\"", log: log, type: .info, searchText)
        let parser = SsArtistParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestSearch(parserDelegate: parser, searchText: searchText, artistCount: Self.searchResultCount)
        library.saveContext()
    }
    
    func searchAlbums(searchText: String, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave(), searchText.count > 0 else { return }
        os_log("Search albums via API: \"%s\"", log: log, type: .info, searchText)
        let parser = SsAlbumParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestSearch(parserDelegate: parser, searchText: searchText, albumCount: Self.searchResultCount)
        library.saveContext()
    }
    
    func searchSongs(searchText: String, library: LibraryStorage) {
        guard isSyncAllowed, let syncWave = library.getLatestSyncWave(), searchText.count > 0 else { return }
        os_log("Search songs via API: \"%s\"", log: log, type: .info, searchText)
        let parser = SsSongParserDelegate(library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestSearch(parserDelegate: parser, searchText: searchText, songCount: Self.searchResultCount)
        library.saveContext()
    }
    
    private func createPlaylistRemote(playlist: Playlist, library: LibraryStorage, syncWave: SyncWave) {
        os_log("Create playlist on server", log: log, type: .info)
        let playlistParser = SsPlaylistSongsParserDelegate(playlist: playlist, library: library, syncWave: syncWave, subsonicUrlCreator: subsonicServerApi)
        subsonicServerApi.requestPlaylistCreate(parserDelegate: playlistParser, playlist: playlist)
        // Old api version -> need to match the created playlist via name
        if playlist.id == "" {
            updatePlaylistIdViaItsName(playlist: playlist, library: library)
        }
    }

    private func updatePlaylistIdViaItsName(playlist: Playlist, library: LibraryStorage) {
        syncDownPlaylistsWithoutSongs(library: library)
        let playlists = library.getPlaylists()
        let nameMatchingPlaylists = playlists.filter{ filterPlaylist in
            if filterPlaylist.name == playlist.name, filterPlaylist.id != "" {
                return true
            }
            return false
        }
        guard !nameMatchingPlaylists.isEmpty, let firstMatch = nameMatchingPlaylists.first else { return }
        let matchedId = firstMatch.id
        library.deletePlaylist(firstMatch)
        playlist.id = matchedId
    }
    
}
