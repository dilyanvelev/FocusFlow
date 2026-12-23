import MediaPlayer
import FocusFlowCore

enum MediaKeyCommand { case toggle, play, pause }

/// Play/Pause media key (keyboard, headphones, Control Center) through the system's "Now Playing".
/// Needs no permission. macOS sends the key to the app that played last, so starting a session
/// brings the key here and starting music elsewhere takes it away.
@MainActor
final class MediaKeyService {
    /// Returns false when the command was not carried out.
    var handler: ((MediaKeyCommand) -> Bool)?
    private(set) var isActive = false
    private var targets: [(MPRemoteCommand, Any)] = []
    private var published: TimerViewModel.Snapshot?

    /// Safe to call every second: the system is told only when the session changes, and it counts the time itself.
    func update(enabled: Bool, snapshot s: TimerViewModel.Snapshot) {
        guard enabled else { stop(); return }
        let info = MPNowPlayingInfoCenter.default()
        if !isActive {
            register()
            info.playbackState = .playing   // only an app that has been "playing" gets the key; corrected below
        } else if let p = published, p.status == s.status, p.mode == s.mode, p.totalSeconds == s.totalSeconds { return }
        published = s
        info.nowPlayingInfo = [
            MPMediaItemPropertyTitle: L("mode.\(s.mode.rawValue)"),
            MPMediaItemPropertyArtist: "FocusFlow",
            MPMediaItemPropertyPlaybackDuration: Double(s.totalSeconds),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(s.totalSeconds - s.remainingSeconds),
            MPNowPlayingInfoPropertyPlaybackRate: s.isRunning ? 1.0 : 0.0,
        ]
        info.playbackState = s.isRunning ? .playing : .paused
    }

    func stop() {
        guard isActive else { return }
        for (command, target) in targets { command.removeTarget(target) }
        targets.removeAll()
        isActive = false
        published = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private func register() {
        let center = MPRemoteCommandCenter.shared()
        let commands: [(MPRemoteCommand, MediaKeyCommand)] =
            [(center.togglePlayPauseCommand, .toggle), (center.playCommand, .play), (center.pauseCommand, .pause)]
        targets = commands.map { command, action in
            (command, command.addTarget { [weak self] _ in
                MainActor.assumeIsolated { self?.handler?(action) == true ? .success : .commandFailed }
            })
        }
        isActive = true
    }
}
