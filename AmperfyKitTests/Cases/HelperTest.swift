import XCTest
import CoreData
import SQLite3
@testable import AmperfyKit

class HelperTest: XCTestCase {
    
    var cdHelper: CoreDataHelper!
    var library: LibraryStorage!

    override func setUp() {
        cdHelper = CoreDataHelper()
        library = cdHelper.createSeededStorage()
    }

    override func tearDown() {
    }
    
    func testAudioFileFormatSniffing() {
        func data(_ header: [UInt8]) -> Data { return Data(header + [UInt8](repeating: 0, count: 12)) }
        XCTAssertEqual(data(Array("fLaC".utf8)).audioFileFormat?.fileExtension, "flac")
        XCTAssertEqual(data([0, 0, 0, 0x20] + Array("ftypM4A ".utf8)).audioFileFormat?.fileExtension, "m4a")
        XCTAssertEqual(data(Array("RIFF".utf8) + [0, 0, 0, 0] + Array("WAVE".utf8)).audioFileFormat?.fileExtension, "wav")
        XCTAssertEqual(data(Array("ID3".utf8)).audioFileFormat?.fileExtension, "mp3")
        XCTAssertEqual(data([0xFF, 0xFB]).audioFileFormat?.fileExtension, "mp3")
        XCTAssertEqual(data([0xFF, 0xF1]).audioFileFormat?.fileExtension, "aac")
        XCTAssertEqual(data([0xFF, 0xF9]).audioFileFormat?.fileExtension, "aac")
        XCTAssertNil(data(Array("OggS".utf8)).audioFileFormat)
        XCTAssertNil(Data([0x66]).audioFileFormat)
    }
    
    func testStreamUrlAsksForAFormatIosCanPlay() {
        let api = SubsonicServerApi(eventLogger: EventLogger(persistentContainer: cdHelper.persistentContainer))
        api.serverApiVersion = SubsonicVersion(major: 1, minor: 16, patch: 1) // known version: no request to the server
        api.provideCredentials(credentials: LoginCredentials(serverUrl: "https://localhost", username: "user", password: "password"))
        guard let song = library.getSongs().first else { XCTFail(); return }
        func format(of url: URL?) -> String? {
            guard let url = url else { return nil }
            return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "format" })?.value
        }
        song.contentType = "audio/mpeg"
        XCTAssertEqual(format(of: api.generateUrl(forStreamingPlayable: song)), "raw")
        XCTAssertEqual(format(of: api.generateUrl(forDownloadingPlayable: song)), "raw")
        XCTAssertEqual(song.streamedContentType, "audio/mpeg")
        for contentType in ["audio/ogg", nil] {
            song.contentType = contentType
            XCTAssertEqual(format(of: api.generateUrl(forStreamingPlayable: song)), "flac")
            XCTAssertEqual(format(of: api.generateUrl(forDownloadingPlayable: song)), "mp3")
            XCTAssertEqual(song.streamedContentType, "audio/flac")
        }
    }
    
    func testSyncWithoutServerIsNotReportedAsComplete() {
        let api = SubsonicServerApi(eventLogger: EventLogger(persistentContainer: cdHelper.persistentContainer))
        api.serverApiVersion = SubsonicVersion(major: 1, minor: 16, patch: 1)
        api.provideCredentials(credentials: LoginCredentials(serverUrl: "https://localhost:1", username: "user", password: "password"))
        let syncer = SubsonicLibrarySyncer(subsonicServerApi: api)
        XCTAssertFalse(syncer.sync(currentContext: cdHelper.persistentContainer.viewContext, persistentContainer: cdHelper.persistentContainer, statusNotifyier: nil))
    }
    
    func testLegacyLoginWithUnknownServerVersionDoesNotSendAToken() {
        let api = SubsonicServerApi(eventLogger: EventLogger(persistentContainer: cdHelper.persistentContainer))
        api.authType = .legacy
        api.provideCredentials(credentials: LoginCredentials(serverUrl: "https://localhost:1", username: "user", password: "password"))
        guard let song = library.getSongs().first, let url = api.generateUrl(forStreamingPlayable: song) else { XCTFail(); return }
        let names = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map { $0.name } ?? []
        XCTAssertTrue(names.contains("p"))
        XCTAssertFalse(names.contains("t"))
    }
    
    func testIdIndexesAreUsedAndCoreDataStillWorks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("Test.sqlite")
        
        func openStore() -> NSPersistentContainer {
            let container = NSPersistentContainer(name: "Amperfy", managedObjectModel: PersistentStorage.managedObjectModel)
            container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: storeURL)]
            container.loadPersistentStores { XCTAssertNil($1) }
            return container
        }
        let container = openStore()
        PersistentStorage.createIdIndexes(at: storeURL)
        let storage = LibraryStorage(context: container.viewContext)
        storage.createSong().id = "abc"
        XCTAssertTrue(storage.saveContext())
        XCTAssertNotNil(storage.getSong(id: "abc"))
        
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(storeURL.path, &database), SQLITE_OK)
        for (table, index) in [("ZABSTRACTLIBRARYENTITY", "AMPERFY_ENTITY_ID"), ("ZARTWORK", "AMPERFY_ARTWORK_ID")] {
            var statement: OpaquePointer?
            let filter = table == "ZARTWORK" ? "ZID = 'x'" : "ZID = 'x' AND Z_ENT = 1"
            XCTAssertEqual(sqlite3_prepare_v2(database, "EXPLAIN QUERY PLAN SELECT * FROM \(table) WHERE \(filter)", -1, &statement, nil), SQLITE_OK)
            XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
            XCTAssertTrue(String(cString: sqlite3_column_text(statement, 3)).contains(index))
            sqlite3_finalize(statement)
        }
        sqlite3_close(database)
        
        // Core Data still accepts the store the next time the app starts
        try container.persistentStoreCoordinator.persistentStores.forEach { try container.persistentStoreCoordinator.remove($0) }
        XCTAssertNotNil(LibraryStorage(context: openStore().viewContext).getSong(id: "abc"))
    }
    
    func testDeletedAlbumKeepsSharedArtwork() {
        let artwork = library.createArtwork()
        let album = library.createAlbum()
        let song = library.createSong()
        album.artwork = artwork
        song.artwork = artwork
        library.deleteAlbum(album: album)
        library.saveContext()
        XCTAssertNotNil(song.artwork)
        XCTAssertFalse(artwork.managedObject.isDeleted)
    }
    
    func testLogKeepsOneDayAndFindsTheSilencedEntry() {
        let old = library.createLogEntry()
        old.creationDate = Date() - 60 * 60 * 48
        let silenced = library.createLogEntry()
        silenced.type = .apiError
        silenced.statusCode = 70
        silenced.message = ""
        silenced.suppressionTimeInterval = 60 * 60 * 24
        old.message = ""
        library.saveContext()
        library.deleteLogEntries(olderThan: Date() - 60 * 60 * 24)
        library.saveContext()
        XCTAssertEqual(try? cdHelper.persistentContainer.viewContext.count(for: LogEntryMO.fetchRequest()), 1)
        XCTAssertNotNil(library.getSuppressedLogEntry(statusCode: 70, type: .apiError))
        XCTAssertNil(library.getSuppressedLogEntry(statusCode: 70, type: .error))
    }
    
    func testSeeder() {
        XCTAssertEqual(library.getArtists().count, cdHelper.seeder.artists.count)
        XCTAssertEqual(library.getAlbums().count, cdHelper.seeder.albums.count)
        XCTAssertEqual(library.getSongs().count, cdHelper.seeder.songs.count)
        XCTAssertEqual(library.getPlaylists().count, cdHelper.seeder.playlists.count)
    }

}
