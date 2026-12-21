import Foundation

public enum EngineStatus: String, Sendable { case idle, running, paused }

public struct SessionRecord: Equatable, Sendable {
    public var mode: SessionMode
    public var seconds: TimeInterval
    public var completed: Bool
    public var endedAt: Date
    /// What the focus session was spent on (nil for breaks or when no task was set).
    public var task: String?
    public init(mode: SessionMode, seconds: TimeInterval, completed: Bool, endedAt: Date, task: String? = nil) {
        self.mode = mode; self.seconds = seconds; self.completed = completed; self.endedAt = endedAt; self.task = task
    }
}

public enum EngineEvent: Equatable, Sendable {
    /// Time that was actually spent in a session (full or partial). Feeds statistics.
    case recorded(SessionRecord)
    /// A session ran to its end naturally.
    case completed(finished: SessionMode, next: SessionMode, autoStarted: Bool)
}

/// Pure timer state machine. It stores an absolute end date while running, so no drift can accumulate
/// no matter how often (or rarely) it is ticked.
public struct TimerEngine: Sendable {
    public private(set) var mode: SessionMode = .focus
    public private(set) var status: EngineStatus = .idle
    public private(set) var totalDuration: TimeInterval
    /// Focus sessions completed in the current set (0..<cycles).
    public private(set) var completedInSet = 0
    public var settings: TimerSettings {
        didSet { settingsChanged() }
    }
    /// Task attached to the records of focus sessions (empty = none).
    public var task = ""
    private var frozenRemaining: TimeInterval
    private var endDate: Date?

    public init(settings: TimerSettings = TimerSettings()) {
        self.settings = settings
        totalDuration = settings.durations.seconds(for: .focus)
        frozenRemaining = totalDuration
    }

    public var cycles: Int { max(1, settings.durations.cycles) }

    public func remaining(at now: Date) -> TimeInterval {
        if status == .running, let end = endDate { return max(0, end.timeIntervalSince(now)) }
        return frozenRemaining
    }
    public func elapsed(at now: Date) -> TimeInterval { max(0, totalDuration - remaining(at: now)) }
    public func progress(at now: Date) -> Double {
        totalDuration > 0 ? min(1, max(0, elapsed(at: now) / totalDuration)) : 0
    }

    private mutating func settingsChanged() {
        completedInSet = min(completedInSet, cycles - 1 < 0 ? 0 : cycles - 1)
        if status == .idle { load(mode) }
    }
    private mutating func load(_ m: SessionMode) {
        mode = m
        totalDuration = settings.durations.seconds(for: m)
        frozenRemaining = totalDuration
        endDate = nil
        status = .idle
    }

    // MARK: Controls

    public mutating func start(now: Date) {
        guard status != .running else { return }
        if frozenRemaining <= 0 { frozenRemaining = totalDuration }
        endDate = now.addingTimeInterval(frozenRemaining)
        status = .running
    }
    public mutating func pause(now: Date) {
        guard status == .running else { return }
        frozenRemaining = remaining(at: now)
        endDate = nil
        status = .paused
    }
    public mutating func toggle(now: Date) {
        status == .running ? pause(now: now) : start(now: now)
    }

    /// Stops the current session and restores its full length. Time already spent is recorded.
    @discardableResult
    public mutating func reset(now: Date) -> [EngineEvent] {
        let events = interrupt(now: now).events
        load(mode)
        return events
    }

    /// Ends the current session early and moves on to the next mode (not counted as a completed cycle).
    @discardableResult
    public mutating func skip(now: Date) -> [EngineEvent] {
        let (events, counted) = interrupt(now: now)
        let wasRunning = status == .running
        let next = nextMode(afterFinishing: mode, completed: counted)
        if mode == .longBreak { completedInSet = 0 }
        load(next)
        if wasRunning { start(now: now) }
        return events
    }

    @discardableResult
    public mutating func setMode(_ m: SessionMode, now: Date) -> [EngineEvent] {
        guard m != mode else { return [] }
        let events = interrupt(now: now).events
        load(m)
        return events
    }

    /// Adds or removes time from the current session. Removing never goes below `minimum` seconds
    /// (or the current remaining time if that is already lower).
    public mutating func adjust(by seconds: TimeInterval, minimum: TimeInterval = 60, now: Date) {
        let rem = remaining(at: now)
        var newRem = rem + seconds
        if seconds < 0 { newRem = max(min(rem, minimum), newRem) }
        let delta = newRem - rem
        guard delta != 0 else { return }
        totalDuration += delta
        if status == .running, let end = endDate { endDate = end.addingTimeInterval(delta) } else { frozenRemaining = newRem }
    }

    /// Starts counting cycles from zero again (the next long break is `cycles` focus sessions away).
    public mutating func resetSet() { completedInSet = 0 }

    /// Call after the computer slept: sleeping time must not count as focus time.
    public mutating func compensateSleep(by slept: TimeInterval) {
        guard slept > 0, status == .running, let end = endDate else { return }
        endDate = end.addingTimeInterval(slept)
    }

    /// Advances the state machine. Returns events if the running session ended at or before `now`.
    @discardableResult
    public mutating func tick(now: Date) -> [EngineEvent] {
        guard status == .running, let end = endDate, now >= end else { return [] }
        let finished = mode
        var events: [EngineEvent] = [.recorded(SessionRecord(mode: finished, seconds: totalDuration, completed: true, endedAt: end, task: taskForRecord(finished)))]
        if finished == .focus { completedInSet += 1 }
        let next = nextMode(afterFinishing: finished, completed: true)
        if finished == .longBreak { completedInSet = 0 }
        load(next)
        let auto = next.isBreak ? settings.autoStartBreaks : settings.autoStartFocus
        if auto { start(now: now) }
        events.append(.completed(finished: finished, next: next, autoStarted: auto))
        return events
    }

    private func nextMode(afterFinishing m: SessionMode, completed: Bool) -> SessionMode {
        switch m {
        case .focus:
            return (completed && completedInSet >= cycles) ? .longBreak : .shortBreak
        case .shortBreak, .longBreak:
            return .focus
        }
    }
    private func taskForRecord(_ m: SessionMode) -> String? { m == .focus && !task.isEmpty ? task : nil }

    /// Records the time spent in an interrupted session. With "count partial sessions" on, a focus session
    /// that got past the threshold counts as completed (and advances the cycle) like a finished one.
    private mutating func interrupt(now: Date) -> (events: [EngineEvent], counted: Bool) {
        guard status != .idle else { return ([], false) }
        let spent = elapsed(at: now)
        guard spent >= 1 else { return ([], false) }
        let counted = mode == .focus && settings.countPartialSessions && totalDuration > 0
            && spent / totalDuration >= Double(settings.partialThresholdPercent) / 100
        if counted { completedInSet += 1 }
        return ([.recorded(SessionRecord(mode: mode, seconds: spent, completed: counted, endedAt: now, task: taskForRecord(mode)))], counted)
    }
}
