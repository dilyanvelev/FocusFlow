import Foundation
import AVFoundation
import FocusFlowCore

/// All sound output. Everything is mixed inside this app's own AVAudioEngine, so the system volume
/// and other apps are never touched. Graph:
///   voice players -> per-category bus mixer (volume/mute) -> main mixer (master volume/mute) -> output
@MainActor
final class AudioService: ObservableObject {
    /// "kind:id" of the sound currently being previewed (for the play/stop button state).
    @Published private(set) var previewing: String?
    var onError: ((String) -> Void)?

    private final class Voice {
        let player = AVAudioPlayerNode()
        var generation = 0
        var currentID: String?
        var fadeTimer: Timer?
        var stopWork: DispatchWorkItem?
        var tailFaded = false
    }

    private let engine = AVAudioEngine()
    private let library: CustomSoundLibrary
    private let monoFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    private var buses: [SoundKind: AVAudioMixerNode] = [:]
    private var voices: [SoundKind: Voice] = [:]
    private let previewVoice = Voice()
    private var settings = SoundSettings()
    private var bufferCache: [String: AVAudioPCMBuffer] = [:]
    private var desiredLoops: [SoundKind: String] = [:]
    private var idleStopWork: DispatchWorkItem?
    var isEngineRunning: Bool { engine.isRunning }
    static let fadeSeconds = 1.2

    init(library: CustomSoundLibrary) {
        self.library = library
        for kind in SoundKind.allCases {
            let bus = AVAudioMixerNode(), voice = Voice()
            engine.attach(bus); engine.attach(voice.player)
            engine.connect(voice.player, to: bus, format: monoFormat)
            engine.connect(bus, to: engine.mainMixerNode, format: stereoFormat)
            buses[kind] = bus; voices[kind] = voice
        }
        engine.attach(previewVoice.player)
        engine.connect(previewVoice.player, to: buses[.notification]!, format: monoFormat)
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resync() }
        }
    }

    // MARK: Mixer

    func apply(_ s: SoundSettings) {
        settings = s
        engine.mainMixerNode.outputVolume = Float(s.masterGain)
        for kind in SoundKind.allCases { buses[kind]?.outputVolume = Float(s.gain(kind)) }
        warmUp([s.focusEndSound, s.shortBreakEndSound, s.longBreakEndSound])
    }

    /// Read back the live mixer state (used by the self-test to prove the sliders reach the audio graph).
    func busVolume(_ kind: SoundKind) -> Float { buses[kind]?.outputVolume ?? -1 }
    var masterVolume: Float { engine.mainMixerNode.outputVolume }
    func isPlaying(_ kind: SoundKind) -> Bool { voices[kind]?.player.isPlaying ?? false }

    // MARK: Looping sounds (tick, ambient)

    /// Sets which loop should be audible. `nil` fades the loop out.
    func setLoop(_ kind: SoundKind, id: String?) {
        guard kind != .notification, let voice = voices[kind] else { return }
        let want = (id == nil || id == SoundCatalog.none) ? nil : id
        if want == voice.currentID && (want == nil || voice.player.isPlaying) { return }
        if let want { desiredLoops[kind] = want } else { desiredLoops[kind] = nil }
        if voice.currentID != nil {
            let next = want
            stop(voice, fadeOut: Self.fadeSeconds * 0.6) { [weak self] in
                guard let self, let next, self.desiredLoops[kind] == next else { return }
                self.start(voice, kind: kind, id: next, loop: true, fadeIn: Self.fadeSeconds)
            }
        } else if let want {
            start(voice, kind: kind, id: want, loop: true, fadeIn: Self.fadeSeconds)
        }
    }

    /// Current player volume of a loop (0...1), used by the self-test.
    func loopVolume(_ kind: SoundKind) -> Float { voices[kind]?.player.volume ?? -1 }

    /// The session is about to end: fades the looping sounds (tick, ambient) to silence over `duration`,
    /// so they are gone exactly when the end-of-session sound plays. Safe to call repeatedly.
    func beginTailFade(duration: Double) {
        for kind in [SoundKind.tick, .ambient, .ambient2] {
            guard let v = voices[kind], v.currentID != nil, v.player.isPlaying, !v.tailFaded else { continue }
            v.tailFaded = true
            fade(v, to: 0, duration: max(0.1, duration), completion: nil)
        }
    }
    /// The end is no longer near (time added, paused, next session started): brings the loops back.
    func endTailFade() {
        for kind in [SoundKind.tick, .ambient, .ambient2] {
            guard let v = voices[kind], v.tailFaded else { continue }
            v.tailFaded = false
            if v.currentID != nil, v.player.isPlaying { fade(v, to: 1, duration: Self.fadeSeconds, completion: nil) }
        }
    }

    // MARK: One-shot sounds

    func playNotification(_ id: String) {
        guard id != SoundCatalog.none, let voice = voices[.notification] else { return }
        voice.player.volume = 1
        start(voice, kind: .notification, id: id, loop: false, fadeIn: 0)
    }

    func togglePreview(_ kind: SoundKind, id: String) {
        let key = "\(kind.rawValue):\(id)"
        if previewing == key { stopPreview(); return }
        guard id != SoundCatalog.none else { return }
        stopPreview(immediately: true)
        previewing = key
        if let bus = buses[kind] {
            engine.disconnectNodeOutput(previewVoice.player)
            engine.connect(previewVoice.player, to: bus, format: monoFormat)
        }
        let seconds: Double = kind == .notification ? 14 : 6
        start(previewVoice, kind: kind, id: id, loop: kind != .notification, fadeIn: kind == .notification ? 0 : 0.3,
              autoStopAfter: seconds, previewKey: key)
    }
    func stopPreview(immediately: Bool = false) {
        guard previewing != nil || previewVoice.player.isPlaying else { return }
        previewing = nil
        stop(previewVoice, fadeOut: immediately ? 0 : 0.25, completion: nil)
    }

    // MARK: Engine plumbing

    private func start(_ voice: Voice, kind: SoundKind, id: String, loop: Bool, fadeIn: Double,
                       autoStopAfter: Double? = nil, previewKey: String? = nil) {
        voice.generation += 1
        let gen = voice.generation
        voice.currentID = id
        voice.tailFaded = false
        voice.stopWork?.cancel()
        idleStopWork?.cancel()

        let ready: (AVAudioFormat, (AVAudioPlayerNode) -> Void) -> Void = { [weak self] format, schedule in
            guard let self, voice.generation == gen else { return }
            guard self.ensureEngineRunning() else { return }
            let bus = self.buses[kind]!
            voice.player.stop()
            self.engine.disconnectNodeOutput(voice.player)
            self.engine.connect(voice.player, to: bus, format: format)
            voice.player.volume = fadeIn > 0 ? 0 : 1
            schedule(voice.player)
            voice.player.play()
            if fadeIn > 0 { self.fade(voice, to: 1, duration: fadeIn, completion: nil) }
            if let after = autoStopAfter {
                let work = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, voice.generation == gen else { return }
                        if previewKey != nil { self.previewing = nil }
                        self.stop(voice, fadeOut: 0.5, completion: nil)
                    }
                }
                voice.stopWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: work)
            }
        }

        if let fileName = SoundCatalog.customFileName(of: id) {
            guard library.exists(fileName), let probe = try? AVAudioFile(forReading: library.url(for: fileName)) else {
                voice.currentID = nil
                if previewKey != nil { previewing = nil }
                onError?(L("sounds.error.missingFile", fileName))
                return
            }
            let url = library.url(for: fileName)
            let completionKind: AVAudioPlayerNodeCompletionCallbackType = .dataConsumed
            ready(probe.processingFormat) { [weak self] player in
                func schedule() {
                    guard let f = try? AVAudioFile(forReading: url) else { return }
                    player.scheduleFile(f, at: nil, completionCallbackType: completionKind) { _ in
                        guard loop else { return }
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated {
                                guard let self, voice.generation == gen, voice.player.isPlaying else { return }
                                schedule()
                            }
                        }
                    }
                }
                schedule(); if loop { schedule() }
            }
            return
        }

        buffer(for: id) { [weak self] buf in
            guard let self, voice.generation == gen else { return }
            guard let buf else { voice.currentID = nil; if previewKey != nil { self.previewing = nil }; return }
            ready(self.monoFormat) { player in
                player.scheduleBuffer(buf, at: nil, options: loop ? .loops : [], completionHandler: nil)
            }
        }
    }

    private func stop(_ voice: Voice, fadeOut: Double, completion: (() -> Void)?) {
        voice.stopWork?.cancel()
        let gen = voice.generation + 1
        voice.generation = gen   // invalidates pending starts / file reschedules
        voice.currentID = nil
        voice.tailFaded = false
        let finish = { [weak self] in
            guard voice.generation == gen else { return }
            voice.player.stop()
            self?.scheduleIdleStop()
            completion?()
        }
        if fadeOut > 0, voice.player.isPlaying { fade(voice, to: 0, duration: fadeOut, completion: finish) }
        else { voice.fadeTimer?.invalidate(); finish() }
    }

    private func fade(_ voice: Voice, to target: Float, duration: Double, completion: (() -> Void)?) {
        voice.fadeTimer?.invalidate()
        let from = voice.player.volume, began = Date()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak voice] t in
            MainActor.assumeIsolated {
                guard let voice else { t.invalidate(); return }
                let p = min(1, Date().timeIntervalSince(began) / duration)
                let eased = Float(p * p * (3 - 2 * p))
                voice.player.volume = from + (target - from) * eased
                if p >= 1 { t.invalidate(); voice.fadeTimer = nil; completion?() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        voice.fadeTimer = timer
    }

    @discardableResult
    private func ensureEngineRunning() -> Bool {
        if engine.isRunning { return true }
        do { engine.prepare(); try engine.start(); return true }
        catch { onError?(L("sounds.error.engine", error.localizedDescription)); return false }
    }

    /// Stops the engine a few seconds after the last sound ends, so an idle app uses no audio resources.
    private func scheduleIdleStop() {
        idleStopWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let busy = self.voices.values.contains { $0.player.isPlaying } || self.previewVoice.player.isPlaying
                if !busy && self.engine.isRunning { self.engine.stop() }
            }
        }
        idleStopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    /// After a device change or wake from sleep: bring the wanted loops back.
    func resync() {
        for (kind, id) in desiredLoops {
            guard let voice = voices[kind], !voice.player.isPlaying else { continue }
            voice.currentID = nil
            start(voice, kind: kind, id: id, loop: true, fadeIn: 0.4)
        }
    }

    // MARK: Built-in sounds (recording or synthesis) and their cache

    private func warmUp(_ ids: [String]) {
        for id in ids where id != SoundCatalog.none && SoundCatalog.customFileName(of: id) == nil && bufferCache[id] == nil {
            buffer(for: id) { _ in }
        }
    }

    /// Samples of the bundled recording `Sounds/<id>.m4a` (mono, 44.1 kHz), or nil if this sound has none.
    nonisolated static func recording(_ id: String) -> [Float]? {
        guard let url = Bundle.main.url(forResource: id, withExtension: "m4a", subdirectory: "Sounds"),
              let file = try? AVAudioFile(forReading: url), file.length > 0,
              file.processingFormat.channelCount == 1, file.processingFormat.sampleRate == 44100,
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buf)) != nil, buf.frameLength > 0, let data = buf.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(buf.frameLength)))
    }

    private func buffer(for id: String, completion: @escaping (AVAudioPCMBuffer?) -> Void) {
        if let cached = bufferCache[id] { completion(cached); return }
        Task.detached(priority: .userInitiated) {
            let samples = Self.recording(id) ?? AudioSynth.render(id)?.samples
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard let samples else { completion(nil); return }
                let n = AVAudioFrameCount(samples.count)
                guard let buf = AVAudioPCMBuffer(pcmFormat: self.monoFormat, frameCapacity: n) else { completion(nil); return }
                buf.frameLength = n
                samples.withUnsafeBufferPointer { src in
                    buf.floatChannelData![0].update(from: src.baseAddress!, count: Int(n))
                }
                if SoundCatalog.ambient.contains(id) && samples.count > 44100 * 10 {
                    // Long ambient loops are about 20 MB each: keep only the newest one and those that should be playing.
                    let wanted = Set(self.desiredLoops.values)
                    for k in self.bufferCache.keys where SoundCatalog.ambient.contains(k) && k != id && !wanted.contains(k) { self.bufferCache[k] = nil }
                }
                self.bufferCache[id] = buf
                completion(buf)
            }
        }
    }

    func shutdown() {
        for v in voices.values { v.fadeTimer?.invalidate(); v.player.stop() }
        previewVoice.player.stop()
        engine.stop()
    }
}
