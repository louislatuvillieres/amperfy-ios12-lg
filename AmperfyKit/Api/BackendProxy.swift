import Foundation
import os.log

// Raw values are persisted: 1 was Ampache (removed in this fork), never reuse it
public enum BackenApiType: Int {
    case notDetected = 0
    case subsonic = 2
    case subsonic_legacy = 3

    public var description : String {
        switch self {
        case .notDetected: return "NotDetected"
        case .subsonic: return "Subsonic"
        case .subsonic_legacy: return "Subsonic (legacy login)"
        }
    }
    
    public var selectorDescription : String {
        switch self {
        case .notDetected: return "Auto-Detect"
        case .subsonic: return "Subsonic"
        case .subsonic_legacy: return "Subsonic (legacy login)"
        }
    }
}

public struct AuthenticationError: Error {
    public enum ErrorKind {
        case notAbleToLogin
        case invalidUrl
        case requestStatusError
        case downloadError
    }
    
    public var message: String = ""
    public let kind: ErrorKind
}

public struct ResponseError {
    var statusCode: Int = 0
    var message: String = ""
}

public class BackendProxy {
    
    private let log = OSLog(subsystem: "Amperfy", category: "BackendProxy")
    private let eventLogger: EventLogger
    private var activeApiType = BackenApiType.subsonic
    public var selectedApi: BackenApiType {
        get {
            return activeApiType
        }
        set {
            os_log("%s is active backend api", log: self.log, type: .info, newValue.description)
            activeApiType = newValue
        }
    }
    
    private var activeApi: BackendApi {
        switch activeApiType {
        case .notDetected:
            return subsonicApi
        case .subsonic:
            return subsonicApi
        case .subsonic_legacy:
            return subsonicLegacyApi
        }
    }
 
    private lazy var subsonicApi: SubsonicApi = {
        let api = SubsonicApi(subsonicServerApi: SubsonicServerApi(eventLogger: eventLogger))
        api.authType = .autoDetect
        return api
    }()
    private lazy var subsonicLegacyApi: BackendApi = {
        let api = SubsonicApi(subsonicServerApi: SubsonicServerApi(eventLogger: eventLogger))
        api.authType = .legacy
        return api
    }()
    
    init(eventLogger: EventLogger) {
        self.eventLogger = eventLogger
    }

    /// Waits for the server: not for the main thread
    public func login(apiType: BackenApiType, credentials: LoginCredentials) throws -> BackenApiType {
        try checkServerReachablity(credentials: credentials)
        if apiType == .notDetected || apiType == .subsonic {
            subsonicApi.authenticate(credentials: credentials)
            if subsonicApi.isAuthenticated() {
                selectedApi = .subsonic
                return .subsonic
            }
        }
        // The legacy login puts the password in the URL: only when chosen, or when the server refuses tokens
        if apiType == .subsonic_legacy || (apiType == .notDetected && subsonicApi.isTokenLoginRefused) {
            subsonicLegacyApi.authenticate(credentials: credentials)
            if subsonicLegacyApi.isAuthenticated() {
                selectedApi = .subsonic_legacy
                return .subsonic_legacy
            }
        }
        throw AuthenticationError(kind: .notAbleToLogin)
    }
    
    private func checkServerReachablity(credentials: LoginCredentials) throws {
        guard let serverUrl = URL(string: credentials.serverUrl) else {
            throw AuthenticationError(kind: .invalidUrl)
        }
            
        let group = DispatchGroup()
        group.enter()
        
        let sessionConfig = URLSessionConfiguration.default
        let session = URLSession(configuration: sessionConfig)
        let request = URLRequest(url: serverUrl)
        var downloadError: AuthenticationError? = nil
        let task = session.downloadTask(with: request) { (tempLocalUrl, response, error) in
            if let error = error {
                downloadError = AuthenticationError(message: error.localizedDescription, kind: .downloadError)
            } else {
                if let statusCode = (response as? HTTPURLResponse)?.statusCode {
                    if statusCode >= 400,
                       // ignore 401 Unauthorized (RFC 7235) status code
                       // -> Can occure if root website requires http basic authentication,
                       //    but the REST API endpoints are reachable without http basic authentication
                       statusCode != 401 {
                        downloadError = AuthenticationError(message: "\(statusCode)", kind: .requestStatusError)
                    } else {
                        os_log("Server url is reachable. Status code: %d", log: self.log, type: .info, statusCode)
                    }
                }
            }
            group.leave()
        }
        task.resume()
        group.wait()
        
        if let error = downloadError {
            throw error
        }
    }

}
    
extension BackendProxy: BackendApi {
  
    public var clientApiVersion: String {
        return activeApi.clientApiVersion
    }
    
    public var serverApiVersion: String {
        return activeApi.serverApiVersion
    }
    
    public var isPodcastSupported: Bool {
        return activeApi.isPodcastSupported
    }
    
    public func provideCredentials(credentials: LoginCredentials) {
        activeApi.provideCredentials(credentials: credentials)
    }
    
    public func authenticate(credentials: LoginCredentials) {
        activeApi.authenticate(credentials: credentials)
    }
    
    public func isAuthenticated() -> Bool {
        return activeApi.isAuthenticated()
    }
    
    public func isAuthenticationValid(credentials: LoginCredentials) -> Bool {
        return activeApi.isAuthenticationValid(credentials: credentials)
    }
    
    public func connect() -> Bool {
        return activeApi.connect()
    }
    
    public func generateUrl(forDownloadingPlayable playable: AbstractPlayable) -> URL? {
        return activeApi.generateUrl(forDownloadingPlayable: playable)
    }
    
    public func generateUrl(forStreamingPlayable playable: AbstractPlayable) -> URL? {
        return activeApi.generateUrl(forStreamingPlayable: playable)
    }
    
    public func generateUrl(forArtwork artwork: Artwork) -> URL? {
        return activeApi.generateUrl(forArtwork: artwork)
    }
    
    public func checkForErrorResponse(inData data: Data) -> ResponseError? {
        return activeApi.checkForErrorResponse(inData: data)
    }
    
    public func createLibrarySyncer() -> LibrarySyncer {
        return activeApi.createLibrarySyncer()
    }

    public func createArtworkArtworkDownloadDelegate() -> DownloadManagerDelegate {
        return activeApi.createArtworkArtworkDownloadDelegate()
    }
    
    public func extractArtworkInfoFromURL(urlString: String) -> ArtworkRemoteInfo? {
        return activeApi.extractArtworkInfoFromURL(urlString: urlString)
    }
    
}
