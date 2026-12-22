import Testing
import Foundation
@testable import FocusFlowCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

private func engine(focus: Int = 25, short: Int = 5, long: Int = 15, cycles: Int = 4,
                    autoBreak: Bool = true, autoFocus: Bool = false) -> TimerEngine {
    TimerEngine(settings: TimerSettings(durations: TimerDurations(focus: focus, shortBreak: short, longBreak: long, cycles: cycles),
                                        autoStartBreaks: autoBreak, autoStartFocus: autoFocus))
}

@Suite struct TimerEngineTests {
    @Test func defaultsAreIdleFocus25() {
        let e = TimerEngine()
        #expect(e.mode == .focus && e.status == .idle)
        #expect(e.remaining(at: t0) == 1500)
    }

    @Test func countsDownFromWallClock() {
        var e = engine()
        e.start(now: t0)
        #expect(e.remaining(at: at(60)) == 1440)
        // Ticking rarely (or never) causes no drift: the answer only depends on the clock.
        #expect(e.remaining(at: at(1499.5)) == 0.5)
    }

    @Test func pauseFreezesAndResumeContinues() {
        var e = engine()
        e.start(now: t0)
        e.pause(now: at(100))
        #expect(e.status == .paused)
        #expect(e.remaining(at: at(5000)) == 1400)
        e.start(now: at(5000))
        #expect(e.remaining(at: at(5100)) == 1300)
    }

    @Test func completionSwitchesToBreakAndAutoStarts() {
        var e = engine()
        e.start(now: t0)
        #expect(e.tick(now: at(1499)).isEmpty)
        let ev = e.tick(now: at(1500))
        #expect(ev.contains(.completed(finished: .focus, next: .shortBreak, autoStarted: true)))
        #expect(e.mode == .shortBreak && e.status == .running)
        #expect(e.completedInSet == 1)
        guard case .recorded(let r)? = ev.first else { Issue.record("no record"); return }
        #expect(r.completed && r.seconds == 1500 && r.mode == .focus)
    }

    @Test func autoStartCanBeDisabled() {
        var e = engine(autoBreak: false)
        e.start(now: t0)
        e.tick(now: at(1500))
        #expect(e.mode == .shortBreak && e.status == .idle)
        #expect(e.remaining(at: at(1500)) == 300)
    }

    @Test func autoStartNextFocus() {
        var e = engine(autoFocus: true)
        e.start(now: t0)
        e.tick(now: at(1500))
        let ev = e.tick(now: at(1800))
        #expect(ev.contains(.completed(finished: .shortBreak, next: .focus, autoStarted: true)))
        #expect(e.mode == .focus && e.status == .running)
    }

    @Test func longBreakAfterConfiguredCycles() {
        var e = engine(focus: 1, short: 1, long: 2, cycles: 3, autoBreak: true, autoFocus: true)
        var clock = t0
        e.start(now: clock)
        var modes: [SessionMode] = []
        for _ in 0..<7 {
            clock = clock.addingTimeInterval(e.remaining(at: clock))
            let ev = e.tick(now: clock)
            for case .completed(let f, _, _) in ev { modes.append(f) }
        }
        // focus, short, focus, short, focus, LONG, focus
        #expect(modes == [.focus, .shortBreak, .focus, .shortBreak, .focus, .longBreak, .focus])
        #expect(e.completedInSet == 1)
    }

    @Test func longBreakIsNextWhenSetFilled() {
        var e = engine(cycles: 2, autoBreak: false)
        e.start(now: t0); e.tick(now: at(1500))          // focus #1 -> short
        e.start(now: at(1500)); e.tick(now: at(1800))    // short -> focus
        e.start(now: at(1800)); let ev = e.tick(now: at(3300)) // focus #2 -> long
        #expect(ev.contains(.completed(finished: .focus, next: .longBreak, autoStarted: false)))
        #expect(e.remaining(at: at(3300)) == 900)
    }

    @Test func skipDoesNotCountAsCycleAndRecordsPartialTime() {
        var e = engine()
        e.start(now: t0)
        let ev = e.skip(now: at(120))
        #expect(e.mode == .shortBreak && e.completedInSet == 0)
        #expect(e.status == .running)
        guard case .recorded(let r)? = ev.first else { Issue.record("no record"); return }
        #expect(!r.completed && r.seconds == 120)
    }

    @Test func resetRestoresFullLengthAndKeepsMode() {
        var e = engine()
        e.start(now: t0)
        let ev = e.reset(now: at(300))
        #expect(e.status == .idle && e.mode == .focus && e.remaining(at: at(300)) == 1500)
        #expect(ev.count == 1)
        #expect(e.reset(now: at(301)).isEmpty)
    }

    @Test func adjustAddsAndRemovesFiveMinutes() {
        var e = engine()
        e.start(now: t0)
        e.adjust(by: 300, now: at(10))
        #expect(e.remaining(at: at(10)) == 1490 + 300)
        #expect(e.totalDuration == 1800)
        e.adjust(by: -300, now: at(10))
        #expect(e.remaining(at: at(10)) == 1490)
        e.adjust(by: -300, now: at(1450))   // 50 s left: cannot remove below what is left
        #expect(e.remaining(at: at(1450)) == 50)
        e.adjust(by: -300, now: at(1200))   // 300 s left -> floor at 60 s
        #expect(e.remaining(at: at(1200)) == 60)
    }

    @Test func resetSetRestartsCycleCount() {
        var e = engine(cycles: 3, autoBreak: false)
        e.start(now: t0); e.tick(now: at(1500))
        #expect(e.completedInSet == 1)
        e.resetSet()
        #expect(e.completedInSet == 0)
    }

    @Test func manualModeSwitch() {
        var e = engine()
        e.setMode(.longBreak, now: t0)
        #expect(e.mode == .longBreak && e.remaining(at: t0) == 900 && e.status == .idle)
    }

    @Test func sleepTimeIsNotCountedAsFocus() {
        var e = engine()
        e.start(now: t0)
        e.compensateSleep(by: 3600)
        #expect(e.remaining(at: at(600)) == 1500 + 3600 - 600)
        var p = engine(); p.start(now: t0); p.pause(now: at(10)); p.compensateSleep(by: 99)
        #expect(p.remaining(at: at(20)) == 1490)
    }

    /// "Count the time away": resuming from the moment of the pause is the same as never having paused.
    @Test func resumingFromAPastMomentCountsTheGap() {
        var e = engine()
        e.start(now: t0); e.pause(now: at(600))
        e.start(now: at(600))
        #expect(e.tick(now: at(900)).isEmpty && e.remaining(at: at(900)) == 600)

        var over = engine(autoBreak: false)
        over.start(now: t0); over.pause(now: at(600)); over.start(now: at(600))
        let events = over.tick(now: at(9000))
        #expect(events.first == .recorded(SessionRecord(mode: .focus, seconds: 1500, completed: true, endedAt: at(1500))))
        #expect(over.mode == .shortBreak && over.status == .idle)
    }

    @Test func settingsChangeAppliesWhenIdleOnly() {
        var e = engine()
        var s = e.settings; s.durations.focus = 50
        e.settings = s
        #expect(e.remaining(at: t0) == 3000)
        e.start(now: t0)
        s.durations.focus = 10
        e.settings = s
        #expect(e.totalDuration == 3000)
    }

    @Test func lateTickStillCompletesOnlyOnce() {
        var e = engine()
        e.start(now: t0)
        let ev = e.tick(now: at(100_000))   // e.g. very late tick
        #expect(ev.filter { if case .completed = $0 { return true } else { return false } }.count == 1)
        #expect(e.mode == .shortBreak)
    }
}

@Suite struct PartialSessionTests {
    private func counting(_ on: Bool, percent: Int = 80) -> TimerEngine {
        var t = TimerSettings(durations: TimerDurations(focus: 25, shortBreak: 5, longBreak: 15, cycles: 4))
        t.countPartialSessions = on; t.partialThresholdPercent = percent
        return TimerEngine(settings: t)
    }
    private func records(_ ev: [EngineEvent]) -> [SessionRecord] { ev.compactMap { if case .recorded(let r) = $0 { return r } else { return nil } } }

    @Test func offByDefaultPartialNeverCounts() {
        var e = counting(false); e.start(now: t0)
        let r = records(e.skip(now: at(24 * 60)))
        #expect(r.count == 1 && r[0].completed == false && e.completedInSet == 0)
    }

    @Test func aboveThresholdCountsAndAdvancesCycle() {
        var e = counting(true); e.start(now: t0)
        let r = records(e.skip(now: at(20 * 60)))     // exactly 80 %
        #expect(r.count == 1 && r[0].completed && abs(r[0].seconds - 1200) < 0.001)
        #expect(e.completedInSet == 1 && e.mode == .shortBreak && e.status == .running)
    }

    @Test func belowThresholdDoesNotCount() {
        var e = counting(true); e.start(now: t0)
        let r = records(e.skip(now: at(19 * 60)))
        #expect(r.count == 1 && r[0].completed == false && e.completedInSet == 0)
    }

    @Test func resetAndModeSwitchFollowTheSameRule() {
        var a = counting(true); a.start(now: t0)
        #expect(records(a.reset(now: at(22 * 60)))[0].completed && a.completedInSet == 1)
        var b = counting(true); b.start(now: t0)
        #expect(records(b.setMode(.longBreak, now: at(23 * 60)))[0].completed)
    }

    @Test func breaksNeverCountAsCompletedWhenInterrupted() {
        var e = counting(true); e.setMode(.shortBreak, now: t0); e.start(now: t0)
        #expect(records(e.skip(now: at(290)))[0].completed == false)
    }

    @Test func fourthPartialSessionLeadsToLongBreak() {
        var e = counting(true)
        for i in 0..<3 { e.start(now: at(Double(i) * 10_000)); _ = e.skip(now: at(Double(i) * 10_000 + 1400)); _ = e.skip(now: at(Double(i) * 10_000 + 1410)) }
        #expect(e.mode == .focus && e.completedInSet == 3)
        e.start(now: at(50_000)); _ = e.skip(now: at(51_400))
        #expect(e.mode == .longBreak)
    }

    @Test func taskIsAttachedToFocusRecordsOnly() {
        var e = counting(false); e.task = "Сайт на клиент"
        e.start(now: t0)
        #expect(records(e.tick(now: at(1500)))[0].task == "Сайт на клиент")
        #expect(records(e.skip(now: at(1500 + 60)))[0].task == nil)     // the break that started on its own
    }
}
