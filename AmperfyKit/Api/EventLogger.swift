import Foundation
import UIKit
import CoreData

public enum AmperfyLogStatusCode: Int {
    case downloadError = 1
    case playerError = 2
    case emailError = 3
    case internalError = 4
}

/// Must be called from main thread
public protocol AlertDisplayable {
    func display(notificationBanner popupVC: UIViewController)
    func display(popup popupVC: UIViewController)
    func createPopupVC(topic: String, message: String, logType: LogEntryType, logEntry: LogEntry) -> UIViewController
}

public class EventLogger {
    public var supressAlerts = false
    
    private static let keptTimeInterval: TimeInterval = 60 * 60 * 24
    public var alertDisplayer: AlertDisplayable?
    private let persistentContainer: NSPersistentContainer
    
    init(persistentContainer: NSPersistentContainer) {
        self.persistentContainer = persistentContainer
    }
    
    public func info(topic: String, statusCode: AmperfyLogStatusCode, message: String, displayPopup: Bool) {
        report(topic: topic, statusCode: statusCode.rawValue, message: message, alertMessage: message, logType: .info, displayPopup: displayPopup)
    }
    
    public func error(topic: String, statusCode: AmperfyLogStatusCode, message: String, displayPopup: Bool) {
        report(topic: topic, statusCode: statusCode.rawValue, message: message, alertMessage: message, logType: .error, displayPopup: displayPopup)
    }
    
    public func report(error: ResponseError, displayPopup: Bool) {
        report(topic: "API Error", statusCode: error.statusCode, message: error.message, alertMessage: "Status code: \(error.statusCode)\n\(error.message)", logType: .apiError, displayPopup: displayPopup)
    }
    
    private func report(topic: String, statusCode: Int, message: String, alertMessage: String, logType: LogEntryType, displayPopup: Bool) {
        persistentContainer.performBackgroundTask { context in
            let library = LibraryStorage(context: context)
            // Entries only serve to silence repeated messages, for one day at most
            library.deleteLogEntries(olderThan: Date() - Self.keptTimeInterval)
            let logEntry = library.createLogEntry()
            logEntry.type = logType
            logEntry.statusCode = statusCode
            logEntry.message = message
            library.saveContext()
            
            if let suppressedEntry = library.getSuppressedLogEntry(statusCode: statusCode, type: logType),
               suppressedEntry.creationDate > Date() - Double(suppressedEntry.suppressionTimeInterval) {
                return
            }
            if displayPopup {
                self.displayAlert(topic: topic, message: alertMessage, logEntry: logEntry)
            }
        }
    }
    
    private func displayAlert(topic: String, message: String, logEntry: LogEntry) {
        let logType = logEntry.type
        guard let displayer = self.alertDisplayer else { return }
        DispatchQueue.main.async {
            guard !self.supressAlerts else { return }
            let popupVC = displayer.createPopupVC(topic: topic, message: message, logType: logType, logEntry: logEntry)
            displayer.display(notificationBanner: popupVC)
        }
    }
    
    public func updateSuppressionTimeInterval(logEntry: LogEntry, suppressionTimeInterval: Int) {
        persistentContainer.performBackgroundTask { context in
            let library = LibraryStorage(context: context)
            let logEntryMO = context.object(with: logEntry.managedObject.objectID) as! LogEntryMO
            let logEntry = LogEntry(managedObject: logEntryMO)
            logEntry.suppressionTimeInterval = suppressionTimeInterval
            library.saveContext()
        }
    }
    
}
