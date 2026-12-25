import Foundation
import os.log

public class ScrobbleSyncer {
    
    private let log = OSLog(subsystem: "Amperfy", category: "ScrobbleSyncer")
    private let persistentStorage: PersistentStorage
    private let backendApi: BackendApi
    private let activeDispatchGroup = DispatchGroup()
    private let uploadSemaphore = DispatchSemaphore(value: 1)
    private var isRunning = false
    private var isActive = false
    
    init(persistentStorage: PersistentStorage, backendApi: BackendApi) {
        self.persistentStorage = persistentStorage
        self.backendApi = backendApi
    }
    
    public func start() {
        let library = LibraryStorage(context: persistentStorage.context)
        guard library.uploadableScrobbleEntryCount > 0 else { return }
        isRunning = true
        if !isActive {
            isActive = true
            uploadInBackground()
        }
    }
    
    public func stopAndWait() {
        isRunning = false
        activeDispatchGroup.wait()
    }
    
    func scrobble(playedSong: Song) {
        // Always queue first: an entry is only marked uploaded once the server handled it
        os_log("Scrobble cache: %s", log: self.log, type: .info, playedSong.displayString)
        cacheScrobbleRequest(playedSong: playedSong)
        if self.persistentStorage.settings.isOnlineMode, Reachability.isConnectedToNetwork() {
            start()
        }
    }
    
    private func uploadInBackground() {
        // Entered before the async hop so stopAndWait() always waits for this run
        activeDispatchGroup.enter()
        DispatchQueue.global().async {
            os_log("start", log: self.log, type: .info)
            
            while self.isRunning, self.persistentStorage.settings.isOnlineMode, Reachability.isConnectedToNetwork() {
                self.uploadSemaphore.wait()
                self.persistentStorage.persistentContainer.performBackgroundTask() { (context) in
                    defer { self.uploadSemaphore.signal() }
                    let library = LibraryStorage(context: context)
                    guard let entry = library.getFirstUploadableScrobbleEntry() else {
                        self.isRunning = false
                        return
                    }
                    guard let song = entry.playable?.asSong, let date = entry.date else {
                        // Can never be sent: drop it so it doesn't block the queue
                        entry.isUploaded = true
                        library.saveContext()
                        return
                    }
                    let syncer = self.backendApi.createLibrarySyncer()
                    if syncer.scrobble(song: song, date: date) {
                        entry.isUploaded = true
                        library.saveContext()
                    } else {
                        // Server unreachable: keep the entry, retried on the next start()
                        self.isRunning = false
                    }
                 }
            }
            
            os_log("stopped", log: self.log, type: .info)
            self.isActive = false
            self.activeDispatchGroup.leave()
        }
    }
    
    private func cacheScrobbleRequest(playedSong: Song) {
        let library = LibraryStorage(context: persistentStorage.context)
        let scrobbleEntry = library.createScrobbleEntry()
        scrobbleEntry.date = Date()
        scrobbleEntry.playable = playedSong
        scrobbleEntry.isUploaded = false
        library.saveContext()
    }
    
}
