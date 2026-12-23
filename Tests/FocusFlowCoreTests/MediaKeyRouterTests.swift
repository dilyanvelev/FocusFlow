import Foundation
import Testing
@testable import FocusFlowCore

@Suite struct MediaKeyRouterTests {
    let brave = "com.brave.Browser", clip: Set = ["com.brave.Browser.helper"], code = "com.microsoft.VSCode"
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    @Test func focusedClipWinsAndBackgroundClipLosesToTheTimer() {
        var r = MediaKeyRouter(), owns: Bool
        owns = r.timerOwnsKey(front: brave, playing: clip, status: .running, now: t0); #expect(!owns)
        owns = r.timerOwnsKey(front: code, playing: clip, status: .running, now: t0 + 1); #expect(owns)
        owns = r.timerOwnsKey(front: code, playing: clip, status: .paused, now: t0 + 2); #expect(owns)
        owns = r.timerOwnsKey(front: brave, playing: clip, status: .paused, now: t0 + 3); #expect(!owns)
    }

    @Test func withoutASessionAnythingPlayingWins() {
        var r = MediaKeyRouter(), owns: Bool
        owns = r.timerOwnsKey(front: code, playing: [], status: .idle, now: t0); #expect(owns)
        owns = r.timerOwnsKey(front: code, playing: clip, status: .idle, now: t0 + 1); #expect(!owns)
    }

    @Test func pausedClipKeepsTheKeyUntilISwitchApps() {
        var r = MediaKeyRouter(), owns: Bool
        _ = r.timerOwnsKey(front: code, playing: clip, status: .running, now: t0)
        owns = r.timerOwnsKey(front: brave, playing: clip, status: .running, now: t0 + 30); #expect(!owns)
        owns = r.timerOwnsKey(front: brave, playing: [], status: .running, now: t0 + 32); #expect(!owns)
        owns = r.timerOwnsKey(front: brave, playing: [], status: .running, now: t0 + 60); #expect(!owns)
        owns = r.timerOwnsKey(front: code, playing: [], status: .running, now: t0 + 61); #expect(owns)
        owns = r.timerOwnsKey(front: brave, playing: [], status: .running, now: t0 + 62); #expect(owns)
    }

    @Test func shortAlertDoesNotKeepTheKey() {
        var r = MediaKeyRouter(), owns: Bool
        owns = r.timerOwnsKey(front: code, playing: [code], status: .running, now: t0); #expect(!owns)
        owns = r.timerOwnsKey(front: code, playing: [], status: .running, now: t0 + 3); #expect(owns)
    }

    @Test func audioProcessesAreMatchedToTheirApp() {
        #expect(MediaKeyRouter.belongs("com.brave.Browser.helper", to: "com.brave.Browser.app.abc"))
        #expect(MediaKeyRouter.belongs("com.apple.WebKit.GPU", to: "com.apple.Safari"))
        #expect(MediaKeyRouter.belongs("com.spotify.client", to: "com.spotify.client"))
        #expect(!MediaKeyRouter.belongs("com.brave.Browser.helper", to: code))
        #expect(!MediaKeyRouter.belongs("com.brave.Browser.helper", to: ""))
    }
}
