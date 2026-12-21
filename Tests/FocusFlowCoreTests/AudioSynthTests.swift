import Testing
import Foundation
@testable import FocusFlowCore

@Suite struct AudioSynthTests {
    @Test(arguments: SoundCatalog.notification.filter { $0 != "none" })
    func notificationSoundsAreAudibleFiniteAndShort(id: String) throws {
        let out = try #require(AudioSynth.render(id))
        #expect(!out.isLoop)
        #expect(out.samples.count > 4000 && out.samples.count < 44100 * 14)
        #expect(out.samples.allSatisfy { $0.isFinite && abs($0) <= 1 })
        #expect(DSP.rms(out.samples) > 0.01)
        #expect(out.samples.last == 0 || abs(out.samples.last!) < 0.01)   // no click at the end
    }

    @Test(arguments: SoundCatalog.tick.filter { $0 != "none" })
    func tickSoundsLoopEveryTwoSeconds(id: String) throws {
        let out = try #require(AudioSynth.render(id))
        #expect(out.isLoop && out.samples.count == 88200)
        #expect(out.samples.allSatisfy { $0.isFinite && abs($0) <= 1 })
        #expect(DSP.rms(out.samples) > 0.003)
    }

    @Test(arguments: SoundCatalog.ambient.filter { $0 != "none" })
    func ambientSoundsLoopSeamlessly(id: String) throws {
        let out = try #require(AudioSynth.render(id))
        let s = out.samples
        #expect(out.isLoop && s.count == AudioSynth.ambientLoopSeconds * 44100)
        #expect(s.allSatisfy { $0.isFinite && abs($0) <= 1 })
        #expect(DSP.rms(s) > 0.03)
        // Seamless: the jump at the loop point is no bigger than a typical sample-to-sample step.
        var diffs = 0.0
        for i in 1..<s.count { diffs += Double(abs(s[i] - s[i - 1])) }
        let typical = Float(diffs / Double(s.count - 1))
        #expect(abs(s[s.count - 1] - s[0]) <= typical * 8 + 0.02)
        // Energy near the loop seam is not a hole or a burst compared to the rest.
        let seam = Array(s[(s.count - 22050)...] + s[..<22050])
        #expect(DSP.rms(seam) > DSP.rms(s) * 0.35 && DSP.rms(seam) < DSP.rms(s) * 2.5)
    }

    @Test func noneAndUnknownRenderNothing() {
        #expect(AudioSynth.render("none") == nil)
        #expect(AudioSynth.render("custom:x.mp3") == nil)
    }

    @Test func generationIsDeterministic() {
        #expect(AudioSynth.render("rain")?.samples == AudioSynth.render("rain")?.samples)
    }
}
