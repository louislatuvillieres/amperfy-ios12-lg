import XCTest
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
    
    func testSeeder() {
        XCTAssertEqual(library.getArtists().count, cdHelper.seeder.artists.count)
        XCTAssertEqual(library.getAlbums().count, cdHelper.seeder.albums.count)
        XCTAssertEqual(library.getSongs().count, cdHelper.seeder.songs.count)
        XCTAssertEqual(library.getPlaylists().count, cdHelper.seeder.playlists.count)
    }

}
