import Foundation
import CoreData
import Security
import SQLite3
import os.log

public enum ArtworkDownloadSetting: Int, CaseIterable {
    case updateOncePerSession = 0
    case onlyOnce = 1
    case never = 2
    
    static let defaultValue: ArtworkDownloadSetting = .onlyOnce
    
    public var description: String {
        switch self {
        case .updateOncePerSession:
            return "Download once per session (change detection)"
        case .onlyOnce:
            return "Download only once"
        case .never:
            return "Never"
        }
    }
}

public enum ArtworkDisplayPreference: Int, CaseIterable {
    case id3TagOnly = 0
    case serverArtworkOnly = 1
    case preferServerArtwork = 2
    case preferId3Tag = 3
    
    static let defaultValue: ArtworkDisplayPreference = .preferId3Tag
    
    public var description: String {
        switch self {
        case .id3TagOnly:
            return "Only ID3 tag artworks"
        case .serverArtworkOnly:
            return "Only server artworks"
        case .preferServerArtwork:
            return "Prefer server artwork over ID3 tag"
        case .preferId3Tag:
            return "Prefer ID3 tag over server artwork"
        }
    }
}

public class PersistentStorage {

    private enum UserDefaultsKey: String {
        case ServerUrl = "serverUrl"
        case AlternativeServerUrls = "alternativeServerUrls"
        case Username = "username"
        case Password = "password"
        case BackendApi = "backendApi"
        case LibraryIsSynced = "libraryIsSynced"
        case ArtworkDownloadSetting = "artworkDownloadSetting"
        case ArtworkDisplayPreference = "artworkDisplayPreference"
        
        case SongActionOnTab = "songActionOnTab"
        case SwipeLeadingActionSettings = "swipeLeadingActionSettings"
        case SwipeTrailingActionSettings = "swipeTrailingActionSettings"
        case PlaylistsSortSetting = "playlistsSortSetting"
        case ArtistsSortSetting = "artistsSortSetting"
        case AlbumsSortSetting = "albumsSortSetting"
        case SongsSortSetting = "songsSortSetting"
        case PodcastsShowSetting = "podcastsShowSetting"
        case PlayerDisplayStyle = "playerDisplayStyle"
        case IsOfflineMode = "isOfflineMode"
        case IsAutoDownloadLatestSongsActive = "isAutoDownloadLatestSongsActive"
        case IsAutoDownloadLatestPodcastEpisodesActive = "isAutoDownloadLatestPodcastEpisodesActive"
        case LibrarySyncVersion = "librarySyncVersion"
        
        case LibrarySyncInfoReadByUser = "librarySyncInfoReadByUser"
    }
    
    public class Settings {
        public var artworkDownloadSetting: ArtworkDownloadSetting {
            get {
                let artworkDownloadSettingRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.ArtworkDownloadSetting.rawValue) as? Int ?? ArtworkDownloadSetting.defaultValue.rawValue
                return ArtworkDownloadSetting(rawValue: artworkDownloadSettingRaw) ?? ArtworkDownloadSetting.defaultValue
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.ArtworkDownloadSetting.rawValue) }
        }
        
        public var artworkDisplayPreference: ArtworkDisplayPreference {
            get {
                let artworkDisplayStyleRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.ArtworkDisplayPreference.rawValue) as? Int ?? ArtworkDisplayPreference.defaultValue.rawValue
                return ArtworkDisplayPreference(rawValue: artworkDisplayStyleRaw) ?? ArtworkDisplayPreference.defaultValue
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.ArtworkDisplayPreference.rawValue) }
        }
        
        public var playlistsSortSetting: PlaylistSortType {
            get {
                let playlistsSortSettingRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.PlaylistsSortSetting.rawValue) as? Int ?? PlaylistSortType.defaultValue.rawValue
                return PlaylistSortType(rawValue: playlistsSortSettingRaw) ?? PlaylistSortType.defaultValue
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.PlaylistsSortSetting.rawValue) }
        }
        
        public var artistsSortSetting: ElementSortType {
            get {
                let artistsSortSettingRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.ArtistsSortSetting.rawValue) as? Int ?? ElementSortType.defaultValue.rawValue
                return ElementSortType(rawValue: artistsSortSettingRaw) ?? ElementSortType.defaultValue
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.ArtistsSortSetting.rawValue) }
        }
        
        
        public var albumsSortSetting: ElementSortType {
            get {
                let albumsSortSettingRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.AlbumsSortSetting.rawValue) as? Int ?? ElementSortType.defaultValue.rawValue
                return ElementSortType(rawValue: albumsSortSettingRaw) ?? ElementSortType.defaultValue
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.AlbumsSortSetting.rawValue) }
        }
        
        public var songsSortSetting: ElementSortType {
            get {
                let songsSortSettingRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.SongsSortSetting.rawValue) as? Int ?? ElementSortType.defaultValue.rawValue
                return ElementSortType(rawValue: songsSortSettingRaw) ?? ElementSortType.defaultValue
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.SongsSortSetting.rawValue) }
        }
        
        public var swipeActionSettings: SwipeActionSettings {
            get {
                guard let swipeLeadingActionsRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.SwipeLeadingActionSettings.rawValue) as? [Int],
                    let swipeTrailingActionsRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.SwipeTrailingActionSettings.rawValue) as? [Int]
                else {
                    return SwipeActionSettings.defaultSettings
                }
                let swipeLeadingActions = swipeLeadingActionsRaw.compactMap{ SwipeActionType(rawValue: $0) }
                let swipeTrailingActions = swipeTrailingActionsRaw.compactMap{ SwipeActionType(rawValue: $0) }
                return SwipeActionSettings(leading: swipeLeadingActions, trailing: swipeTrailingActions)
            }
            set {
                UserDefaults.standard.set(newValue.leading.compactMap{ $0.rawValue }, forKey: UserDefaultsKey.SwipeLeadingActionSettings.rawValue)
                UserDefaults.standard.set(newValue.trailing.compactMap{ $0.rawValue }, forKey: UserDefaultsKey.SwipeTrailingActionSettings.rawValue)
            }
        }
        
        public var podcastsShowSetting: PodcastsShowType {
            get {
                let podcastSortRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.PodcastsShowSetting.rawValue) as? Int ?? PodcastsShowType.defaultValue.rawValue
                return PodcastsShowType(rawValue: podcastSortRaw) ?? PodcastsShowType.defaultValue
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.PodcastsShowSetting.rawValue) }
        }
        
        public var playerDisplayStyle: PlayerDisplayStyle {
            get {
                let playerDisplayStyleRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.PlayerDisplayStyle.rawValue) as? Int ?? PlayerDisplayStyle.defaultValue.rawValue
                return PlayerDisplayStyle(rawValue: playerDisplayStyleRaw) ?? PlayerDisplayStyle.defaultValue
            }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.PlayerDisplayStyle.rawValue) }
        }
        
        public var isOfflineMode: Bool {
            get { return UserDefaults.standard.object(forKey: UserDefaultsKey.IsOfflineMode.rawValue) as? Bool ?? false }
            set { UserDefaults.standard.set(newValue, forKey: UserDefaultsKey.IsOfflineMode.rawValue) }
        }
        
        public var isAutoDownloadLatestSongsActive: Bool {
            get { return UserDefaults.standard.object(forKey: UserDefaultsKey.IsAutoDownloadLatestSongsActive.rawValue) as? Bool ?? false }
            set { UserDefaults.standard.set(newValue, forKey: UserDefaultsKey.IsAutoDownloadLatestSongsActive.rawValue) }
        }
        
        public var isAutoDownloadLatestPodcastEpisodesActive: Bool {
            get { return UserDefaults.standard.object(forKey: UserDefaultsKey.IsAutoDownloadLatestPodcastEpisodesActive.rawValue) as? Bool ?? false }
            set { UserDefaults.standard.set(newValue, forKey: UserDefaultsKey.IsAutoDownloadLatestPodcastEpisodesActive.rawValue) }
        }
        
        public var isOnlineMode: Bool {
            return !isOfflineMode
        }
    }
    
    public var settings = Settings()

    public var loginCredentials: LoginCredentials? {
        get {
            if  let serverUrl = UserDefaults.standard.object(forKey: UserDefaultsKey.ServerUrl.rawValue) as? String,
                let username = UserDefaults.standard.object(forKey: UserDefaultsKey.Username.rawValue) as? String,
                let passwordHash = loginPassword,
                let backendApiRaw = UserDefaults.standard.object(forKey: UserDefaultsKey.BackendApi.rawValue) as? Int,
                let backendApi = BackenApiType(rawValue: backendApiRaw) {
                    return LoginCredentials(serverUrl: serverUrl, username: username, password: passwordHash, backendApi: backendApi)
            }
            return nil
        }
        set {
            if let newCredentials = newValue {
                UserDefaults.standard.set(newCredentials.serverUrl, forKey: UserDefaultsKey.ServerUrl.rawValue)
                UserDefaults.standard.set(newCredentials.username, forKey: UserDefaultsKey.Username.rawValue)
                storeLoginPassword(newCredentials.password)
                UserDefaults.standard.set(newCredentials.backendApi.rawValue, forKey: UserDefaultsKey.BackendApi.rawValue)
            } else {
                UserDefaults.standard.removeObject(forKey: UserDefaultsKey.ServerUrl.rawValue)
                UserDefaults.standard.removeObject(forKey: UserDefaultsKey.Username.rawValue)
                UserDefaults.standard.removeObject(forKey: UserDefaultsKey.Password.rawValue)
                PasswordKeychain.delete()
                UserDefaults.standard.removeObject(forKey: UserDefaultsKey.BackendApi.rawValue)
            }
        }
    }
    
    // Keychain first; a password still in UserDefaults (older versions, or Keychain refused) is moved on read
    private var loginPassword: String? {
        if let password = PasswordKeychain.read() {
            return password
        }
        guard let password = UserDefaults.standard.object(forKey: UserDefaultsKey.Password.rawValue) as? String else { return nil }
        storeLoginPassword(password)
        return password
    }
    
    private func storeLoginPassword(_ password: String) {
        if PasswordKeychain.save(password) {
            UserDefaults.standard.removeObject(forKey: UserDefaultsKey.Password.rawValue)
        } else {
            // Never lock the user out: keep the old plain storage if the Keychain is unavailable (e.g. missing entitlement)
            os_log("Keychain unavailable, password kept in UserDefaults", log: OSLog(subsystem: "Amperfy", category: "PersistentStorage"), type: .error)
            UserDefaults.standard.set(password, forKey: UserDefaultsKey.Password.rawValue)
        }
    }
    
    public var alternativeServerURLs: [String] {
        get {
            return UserDefaults.standard.object(forKey: UserDefaultsKey.AlternativeServerUrls.rawValue) as? [String] ?? [String]()
        }
        set {
            UserDefaults.standard.set(newValue, forKey: UserDefaultsKey.AlternativeServerUrls.rawValue)
        }
    }
    
    public var isLibrarySyncInfoReadByUser: Bool {
        get { return UserDefaults.standard.object(forKey: UserDefaultsKey.LibrarySyncInfoReadByUser.rawValue) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: UserDefaultsKey.LibrarySyncInfoReadByUser.rawValue) }
    }

    public var isLibrarySynced: Bool {
        get { return UserDefaults.standard.object(forKey: UserDefaultsKey.LibraryIsSynced.rawValue) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: UserDefaultsKey.LibraryIsSynced.rawValue) }
    }
    
    public var librarySyncVersion: LibrarySyncVersion {
        get {
            if let raw = UserDefaults.standard.object(forKey: UserDefaultsKey.LibrarySyncVersion.rawValue) as? Int,
               let version = LibrarySyncVersion(rawValue: raw) {
                    return version
            }
            return LibrarySyncVersion.v6
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: UserDefaultsKey.LibrarySyncVersion.rawValue)
        }
    }

    
    // MARK: - Core Data stack
    
    static var managedObjectModel: NSManagedObjectModel = NSManagedObjectModel.mergedModel(from: [Bundle.main])!

    /// Every synced song, album and artwork is looked up by its id: without an index each lookup reads the whole table.
    /// Created directly in the database: a new model version would copy the whole store, too much for a 1 GB phone.
    static func createIdIndexes(at storeURL: URL) {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(storeURL.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return }
        sqlite3_busy_timeout(database, 1000)
        let sql = "CREATE INDEX IF NOT EXISTS AMPERFY_ENTITY_ID ON ZABSTRACTLIBRARYENTITY (ZID, Z_ENT);"
            + "CREATE INDEX IF NOT EXISTS AMPERFY_ARTWORK_ID ON ZARTWORK (ZID);"
        if sqlite3_exec(database, sql, nil, nil, nil) != SQLITE_OK {
            os_log("Id indexes could not be created: %s", log: OSLog(subsystem: "Amperfy", category: "PersistentStorage"), type: .error, String(cString: sqlite3_errmsg(database)))
        }
    }

    public lazy var persistentContainer: NSPersistentContainer = {
        /*
         The persistent container for the application. This implementation
         creates and returns a container, having loaded the store for the
         application to it. This property is optional since there are legitimate
         error conditions that could cause the creation of the store to fail.
         */
        let container = NSPersistentContainer(name: "Amperfy", managedObjectModel: PersistentStorage.managedObjectModel)
        let description = container.persistentStoreDescriptions.first
        description?.shouldInferMappingModelAutomatically = false
        description?.shouldMigrateStoreAutomatically = false
        description?.type = NSSQLiteStoreType
        
        guard let storeURL = container.persistentStoreDescriptions.first?.url else {
            fatalError("persistentContainer was not set up properly")
        }
        
        let migrator = CoreDataMigrator()
        if migrator.requiresMigration(at: storeURL, toVersion: CoreDataMigrationVersion.current) {
            migrator.migrateStore(at: storeURL, toVersion: CoreDataMigrationVersion.current)
        }
        
        container.loadPersistentStores(completionHandler: { (storeDescription, error) in
            if let error = error as NSError? {
                // Replace this implementation with code to handle the error appropriately.
                // fatalError() causes the application to generate a crash log and terminate. You should not use this function in a shipping application, although it may be useful during development.
                
                /*
                 Typical reasons for an error here include:
                 * The parent directory does not exist, cannot be created, or disallows writing.
                 * The persistent store is not accessible, due to permissions or data protection when the device is locked.
                 * The device is out of space.
                 * The store could not be migrated to the current model version.
                 Check the error message to determine what the actual problem was.
                 */
                fatalError("Unresolved error \(error), \(error.userInfo)")
            }
        })
        PersistentStorage.createIdIndexes(at: storeURL)

        return container
    }()
    
    public lazy var context: NSManagedObjectContext = {
        persistentContainer.viewContext.automaticallyMergesChangesFromParent = true
        return persistentContainer.viewContext
    }()

}

private enum PasswordKeychain {
    private static let baseQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "Amperfy.LoginPassword"
    ]
    
    static func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
    
    static func save(_ password: String) -> Bool {
        delete()
        var query = baseQuery
        query[kSecValueData as String] = Data(password.utf8)
        // Readable by background sync after the first unlock; never copied into backups or to another device
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            os_log("Keychain save failed: %d", log: OSLog(subsystem: "Amperfy", category: "PersistentStorage"), type: .error, status)
        }
        return status == errSecSuccess
    }
    
    static func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}
