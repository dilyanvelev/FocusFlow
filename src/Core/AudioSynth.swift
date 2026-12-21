import Foundation

/// Procedurally generated sounds. Nothing here needs external audio files or licenses.
public enum AudioSynth {
    public static let sampleRate: Double = 44100
    public static let ambientLoopSeconds = 24
    private static let sr = sampleRate

    public struct Output {
        public let samples: [Float]   // mono
        public let isLoop: Bool
    }

    public static func render(_ id: String) -> Output? {
        switch id {
        case "classicBell": return one(classicBell())
        case "digitalAlarm": return one(digitalAlarm())
        case "softBell": return one(softBell())
        case "zenBell": return one(zenBell())
        case "tibetanBowl": return one(tibetanBowl())
        case "crystalChime": return one(crystalChime())
        case "woodenKnock": return one(woodenKnock())
        case "marimba": return one(marimba())
        case "minimalBeep": return one(minimalBeep())
        case "meditationGong": return one(meditationGong())
        case "mechanicalClock": return tickLoop(mechanical: true)
        case "kitchenTimer": return tickLoop(kitchen: true)
        case "metronome": return tickLoop(metronome: true)
        case "digitalTick": return tickLoop(digital: true)
        case "whiteNoise": return ambient(white)
        case "pinkNoise": return ambient(pink)
        case "brownNoise": return ambient(deepBrown, linear: true)
        case "rain": return ambient(rain)
        case "thunderstorm": return ambient(thunder)
        case "fireplace": return ambient(fire)
        case "forest": return ambient(forest)
        case "ocean": return ambient(ocean)
        case "cafe": return ambient(cafe)
        default: return nil
        }
    }

    private static func one(_ s: [Float]) -> Output {
        var s = s
        DSP.normalizePeak(&s, to: 0.85)
        // 20 ms fade-out guards against clicks.
        let f = min(s.count, Int(0.02 * sr))
        for i in 0..<f { s[s.count - 1 - i] *= Float(i) / Float(f) }
        return Output(samples: s, isLoop: false)
    }
    private static func buffer(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(seconds * sr)) }

    // MARK: Notification sounds

    private static func classicBell() -> [Float] {
        var b = buffer(3.4)
        let partials: [(Double, Float, Double)] = [(1, 1, 1.1), (2.76, 0.5, 0.65), (5.4, 0.25, 0.4), (8.93, 0.12, 0.2)]
        for t in [0.0, 0.85, 1.7] {
            for (r, a, d) in partials { DSP.addPartial(&b, start: t, freq: 1318.5 * r, amp: a, decay: d, sampleRate: sr) }
        }
        return b
    }
    private static func digitalAlarm() -> [Float] {
        var b = buffer(2.6)
        for group in 0..<2 {
            for beep in 0..<3 {
                let start = Double(group) * 1.2 + Double(beep) * 0.15
                let n = Int(0.09 * sr), s0 = Int(start * sr)
                for i in 0..<n {
                    let t = Double(i) / sr
                    let env = Float(min(1, t / 0.004) * min(1, (0.09 - t) / 0.004))
                    let sq: Float = sin(2 * .pi * 1500 * t) >= 0 ? 1 : -1
                    b[s0 + i] += 0.35 * sq * env
                }
            }
        }
        var lp = OnePole(cutoff: 5000, sampleRate: sr)
        return b.map { lp.lowpass($0) }
    }
    private static func softBell() -> [Float] {
        var b = buffer(4.5)
        DSP.addPartial(&b, start: 0, freq: 659.25, amp: 1, decay: 1.6, attack: 0.012, sampleRate: sr)
        DSP.addPartial(&b, start: 0, freq: 1318.5, amp: 0.3, decay: 1.0, attack: 0.012, sampleRate: sr)
        DSP.addPartial(&b, start: 0, freq: 1977.7, amp: 0.1, decay: 0.6, attack: 0.012, sampleRate: sr)
        return b
    }
    private static func zenBell() -> [Float] {
        var b = buffer(8)
        for t in [0.0, 3.2] {
            let amp: Float = t == 0 ? 1 : 0.7
            for (r, a, d) in [(1.0, 1.0, 4.0), (1.004, 0.8, 4.0), (2.01, 0.35, 2.5), (3.99, 0.18, 1.5), (5.95, 0.08, 1.0)] as [(Double, Double, Double)] {
                DSP.addPartial(&b, start: t, freq: 392 * r, amp: amp * Float(a), decay: d, attack: 0.01, sampleRate: sr)
            }
        }
        return b
    }
    private static func tibetanBowl() -> [Float] {
        var b = buffer(10)
        let modes: [(Double, Double, Double)] = [(1, 1, 6), (2.71, 0.55, 4.5), (5.15, 0.25, 3), (8.4, 0.1, 2)]
        for (r, a, d) in modes {
            DSP.addPartial(&b, start: 0, freq: 196 * r, amp: Float(a), decay: d, attack: 0.04, sampleRate: sr)
            DSP.addPartial(&b, start: 0, freq: 196 * r + 0.7 + r * 0.15, amp: Float(a) * 0.9, decay: d, attack: 0.04, sampleRate: sr)
        }
        return b
    }
    private static func crystalChime() -> [Float] {
        var b = buffer(4)
        for (i, f) in [2093.0, 2637.0, 3136.0, 4186.0].enumerated() {
            let t = Double(i) * 0.14
            DSP.addPartial(&b, start: t, freq: f, amp: 0.8, decay: 1.2, attack: 0.002, sampleRate: sr)
            DSP.addPartial(&b, start: t, freq: f * 2.003, amp: 0.15, decay: 0.7, attack: 0.002, sampleRate: sr)
            DSP.addPartial(&b, start: t, freq: f * 1.0035, amp: 0.4, decay: 1.4, attack: 0.002, sampleRate: sr)
        }
        return b
    }
    private static func woodenKnock() -> [Float] {
        var b = buffer(1.4)
        var rng = SplitMix(seed: 11)
        for t in [0.0, 0.3, 0.7] {
            DSP.addPartial(&b, start: t, freq: 230, amp: 1, decay: 0.04, attack: 0.0008, sampleRate: sr)
            DSP.addPartial(&b, start: t, freq: 470, amp: 0.5, decay: 0.025, attack: 0.0008, sampleRate: sr)
            DSP.addNoiseBurst(&b, start: t, amp: 0.5, decay: 0.006, lowpass: 3500, sampleRate: sr, rng: &rng)
        }
        return b
    }
    private static func marimba() -> [Float] {
        var b = buffer(2.6)
        for (i, f) in [523.25, 659.25, 783.99, 1046.5].enumerated() {
            let t = Double(i) * 0.2
            DSP.addPartial(&b, start: t, freq: f, amp: 1, decay: 0.5, attack: 0.002, sampleRate: sr)
            DSP.addPartial(&b, start: t, freq: f * 4, amp: 0.3, decay: 0.09, attack: 0.001, sampleRate: sr)
            DSP.addPartial(&b, start: t, freq: f * 9.9, amp: 0.08, decay: 0.03, attack: 0.001, sampleRate: sr)
        }
        return b
    }
    private static func minimalBeep() -> [Float] {
        var b = buffer(0.6)
        for t in [0.0, 0.22] {
            let s0 = Int(t * sr), n = Int(0.12 * sr)
            for i in 0..<n {
                let x = Double(i) / sr
                let env = Float(min(1, x / 0.006) * min(1, (0.12 - x) / 0.012))
                b[s0 + i] = 0.8 * env * Float(sin(2 * .pi * 1000 * x))
            }
        }
        return b
    }
    private static func meditationGong() -> [Float] {
        var b = buffer(12)
        let modes: [(Double, Double, Double)] = [(1, 1, 8), (1.52, 0.7, 6), (2.03, 0.5, 5), (2.58, 0.35, 3.5), (3.31, 0.2, 2.2)]
        for (r, a, d) in modes {
            DSP.addPartial(&b, start: 0, freq: 98 * r, amp: Float(a), decay: d, attack: 0.03, sampleRate: sr)
            DSP.addPartial(&b, start: 0, freq: 98 * r * 1.006, amp: Float(a) * 0.6, decay: d * 0.9, attack: 0.08, sampleRate: sr)
        }
        var rng = SplitMix(seed: 5)
        DSP.addNoiseBurst(&b, start: 0, amp: 0.25, decay: 0.05, lowpass: 900, sampleRate: sr, rng: &rng)
        return b
    }

    // MARK: Tick sounds (2 s loop: tick at 0 s, tock at 1 s)

    private static func tickLoop(mechanical: Bool = false, kitchen: Bool = false, metronome: Bool = false, digital: Bool = false) -> Output {
        var b = buffer(2)
        var rng = SplitMix(seed: 21)
        for (i, t) in [0.0, 1.0].enumerated() {
            let high = i == 0
            if mechanical {
                DSP.addNoiseBurst(&b, start: t, amp: 0.8, decay: 0.002, lowpass: nil, highpass: 1500, sampleRate: sr, rng: &rng)
                DSP.addPartial(&b, start: t, freq: high ? 3300 : 2500, amp: 0.5, decay: 0.008, attack: 0.0003, sampleRate: sr)
                DSP.addPartial(&b, start: t, freq: high ? 190 : 150, amp: 0.4, decay: 0.014, attack: 0.0005, sampleRate: sr)
            } else if kitchen {
                DSP.addPartial(&b, start: t, freq: high ? 1150 : 900, amp: 1, decay: 0.022, attack: 0.0004, sampleRate: sr)
                DSP.addPartial(&b, start: t, freq: high ? 2300 : 1800, amp: 0.45, decay: 0.012, attack: 0.0004, sampleRate: sr)
                DSP.addNoiseBurst(&b, start: t, amp: 0.4, decay: 0.004, lowpass: 5000, sampleRate: sr, rng: &rng)
                DSP.addPartial(&b, start: t + 0.03, freq: 700, amp: 0.2, decay: 0.03, attack: 0.001, sampleRate: sr)
            } else if metronome {
                DSP.addPartial(&b, start: t, freq: high ? 1500 : 1000, amp: 1, decay: 0.03, attack: 0.0004, sampleRate: sr)
                DSP.addPartial(&b, start: t, freq: high ? 3000 : 2000, amp: 0.3, decay: 0.012, attack: 0.0004, sampleRate: sr)
                DSP.addNoiseBurst(&b, start: t, amp: 0.25, decay: 0.003, lowpass: 4000, sampleRate: sr, rng: &rng)
            } else if digital {
                let f = high ? 2200.0 : 1800.0
                let s0 = Int(t * sr), n = Int(0.014 * sr)
                for k in 0..<n {
                    let x = Double(k) / sr
                    let env = Float(min(1, x / 0.001) * min(1, (0.014 - x) / 0.003))
                    b[s0 + k] += 0.7 * env * (sin(2 * .pi * f * x) >= 0 ? 1 : -1)
                }
            }
        }
        var lp = OnePole(cutoff: digital ? 6000 : 9000, sampleRate: sr)
        b = b.map { lp.lowpass($0) }
        DSP.normalizePeak(&b, to: 0.9)
        return Output(samples: b, isLoop: true)
    }

    // MARK: Ambient loops

    private static func ambient(_ gen: (Int, inout SplitMix) -> [Float], linear: Bool = false) -> Output {
        let length = ambientLoopSeconds * Int(sr)
        let fade = 3 * Int(sr)
        var rng = SplitMix(seed: 1234)
        var raw = gen(length + fade, &rng)
        if linear { DSP.normalizeRMSLinear(&raw, to: 0.14) } else { DSP.normalizeRMS(&raw, to: 0.14) }
        return Output(samples: DSP.makeLoop(raw, length: length, fade: fade), isLoop: true)
    }

    private static func white(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        (0..<n).map { _ in rng.bipolar() }
    }
    private static func pink(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
        return (0..<n).map { _ in
            let w = rng.bipolar()
            b0 = 0.99886 * b0 + w * 0.0555179; b1 = 0.99332 * b1 + w * 0.0750759
            b2 = 0.96900 * b2 + w * 0.1538520; b3 = 0.86650 * b3 + w * 0.3104856
            b4 = 0.55000 * b4 + w * 0.5329522; b5 = -0.7616 * b5 - w * 0.0168980
            let out = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
            b6 = w * 0.115926
            return out * 0.11
        }
    }
    private static func brown(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        var y: Float = 0
        var hp = Biquad(.highpass, freq: 25, sampleRate: sr)
        return (0..<n).map { _ in
            y = (y + 0.02 * rng.bipolar()) / 1.02
            return hp.process(y * 3.5)
        }
    }
    /// "Deep" brown noise, tuned to the reference recording (octave-band levels relative to the plateau):
    /// flat (equal energy per octave) from ~60 Hz to ~250 Hz, about -7 dB at 500 Hz, -20 dB at 1 kHz,
    /// -40 dB at 2 kHz, and a soft bottom (-15 dB at 31 Hz). Built from pink noise through a 3rd-order
    /// low-pass (450 Hz) and a 4th-order high-pass (56 + 40 Hz). Purely linear, so there is no hiss or distortion.
    private static func deepBrown(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        let warm = Int(sr)   // discard filter start-up
        let src = pink(n + warm, &rng)
        var lpA = Biquad(.lowpass, freq: 450, q: 0.707, sampleRate: sr)
        var lpB = OnePole(cutoff: 450, sampleRate: sr)
        var hp = Biquad(.highpass, freq: 56, q: 0.9, sampleRate: sr)
        var hp2 = Biquad(.highpass, freq: 40, q: 0.707, sampleRate: sr)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<(n + warm) {
            let v = hp2.process(hp.process(lpB.lowpass(lpA.process(src[i]))))
            if i >= warm { out[i - warm] = v }
        }
        return out
    }
    private static func rainBed(_ n: Int, _ rng: inout SplitMix, density: Double, level: Float) -> [Float] {
        var out = [Float](repeating: 0, count: n)
        var hiss = Biquad(.bandpass, freq: 4500, q: 0.35, sampleRate: sr)
        var body = Biquad(.bandpass, freq: 1400, q: 0.5, sampleRate: sr)
        for i in 0..<n {
            let w = rng.bipolar()
            out[i] = 0.35 * level * hiss.process(w) + 0.25 * level * body.process(w)
        }
        // Individual drops.
        let drops = Int(Double(n) / sr * density)
        for _ in 0..<drops {
            let s0 = Int(rng.unit() * Double(n - 400))
            let f = rng.range(2200, 7000), amp = Float(pow(rng.unit(), 2.2)) * 0.8 * level
            let len = 360
            for k in 0..<len {
                let t = Double(k) / sr
                out[s0 + k] += amp * Float(sin(2 * .pi * f * t) * exp(-t / 0.0022))
            }
        }
        return out
    }
    private static func rain(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        rainBed(n, &rng, density: 260, level: 1)
    }
    private static func thunder(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        var out = rainBed(n, &rng, density: 170, level: 0.8)
        var rumbleSrc = brown(n, &rng)
        var lp1 = OnePole(cutoff: 140, sampleRate: sr), lp2 = OnePole(cutoff: 140, sampleRate: sr)
        for i in 0..<n { rumbleSrc[i] = lp2.lowpass(lp1.lowpass(rumbleSrc[i])) * 5 }
        var mod = [Float](repeating: 0, count: n)
        for t in [2.5, 10.5, 18.0, 24.5] {
            let s0 = Int(t * sr)
            let len = min(Int(9 * sr), n - s0)
            guard len > 0 else { continue }
            let wobble = rng.range(0.4, 0.9)
            for k in 0..<len {
                let x = Double(k) / sr
                let attack = min(1, x / 0.25)
                let env = attack * exp(-x / 3.2) * (0.75 + 0.25 * sin(2 * .pi * wobble * x + 1.3))
                mod[s0 + k] += Float(env)
            }
        }
        var crack = [Float](repeating: 0, count: n)
        for t in [2.45, 10.45, 18.0, 24.45] {
            DSP.addNoiseBurst(&crack, start: t, amp: 1.2, decay: 0.12, lowpass: 2500, highpass: 120, sampleRate: sr, rng: &rng)
        }
        for i in 0..<n { out[i] += rumbleSrc[i] * mod[i] * 3.2 + crack[i] * 0.8 }
        return out
    }
    private static func fire(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        var out = [Float](repeating: 0, count: n)
        var base = brown(n, &rng)
        var lp = OnePole(cutoff: 500, sampleRate: sr)
        for i in 0..<n {
            let flicker = 0.55 + 0.45 * Float(sin(2 * .pi * 0.31 * Double(i) / sr) * sin(2 * .pi * 0.13 * Double(i) / sr + 1))
            out[i] = lp.lowpass(base[i]) * 1.4 * flicker
        }
        base = []
        let crackles = Int(Double(n) / sr * 16)
        for _ in 0..<crackles {
            let big = rng.unit() > 0.93
            DSP.addNoiseBurst(&out, start: rng.unit() * (Double(n) / sr - 0.2), amp: Float(pow(rng.unit(), 2)) * (big ? 1.6 : 0.7) + 0.05,
                              decay: big ? 0.012 : rng.range(0.001, 0.005), lowpass: rng.range(2500, 7000), highpass: 600, sampleRate: sr, rng: &rng)
        }
        return out
    }
    private static func forest(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        var out = [Float](repeating: 0, count: n)
        var wind = Biquad(.lowpass, freq: 700, sampleRate: sr)
        var leaves = Biquad(.bandpass, freq: 3000, q: 0.4, sampleRate: sr)
        for i in 0..<n {
            let t = Double(i) / sr
            let gust = Float(0.5 + 0.5 * sin(2 * .pi * 0.09 * t) * sin(2 * .pi * 0.043 * t + 2))
            let w = rng.bipolar()
            out[i] = wind.process(w) * 1.6 * (0.3 + 0.7 * gust) + leaves.process(w) * 0.25 * gust * gust
        }
        let phrases = Int(Double(n) / sr * 0.55)
        for _ in 0..<phrases {
            var t = rng.unit() * (Double(n) / sr - 1)
            let base = rng.range(2400, 5200), count = Int(rng.range(2, 6)), amp = Float(rng.range(0.12, 0.35))
            let sweep = rng.range(-900, 1200), dur = rng.range(0.05, 0.13)
            for _ in 0..<count {
                let s0 = Int(t * sr), len = Int(dur * sr)
                if s0 + len >= n { break }
                var phase = 0.0
                for k in 0..<len {
                    let x = Double(k) / Double(len)
                    let f = base + sweep * x + 250 * sin(2 * .pi * 28 * x)
                    phase += 2 * .pi * f / sr
                    out[s0 + k] += amp * Float(sin(phase) * sin(.pi * x))
                }
                t += dur + rng.range(0.04, 0.09)
            }
        }
        return out
    }
    private static func ocean(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        var out = [Float](repeating: 0, count: n)
        var p = pink(n, &rng)
        var lp = Biquad(.lowpass, freq: 900, sampleRate: sr)
        var foam = Biquad(.highpass, freq: 2200, sampleRate: sr)
        let periods: [(Double, Double)] = [(8.3, 0), (11.7, 2.1)]
        for i in 0..<n {
            let t = Double(i) / sr
            var swell = 0.0
            for (period, ph) in periods {
                let s = (sin(2 * .pi * t / period + ph) + 1) / 2
                swell += 0.5 * s * s
            }
            let env = Float(0.2 + 0.8 * swell)
            let w = p[i]
            out[i] = lp.process(w) * 3.2 * env + foam.process(rng.bipolar()) * 0.35 * env * env * env
        }
        p = []
        return out
    }
    private static func cafe(_ n: Int, _ rng: inout SplitMix) -> [Float] {
        var out = [Float](repeating: 0, count: n)
        var rumble = Biquad(.lowpass, freq: 320, sampleRate: sr)
        for i in 0..<n { out[i] = rumble.process(rng.bipolar()) * 0.5 }
        for _ in 0..<7 {
            var f1 = Biquad(.bandpass, freq: rng.range(350, 700), q: 3, sampleRate: sr)
            var f2 = Biquad(.bandpass, freq: rng.range(1100, 2200), q: 3, sampleRate: sr)
            let syll = rng.range(3.5, 6.5), phrase = rng.range(0.15, 0.35), p1 = rng.range(0, 6), p2 = rng.range(0, 6)
            let level = Float(rng.range(0.5, 1))
            for i in 0..<n {
                let t = Double(i) / sr
                let a = max(0, sin(2 * .pi * phrase * t + p1))
                let s = max(0, sin(2 * .pi * syll * t + p2))
                let w = rng.bipolar()
                out[i] += (f1.process(w) + 0.6 * f2.process(w)) * Float(a * a * (0.4 + 0.6 * s)) * level * 0.9
            }
        }
        let clinks = Int(Double(n) / sr / 3.2)
        for _ in 0..<clinks {
            let t = rng.unit() * (Double(n) / sr - 0.6), f = rng.range(3000, 6200)
            DSP.addPartial(&out, start: t, freq: f, amp: Float(rng.range(0.1, 0.25)), decay: 0.05, attack: 0.0005, sampleRate: sr)
            DSP.addPartial(&out, start: t, freq: f * 1.51, amp: 0.08, decay: 0.03, attack: 0.0005, sampleRate: sr)
        }
        return out
    }
}
