import Foundation

public struct TimerDurations: Codable, Equatable, Sendable {
    public var focus = 25
    public var shortBreak = 5
    public var longBreak = 15
    public var cycles = 4
    public init(focus: Int = 25, shortBreak: Int = 5, longBreak: Int = 15, cycles: Int = 4) {
        self.focus = focus; self.shortBreak = shortBreak; self.longBreak = longBreak; self.cycles = cycles
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        focus = c.value(.focus, 25); shortBreak = c.value(.shortBreak, 5)
        longBreak = c.value(.longBreak, 15); cycles = c.value(.cycles, 4)
        self = clamped()
    }
    enum K: String, CodingKey { case focus, shortBreak, longBreak, cycles }
    public func clamped() -> TimerDurations {
        TimerDurations(focus: clampMinutes(focus), shortBreak: clampMinutes(shortBreak),
                       longBreak: clampMinutes(longBreak), cycles: min(12, max(1, cycles)))
    }
    public func seconds(for mode: SessionMode) -> TimeInterval {
        switch mode {
        case .focus: return Double(clampMinutes(focus) * 60)
        case .shortBreak: return Double(clampMinutes(shortBreak) * 60)
        case .longBreak: return Double(clampMinutes(longBreak) * 60)
        }
    }
}

public struct TimerSettings: Codable, Equatable, Sendable {
    public var durations = TimerDurations()
    public var autoStartBreaks = true
    public var autoStartFocus = false
    /// An interrupted focus session counts as completed once this share of it has passed.
    public var countPartialSessions = false
    public var partialThresholdPercent = 80
    /// Seconds before the end of a focus session at which the widget starts to warn (0 = off).
    public var warnBeforeEndSeconds = 60
    public var warnSound = false
    /// Pause a focus session while the screen is locked or the Mac sleeps, and ask how to go on afterwards.
    public var pauseWhenAway = true
    public static let warnChoices = [0, 30, 60, 120]
    public init() {}
    public init(durations: TimerDurations, autoStartBreaks: Bool = true, autoStartFocus: Bool = false) {
        self.durations = durations; self.autoStartBreaks = autoStartBreaks; self.autoStartFocus = autoStartFocus
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        durations = c.value(.durations, TimerDurations())
        autoStartBreaks = c.value(.autoStartBreaks, true)
        autoStartFocus = c.value(.autoStartFocus, false)
        countPartialSessions = c.value(.countPartialSessions, false)
        partialThresholdPercent = min(95, max(50, c.value(.partialThresholdPercent, 80)))
        let w = c.value(.warnBeforeEndSeconds, 60)
        warnBeforeEndSeconds = TimerSettings.warnChoices.contains(w) ? w : 60
        warnSound = c.value(.warnSound, false)
        pauseWhenAway = c.value(.pauseWhenAway, true)
    }
    enum K: String, CodingKey { case durations, autoStartBreaks, autoStartFocus, countPartialSessions, partialThresholdPercent, warnBeforeEndSeconds, warnSound, pauseWhenAway }
}

public struct SoundSettings: Codable, Equatable, Sendable {
    public var masterVolume = 0.8
    public var notificationVolume = 0.8
    public var tickVolume = 0.3
    public var ambientVolume = 0.5
    public var masterMuted = false
    public var notificationMuted = false
    public var tickMuted = false
    public var ambientMuted = false
    public var focusEndSound = "classicBell"
    public var shortBreakEndSound = "softBell"
    public var longBreakEndSound = "zenBell"
    public var tickSound = "none"
    public var ambientSound = "none"
    /// Second background sound, mixed with the first one, with its own volume.
    public var ambient2Sound = "none"
    public var ambient2Volume = 0.5
    public var ambient2Muted = false
    public var ambientInBreaks = false
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        masterVolume = c.value(.masterVolume, 0.8); notificationVolume = c.value(.notificationVolume, 0.8)
        tickVolume = c.value(.tickVolume, 0.3); ambientVolume = c.value(.ambientVolume, 0.5)
        masterMuted = c.value(.masterMuted, false); notificationMuted = c.value(.notificationMuted, false)
        tickMuted = c.value(.tickMuted, false); ambientMuted = c.value(.ambientMuted, false)
        focusEndSound = c.value(.focusEndSound, "classicBell")
        shortBreakEndSound = c.value(.shortBreakEndSound, "softBell")
        longBreakEndSound = c.value(.longBreakEndSound, "zenBell")
        tickSound = c.value(.tickSound, "none"); ambientSound = c.value(.ambientSound, "none")
        // White and pink noise were removed: saved settings and presets that use them get the closest sound left.
        if ["whiteNoise", "pinkNoise"].contains(ambientSound) { ambientSound = "brownNoise" }
        ambient2Sound = c.value(.ambient2Sound, "none"); ambient2Volume = c.value(.ambient2Volume, 0.5)
        ambient2Muted = c.value(.ambient2Muted, false)
        ambientInBreaks = c.value(.ambientInBreaks, false)
    }
    enum K: String, CodingKey {
        case masterVolume, notificationVolume, tickVolume, ambientVolume
        case masterMuted, notificationMuted, tickMuted, ambientMuted
        case focusEndSound, shortBreakEndSound, longBreakEndSound, tickSound, ambientSound, ambientInBreaks
        case ambient2Sound, ambient2Volume, ambient2Muted
    }
    /// Sound played when the given session ends.
    public func endSound(for mode: SessionMode) -> String {
        switch mode {
        case .focus: return focusEndSound
        case .shortBreak: return shortBreakEndSound
        case .longBreak: return longBreakEndSound
        }
    }
    /// Effective linear gain of a channel (volume, mute); master is applied separately.
    public func gain(_ kind: SoundKind) -> Double {
        switch kind {
        case .notification: return notificationMuted ? 0 : notificationVolume
        case .tick: return tickMuted ? 0 : tickVolume
        case .ambient: return ambientMuted ? 0 : ambientVolume
        case .ambient2: return ambient2Muted ? 0 : ambient2Volume
        }
    }
    public var masterGain: Double { masterMuted ? 0 : masterVolume }
}

public struct AppearanceSettings: Codable, Equatable, Sendable {
    public var theme = ThemeMode.system
    public var opacity = 1.0
    public var focusColor = "#FF6B6B"
    public var shortBreakColor = "#4ADE80"
    public var longBreakColor = "#60A5FA"
    public var size = WidgetSize.compact
    public var showTimeInMenuBar = true
    /// Apple's "Liquid Glass" material for the widget (macOS 26 and later; ignored on older systems).
    public var liquidGlass = false
    /// How dense the Liquid Glass looks: 0 = fully see-through glass, 1 = strongly tinted, more opaque.
    public var glassDensity = 0.15
    public static let defaultFocusColor = "#FF6B6B"
    public static let defaultShortBreakColor = "#4ADE80"
    public static let defaultLongBreakColor = "#60A5FA"
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        theme = c.value(.theme, .system); opacity = min(1, max(0.2, c.value(.opacity, 1.0)))
        focusColor = c.value(.focusColor, Self.defaultFocusColor)
        shortBreakColor = c.value(.shortBreakColor, Self.defaultShortBreakColor)
        longBreakColor = c.value(.longBreakColor, Self.defaultLongBreakColor)
        size = c.value(.size, .compact); showTimeInMenuBar = c.value(.showTimeInMenuBar, true)
        liquidGlass = c.value(.liquidGlass, false)
        glassDensity = min(1, max(0, c.value(.glassDensity, 0.15)))
    }
    enum K: String, CodingKey { case theme, opacity, focusColor, shortBreakColor, longBreakColor, size, showTimeInMenuBar, liquidGlass, glassDensity }
    public func colorHex(for mode: SessionMode) -> String {
        switch mode {
        case .focus: return focusColor
        case .shortBreak: return shortBreakColor
        case .longBreak: return longBreakColor
        }
    }
}

public struct WindowSettings: Codable, Equatable, Sendable {
    public var alwaysOnTop = true
    public var locked = false
    public var snapToEdges = true
    public var hideDockIcon = true
    public var launchAtLogin = false
    public var notificationsEnabled = true
    public var originX: Double?
    public var originY: Double?
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        alwaysOnTop = c.value(.alwaysOnTop, true); locked = c.value(.locked, false)
        snapToEdges = c.value(.snapToEdges, true); hideDockIcon = c.value(.hideDockIcon, true)
        launchAtLogin = c.value(.launchAtLogin, false); notificationsEnabled = c.value(.notificationsEnabled, true)
        originX = try? c.decodeIfPresent(Double.self, forKey: .originX)
        originY = try? c.decodeIfPresent(Double.self, forKey: .originY)
    }
    enum K: String, CodingKey { case alwaysOnTop, locked, snapToEdges, hideDockIcon, launchAtLogin, notificationsEnabled, originX, originY }
}

public struct HotkeyBinding: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    /// Carbon modifier mask (cmdKey 256, shiftKey 512, optionKey 2048, controlKey 4096).
    public var modifiers: UInt32
    public var label: String
    public var enabled: Bool
    public init(keyCode: UInt32, modifiers: UInt32, label: String, enabled: Bool = true) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.label = label; self.enabled = enabled
    }
    public static let cmd: UInt32 = 256, shift: UInt32 = 512, option: UInt32 = 2048, control: UInt32 = 4096

    public static func defaults() -> [HotkeyAction: HotkeyBinding] {
        let m = option | cmd
        return [
            .startPause: HotkeyBinding(keyCode: 35, modifiers: m, label: "⌥⌘P"),
            .reset: HotkeyBinding(keyCode: 15, modifiers: m, label: "⌥⌘R"),
            .skip: HotkeyBinding(keyCode: 1, modifiers: m, label: "⌥⌘S"),
            .toggleVisibility: HotkeyBinding(keyCode: 4, modifiers: m, label: "⌥⌘H"),
            .cycleSize: HotkeyBinding(keyCode: 46, modifiers: m, label: "⌥⌘M"),
        ]
    }
    /// Actions whose enabled bindings use the same key combination as another one.
    public static func duplicates(in bindings: [HotkeyAction: HotkeyBinding]) -> Set<HotkeyAction> {
        var seen: [String: HotkeyAction] = [:]
        var result = Set<HotkeyAction>()
        for action in HotkeyAction.allCases {
            guard let b = bindings[action], b.enabled else { continue }
            let key = "\(b.keyCode)-\(b.modifiers)"
            if let other = seen[key] { result.insert(action); result.insert(other) } else { seen[key] = action }
        }
        return result
    }
}

public struct Preset: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var isBuiltin: Bool
    public var durations: TimerDurations
    public var sounds: SoundSettings

    public init(id: UUID = UUID(), name: String, isBuiltin: Bool = false,
                durations: TimerDurations, sounds: SoundSettings = SoundSettings()) {
        self.id = id; self.name = name; self.isBuiltin = isBuiltin
        self.durations = durations; self.sounds = sounds
    }

    private static func builtin(_ id: String, _ name: String, _ f: Int, _ s: Int, _ l: Int) -> Preset {
        Preset(id: UUID(uuidString: id)!, name: name, isBuiltin: true,
               durations: TimerDurations(focus: f, shortBreak: s, longBreak: l, cycles: 4))
    }
    /// Built-in presets. Long breaks are not part of the brief; they are chosen as roughly 3x the short break.
    public static let builtins: [Preset] = [
        builtin("00000000-0000-0000-0000-000000000001", "Classic Pomodoro", 25, 5, 15),
        builtin("00000000-0000-0000-0000-000000000002", "Deep Work", 50, 10, 30),
        builtin("00000000-0000-0000-0000-000000000003", "Programmer", 60, 10, 30),
        builtin("00000000-0000-0000-0000-000000000004", "Trading", 45, 5, 15),
        builtin("00000000-0000-0000-0000-000000000005", "Ultradian", 90, 20, 30),
        builtin("00000000-0000-0000-0000-000000000006", "Quick Focus", 15, 3, 10),
    ]
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var timer = TimerSettings()
    public var sounds = SoundSettings()
    public var appearance = AppearanceSettings()
    public var window = WindowSettings()
    public var hotkeys = HotkeyBinding.defaults()
    /// The Play/Pause media key starts and pauses the timer. Off by default: it takes the key from music players.
    public var mediaKeyControlsTimer = false
    public var customPresets: [Preset] = []
    public var activePresetID: UUID? = Preset.builtins[0].id
    public var dailyGoalMinutes = 120
    public var language = "bg"
    /// What I am working on now (shown in the widget, stored with each focus session) and the last few tasks.
    public var currentTask = ""
    public var recentTasks: [String] = []
    public static let maxTaskLength = 60
    public static let maxRecentTasks = 8
    /// Trims, collapses whitespace and limits the length of a task name.
    public static func normalizeTask(_ s: String) -> String {
        let t = s.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return String(t.prefix(maxTaskLength)).trimmingCharacters(in: .whitespaces)
    }
    /// Moves `task` to the front of the recent list (case-insensitive, no duplicates).
    public mutating func remember(task: String) {
        let t = AppSettings.normalizeTask(task)
        guard !t.isEmpty else { return }
        recentTasks.removeAll { $0.caseInsensitiveCompare(t) == .orderedSame }
        recentTasks.insert(t, at: 0)
        if recentTasks.count > AppSettings.maxRecentTasks { recentTasks.removeLast(recentTasks.count - AppSettings.maxRecentTasks) }
    }
    /// Removes a task from the recent list; if it is the current task, that is cleared too (otherwise starting
    /// the next session would put it straight back). Time already recorded in the statistics is not touched.
    public mutating func forget(task: String) {
        let t = AppSettings.normalizeTask(task)
        recentTasks.removeAll { $0.caseInsensitiveCompare(t) == .orderedSame }
        if currentTask.caseInsensitiveCompare(t) == .orderedSame { currentTask = "" }
    }
    public mutating func forgetAllTasks() { recentTasks = []; currentTask = "" }
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        timer = c.value(.timer, TimerSettings()); sounds = c.value(.sounds, SoundSettings())
        appearance = c.value(.appearance, AppearanceSettings()); window = c.value(.window, WindowSettings())
        let stored: [String: HotkeyBinding] = c.value(.hotkeys, [:])
        var map = HotkeyBinding.defaults()
        for (k, v) in stored { if let a = HotkeyAction(rawValue: k) { map[a] = v } }
        hotkeys = map
        mediaKeyControlsTimer = c.value(.mediaKeyControlsTimer, false)
        customPresets = c.value(.customPresets, [])
        activePresetID = (try? c.decodeIfPresent(UUID.self, forKey: .activePresetID)) ?? nil
        dailyGoalMinutes = min(1440, max(1, c.value(.dailyGoalMinutes, 120)))
        language = c.value(.language, "bg")
        currentTask = AppSettings.normalizeTask(c.value(.currentTask, ""))
        recentTasks = Array(c.value(.recentTasks, [String]()).map(AppSettings.normalizeTask).filter { !$0.isEmpty }.prefix(AppSettings.maxRecentTasks))
    }
    enum K: String, CodingKey { case timer, sounds, appearance, window, hotkeys, mediaKeyControlsTimer, customPresets, activePresetID, dailyGoalMinutes, language, currentTask, recentTasks }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        try c.encode(timer, forKey: .timer); try c.encode(sounds, forKey: .sounds)
        try c.encode(appearance, forKey: .appearance); try c.encode(window, forKey: .window)
        var raw: [String: HotkeyBinding] = [:]
        for (a, b) in hotkeys { raw[a.rawValue] = b }
        try c.encode(raw, forKey: .hotkeys)
        try c.encode(mediaKeyControlsTimer, forKey: .mediaKeyControlsTimer)
        try c.encode(customPresets, forKey: .customPresets)
        try c.encodeIfPresent(activePresetID, forKey: .activePresetID)
        try c.encode(dailyGoalMinutes, forKey: .dailyGoalMinutes); try c.encode(language, forKey: .language)
        try c.encode(currentTask, forKey: .currentTask); try c.encode(recentTasks, forKey: .recentTasks)
    }
    public var allPresets: [Preset] { Preset.builtins + customPresets }
    public func preset(id: UUID?) -> Preset? { allPresets.first { $0.id == id } }

    public static let defaultsKey = "FocusFlow.settings.v1"
    /// Language for a first start: the first one in the system's list that the app has, otherwise English.
    public static func initialLanguage(preferred: [String]) -> String {
        preferred.compactMap { Locale(identifier: $0).language.languageCode?.identifier }.first { ["bg", "en"].contains($0) } ?? "en"
    }

    public static func load(from defaults: UserDefaults = .standard) -> AppSettings {
        guard let data = defaults.data(forKey: defaultsKey),
              let s = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return s
    }
    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
