import Foundation
import Combine
import FocusFlowCore

/// What to do with the time away after a focus session was paused by a locked screen or sleep.
enum AwayChoice { case resume, countAway, stayPaused }

enum WidgetOverlay: Equatable { case none, sound, quickSettings }

/// Drives the engine from a single one-shot timer that only fires when the displayed second changes,
/// so an idle or paused app does nothing and a running one wakes once per second.
@MainActor
final class TimerViewModel: ObservableObject {
    struct Snapshot: Equatable {
        var mode: SessionMode = .focus
        var status: EngineStatus = .idle
        var remainingSeconds = 1500
        var totalSeconds = 1500
        var progress = 0.0
        var completedInSet = 0
        var cycles = 4
        /// The end of a focus session is near (see Settings > Timer): the widget pulses.
        var warning = false
        var isRunning: Bool { status == .running }
    }

    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var todayFocusSeconds = 0.0
    @Published private(set) var todaySessions = 0
    @Published var overlay: WidgetOverlay = .none

    private(set) var engine: TimerEngine
    private let settings: SettingsStore
    private let audio: AudioService
    private let notifier: NotificationService
    let stats: StatsStore
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var sleepStart: Date?
    private var away = false
    /// When the focus session was paused because I left (nil = nothing to decide).
    private(set) var awaySince: Date?
    static let awayAskSeconds = 60.0
    /// Asks how to go on after a longer absence; the answer comes back through `resolveAway`.
    var onReturn: (() -> Void)?
    var now: () -> Date = { Date() }
    /// Called after every state change (menu bar title, menu state).
    var onChange: (() -> Void)?
    /// Called when a session ended on its own.
    var onSessionCompleted: ((SessionMode, SessionMode) -> Void)?

    init(settings: SettingsStore, audio: AudioService, notifier: NotificationService, stats: StatsStore) {
        self.settings = settings; self.audio = audio; self.notifier = notifier; self.stats = stats
        engine = TimerEngine(settings: settings.settings.timer)
        refreshStats()
        publish()
        // Timer durations / auto-start flags
        settings.$settings.map(\.timer).removeDuplicates().sink { [weak self] t in
            guard let self else { return }
            self.engine.settings = t
            self.publish()
            self.syncWarning()
        }.store(in: &cancellables)
        // The task attached to focus sessions
        settings.$settings.map(\.currentTask).removeDuplicates().sink { [weak self] t in
            self?.engine.task = AppSettings.normalizeTask(t)
        }.store(in: &cancellables)
        engine.task = AppSettings.normalizeTask(settings.settings.currentTask)
        // Anything that changes what should be audible
        settings.$settings.map(\.sounds).removeDuplicates().sink { [weak self] s in
            self?.audio.apply(s)
            self?.syncAudio(sounds: s)
        }.store(in: &cancellables)
        audio.apply(settings.settings.sounds)
    }

    // MARK: Controls

    func startPause() {
        awaySince = nil
        engine.toggle(now: now())
        if engine.status == .running {
            notifier.requestAuthorizationIfNeeded()
            if engine.mode == .focus { remember(task: settings.settings.currentTask) }
        }
        changed()
    }

    // MARK: Task

    /// Sets what I am working on ("" = nothing). Applies to the focus session in progress and the following ones.
    func selectTask(_ name: String) {
        let t = AppSettings.normalizeTask(name)
        settings.settings.currentTask = t
        remember(task: t)
    }
    private func remember(task: String) {
        var s = settings.settings
        s.remember(task: task)
        if s.recentTasks != settings.settings.recentTasks { settings.settings.recentTasks = s.recentTasks }
    }
    func reset() { awaySince = nil; handle(engine.reset(now: now())); changed() }
    func skip() { awaySince = nil; handle(engine.skip(now: now())); changed() }
    func adjust(minutes: Int) { engine.adjust(by: Double(minutes * 60), now: now()); changed() }
    func setMode(_ m: SessionMode) { if m != engine.mode { awaySince = nil }; handle(engine.setMode(m, now: now())); changed() }

    /// Time while the Mac slept does not count towards the session.
    func willSleep() { leave(); sleepStart = now() }
    /// `locked`: the lock screen is still up, so the return is only complete after `comeBack()` from the unlock.
    func didWake(locked: Bool = false) {
        if let s = sleepStart {
            engine.compensateSleep(by: now().timeIntervalSince(s))
            sleepStart = nil
        }
        audio.resync()
        changed()
        if !locked { comeBack() }
    }

    // MARK: Away (locked screen, sleep)

    func leave() {
        guard settings.settings.timer.pauseWhenAway else { return }
        away = true
        changed()
    }
    func comeBack() {
        away = false
        guard let since = awaySince else { return }
        if now().timeIntervalSince(since) < Self.awayAskSeconds { resolveAway(.resume) } else { onReturn?() }
    }
    func resolveAway(_ choice: AwayChoice) {
        guard let since = awaySince else { return }   // decided meanwhile, e.g. with a hotkey
        awaySince = nil
        switch choice {
        case .resume: engine.start(now: now())
        case .countAway:
            engine.start(now: since)                  // as if it had never paused; may already be over
            handle(engine.tick(now: now()))
        case .stayPaused: break
        }
        changed()
    }
    /// Breaks go on while I am away; focus time, including an auto-started session, waits for me.
    private func holdFocusWhileAway() {
        guard away, engine.status == .running, engine.mode == .focus else { return }
        awaySince = now()
        engine.pause(now: now())
    }
    /// Quitting mid-session still records the time that was spent.
    func prepareForTermination() { handle(engine.reset(now: now())) }

    func resetCycles() { engine.resetSet(); publish(); onChange?() }
    func debugAdjustSeconds(_ s: Double) { engine.adjust(by: s, minimum: 1, now: now()); changed() }

    // MARK: Internals

    private func changed() {
        holdFocusWhileAway()
        publish()
        scheduleTick()
        syncAudio()
        syncTailFade()
        syncWarning()
        onChange?()
    }

    /// Looping sounds fade out during the last seconds of a session (not for very short test sessions).
    static let tailFadeSeconds = 5.0
    static let tailFadeMinSession = 10.0
    private func syncTailFade() {
        let rem = engine.remaining(at: now())
        if engine.status == .running, engine.totalDuration >= Self.tailFadeMinSession,
           rem <= Self.tailFadeSeconds, rem > 0.05 {
            audio.beginTailFade(duration: rem)
        } else {
            audio.endTailFade()
        }
    }

    private func publish() {
        let n = now()
        let rem = engine.remaining(at: n)
        let snap = Snapshot(mode: engine.mode, status: engine.status, remainingSeconds: Int(rem.rounded(.up)),
                            totalSeconds: Int(engine.totalDuration.rounded()), progress: engine.progress(at: n),
                            completedInSet: engine.completedInSet, cycles: engine.cycles,
                            warning: isWarning(rem))
        if snap != snapshot { snapshot = snap }
    }

    /// Last `warnBeforeEndSeconds` of a running focus session (not for sessions shorter than three times that).
    private func isWarning(_ rem: TimeInterval) -> Bool {
        let w = Double(settings.settings.timer.warnBeforeEndSeconds)
        return w > 0 && engine.status == .running && engine.mode == .focus
            && engine.totalDuration >= 3 * w && rem <= w && rem > 0
    }
    private var warned = false
    private func syncWarning() {
        let t = settings.settings.timer
        let rem = engine.remaining(at: now())
        if snapshot.warning {
            if !warned { warned = true; if t.warnSound { audio.playNotification("crystalChime") } }
        } else if engine.status == .idle || rem > Double(t.warnBeforeEndSeconds) {
            warned = false
        }
    }

    private func scheduleTick() {
        timer?.invalidate(); timer = nil
        guard engine.status == .running else { return }
        let rem = engine.remaining(at: now())
        var delay = rem - rem.rounded(.down)
        if delay < 0.01 { delay = 1 }
        let t = Timer(timeInterval: delay + 0.002, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.fire() }
        }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func fire() {
        let events = engine.tick(now: now())
        handle(events)
        changed()
    }

    private func handle(_ events: [EngineEvent]) {
        for e in events {
            switch e {
            case .recorded(let r):
                stats.record(r)
                refreshStats()
            case .completed(let finished, let next, _):
                let s = settings.settings
                audio.playNotification(s.sounds.endSound(for: finished))
                if s.window.notificationsEnabled {
                    notifier.requestAuthorizationIfNeeded()
                    notifier.sessionEnded(finished: finished, next: next,
                                          nextMinutes: Int(s.timer.durations.seconds(for: next) / 60))
                }
                onSessionCompleted?(finished, next)
            }
        }
    }

    func refreshToday() { refreshStats() }

    private func refreshStats() {
        let d = stats.stats(for: now())
        todayFocusSeconds = d.focusSeconds
        todaySessions = d.completedSessions
    }

    /// Tick and ambient sounds play only while a session is actually running; they fade in and out.
    private func syncAudio(sounds: SoundSettings? = nil) {
        let s = sounds ?? settings.settings.sounds
        let running = engine.status == .running
        let focus = engine.mode == .focus
        audio.setLoop(.tick, id: running && focus ? s.tickSound : nil)
        let ambient = running && (focus || s.ambientInBreaks)
        audio.setLoop(.ambient, id: ambient ? s.ambientSound : nil)
        audio.setLoop(.ambient2, id: ambient && s.ambient2Sound != s.ambientSound ? s.ambient2Sound : nil)
    }

    func shutdown() {
        timer?.invalidate()
        prepareForTermination()
    }
}
