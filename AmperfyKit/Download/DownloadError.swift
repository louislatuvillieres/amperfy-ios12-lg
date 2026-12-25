import Foundation

public enum DownloadError: Error, Equatable {
    
    case urlInvalid
    case noConnectivity
    case alreadyDownloaded
    case fetchFailed
    case emptyFile
    case apiErrorResponse
    case canceled
    case notEnoughStorage
    case transferInterrupted
    case webPage
    case httpStatus(Int)
    
    /// Shown to the user as the reason of a failed download
    public var description : String {
        switch self {
        case .urlInvalid: return "Invalid URL"
        case .noConnectivity: return "No connection"
        case .alreadyDownloaded: return "Already downloaded"
        case .fetchFailed: return "Could not be stored"
        case .emptyFile: return "The server sent an empty file"
        case .apiErrorResponse: return "Refused by the server"
        case .canceled: return "Canceled"
        case .notEnoughStorage: return "Not enough storage on the device"
        case .transferInterrupted: return "The transfer was interrupted"
        case .webPage: return "Got a web page instead of the song"
        case .httpStatus(404): return "Not found on the server (404)"
        case .httpStatus(let code) where code >= 500: return "Server error (\(code))"
        case .httpStatus(let code): return "Refused by the server (\(code))"
        }
    }
    
    /// The server answered about this one file: neither a network problem nor a server in trouble
    var isAboutFile: Bool {
        switch self {
        case .emptyFile, .apiErrorResponse: return true
        // Timeout, file changed since the interrupted transfer, too many requests
        case .httpStatus(let code): return (400..<500).contains(code) && ![408, 412, 416, 429].contains(code)
        default: return false
        }
    }
    
    /// Stored in the database. HTTP status codes follow after this offset.
    private static let httpStatusOffset = 1000
    
    var rawValue : Int {
        switch self {
        case .urlInvalid: return 1
        case .noConnectivity: return 2
        case .alreadyDownloaded: return 3
        case .fetchFailed: return 4
        case .emptyFile: return 5
        case .apiErrorResponse: return 6
        case .canceled: return 7
        case .notEnoughStorage: return 8
        case .transferInterrupted: return 9
        case .webPage: return 10
        case .httpStatus(let code): return Self.httpStatusOffset + code
        }
    }
    
    public static func create(rawValue: Int) -> DownloadError? {
        switch rawValue {
        case 1: return .urlInvalid
        case 2: return .noConnectivity
        case 3: return .alreadyDownloaded
        case 4: return .fetchFailed
        case 5: return .emptyFile
        case 6: return .apiErrorResponse
        case 7: return .canceled
        case 8: return .notEnoughStorage
        case 9: return .transferInterrupted
        case 10: return .webPage
        case httpStatusOffset...: return .httpStatus(rawValue - httpStatusOffset)
        default:
            return nil
        }
    }
}
