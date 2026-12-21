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

    /// Power of `s` at a single frequency (Goertzel), in dB.
    private func level(_ s: [Float], _ f: Double) -> Double {
        let w = 2 * Double.pi * f / 44100, c = 2 * cos(w)
        var q1 = 0.0, q2 = 0.0
        for x in s.prefix(44100 * 10) { let q0 = Double(x) + c * q1 - q2; q2 = q1; q1 = q0 }
        return 10 * log10((q1 * q1 + q2 * q2 - c * q1 * q2) + 1e-20)
    }

    /// Mean level (dB) over several frequencies around `f`; a single bin of noise is too random to assert on.
    private func band(_ s: [Float], _ f: Double) -> Double {
        let fs = (0..<12).map { f * pow(2, (Double($0) - 5.5) / 12 * 0.9) }
        return fs.map { level(s, $0) }.reduce(0, +) / Double(fs.count)
    }

    @Test func brownNoiseIsDeepAndDark() throws {
        let s = try #require(AudioSynth.render("brownNoise")).samples
        let ref = band(s, 125)                           // plateau
        // PSD -> octave-band energy: add 10*log10(f/125) so numbers match the reference analysis
        func rel(_ f: Double) -> Double { band(s, f) - ref + 10 * log10(f / 125) }
        #expect(abs(rel(63)) < 5)                        // flat low plateau
        #expect(rel(500) < -2 && rel(500) > -14)         // knee
        #expect(rel(1000) < -12 && rel(1000) > -32)      // steep roll-off
        #expect(rel(4000) < -35)                         // clean top, no hiss
        #expect(rel(30) < rel(63) - 3)                   // soft bottom
        #expect(DSP.peak(s) < 0.96)                      // no clipping
    }

    @Test func noneAndUnknownRenderNothing() {
        #expect(AudioSynth.render("none") == nil)
        #expect(AudioSynth.render("custom:x.mp3") == nil)
    }

    @Test func generationIsDeterministic() {
        #expect(AudioSynth.render("rain")?.samples == AudioSynth.render("rain")?.samples)
    }
}
