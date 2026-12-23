import Foundation

/// Decides whether the Play/Pause key belongs to the timer or to a media player. Pure logic: apps are bundle ids.
/// - The app in front is playing: the key is its own.
/// - Otherwise a session in progress (running or paused) has the key, even if something plays in the background.
/// - Without a session, anything that plays has the key.
/// A player that stops after real playback keeps the key until I switch apps or the timer changes state,
/// so the next press resumes the clip. Short sounds (alerts) do not count as playback.
public struct MediaKeyRouter: Sendable {
    public static let minPlayback = 10.0
    private var playingSince: [String: Date] = [:]
    private var lastFront = ""
    private var lastStatus = EngineStatus.idle
    private var heldByPlayer = false
    public init() {}

    public mutating func timerOwnsKey(front: String, playing: Set<String>, status: EngineStatus, now: Date) -> Bool {
        let finished = playingSince.filter { !playing.contains($0.key) && now.timeIntervalSince($0.value) >= Self.minPlayback }.keys
        playingSince = playingSince.filter { playing.contains($0.key) }
        for id in playing where playingSince[id] == nil { playingSince[id] = now }

        if front != lastFront || status != lastStatus { heldByPlayer = false }
        lastFront = front; lastStatus = status

        func hasPriority(_ id: String) -> Bool { status == .idle || Self.belongs(id, to: front) }
        if playing.contains(where: hasPriority) { return false }
        if finished.contains(where: hasPriority) { heldByPlayer = true }
        return !heldByPlayer
    }

    /// Browsers play sound from a helper process, and their installed web apps have ids of their own.
    public static func belongs(_ audio: String, to front: String) -> Bool {
        guard !audio.isEmpty, !front.isEmpty else { return false }
        if audio.hasPrefix("com.apple.WebKit.") { return front.hasPrefix("com.apple.Safari") }
        let owner = audio.range(of: ".helper", options: .caseInsensitive).map { String(audio[..<$0.lowerBound]) } ?? audio
        return owner == front || front.hasPrefix(owner + ".") || owner.hasPrefix(front + ".")
    }
}
