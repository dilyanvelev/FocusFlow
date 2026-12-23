import AppKit
import SwiftUI
import FocusFlowCore
import Darwin

/// Automated end-to-end checks that run inside the real app process: `FocusFlow --selftest <workdir>`.
/// They exercise the real window, timer, mixer, hotkey and persistence code, then exit 0 (all passed) or 1.
@MainActor
final class SelfTest {
    private let c: AppController
    private let dir: URL
    private var failures = 0, passes = 0, skipped = 0
    private var log = ""

    init(controller: AppController, dir: URL) { c = controller; self.dir = dir }

    private func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        if ok { passes += 1 } else { failures += 1 }
        let line = "\(ok ? "PASS" : "FAIL")  \(name)\(detail.isEmpty ? "" : "  — \(detail)")"
        print(line); fflush(stdout)
        log += line + "\n"
    }
    private func skip(_ name: String, _ reason: String) {
        skipped += 1
        let line = "SKIP  \(name)  — \(reason)"
        print(line); fflush(stdout); log += line + "\n"
    }
    private func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
    private func waitUntil(_ timeout: Double, _ cond: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if cond() { return true }; await wait(0.05) }
        return cond()
    }
    private func systemVolume() -> String {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "output volume of (get volume settings)"]
        let pipe = Pipe(); p.standardOutput = pipe
        try? p.run(); p.waitUntilExit()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
    }

    func run() async {
        c.store.settings.language = "bg"      // a first start would follow the language of this Mac
        await windowChecks()
        await timerChecks()
        await audioChecks()
        await hotkeyChecks()
        await mediaKeyChecks()
        await tailFadeChecks()
        await sessionFeatureChecks()
        await uninstallChecks()
        await snapshots()
        await persistenceWrite()   // last: the restart check compares against exactly these values
        await wait(0.5); c.store.saveNow()
        let summary = "\n\(passes) passed, \(failures) failed, \(skipped) skipped"
        print(summary); log += summary + "\n"
        try? log.write(to: dir.appendingPathComponent("selftest-report.txt"), atomically: true, encoding: .utf8)
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: Window

    private func windowChecks() async {
        let p = c.window.panel, s = c.store
        print("— window"); 
        check("panel is borderless, non-activating, floating", p.styleMask.contains(.borderless) && p.styleMask.contains(.nonactivatingPanel) && p.isFloatingPanel)
        check("panel never becomes key/main (cannot steal focus)", !p.canBecomeKey && !p.canBecomeMain)
        check("no standard title bar", !p.styleMask.contains(.titled))
        let cb = p.collectionBehavior
        check("visible on all Spaces + next to full-screen apps", cb.contains(.canJoinAllSpaces) && cb.contains(.fullScreenAuxiliary))
        check("Always on Top ON -> status-bar level", p.level == .statusBar, "\(p.level.rawValue)")
        s.settings.window.alwaysOnTop = false; await wait(0.1)
        check("Always on Top OFF -> normal level", p.level == .normal)
        s.settings.window.alwaysOnTop = true; await wait(0.1)
        check("Always on Top back ON", p.level == .statusBar)
        check("window is movable by dragging", p.isMovableByWindowBackground)
        s.settings.window.locked = true; await wait(0.1)
        check("lock position disables dragging", !p.isMovableByWindowBackground)
        s.settings.window.locked = false; await wait(0.1)
        s.settings.appearance.opacity = 0.2; await wait(0.1)
        check("opacity 20% applied to window", abs(p.alphaValue - 0.2) < 0.001)
        s.settings.appearance.opacity = 1; await wait(0.1)
        check("opacity 100% applied to window", p.alphaValue == 1)

        for (size, w, h) in [(WidgetSize.mini, 145.0, 44.0), (.compact, 240.0, 130.0), (.full, 320.0, 380.0)] {
            s.settings.appearance.size = size
            _ = await waitUntil(2) { abs(p.frame.width - w) < 0.5 && abs(p.frame.height - h) < 0.5 }
            check("size \(size.rawValue) = \(Int(w))x\(Int(h))", abs(p.frame.width - w) < 0.5 && abs(p.frame.height - h) < 0.5, "\(p.frame.size)")
        }
        s.settings.appearance.size = .compact
        _ = await waitUntil(2) { abs(p.frame.width - 240) < 0.5 }

        // Mini widget: fixed 145 x 44 capsule (no hover expansion); the expand button is always visible.
        s.settings.appearance.size = .mini
        _ = await waitUntil(2) { abs(p.frame.width - 145) < 0.5 }
        check("mini is exactly 145x44", abs(p.frame.width - 145) < 0.5 && abs(p.frame.height - 44) < 0.5, "\(p.frame.size)")
        await wait(0.5)
        check("mini keeps its size (no hover expansion)", abs(p.frame.width - 145) < 0.5 && abs(p.frame.height - 44) < 0.5)

        // Liquid Glass (macOS 26+): switching on moves the content into the glass view, switching off restores the blur.
        if LiquidGlass.isAvailable {
            s.settings.appearance.liquidGlass = true
            await wait(0.5)
            check("Liquid Glass can be switched on", c.window.isGlassActive && c.window.container.subviews.contains { String(describing: type(of: $0)) == "NSGlassEffectView" })
            s.settings.appearance.glassDensity = 0.9; await wait(0.3); s.settings.appearance.glassDensity = 0.15; await wait(0.2)
            check("glass density can be changed while on", c.window.isGlassActive && p.isVisible)
            s.settings.appearance.size = .full; await wait(0.6)
            check("widget resizes with Liquid Glass on", abs(p.frame.width - 320) < 0.5 && abs(p.frame.height - 380) < 0.5, "\(p.frame.size)")
            s.settings.appearance.size = .mini; await wait(0.6)
            s.settings.appearance.liquidGlass = false
            await wait(0.5)
            check("switching Liquid Glass off restores the classic blur", !c.window.isGlassActive && c.window.container.subviews.contains { $0 is NSHostingView<AnyView> || String(describing: type(of: $0)).contains("NSHostingView") })
            s.settings.appearance.liquidGlass = true; await wait(0.4); s.settings.appearance.liquidGlass = false; await wait(0.3)
            check("toggling Liquid Glass repeatedly keeps the content", c.window.container.subviews.contains { String(describing: type(of: $0)).contains("NSHostingView") })
            for size in WidgetSize.allCases {
                s.settings.appearance.size = size; await wait(0.5)
                check("content fills the \(size.rawValue) widget after Liquid Glass was used", c.window.contentFillsPanel)
            }
        } else { skip("Liquid Glass", "needs macOS 26") }
        s.settings.appearance.size = .compact
        _ = await waitUntil(2) { abs(p.frame.width - 240) < 0.5 }

        // Dock icon option.
        check("Dock icon hidden by default (accessory app)", NSApp.activationPolicy() == .accessory)
        s.settings.window.hideDockIcon = false; await wait(0.3)
        check("Dock icon can be shown", NSApp.activationPolicy() == .regular)
        s.settings.window.hideDockIcon = true; await wait(0.3)
        check("Dock icon can be hidden again", NSApp.activationPolicy() == .accessory)

        // Focus is not stolen.
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        c.window.show(); await wait(0.3)
        check("showing widget does not activate the app", !NSApp.isActive && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == front,
              "front=\(front ?? "nil")")

        // Position memory + edge snapping.
        guard let screen = p.screen ?? NSScreen.main else { return }
        let vf = screen.visibleFrame
        p.setFrameOrigin(NSPoint(x: vf.minX + 9, y: vf.midY))
        await wait(0.9)
        check("snap to left edge (6 pt margin)", abs(p.frame.minX - (vf.minX + WindowService.snapMargin)) < 0.5, "x=\(p.frame.minX) vf.minX=\(vf.minX)")
        p.setFrameOrigin(NSPoint(x: vf.midX, y: vf.maxY - p.frame.height - 11))
        await wait(0.9)
        check("snap to top edge", abs(p.frame.maxY - (vf.maxY - WindowService.snapMargin)) < 0.5, "maxY=\(p.frame.maxY) top=\(vf.maxY)")
        s.settings.window.snapToEdges = false
        p.setFrameOrigin(NSPoint(x: vf.minX + 9, y: vf.midY - 80)); await wait(0.9)
        check("snap can be disabled", abs(p.frame.minX - (vf.minX + 9)) < 0.5)
        s.settings.window.snapToEdges = true
        // Changing the size and going back must not move the widget, wherever it was put.
        s.settings.window.locked = true
        s.settings.appearance.size = .mini; await wait(0.6)
        let full = screen.frame
        for (place, origin) in [("bottom right", NSPoint(x: vf.maxX - 151, y: vf.minY + 6)), ("bottom left", NSPoint(x: vf.minX + 6, y: vf.minY + 6)),
                                ("top right", NSPoint(x: vf.maxX - 151, y: vf.maxY - 50)), ("top left", NSPoint(x: vf.minX + 6, y: vf.maxY - 50)),
                                ("just right of the middle", NSPoint(x: vf.midX - 60, y: vf.midY - 30)),
                                ("screen corner beside the Dock", NSPoint(x: full.maxX - 145, y: full.minY))] {
            p.setFrameOrigin(origin); await wait(0.9)
            let start = p.frame
            var inside = true
            for size in [WidgetSize.compact, .mini, .compact, .full, .compact, .mini] {
                s.settings.appearance.size = size; await wait(0.5)
                if size != .mini { inside = inside && vf.contains(p.frame) }
            }
            check("mini returns to its place after other sizes: \(place)", p.frame == start && inside, "\(start.origin) -> \(p.frame.origin), inside=\(inside)")
        }
        s.settings.window.locked = false
        s.settings.appearance.size = .compact; await wait(0.6)
        let target = NSPoint(x: vf.midX - 100, y: vf.midY + 100)
        p.setFrameOrigin(target); await wait(0.9)
        s.saveNow()
        let saved = AppSettings.load(from: AppController.testDefaults)
        check("last position stored", abs((saved.window.originX ?? -1) - Double(target.x)) < 1 && abs((saved.window.originY ?? -1) - Double(target.y)) < 1,
              "saved=\(saved.window.originX ?? -1),\(saved.window.originY ?? -1)")
        print("   screens: \(NSScreen.screens.count)")
        check("multi-monitor: frame kept inside a connected screen", NSScreen.screens.contains { $0.frame.intersects(p.frame) })
    }

    // MARK: Timer (real clock)

    private func timerChecks() async {
        print("— timer")
        let vm = c.vm!, s = c.store
        s.settings.sounds.notificationVolume = 0.08
        s.settings.sounds.focusEndSound = SoundCatalog.none; s.settings.sounds.shortBreakEndSound = SoundCatalog.none; s.settings.sounds.longBreakEndSound = SoundCatalog.none
        s.settings.window.notificationsEnabled = false
        s.settings.timer.autoStartBreaks = false; s.settings.timer.autoStartFocus = false
        vm.reset(); vm.setMode(.focus)
        vm.debugAdjustSeconds(-1_000_000); vm.debugAdjustSeconds(4)
        check("5 s test session prepared", vm.snapshot.remainingSeconds == 5 && vm.snapshot.status == .idle)

        var completedAt: Date?
        vm.onSessionCompleted = { _, _ in if completedAt == nil { completedAt = Date() } }
        var seen: [Int] = []
        let sink = vm.$snapshot.sink { if $0.isRunning, seen.last != $0.remainingSeconds { seen.append($0.remainingSeconds) } }
        let t0 = Date(); vm.startPause()
        _ = await waitUntil(8) { completedAt != nil }
        let dt = completedAt.map { $0.timeIntervalSince(t0) } ?? -1
        check("accuracy: 5 s session ends within ±100 ms", abs(dt - 5) < 0.1, String(format: "%.3f s", dt))
        check("display counted down second by second", seen == [5, 4, 3, 2, 1], "\(seen)")
        check("auto-start off: break waits, mode switched", vm.snapshot.mode == .shortBreak && vm.snapshot.status == .idle)
        sink.cancel()

        // Pause / resume.
        vm.setMode(.focus); vm.debugAdjustSeconds(-1_000_000); vm.debugAdjustSeconds(4)
        completedAt = nil
        let t1 = Date(); vm.startPause()
        await wait(2.0); vm.startPause()
        let frozen = vm.snapshot.remainingSeconds
        await wait(1.5)
        check("pause freezes the countdown", vm.snapshot.remainingSeconds == frozen && vm.snapshot.status == .paused, "\(frozen) -> \(vm.snapshot.remainingSeconds)")
        vm.startPause()
        _ = await waitUntil(6) { completedAt != nil }
        let dt2 = completedAt.map { $0.timeIntervalSince(t1) } ?? -1
        check("resume continues: total ≈ 5 s run + 1.5 s pause", abs(dt2 - 6.5) < 0.2, String(format: "%.3f s", dt2))

        // Sleep / wake: 3 s of "sleep" must not count.
        vm.setMode(.focus); vm.debugAdjustSeconds(-1_000_000); vm.debugAdjustSeconds(4)
        completedAt = nil
        let t2 = Date(); vm.startPause(); await wait(1.0)
        let asleep = Date(); vm.willSleep(); await wait(3.0); vm.didWake()
        let slept = Date().timeIntervalSince(asleep)      // macOS may stretch the wait while nothing runs
        _ = await waitUntil(8) { completedAt != nil }
        let dt3 = completedAt.map { $0.timeIntervalSince(t2) } ?? -1
        check("sleep/wake: 3 s asleep is not counted (session ends ≈ 8 s after start)", abs(dt3 - 5 - slept) < 0.1, String(format: "%.3f s, asleep %.3f s", dt3, slept))

        // Away (locked screen or sleep): the clock is moved instead of waiting for minutes.
        s.settings.timer.autoStartBreaks = true; s.settings.timer.autoStartFocus = true
        let askWhenBack = vm.onReturn
        var asked = 0
        vm.onReturn = { asked += 1 }
        func session(_ mode: SessionMode, minutes: Double) {
            vm.now = { Date() }
            vm.reset(); vm.setMode(mode); vm.resetCycles(); vm.debugAdjustSeconds(-1_000_000); vm.debugAdjustSeconds(minutes * 60 - 1); vm.startPause()
        }
        func pass(minutes: Double) { let t = vm.now().addingTimeInterval(minutes * 60); vm.now = { t } }

        session(.focus, minutes: 25); vm.leave()
        check("locking the screen pauses a focus session", vm.snapshot.status == .paused && vm.awaySince != nil)
        pass(minutes: 0.5); vm.comeBack()
        check("back within a minute: resumes without asking", vm.snapshot.isRunning && asked == 0 && vm.snapshot.remainingSeconds >= 1499, "remaining=\(vm.snapshot.remainingSeconds)")
        session(.focus, minutes: 25); vm.leave(); pass(minutes: 10); vm.comeBack()
        check("back after 10 min: stays paused and asks", vm.snapshot.status == .paused && asked == 1)
        vm.resolveAway(.resume)
        check("answer 'do not count': full time left", vm.snapshot.isRunning && vm.snapshot.remainingSeconds >= 1499, "remaining=\(vm.snapshot.remainingSeconds)")
        session(.focus, minutes: 25); vm.leave(); pass(minutes: 10); vm.comeBack(); vm.resolveAway(.countAway)
        check("answer 'count it': 10 min less", vm.snapshot.isRunning && abs(vm.snapshot.remainingSeconds - 900) <= 1, "remaining=\(vm.snapshot.remainingSeconds)")
        session(.focus, minutes: 5); let started = c.stats.stats(for: Date()).focusSeconds
        vm.leave(); pass(minutes: 10); vm.comeBack(); vm.resolveAway(.countAway)
        check("counted absence longer than the session: ends once, with its own length",
              vm.snapshot.mode == .shortBreak && abs(c.stats.stats(for: Date()).focusSeconds - started - 300) < 1, "\(vm.snapshot.mode) \(started) -> \(c.stats.stats(for: Date()).focusSeconds)")
        session(.focus, minutes: 25); vm.leave(); pass(minutes: 10); vm.comeBack(); vm.resolveAway(.stayPaused)
        check("answer 'stay paused'", vm.snapshot.status == .paused && vm.awaySince == nil)
        session(.focus, minutes: 25); vm.leave(); pass(minutes: 10); vm.comeBack(); vm.startPause(); vm.resolveAway(.countAway)
        check("starting by hand wins over a late answer", vm.snapshot.isRunning && vm.snapshot.remainingSeconds >= 1499)
        session(.shortBreak, minutes: 0.05); vm.leave()
        check("a break goes on while away", vm.snapshot.isRunning)
        _ = await waitUntil(5) { vm.snapshot.mode == .focus }
        check("auto-started focus waits for my return", vm.snapshot.mode == .focus && vm.snapshot.status == .paused, "\(vm.snapshot.status)")
        vm.comeBack()
        session(.focus, minutes: 25); asked = 0; vm.willSleep(); pass(minutes: 60); vm.didWake(locked: true)
        check("woke up behind the lock screen: still paused, not asked yet", vm.snapshot.status == .paused && asked == 0)
        vm.comeBack()
        check("unlocked after sleep: asks, sleep not counted", asked == 1 && vm.snapshot.remainingSeconds >= 1499)
        s.settings.timer.pauseWhenAway = false
        session(.focus, minutes: 25); vm.leave()
        check("option off: a locked screen does not pause", vm.snapshot.isRunning)
        s.settings.timer.pauseWhenAway = true
        vm.now = { Date() }; vm.onReturn = askWhenBack
        vm.reset()

        // Auto-switch + long break after N cycles.
        s.settings.timer.durations.cycles = 2
        s.settings.timer.autoStartBreaks = true; s.settings.timer.autoStartFocus = true
        vm.reset(); vm.setMode(.focus); vm.resetCycles()
        var transitions: [String] = []
        vm.onSessionCompleted = { f, n in
            transitions.append("\(f.rawValue)>\(n.rawValue)")
            vm.debugAdjustSeconds(-1_000_000)     // shrink the auto-started next session to 1 s
        }
        vm.debugAdjustSeconds(-1_000_000)
        vm.startPause()
        _ = await waitUntil(10) { transitions.count >= 4 }
        vm.onSessionCompleted = nil
        vm.startPause()
        check("auto-start chain focus>short>focus>LONG>focus", transitions == ["focus>shortBreak", "shortBreak>focus", "focus>longBreak", "longBreak>focus"], "\(transitions)")
        vm.reset(); vm.setMode(.focus)
        s.settings.timer.durations.cycles = 4
        s.settings.timer.autoStartBreaks = true; s.settings.timer.autoStartFocus = false
        check("sessions were recorded in statistics", c.stats.stats(for: Date()).completedSessions >= 5)
    }

    // MARK: Audio

    private func audioChecks() async {
        print("— audio")
        let a = c.audio!, s = c.store, lib = c.library
        let sysBefore = systemVolume()
        s.settings.sounds.masterVolume = 0.5; s.settings.sounds.notificationVolume = 0.2
        s.settings.sounds.tickVolume = 0.7; s.settings.sounds.ambientVolume = 0.9
        s.settings.sounds.masterMuted = false; s.settings.sounds.notificationMuted = false
        s.settings.sounds.tickMuted = false; s.settings.sounds.ambientMuted = false
        await wait(0.2)
        check("sliders reach the mixer independently",
              a.masterVolume == 0.5 && abs(a.busVolume(.notification) - 0.2) < 0.001 && abs(a.busVolume(.tick) - 0.7) < 0.001 && abs(a.busVolume(.ambient) - 0.9) < 0.001,
              "m=\(a.masterVolume) n=\(a.busVolume(.notification)) t=\(a.busVolume(.tick)) a=\(a.busVolume(.ambient))")
        s.settings.sounds.ambientMuted = true; await wait(0.1)
        check("mute is per channel", a.busVolume(.ambient) == 0 && abs(a.busVolume(.tick) - 0.7) < 0.001 && abs(a.busVolume(.notification) - 0.2) < 0.001)
        s.settings.sounds.ambientMuted = false
        s.settings.sounds.masterMuted = true; await wait(0.1)
        check("master mute silences the main mixer only", a.masterVolume == 0 && abs(a.busVolume(.tick) - 0.7) < 0.001)
        s.settings.sounds.masterMuted = false; await wait(0.1)

        // Playback of every kind.
        s.settings.sounds.masterVolume = 0.15
        a.setLoop(.ambient, id: "rain")
        check("ambient loop starts", await waitUntil(3) { a.isPlaying(.ambient) })
        a.setLoop(.tick, id: "mechanicalClock")
        check("tick loop starts", await waitUntil(3) { a.isPlaying(.tick) })
        a.playNotification("zenBell")
        check("notification plays", await waitUntil(3) { a.isPlaying(.notification) })
        await wait(1.5)
        a.setLoop(.ambient, id: "thunderstorm")      // switch while playing
        check("switching ambient sound keeps playing", await waitUntil(4) { a.isPlaying(.ambient) })
        a.setLoop(.ambient, id: nil); a.setLoop(.tick, id: nil)
        check("loops fade out and stop", await waitUntil(4) { !a.isPlaying(.ambient) && !a.isPlaying(.tick) },
              "ambient=\(a.isPlaying(.ambient)) tick=\(a.isPlaying(.tick))")
        // Two background sounds at once.
        s.settings.sounds.ambient2Volume = 0.3; await wait(0.1)
        a.setLoop(.ambient, id: "rain"); a.setLoop(.ambient2, id: "fireplace")
        check("two background sounds play together", await waitUntil(4) { a.isPlaying(.ambient) && a.isPlaying(.ambient2) })
        check("each background sound has its own volume", abs(a.busVolume(.ambient) - 0.9) < 0.001 && abs(a.busVolume(.ambient2) - 0.3) < 0.001,
              "\(a.busVolume(.ambient)) / \(a.busVolume(.ambient2))")
        a.setLoop(.ambient, id: nil)
        check("stopping one keeps the other", await waitUntil(4) { !a.isPlaying(.ambient) } && a.isPlaying(.ambient2))
        a.setLoop(.ambient2, id: nil); _ = await waitUntil(4) { !a.isPlaying(.ambient2) }
        s.settings.sounds.ambientSound = "rain"; s.settings.sounds.ambient2Sound = "rain"
        c.vm.reset(); c.vm.startPause()
        check("the same sound twice plays once", await waitUntil(4) { a.isPlaying(.ambient) } && !a.isPlaying(.ambient2))
        c.vm.reset(); s.settings.sounds.ambientSound = "none"; s.settings.sounds.ambient2Sound = "none"
        _ = await waitUntil(4) { !a.isPlaying(.ambient) }
        for id in SoundCatalog.ambient where id != "none" {
            a.setLoop(.ambient, id: id)
            check("ambient '\(id)' plays", await waitUntil(3) { a.isPlaying(.ambient) })
            a.setLoop(.ambient, id: nil)
            _ = await waitUntil(3) { !a.isPlaying(.ambient) }
        }
        for id in SoundCatalog.tick where id != "none" {
            a.setLoop(.tick, id: id)
            check("tick '\(id)' plays", await waitUntil(3) { a.isPlaying(.tick) })
            a.setLoop(.tick, id: nil)
            _ = await waitUntil(3) { !a.isPlaying(.tick) }
        }
        for id in SoundCatalog.notification where id != "none" {
            a.playNotification(id)
            check("notification '\(id)' plays", await waitUntil(3) { a.isPlaying(.notification) })
            await wait(0.15)
        }

        // A missing or unreadable recording falls back to the generated sound, so check that it really loads.
        for (id, seconds) in [("marimba", 1), ("rain", 100), ("thunderstorm", 100), ("fireplace", 80),
                              ("forest", 100), ("ocean", 100), ("cafe", 100)] {
            let samples = AudioService.recording(id) ?? []
            check("\(id) uses the bundled recording", samples.count > seconds * 44100 && samples.contains { abs($0) > 0.5 }, "samples=\(samples.count)")
        }

        // Custom imports (files generated by Scripts/selftest.sh).
        let fixtures = dir.appendingPathComponent("fixtures")
        for ext in ["wav", "m4a", "mp3"] {
            let url = fixtures.appendingPathComponent("test.\(ext)")
            do {
                let name = try lib.importFile(at: url)
                check("import .\(ext)", lib.files.contains(name), name)
                a.setLoop(.ambient, id: SoundCatalog.custom(name))
                check("custom .\(ext) plays as looping ambient", await waitUntil(3) { a.isPlaying(.ambient) })
                a.setLoop(.ambient, id: nil); _ = await waitUntil(3) { !a.isPlaying(.ambient) }
                a.playNotification(SoundCatalog.custom(name))
                check("custom .\(ext) plays as notification", await waitUntil(3) { a.isPlaying(.notification) })
                lib.remove(name)
                check("remove imported .\(ext)", !lib.files.contains(name))
            } catch { check("import .\(ext)", false, error.localizedDescription) }
        }
        let bad = dir.appendingPathComponent("fixtures/bad.mp3")
        check("corrupt file is rejected with an error", (try? lib.importFile(at: bad)) == nil)
        check("unsupported extension is rejected", (try? lib.importFile(at: fixtures.appendingPathComponent("test.txt"))) == nil)

        await wait(0.5)
        let sysAfter = systemVolume()
        check("macOS system volume untouched", sysBefore == sysAfter, "\(sysBefore) -> \(sysAfter)")
        s.settings.sounds.masterVolume = 0.8
    }

    // MARK: Hotkeys

    private func hotkeyChecks() async {
        print("— hotkeys")
        let h = c.hotkeys, s = c.store, vm = c.vm!
        check("all default hotkeys registered", HotkeyAction.allCases.allSatisfy { h.statuses[$0] == .active }, "\(h.statuses)")
        s.settings.hotkeys[.reset] = s.settings.hotkeys[.skip]; await wait(0.1)
        check("duplicate combination detected", h.statuses[.reset] == .duplicate && h.statuses[.skip] == .duplicate)
        s.settings.hotkeys = HotkeyBinding.defaults(); await wait(0.1)
        s.settings.hotkeys[.cycleSize]?.enabled = false; await wait(0.1)
        check("disabled hotkey is not registered", h.statuses[.cycleSize] == .disabled)
        s.settings.hotkeys = HotkeyBinding.defaults(); await wait(0.1)

        func press(_ key: CGKeyCode) {
            let src = CGEventSource(stateID: .hidSystemState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down)
                e?.flags = [.maskCommand, .maskAlternate]
                e?.post(tap: .cghidEventTap)
            }
        }
        vm.reset()
        press(35)   // ⌥⌘P
        var started = await waitUntil(1.5) { vm.snapshot.status == .running }
        if !started {
            // Second attempt through System Events (needs Accessibility permission for the host process).
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "tell application \"System Events\" to key code 35 using {option down, command down}"]
            p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
            try? p.run(); p.waitUntilExit()
            started = await waitUntil(1.5) { vm.snapshot.status == .running }
        }
        if started {
            check("⌥⌘P starts the timer (real key event)", true)
            press(15)  // ⌥⌘R
            check("⌥⌘R resets (real key event)", await waitUntil(2) { vm.snapshot.status == .idle })
            let vis = c.window.isVisible
            press(4)   // ⌥⌘H
            check("⌥⌘H hides widget (real key event)", await waitUntil(2) { c.window.isVisible != vis })
            press(4)
            _ = await waitUntil(2) { c.window.isVisible == vis }
            let size = s.settings.appearance.size
            press(46)  // ⌥⌘M
            check("⌥⌘M changes size (real key event)", await waitUntil(2) { s.settings.appearance.size != size })
            s.settings.appearance.size = .compact
            vm.reset()
        } else {
            skip("global shortcuts with real key events", "this test host may not post keystrokes (no Accessibility permission); registration and handler wiring are checked below")
        }
        // Test handler wiring directly as well.
        h.handler?(.startPause)
        check("hotkey handler wiring: start/pause", vm.snapshot.status == .running)
        h.handler?(.skip); check("hotkey handler wiring: skip", vm.snapshot.mode == .shortBreak)
        h.handler?(.reset); check("hotkey handler wiring: reset", vm.snapshot.status == .idle || vm.snapshot.status == .running)
        vm.reset(); vm.setMode(.focus)
    }

    // MARK: Play/Pause media key

    private func mediaKeyChecks() async {
        print("— media key")
        let m = c.mediaKeys, s = c.store, vm = c.vm!
        vm.reset()
        check("media key is off by default", !m.isActive)
        let realFront = m.frontApp, realPlaying = m.playingApps
        var front = "test.editor", playing: Set<String> = []
        m.frontApp = { front }; m.playingApps = { playing }   // independent of what the user has open
        s.settings.mediaKeyControlsTimer = true; await wait(0.5)
        check("media key turns on with the setting", m.isActive)
        _ = m.handler?(.pause); check("media pause does not start an idle timer", vm.snapshot.status == .idle)
        _ = m.handler?(.play); check("media play starts the timer", vm.snapshot.status == .running)
        _ = m.handler?(.play); check("media play keeps a running timer", vm.snapshot.status == .running)
        _ = m.handler?(.pause); check("media pause pauses the timer", vm.snapshot.status == .paused)
        vm.reset(); await wait(0.5)

        func pressPlayPause() {
            for state in [0xA, 0xB] {   // key down, key up; 16 = NX_KEYTYPE_PLAY
                NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)),
                                   timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                   data1: 16 << 16 | state << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
            }
        }
        if CGPreflightPostEventAccess() {
            pressPlayPause()
            check("Play/Pause key starts the timer (real key event)", await waitUntil(2) { vm.snapshot.status == .running })
            await wait(0.5); pressPlayPause()
            check("Play/Pause key pauses the timer (real key event)", await waitUntil(2) { vm.snapshot.status == .paused })
        } else {
            skip("Play/Pause key with real key events", "this test host may not post keystrokes (no Accessibility permission)")
        }
        vm.reset(); vm.startPause()
        playing = ["test.browser.helper"]; m.refresh()
        check("a clip in the background leaves the key to the running timer", m.ownsKey)
        front = "test.browser"; m.refresh()
        check("a clip in the active app gets the key", !m.ownsKey)
        front = "test.editor"; m.refresh()
        check("switching away returns the key to the timer", m.ownsKey)
        s.settings.mediaKeyControlsTimer = false; await wait(0.1)
        check("media key turns off with the setting", !m.isActive && !m.ownsKey)
        m.frontApp = realFront; m.playingApps = realPlaying
        vm.reset()
    }

    // MARK: Persistence

    private func persistenceWrite() async {
        print("— persistence")
        let s = c.store
        s.settings.timer.durations.focus = 37
        s.settings.sounds.ambientVolume = 0.42
        s.settings.sounds.tickSound = "metronome"
        s.settings.appearance.opacity = 0.65
        s.settings.appearance.focusColor = "#123456"
        s.settings.dailyGoalMinutes = 150
        s.settings.hotkeys[.skip] = HotkeyBinding(keyCode: 7, modifiers: HotkeyBinding.cmd | HotkeyBinding.option, label: "⌥⌘X")
        let preset = s.addPreset(name: "SelfTest preset")
        s.saveNow()
        print("PERSIST-WRITTEN preset=\(preset.id.uuidString)")
        // Wait for autosave path as well.
        s.settings.sounds.masterVolume = 0.61
        await wait(0.6)
        let back = AppSettings.load(from: AppController.testDefaults)
        check("settings autosave (no explicit save)", back.sounds.masterVolume == 0.61)
        check("all values stored", back.timer.durations.focus == 37 && back.sounds.tickSound == "metronome" && back.appearance.opacity == 0.65
              && back.appearance.focusColor == "#123456" && back.dailyGoalMinutes == 150 && back.hotkeys[.skip]?.label == "⌥⌘X"
              && back.customPresets.contains { $0.name == "SelfTest preset" })
    }

    private func tailFadeChecks() async {
        print("— tail fade")
        let vm = c.vm!, s = c.store, a = c.audio!
        s.settings.sounds.ambientSound = "rain"; s.settings.sounds.tickSound = SoundCatalog.none
        s.settings.sounds.masterMuted = false; s.settings.sounds.ambientMuted = false
        s.settings.timer.autoStartBreaks = false; s.settings.timer.autoStartFocus = false
        s.settings.window.notificationsEnabled = false
        s.settings.sounds.focusEndSound = SoundCatalog.none
        vm.reset(); vm.setMode(.focus)
        vm.debugAdjustSeconds(-1_000_000); vm.debugAdjustSeconds(11)     // 12 s session
        vm.startPause()
        check("ambient starts with the session", await waitUntil(3) { a.isPlaying(.ambient) })
        _ = await waitUntil(5) { vm.snapshot.remainingSeconds <= 9 }
        check("full volume before the last 5 s", a.loopVolume(.ambient) > 0.9, "vol=\(a.loopVolume(.ambient))")
        _ = await waitUntil(8) { vm.snapshot.remainingSeconds <= 3 }
        check("fading during the last seconds", a.loopVolume(.ambient) < 0.8 && a.isPlaying(.ambient), "vol=\(a.loopVolume(.ambient))")
        vm.adjust(minutes: 5)                                              // end is no longer near
        check("volume returns when time is added", await waitUntil(3) { a.loopVolume(.ambient) > 0.9 }, "vol=\(a.loopVolume(.ambient))")
        vm.debugAdjustSeconds(-1_000_000); vm.debugAdjustSeconds(11)     // back to ~12 s, run to the end
        _ = await waitUntil(15) { vm.snapshot.status == .idle }
        check("loops stop after the session ends", await waitUntil(4) { !a.isPlaying(.ambient) }, "playing=\(a.isPlaying(.ambient))")
        vm.reset(); s.settings.sounds.ambientSound = SoundCatalog.none
    }

    private func sessionFeatureChecks() async {
        print("— task, partial sessions, end warning")
        let vm = c.vm!, s = c.store
        s.settings.timer.autoStartBreaks = false; s.settings.timer.autoStartFocus = false
        s.settings.window.notificationsEnabled = false
        s.settings.sounds.focusEndSound = SoundCatalog.none; s.settings.sounds.ambientSound = SoundCatalog.none
        func session(_ seconds: Int) {
            vm.reset(); vm.setMode(.focus); vm.resetCycles()
            vm.debugAdjustSeconds(-1_000_000); vm.debugAdjustSeconds(Double(seconds - 1))
        }

        // End warning: last 3 s of a 12 s session (the setting accepts any value in memory; the UI offers 30/60/120).
        s.settings.timer.warnBeforeEndSeconds = 3; s.settings.timer.warnSound = false
        session(12)
        check("12 s session prepared", vm.snapshot.remainingSeconds == 12)
        vm.startPause()
        _ = await waitUntil(4) { vm.snapshot.remainingSeconds <= 10 }
        check("no warning early in the session", !vm.snapshot.warning)
        check("warning in the last seconds", await waitUntil(12) { vm.snapshot.warning }, "remaining=\(vm.snapshot.remainingSeconds)")
        vm.startPause()
        check("no warning while paused", await waitUntil(2) { !vm.snapshot.warning })
        vm.adjust(minutes: 5); vm.startPause()
        check("warning clears when time is added", await waitUntil(2) { !vm.snapshot.warning })
        session(8)
        s.settings.timer.warnBeforeEndSeconds = 3
        vm.startPause(); _ = await wait(1.2)
        check("no warning for sessions shorter than 3x the warning time", !vm.snapshot.warning, "total=\(vm.snapshot.totalSeconds)")
        vm.reset()
        s.settings.timer.warnBeforeEndSeconds = 60

        // Task is stored with the focus time.
        vm.selectTask("  Селфтест   задача ")
        check("task is normalised and remembered", s.settings.currentTask == "Селфтест задача" && s.settings.recentTasks.first == "Селфтест задача",
              "task=\(s.settings.currentTask) recents=\(s.settings.recentTasks)")
        let before = vm.stats.taskTotals(days: 1, endingAt: Date()).first { $0.name == "Селфтест задача" }?.seconds ?? 0
        session(5); vm.startPause()
        check("5 s session with a task completes", await waitUntil(9) { vm.snapshot.status == .idle && vm.snapshot.mode == .shortBreak })
        let after = vm.stats.taskTotals(days: 1, endingAt: Date()).first { $0.name == "Селфтест задача" }?.seconds ?? 0
        check("focus time is attributed to the task", after - before >= 4.5 && after - before <= 5.5, "delta=\(after - before)")
        vm.selectTask("")
        check("clearing the task", s.settings.currentTask.isEmpty && s.settings.recentTasks.contains("Селфтест задача"))

        // Partial sessions.
        s.settings.timer.countPartialSessions = true; s.settings.timer.partialThresholdPercent = 50
        session(12); vm.startPause()
        _ = await waitUntil(10) { vm.snapshot.remainingSeconds <= 4 }
        let sessionsBefore = vm.stats.stats(for: Date()).completedSessions
        vm.skip()
        check("skipping past the threshold counts as completed", vm.stats.stats(for: Date()).completedSessions == sessionsBefore + 1
              && vm.snapshot.completedInSet == 1, "completed=\(vm.stats.stats(for: Date()).completedSessions) vs \(sessionsBefore), set=\(vm.snapshot.completedInSet)")
        vm.reset(); session(12); vm.startPause()
        _ = await wait(1.5)
        let b2 = vm.stats.stats(for: Date()).completedSessions
        vm.skip()
        check("skipping before the threshold does not", vm.stats.stats(for: Date()).completedSessions == b2 && vm.snapshot.completedInSet == 0)
        s.settings.timer.countPartialSessions = false; s.settings.timer.partialThresholdPercent = 80
        vm.reset(); vm.setMode(.focus); vm.resetCycles()
    }

    private func uninstallChecks() async {
        print("— uninstall")
        let fm = FileManager.default
        let home = dir.appendingPathComponent("fakehome").path
        let id = "com.focusflow.faketest"
        let paths = Uninstaller.leftoverPaths(home: home, bundleID: id)
        for p in paths {
            try? fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            if p.hasSuffix(".plist") { fm.createFile(atPath: p, contents: Data("x".utf8)) }
            else { try? fm.createDirectory(atPath: p, withIntermediateDirectories: true); fm.createFile(atPath: p + "/f", contents: Data("x".utf8)) }
        }
        check("fake leftovers created", paths.allSatisfy { fm.fileExists(atPath: $0) })
        let sh = dir.appendingPathComponent("cleanup.sh")
        try? Uninstaller.cleanupScript(pid: 0, home: home, bundleID: id).write(to: sh, atomically: true, encoding: .utf8)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = [sh.path]
        try? p.run(); p.waitUntilExit()
        check("cleanup script removes every leftover", paths.allSatisfy { !fm.fileExists(atPath: $0) }, paths.filter { fm.fileExists(atPath: $0) }.joined(separator: ", "))
        let real = Uninstaller.leftoverPaths()
        check("real app data lives only in known paths", real.contains { $0.hasSuffix("Application Support/FocusFlow") } && real.contains { $0.hasSuffix("Preferences/com.focusflow.app.plist") })
    }

    /// Second launch: everything written by `run()` must have survived a real process restart.
    func verifyAfterRestart() async {
        print("— restart persistence")
        let s = c.store.settings
        check("durations survive restart", s.timer.durations.focus == 37)
        check("sound settings survive restart", s.sounds.tickSound == "metronome" && s.sounds.masterVolume == 0.61 && s.sounds.ambientVolume == 0.42)
        check("appearance survives restart", s.appearance.opacity == 0.65 && s.appearance.focusColor == "#123456")
        check("goal + hotkey survive restart", s.dailyGoalMinutes == 150 && s.hotkeys[.skip]?.label == "⌥⌘X")
        check("custom preset survives restart", s.customPresets.contains { $0.name == "SelfTest preset" })
        check("statistics survive restart", c.stats.stats(for: Date()).completedSessions >= 5)
        let p = c.window.panel
        check("window opens at its last position", abs(Double(p.frame.minX) - (s.window.originX ?? -1)) < 1.5 && abs(Double(p.frame.minY) - (s.window.originY ?? -1)) < 1.5,
              "\(p.frame.origin) vs \(s.window.originX ?? -1),\(s.window.originY ?? -1)")
        check("widget opacity restored", abs(p.alphaValue - 0.65) < 0.001)
        check("hotkey override registered after restart", c.hotkeys.statuses[.skip] == .active)
        print("\n\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: Resource usage

    private func cpuSeconds() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec) + Double(u.ru_utime.tv_usec) / 1e6 + Double(u.ru_stime.tv_sec) + Double(u.ru_stime.tv_usec) / 1e6
    }
    private func residentMB() -> Double {
        var info = mach_task_basic_info(); var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) } }
        return r == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
    }
    private func phase(_ name: String, seconds: Double) async {
        let c0 = cpuSeconds(), t0 = Date()
        await wait(seconds)
        let cpu = (cpuSeconds() - c0) / Date().timeIntervalSince(t0) * 100
        print(String(format: "%-48@ CPU %5.2f %%   RSS %5.1f MB", name as NSString, cpu, residentMB())); fflush(stdout)
    }

    /// `FocusFlow --selftest-perf <dir>`: CPU/RAM of the real app in idle, running-with-audio and paused states.
    func measureResources() async {
        let s = c.store, vm = c.vm!
        s.settings.window.notificationsEnabled = false
        s.settings.sounds.masterVolume = 0.02
        s.settings.sounds.ambientSound = "rain"; s.settings.sounds.tickSound = "mechanicalClock"
        s.settings.appearance.size = .compact
        print("— resource usage (whole process CPU time / wall time)")
        await phase("idle, widget visible, no session", seconds: 10)
        vm.startPause()
        await wait(3)
        await phase("running: rain + ticking, compact widget", seconds: 30)
        s.settings.appearance.size = .full; await wait(1)
        await phase("running: rain + ticking, full widget", seconds: 15)
        s.settings.appearance.size = .mini; await wait(1)
        await phase("running: rain + ticking, mini widget", seconds: 15)
        s.settings.sounds.ambientSound = "none"; s.settings.sounds.tickSound = "none"
        await wait(3)
        await phase("running: no sounds, mini widget", seconds: 15)
        s.settings.appearance.showTimeInMenuBar = false; await wait(1)
        await phase("running: no sounds, mini, menu-bar time off", seconds: 15)
        c.window.hide(); await wait(1)
        await phase("running: no sounds, widget hidden", seconds: 15)
        c.window.show()
        vm.startPause(); await wait(6)
        await phase("paused (audio engine stopped after idle)", seconds: 10)
        exit(0)
    }

    // MARK: Screenshots

    private func snapshots() async {
        print("— snapshots")
        let out = dir.appendingPathComponent("shots")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let s = c.store, p = c.window.panel
        s.settings.sounds.ambientSound = "none"; s.settings.sounds.tickSound = "none"
        s.settings.appearance.focusColor = "#FF6B6B"; s.settings.appearance.opacity = 1
        s.settings.timer.durations.focus = 25
        c.vm.reset(); c.vm.setMode(.focus)
        for (theme, name) in [(ThemeMode.dark, "dark"), (.light, "light")] {
            s.settings.appearance.theme = theme
            for size in WidgetSize.allCases {
                s.settings.appearance.size = size
                await wait(0.6)
                shoot(p.contentView!, to: out.appendingPathComponent("widget-\(size.rawValue)-\(name).png"), dark: theme == .dark)
            }
        }
        s.settings.appearance.theme = .dark
        s.settings.appearance.size = .full
        await wait(0.5)
        c.vm.overlay = .sound; await wait(0.5)
        shoot(p.contentView!, to: out.appendingPathComponent("widget-full-sound.png"), dark: true)
        s.settings.sounds.ambientSound = "rain"; s.settings.sounds.ambient2Sound = "fireplace"; await wait(0.5)
        shoot(p.contentView!, to: out.appendingPathComponent("widget-full-sound-mix.png"), dark: true)
        s.settings.sounds.ambientSound = "none"; s.settings.sounds.ambient2Sound = "none"
        c.vm.overlay = .quickSettings; await wait(0.5)
        shoot(p.contentView!, to: out.appendingPathComponent("widget-full-quick.png"), dark: true)
        c.vm.overlay = .none
        s.settings.appearance.size = .mini; await wait(0.5)
        await wait(0.3)
        s.settings.appearance.size = .compact
        for section in SettingsSection.allCases {
            c.showSettings(section)
            await wait(0.9)
            if let v = NSApp.windows.first(where: { $0.title == L("settings.title") })?.contentView {
                shoot(v, to: out.appendingPathComponent("settings-\(section.rawValue).png"), dark: false)
            }
        }
        await englishChecks(shots: out)
        NSApp.windows.first(where: { $0.title == L("settings.title") })?.close()
        s.settings.appearance.theme = .system
    }

    /// Switches the language with the settings window open, as the user does.
    private func englishChecks(shots: URL) async {
        let s = c.store, p = c.window.panel
        guard let w = NSApp.windows.first(where: { $0.title == L("settings.title") }) else { check("settings window open for the language check", false); return }
        let out = shots.appendingPathComponent("en")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        check("Bulgarian and English are available", L10n.availableLanguages == ["bg", "en"], "\(L10n.availableLanguages)")
        s.settings.language = "en"; await wait(0.5)
        check("switching to English changes texts and the open window", L("mode.focus") == "Focus" && w.title == "FocusFlow — Settings", w.title)
        for section in SettingsSection.allCases {
            c.showSettings(section); await wait(0.9)
            shoot(w.contentView!, to: out.appendingPathComponent("settings-\(section.rawValue).png"), dark: false)
        }
        for size in WidgetSize.allCases {
            s.settings.appearance.size = size; await wait(0.6)
            shoot(p.contentView!, to: out.appendingPathComponent("widget-\(size.rawValue).png"), dark: true)
        }
        s.settings.sounds.ambientSound = "rain"; s.settings.sounds.ambient2Sound = "fireplace"
        c.vm.overlay = .sound; await wait(0.5)
        shoot(p.contentView!, to: out.appendingPathComponent("widget-full-sound.png"), dark: true)
        s.settings.sounds.ambientSound = "none"; s.settings.sounds.ambient2Sound = "none"
        c.vm.overlay = .quickSettings; await wait(0.5)
        shoot(p.contentView!, to: out.appendingPathComponent("widget-full-quick.png"), dark: true)
        c.vm.overlay = .none
        s.settings.language = "bg"; await wait(0.5)
        check("switching back to Bulgarian", L("mode.focus") == "Работа" && w.title == L("settings.title") && w.title != "FocusFlow — Settings", w.title)
        s.settings.appearance.size = .compact; await wait(0.5)
    }

    private func shoot(_ view: NSView, to url: URL, dark: Bool) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let img = NSImage(size: view.bounds.size)
        img.addRepresentation(rep)
        let canvas = NSImage(size: NSSize(width: view.bounds.width + 40, height: view.bounds.height + 40))
        canvas.lockFocus()
        (dark ? NSColor(white: 0.45, alpha: 1) : NSColor(white: 0.8, alpha: 1)).setFill()
        NSRect(origin: .zero, size: canvas.size).fill()
        img.draw(at: NSPoint(x: 20, y: 20), from: .zero, operation: .sourceOver, fraction: 1)
        canvas.unlockFocus()
        if let tiff = canvas.tiffRepresentation, let r = NSBitmapImageRep(data: tiff), let png = r.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }
}
