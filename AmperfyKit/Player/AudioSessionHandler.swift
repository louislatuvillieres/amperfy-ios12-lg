import Foundation
import MediaPlayer
import os.log

class AudioSessionHandler {
    
    private let musicPlayer: AudioPlayer
    private var wasPlayingBeforeInterruption = false

    init(musicPlayer: AudioPlayer) {
        self.musicPlayer = musicPlayer
    }
    
    func configureObserverForAudioSessionInterruption(audioSession: AVAudioSession) {
        NotificationCenter.default.addObserver(self, selector: #selector(handleAudioSessionInterruption), name: AVAudioSession.interruptionNotification, object: audioSession)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAudioRouteChange), name: AVAudioSession.routeChangeNotification, object: audioSession)
    }
    
    /// Headphones unplugged: iOS silences the player by itself, the app has to follow
    @objc private func handleAudioRouteChange(notification: NSNotification) {
        guard let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber,
              AVAudioSession.RouteChangeReason(rawValue: reasonRaw.uintValue) == .oldDeviceUnavailable
        else { return }
        // Posted on a background thread
        DispatchQueue.main.async {
            if self.musicPlayer.isPlaying { self.musicPlayer.pause() }
        }
    }
    
    @objc private func handleAudioSessionInterruption(notification: NSNotification) {
        guard let interruptionTypeRaw: NSNumber = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber,
            let interruptionType = AVAudioSession.InterruptionType(rawValue: interruptionTypeRaw.uintValue) else {
                os_log(.error, "Audio interruption type invalid")
                return
        }
        
        switch (interruptionType) {
        case AVAudioSession.InterruptionType.began:
            // Audio has stopped, already inactive
            // Change state of UI, etc., to reflect non-playing state
            os_log(.info, "Audio interruption began")
            wasPlayingBeforeInterruption = musicPlayer.isPlaying
            musicPlayer.pause()
        case AVAudioSession.InterruptionType.ended:
            // Make session active
            // Update user interface
            // AVAudioSessionInterruptionOptionShouldResume option
            os_log(.info, "Audio interruption ended")
            if let interruptionOptionRaw: NSNumber = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber {
                let interruptionOption = AVAudioSession.InterruptionOptions(rawValue: interruptionOptionRaw.uintValue)
                if wasPlayingBeforeInterruption, interruptionOption == AVAudioSession.InterruptionOptions.shouldResume {
                    // Here you should continue playback
                    os_log(.info, "Audio interruption ended -> Resume playing")
                    musicPlayer.play()
                }
            }
        default: break
        }
    }

    func configureBackgroundPlayback(audioSession: AVAudioSession) {
        do {
            try audioSession.setCategory(AVAudioSession.Category.playback, mode: AVAudioSession.Mode.default, options: AVAudioSession.CategoryOptions.defaultToSpeaker)
            try audioSession.setActive(true)
        } catch {
            os_log(.error, "Error Player: %s", error.localizedDescription)
        }
    }
    
}
