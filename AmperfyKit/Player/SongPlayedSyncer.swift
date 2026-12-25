import Foundation

class SongPlayedSyncer  {
    
    private static let minimumPlaytimeTillSyncedAsPlayedToServerInSec = 5.0
    
    private let musicPlayer: AudioPlayer
    private let backendAudioPlayer: BackendAudioPlayer
    private let scrobbleSyncer: ScrobbleSyncer
    private var syncedPlayable: AbstractPlayable?

    init(musicPlayer: AudioPlayer, backendAudioPlayer: BackendAudioPlayer, scrobbleSyncer: ScrobbleSyncer) {
        self.musicPlayer = musicPlayer
        self.backendAudioPlayer = backendAudioPlayer
        self.scrobbleSyncer = scrobbleSyncer
    }
    
    /// Once per play, streamed or downloaded: pausing and resuming doesn't count again, starting over does
    private func syncSongPlayed() {
        guard backendAudioPlayer.isPlaying, let curPlaying = musicPlayer.currentlyPlaying else { return }
        guard backendAudioPlayer.elapsedTime >= Self.minimumPlaytimeTillSyncedAsPlayedToServerInSec else {
            syncedPlayable = nil
            return
        }
        guard curPlaying != syncedPlayable, let curPlayingSong = curPlaying.asSong else { return }
        syncedPlayable = curPlaying
        scrobbleSyncer.scrobble(playedSong: curPlayingSong)
    }

}

extension SongPlayedSyncer: MusicPlayable {
    func didElapsedTimeChange() {
        syncSongPlayed()
    }
    
    func didStartPlaying() { }
    func didPause() { }
    func didStopPlaying() { }
    func didPlaylistChange() { }
    func didArtworkChange() { }
}
