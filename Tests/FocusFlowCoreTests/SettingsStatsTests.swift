import Testing
import Foundation
@testable import FocusFlowCore

@Suite struct SettingsTests {
    @Test func durationsAreClampedTo1Through180() {
        let d = TimerDurations(focus: 0, shortBreak: 999, longBreak: -3, cycles: 0).clamped()
        #expect(d.focus == 1 && d.shortBreak == 180 && d.longBreak == 1 && d.cycles == 1)
    }

    @Test func settingsRoundTripThroughJSON() throws {
        var s = AppSettings()
        s.timer.durations.focus = 42
        s.sounds.ambientVolume = 0.33
        s.sounds.tickMuted = true
        s.appearance.opacity = 0.5
        s.hotkeys[.skip] = HotkeyBinding(keyCode: 7, modifiers: 256, label: "⌘X", enabled: false)
        s.mediaKeyControlsTimer = true
        s.customPresets = [Preset(name: "Mine", durations: TimerDurations(focus: 33))]
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }

    @Test func oldOrPartialSettingsStillLoadWithDefaults() throws {
        let json = #"{"timer":{"durations":{"focus":30}},"sounds":{"tickSound":"metronome"}}"#
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(s.timer.durations.focus == 30 && s.timer.durations.shortBreak == 5)
        #expect(s.sounds.tickSound == "metronome" && s.sounds.masterVolume == 0.8)
        #expect(s.hotkeys.count == HotkeyAction.allCases.count)
        #expect(!s.mediaKeyControlsTimer)
    }

    @Test func settingsPersistInUserDefaults() {
        let name = "FocusFlowTests-\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        defer { suite.removePersistentDomain(forName: name); try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(name).plist") }
        var s = AppSettings(); s.window.locked = true; s.appearance.size = .full
        s.save(to: suite)
        let back = AppSettings.load(from: suite)
        #expect(back.window.locked && back.appearance.size == .full)
    }

    @Test func opacityIsClampedOnLoad() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"appearance":{"opacity":0.01}}"#.utf8))
        #expect(s.appearance.opacity == 0.2)
    }

    @Test func builtInPresetsMatchTheBrief() {
        let p = Dictionary(uniqueKeysWithValues: Preset.builtins.map { ($0.name, $0.durations) })
        #expect(p["Classic Pomodoro"]?.focus == 25 && p["Classic Pomodoro"]?.shortBreak == 5)
        #expect(p["Deep Work"]?.focus == 50 && p["Deep Work"]?.shortBreak == 10)
        #expect(p["Programmer"]?.focus == 60 && p["Programmer"]?.shortBreak == 10)
        #expect(p["Trading"]?.focus == 45 && p["Trading"]?.shortBreak == 5)
        #expect(p["Ultradian"]?.focus == 90 && p["Ultradian"]?.shortBreak == 20)
        #expect(p["Quick Focus"]?.focus == 15 && p["Quick Focus"]?.shortBreak == 3)
        #expect(Set(Preset.builtins.map(\.id)).count == 6)
    }

    @Test func endSoundPerMode() {
        var s = SoundSettings()
        s.focusEndSound = "marimba"; s.shortBreakEndSound = "woodenKnock"; s.longBreakEndSound = "none"
        #expect(s.endSound(for: .focus) == "marimba")
        #expect(s.endSound(for: .shortBreak) == "woodenKnock")
        #expect(s.endSound(for: .longBreak) == "none")
    }

    @Test func removedNoisesFallBackToBrownNoise() throws {
        for (saved, expected) in [("whiteNoise", "brownNoise"), ("pinkNoise", "brownNoise"), ("rain", "rain"), ("custom:a.mp3", "custom:a.mp3")] {
            let s = try JSONDecoder().decode(SoundSettings.self, from: Data(#"{"ambientSound":"\#(saved)"}"#.utf8))
            #expect(s.ambientSound == expected)
        }
        #expect(!SoundCatalog.ambient.contains("whiteNoise") && !SoundCatalog.ambient.contains("pinkNoise"))
    }

    @Test func awayPauseAndSecondAmbientLoadFromOldAndNewSettings() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"timer":{"warnSound":true},"sounds":{"ambientSound":"rain"}}"#.utf8))
        #expect(old.timer.pauseWhenAway && old.timer.warnSound)
        #expect(old.sounds.ambientSound == "rain" && old.sounds.ambient2Sound == "none")

        var s = AppSettings()
        s.timer.pauseWhenAway = false
        s.sounds.ambient2Sound = "fireplace"; s.sounds.ambient2Volume = 0.3
        #expect(s.sounds.gain(.ambient2) == 0.3 && s.sounds.gain(.ambient) == 0.5)
        s.sounds.ambient2Muted = true
        #expect(s.sounds.gain(.ambient2) == 0 && s.sounds.gain(.ambient) == 0.5)
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)) == s)
    }

    @Test func channelGainsAreIndependent() {
        var s = SoundSettings()
        s.notificationVolume = 0.2; s.tickVolume = 0.7; s.ambientVolume = 1; s.tickMuted = true
        #expect(s.gain(.notification) == 0.2 && s.gain(.tick) == 0 && s.gain(.ambient) == 1)
        s.masterMuted = true
        #expect(s.masterGain == 0 && s.gain(.ambient) == 1)
    }

    @Test func hotkeyDuplicatesAreDetected() {
        var h = HotkeyBinding.defaults()
        #expect(HotkeyBinding.duplicates(in: h).isEmpty)
        h[.reset] = h[.skip]
        #expect(HotkeyBinding.duplicates(in: h) == [.reset, .skip])
        h[.reset]?.enabled = false
        #expect(HotkeyBinding.duplicates(in: h).isEmpty)
    }

    @Test func customSoundIds() {
        #expect(SoundCatalog.customFileName(of: "custom:a b.mp3") == "a b.mp3")
        #expect(SoundCatalog.customFileName(of: "rain") == nil)
        #expect(SoundCatalog.notification.count == 11 && SoundCatalog.ambient.count == 8 && SoundCatalog.tick.count == 5)
    }
}

@Suite struct StatsTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; c.firstWeekday = 2; return c }
    private func day(_ d: Int, hour: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: 3, day: d, hour: hour))! }
    private func rec(_ mode: SessionMode, _ min: Double, _ date: Date, done: Bool = true) -> SessionRecord {
        SessionRecord(mode: mode, seconds: min * 60, completed: done, endedAt: date)
    }

    @Test func aggregatesPerDay() {
        let s = StatsStore(fileURL: nil, calendar: cal)
        s.record(rec(.focus, 25, day(10))); s.record(rec(.focus, 25, day(10, hour: 15)))
        s.record(rec(.shortBreak, 5, day(10))); s.record(rec(.focus, 10, day(10), done: false))
        let d = s.stats(for: day(10))
        #expect(d.focusSeconds == 60 * 60 && d.breakSeconds == 300 && d.completedSessions == 2)
        #expect(s.stats(for: day(11)).focusSeconds == 0)
    }

    @Test func streakCountsConsecutiveDays() {
        let s = StatsStore(fileURL: nil, calendar: cal)
        for d in [7, 8, 9, 10] { s.record(rec(.focus, 25, day(d))) }
        s.record(rec(.focus, 25, day(5)))
        #expect(s.streak(asOf: day(10)) == 4)
        #expect(s.streak(asOf: day(11)) == 4)   // today empty: streak is still alive
        #expect(s.streak(asOf: day(12)) == 0)
    }

    @Test func weekAndMonthTotals() {
        let s = StatsStore(fileURL: nil, calendar: cal)
        // 2026-03-09 is a Monday.
        s.record(rec(.focus, 30, day(8)))     // Sunday, previous week
        s.record(rec(.focus, 20, day(9)))
        s.record(rec(.focus, 40, day(11)))
        s.record(rec(.focus, 60, day(1)))
        #expect(s.weekTotal(containing: day(11)).focusSeconds == 60 * 60)
        #expect(s.monthTotal(containing: day(11)).focusSeconds == 150 * 60)
        #expect(s.series(days: 7, endingAt: day(11)).count == 7)
        #expect(s.series(days: 7, endingAt: day(11)).last?.stats.focusSeconds == Double(2400))
    }

    @Test func persistsToDiskAndExportsCSV() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ff-\(UUID().uuidString)/stats.json")
        let a = StatsStore(fileURL: url, calendar: cal)
        a.record(rec(.focus, 25, day(10))); a.record(rec(.shortBreak, 5, day(10)))
        let b = StatsStore(fileURL: url, calendar: cal)
        #expect(b.stats(for: day(10)).completedSessions == 1)
        let csv = b.csv(dailyGoalMinutes: 20)
        #expect(csv.hasPrefix("date,focus_minutes,break_minutes,completed_sessions,goal_reached\n"))
        #expect(csv.contains("10-03-2026,25.0,5.0,1,yes"))
        b.reset()
        #expect(StatsStore(fileURL: url, calendar: cal).days.isEmpty)
    }
}

@Suite struct TaskTests {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; c.firstWeekday = 2; return c }
    private func day(_ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 3, day: d, hour: 12))! }
    private func rec(_ min: Double, _ task: String?, _ d: Int, mode: SessionMode = .focus) -> SessionRecord {
        SessionRecord(mode: mode, seconds: min * 60, completed: true, endedAt: day(d), task: task)
    }

    @Test func totalsPerTaskIncludeUntaggedTime() {
        let s = StatsStore(fileURL: nil, calendar: cal)
        s.record(rec(25, "Сайт", 10)); s.record(rec(25, "Сайт", 11)); s.record(rec(25, "Имейли", 11)); s.record(rec(10, nil, 11))
        s.record(rec(5, "Сайт", 11, mode: .shortBreak))          // breaks are never attributed
        let t = s.taskTotals(days: 7, endingAt: day(12))
        #expect(t.map(\.name) == ["Сайт", "Имейли", nil])
        #expect(t[0].seconds == 3000 && t[1].seconds == 1500 && t[2].seconds == 600)
    }

    @Test func oldStatsFilesWithoutTasksStillLoad() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ff-old-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(#"{"2026-03-10":{"focusSeconds":1500,"breakSeconds":300,"completedSessions":1}}"#.utf8).write(to: url)
        let s = StatsStore(fileURL: url, calendar: cal)
        #expect(s.stats(for: day(10)).completedSessions == 1 && s.stats(for: day(10)).tasks.isEmpty)
    }

    @Test func taskCsvQuotesAndKeepsUntaggedRow() {
        let s = StatsStore(fileURL: nil, calendar: cal)
        s.record(rec(30, "Клиент, \"А\"", 10)); s.record(rec(15, nil, 10))
        let csv = s.csvByTask()
        #expect(csv.hasPrefix("date,task,focus_minutes\n"))
        #expect(csv.contains("10-03-2026,\"Клиент, \"\"А\"\"\",30.0"))
        #expect(csv.contains("10-03-2026,,15.0"))
    }

    @Test func taskNamesAreNormalisedAndRecentsDeduplicated() {
        #expect(AppSettings.normalizeTask("  Сайт   на \n клиент ") == "Сайт на клиент")
        #expect(AppSettings.normalizeTask(String(repeating: "а", count: 200)).count == 60)
        var s = AppSettings()
        for t in ["A", "B", "a", "C"] { s.remember(task: t) }
        #expect(s.recentTasks == ["C", "a", "B"])
        for i in 0..<20 { s.remember(task: "T\(i)") }
        #expect(s.recentTasks.count == 8 && s.recentTasks[0] == "T19")
    }

    @Test func glassDensityIsClampedAndDefaultsForOldSettings() throws {
        #expect(AppSettings().appearance.glassDensity == 0.15 && !AppSettings().appearance.liquidGlass)
        let hi = try JSONDecoder().decode(AppearanceSettings.self, from: Data(#"{"glassDensity": 7, "liquidGlass": true}"#.utf8))
        let lo = try JSONDecoder().decode(AppearanceSettings.self, from: Data(#"{"glassDensity": -2}"#.utf8))
        let old = try JSONDecoder().decode(AppearanceSettings.self, from: Data(#"{"opacity": 0.8}"#.utf8))
        #expect(hi.glassDensity == 1 && hi.liquidGlass && lo.glassDensity == 0 && old.glassDensity == 0.15 && !old.liquidGlass)
    }

    @Test func firstStartFollowsTheSystemLanguage() throws {
        #expect(AppSettings.initialLanguage(preferred: ["bg-BG", "en-US"]) == "bg")
        #expect(AppSettings.initialLanguage(preferred: ["en-BG", "bg-BG"]) == "en")
        #expect(AppSettings.initialLanguage(preferred: ["de-DE", "bg-BG"]) == "bg")
        #expect(AppSettings.initialLanguage(preferred: ["fr-FR"]) == "en" && AppSettings.initialLanguage(preferred: []) == "en")
        // Settings saved before there was a choice stay in Bulgarian.
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).language == "bg")
    }

    @Test func forgettingTasks() {
        var s = AppSettings()
        for t in ["A", "B", "C"] { s.remember(task: t) }
        s.currentTask = "B"
        s.forget(task: "a")                                  // case-insensitive
        #expect(s.recentTasks == ["C", "B"] && s.currentTask == "B")
        s.forget(task: "B")                                  // current task is cleared with it
        #expect(s.recentTasks == ["C"] && s.currentTask.isEmpty)
        s.currentTask = "C"; s.forgetAllTasks()
        #expect(s.recentTasks.isEmpty && s.currentTask.isEmpty)
    }

    @Test func newSettingsDecodeFromOldJson() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"timer":{"autoStartBreaks":false}}"#.utf8))
        #expect(!s.timer.countPartialSessions && s.timer.partialThresholdPercent == 80 && s.timer.warnBeforeEndSeconds == 60)
        #expect(s.currentTask.isEmpty && s.recentTasks.isEmpty)
        var bad = TimerSettings(); bad.warnBeforeEndSeconds = 45
        let back = try JSONDecoder().decode(TimerSettings.self, from: JSONEncoder().encode(bad))
        #expect(back.warnBeforeEndSeconds == 60)       // unknown value falls back
    }
}
