import Foundation
import Combine
import FocusFlowCore

/// Single source of truth for all user settings. Every change is saved automatically.
@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet { scheduleSave() }
    }
    private let defaults: UserDefaults
    private var saveWork: DispatchWorkItem?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var s = AppSettings.load(from: defaults)
        // Only without saved settings: an existing installation keeps its language.
        if defaults.data(forKey: AppSettings.defaultsKey) == nil { s.language = AppSettings.initialLanguage(preferred: Locale.preferredLanguages) }
        settings = s
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated { self.settings.save(to: self.defaults) }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
    func saveNow() {
        saveWork?.cancel()
        settings.save(to: defaults)
        defaults.synchronize()
    }

    // MARK: Presets

    /// Copies the preset's durations and sound settings into the live settings.
    func apply(preset: Preset) {
        settings.timer.durations = preset.durations.clamped()
        settings.sounds = preset.sounds
        settings.activePresetID = preset.id
    }
    @discardableResult
    func addPreset(name: String, from current: Bool = true) -> Preset {
        let p = Preset(name: name, durations: current ? settings.timer.durations : TimerDurations(),
                       sounds: current ? settings.sounds : SoundSettings())
        settings.customPresets.append(p)
        return p
    }
    func updatePreset(_ p: Preset) {
        guard let i = settings.customPresets.firstIndex(where: { $0.id == p.id }) else { return }
        var p = p
        p.durations = p.durations.clamped()
        settings.customPresets[i] = p
        if settings.activePresetID == p.id { apply(preset: p) }
    }
    func deletePreset(id: UUID) {
        settings.customPresets.removeAll { $0.id == id }
        if settings.activePresetID == id { settings.activePresetID = Preset.builtins[0].id }
    }
    func duplicate(_ p: Preset) -> Preset {
        let copy = Preset(name: p.name + " " + L("preset.copySuffix"), durations: p.durations, sounds: p.sounds)
        settings.customPresets.append(copy)
        return copy
    }
}
