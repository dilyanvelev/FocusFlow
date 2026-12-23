import AppKit
import MediaPlayer
import FocusFlowCore

enum MediaKeyCommand { case toggle, play, pause }

/// Play/Pause media key (keyboard, headphones, Control Center) through the system's "Now Playing"; needs no permission.
/// macOS sends the key to the app that started playing last. `MediaKeyRouter` decides whose it should be: to take it,
/// the timer reports that it starts playing; to give it up, it leaves "Now Playing" and the key returns to the player.
@MainActor
final class MediaKeyService {
    /// Returns false when the command was not carried out.
    var handler: ((MediaKeyCommand) -> Bool)?
    private(set) var isActive = false
    var ownsKey: Bool { !targets.isEmpty }
    // Replaced by the self-test.
    var frontApp: () -> String = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" }
    lazy var playingApps: () -> Set<String> = { [monitor] in monitor.playingApps() }

    private let monitor = AudioActivityMonitor()
    private var router = MediaKeyRouter()
    private var activation: NSObjectProtocol?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var snapshot = TimerViewModel.Snapshot()
    private var published: TimerViewModel.Snapshot?
    private var lastFront = "", lastPlaying: Set<String> = []
    private var claimedAt = Date.distantPast
    /// A player in the background takes the key back when its next clip starts; the running timer renews its claim.
    private static let renewSeconds = 5.0

    /// Called on every snapshot, so once a second while the timer runs.
    func update(enabled: Bool, snapshot s: TimerViewModel.Snapshot) {
        guard enabled else { stop(); return }
        snapshot = s
        if !isActive { start() }
        refresh()
    }

    func refresh() {
        guard isActive else { return }
        let front = frontApp(), playing = playingApps(), now = Date()
        guard router.timerOwnsKey(front: front, playing: playing, status: snapshot.status, now: now) else { release(); return }
        let renew = !ownsKey || front != lastFront || playing != lastPlaying
            || (!playing.isEmpty && now.timeIntervalSince(claimedAt) >= Self.renewSeconds)
        lastFront = front; lastPlaying = playing
        if renew { claimedAt = now }
        publish(claim: renew)
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        monitor.stop()
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        release()
    }

    private func start() {
        isActive = true
        router = MediaKeyRouter()
        monitor.onChange = { [weak self] in self?.refresh() }
        monitor.start()
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func publish(claim: Bool) {
        let s = snapshot, info = MPNowPlayingInfoCenter.default()
        // The system counts the time itself, so it is told only when the session changes.
        if !claim, let p = published, p.status == s.status, p.mode == s.mode, p.totalSeconds == s.totalSeconds { return }
        if !ownsKey { register() }
        published = s
        info.nowPlayingInfo = [
            MPMediaItemPropertyTitle: L("mode.\(s.mode.rawValue)"),
            MPMediaItemPropertyArtist: "FocusFlow",
            MPMediaItemPropertyPlaybackDuration: Double(s.totalSeconds),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(s.totalSeconds - s.remainingSeconds),
            MPNowPlayingInfoPropertyPlaybackRate: s.isRunning ? 1.0 : 0.0,
        ]
        if claim { info.playbackState = .paused; info.playbackState = .playing }   // the change to "playing" takes the key
        info.playbackState = s.isRunning ? .playing : .paused
    }

    private func release() {
        guard ownsKey else { return }
        for (command, target) in targets { command.removeTarget(target) }
        targets.removeAll()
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
    }
}
