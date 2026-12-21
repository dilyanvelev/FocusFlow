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
        #expect(SoundCatalog.notification.count == 11 && SoundCatalog.ambient.count == 10 && SoundCatalog.tick.count == 5)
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
