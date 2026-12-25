import Foundation
import AVFoundation
import UIKit
import os.log

protocol BackendAudioPlayerNotifiable {
    func didElapsedTimeChange()
    func pause()
    func stop()
    func playPrevious()
    func playNext()
    func didItemFinishedPlaying()
    func notifyItemPreparationFinished()
}

enum PlayType {
    case stream
    case cache
}

class BackendAudioPlayer {

    private let playableDownloader: DownloadManageable
    private let cacheProxy: PlayableFileCachable
    private let backendApi: BackendApi
    private let userStatistics: UserStatistics
    private let player: AVPlayer
    private let eventLogger: EventLogger
    private let updateElapsedTimeInterval = CMTime(seconds: 1.0, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
    private let semaphore = DispatchSemaphore(value: 1)
    /// Downloaded once it is no longer playing: a download now would compete with its own stream
    private var streamedPlayableToCache: AbstractPlayable?
    private var itemStatusObservation: NSKeyValueObservation?
    
    public var isOfflineMode: Bool = false
    public var isAutoCachePlayedItems: Bool = true
    public private(set) var isPlaying: Bool = false
    public private(set) var playType: PlayType?

    var responder: BackendAudioPlayerNotifiable?
    var isPlayableLoaded: Bool {
        return player.currentItem?.status == AVPlayerItem.Status.readyToPlay
    }
    var isStopped: Bool {
        return playType == nil
    }
    var elapsedTime: Double {
        guard isPlayableLoaded else { return 0.0 }
        let elapsedTimeInSeconds = player.currentTime().seconds
        guard elapsedTimeInSeconds.isFinite else { return 0.0 }
        return elapsedTimeInSeconds
    }
    var duration: Double {
        guard isPlayableLoaded,
              let duration = player.currentItem?.asset.duration.seconds,
              duration.isFinite else {
            return 0.0
        }
        return duration
    }
    var canBeContinued: Bool {
        return player.currentItem != nil
    }
    
    init(mediaPlayer: AVPlayer, eventLogger: EventLogger, backendApi: BackendApi, playableDownloader: DownloadManageable, cacheProxy: PlayableFileCachable, userStatistics: UserStatistics) {
        self.player = mediaPlayer
        self.backendApi = backendApi
        self.eventLogger = eventLogger
        self.playableDownloader = playableDownloader
        self.cacheProxy = cacheProxy
        self.userStatistics = userStatistics

        self.player.allowsExternalPlayback = false // Disable video transmission via AirPlay -> only audio
        player.addPeriodicTimeObserver(forInterval: updateElapsedTimeInterval, queue: DispatchQueue.main) { [weak self] time in
            if let self = self {
                self.responder?.didElapsedTimeChange()
            }
        }
    }
    
    @objc private func itemFinishedPlaying() {
        responder?.didItemFinishedPlaying()
    }
    
    @objc private func itemFailedToPlay(notification: Notification) {
        guard let item = notification.object as? AVPlayerItem else { return }
        handleFailure(of: item)
    }
    
    private func handleFailure(of item: AVPlayerItem) {
        DispatchQueue.main.async {
            // One failure can be reported twice, or after the next song has started
            guard self.player.currentItem === item else { return }
            // Without an item the next tap on play loads the song again
            self.streamedPlayableToCache = nil
            self.clearPlayer()
            self.responder?.pause()
            self.eventLogger.info(topic: "Player Info", statusCode: .playerError, message: "The song could not be played. \(item.error?.localizedDescription ?? "")", displayPopup: true)
        }
    }
    
    func continuePlay() {
        isPlaying = true
        player.play()
    }
    
    func pause() {
        isPlaying = false
        player.pause()
    }
    
    func stop() {
        isPlaying = false
        cacheStreamedPlayable()
        clearPlayer()
    }
    
    func seek(toSecond: Double) {
        player.seek(to: CMTime(seconds: toSecond, preferredTimescale: CMTimeScale(NSEC_PER_SEC)))
    }
    
    private func cacheStreamedPlayable() {
        guard let playable = streamedPlayableToCache else { return }
        streamedPlayableToCache = nil
        playableDownloader.download(object: playable)
    }
    
    func requestToPlay(playable: AbstractPlayable) {
        semaphore.wait()
        cacheStreamedPlayable()
        if playable.isCached, let fileURL = cacheProxy.getFileURL(forPlayable: playable) {
            insertCachedPlayable(playable: playable, fileURL: fileURL)
        } else if !isOfflineMode{
            insertStreamPlayable(playable: playable)
            if isAutoCachePlayedItems {
                streamedPlayableToCache = playable
            }
        } else {
            clearPlayer()
            if playable.isCached {
                eventLogger.info(topic: "Player Info", statusCode: .playerError, message: "The downloaded file of \"\(playable.displayString)\" could not be read. The device storage may be full.", displayPopup: true)
            }
        }
        // Offline and not downloaded, or a file that can't be prepared: nothing to play, so don't report playing
        if player.currentItem != nil {
            continuePlay()
        } else {
            isPlaying = false
        }
        self.responder?.notifyItemPreparationFinished()
        semaphore.signal()
    }
    
    private func clearPlayer() {
        playType = nil
        removeCurrentItem()
    }
    
    private func removeCurrentItem() {
        NotificationCenter.default.removeObserver(self)
        itemStatusObservation = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
    
    private func insertCachedPlayable(playable: AbstractPlayable, fileURL: URL) {
        os_log(.default, "Play item: %s", playable.displayString)
        playType = .cache
        if playable.isSong { userStatistics.playedSong(isPlayedFromCache: true) }
        // The stored file is the original or a server transcode: announce it by what it really is
        insert(playable: playable, withUrl: fileURL, mimeType: fileURL.audioFileFormat?.mimeType)
    }
    
    private func insertStreamPlayable(playable: AbstractPlayable) {
        guard let streamUrl = backendApi.generateUrl(forStreamingPlayable: playable) else {
            clearPlayer()
            return
        }
        os_log(.default, "Stream item: %s", playable.displayString)
        playType = .stream
        if playable.isSong { userStatistics.playedSong(isPlayedFromCache: false) }
        insert(playable: playable, withUrl: streamUrl, mimeType: playable.streamedContentType)
    }

    private func insert(playable: AbstractPlayable, withUrl url: URL, mimeType: String?) {
        removeCurrentItem()
        let item: AVPlayerItem
        if let mimeType = mimeType {
            let asset: AVURLAsset = AVURLAsset(url: url, options: ["AVURLAssetOutOfBandMIMETypeKey" : mimeType])
            item = AVPlayerItem(asset: asset)
        } else {
            item = AVPlayerItem(url: url)
        }
        player.replaceCurrentItem(with: item)
        NotificationCenter.default.addObserver(self, selector: #selector(itemFinishedPlaying), name: NSNotification.Name.AVPlayerItemDidPlayToEndTime, object: item)
        NotificationCenter.default.addObserver(self, selector: #selector(itemFailedToPlay), name: NSNotification.Name.AVPlayerItemFailedToPlayToEndTime, object: item)
        itemStatusObservation = item.observe(\.status) { [weak self] (item, _) in
            if item.status == .failed { self?.handleFailure(of: item) }
        }
    }

}

typealias AudioFileFormat = (fileExtension: String, mimeType: String)

extension Data {
    /// Audio format read from the file's first bytes; nil when unknown (AVPlayer then sniffs it itself)
    var audioFileFormat: AudioFileFormat? {
        guard count >= 12 else { return nil }
        let bytes = [UInt8](prefix(12))
        func ascii(_ range: Range<Int>) -> String { return String(bytes: bytes[range], encoding: .ascii) ?? "" }
        if ascii(0..<4) == "fLaC" { return ("flac", "audio/flac") }
        if ascii(4..<8) == "ftyp" { return ("m4a", "audio/mp4") }
        if ascii(0..<4) == "RIFF", ascii(8..<12) == "WAVE" { return ("wav", "audio/x-wav") }
        if ascii(0..<4) == "FORM" { return ("aiff", "audio/x-aiff") }
        // Raw AAC (ADTS) starts like an MPEG frame, but its two layer bits are 0
        if bytes[0] == 0xFF && bytes[1] & 0xF6 == 0xF0 { return ("aac", "audio/aac") }
        // MP3: an ID3 tag or an MPEG frame sync
        if ascii(0..<3) == "ID3" || (bytes[0] == 0xFF && bytes[1] & 0xE0 == 0xE0) { return ("mp3", "audio/mpeg") }
        return nil
    }
}
