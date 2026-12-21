import Foundation

/// Deterministic random numbers so generated sounds are reproducible.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// Uniform in -1...1.
    mutating func bipolar() -> Float { Float(Double(next() >> 11) / Double(1 << 53)) * 2 - 1 }
    /// Uniform in 0..<1.
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func range(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * unit() }
}

/// RBJ biquad filter.
struct Biquad {
    private var b0 = 0.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
    enum Kind { case lowpass, highpass, bandpass }
    init(_ kind: Kind, freq: Double, q: Double = 0.707, sampleRate: Double) {
        let w = 2 * Double.pi * min(freq, sampleRate * 0.45) / sampleRate
        let alpha = sin(w) / (2 * q), cw = cos(w)
        var a0 = 1.0
        switch kind {
        case .lowpass: b0 = (1 - cw) / 2; b1 = 1 - cw; b2 = (1 - cw) / 2
        case .highpass: b0 = (1 + cw) / 2; b1 = -(1 + cw); b2 = (1 + cw) / 2
        case .bandpass: b0 = alpha; b1 = 0; b2 = -alpha
        }
        a0 = 1 + alpha; a1 = -2 * cw; a2 = 1 - alpha
        b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0
    }
    mutating func process(_ x: Float) -> Float {
        let xd = Double(x)
        let y = b0 * xd + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = xd; y2 = y1; y1 = y
        return Float(y)
    }
}

struct OnePole {
    private var y: Float = 0
    private let a: Float
    init(cutoff: Double, sampleRate: Double) { a = Float(1 - exp(-2 * Double.pi * cutoff / sampleRate)) }
    mutating func lowpass(_ x: Float) -> Float { y += a * (x - y); return y }
}

enum DSP {
    static func rms(_ s: [Float]) -> Float {
        guard !s.isEmpty else { return 0 }
        var acc = 0.0
        for v in s { acc += Double(v * v) }
        return Float((acc / Double(s.count)).squareRoot())
    }
    static func peak(_ s: [Float]) -> Float { s.reduce(0) { max($0, abs($1)) } }

    static func normalizePeak(_ s: inout [Float], to target: Float) {
        let p = peak(s)
        guard p > 1e-9 else { return }
        let g = target / p
        for i in s.indices { s[i] *= g }
    }
    /// Scales to a target RMS and softly limits peaks.
    static func normalizeRMS(_ s: inout [Float], to target: Float) {
        let r = rms(s)
        guard r > 1e-9 else { return }
        let g = target / r
        for i in s.indices { s[i] = tanhf(s[i] * g) }
    }
    /// Scales to a target RMS without any nonlinearity (keeps very dark spectra clean); only reduces gain if peaks would clip.
    static func normalizeRMSLinear(_ s: inout [Float], to target: Float, peakLimit: Float = 0.95) {
        let r = rms(s), p = peak(s)
        guard r > 1e-9, p > 1e-9 else { return }
        let g = min(target / r, peakLimit / p)
        for i in s.indices { s[i] *= g }
    }
    /// Makes a seamless loop: `samples` holds `length + fade` samples; the tail is cross-faded into the head.
    static func makeLoop(_ samples: [Float], length: Int, fade: Int) -> [Float] {
        precondition(samples.count >= length + fade)
        var out = Array(samples[0..<length])
        for i in 0..<fade {
            let w = Float(i) / Float(fade) * Float.pi / 2
            out[i] = samples[i] * sinf(w) + samples[length + i] * cosf(w)
        }
        return out
    }
    static func addPartial(_ buf: inout [Float], start: Double, freq: Double, amp: Float, decay: Double,
                           attack: Double = 0.003, sampleRate: Double, duration: Double? = nil, phase: Double = 0) {
        let s0 = Int(start * sampleRate)
        let dur = duration ?? min(decay * 7, Double(buf.count - s0) / sampleRate)
        let n = min(Int(dur * sampleRate), buf.count - s0)
        guard n > 0, s0 >= 0 else { return }
        let w = 2 * Double.pi * freq / sampleRate
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let env = (1 - exp(-t / attack)) * exp(-t / decay)
            buf[s0 + i] += amp * Float(env * sin(w * Double(i) + phase))
        }
    }
    static func addNoiseBurst(_ buf: inout [Float], start: Double, amp: Float, decay: Double, lowpass: Double?, highpass: Double? = nil,
                              sampleRate: Double, rng: inout SplitMix) {
        let s0 = Int(start * sampleRate)
        let n = min(Int(decay * 8 * sampleRate), buf.count - s0)
        guard n > 0, s0 >= 0 else { return }
        var lp = lowpass.map { OnePole(cutoff: $0, sampleRate: sampleRate) }
        var hp = highpass.map { Biquad(.highpass, freq: $0, sampleRate: sampleRate) }
        for i in 0..<n {
            let t = Double(i) / sampleRate
            var v = rng.bipolar()
            if lp != nil { v = lp!.lowpass(v) }
            if hp != nil { v = hp!.process(v) }
            buf[s0 + i] += amp * v * Float(exp(-t / decay))
        }
    }
}
