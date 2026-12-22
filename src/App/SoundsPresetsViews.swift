import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FocusFlowCore

/// Mixer + sound choices. Shared by the Sounds page and the preset editor.
struct SoundSettingsForm: View {
    @Binding var sounds: SoundSettings
    var body: some View {
        Section(L("mixer.title")) {
            VolumeRow(title: L("mixer.master"), symbol: "speaker.wave.3.fill", volume: $sounds.masterVolume, muted: $sounds.masterMuted)
            VolumeRow(title: L("mixer.notifications"), symbol: "bell.fill", volume: $sounds.notificationVolume, muted: $sounds.notificationMuted)
            VolumeRow(title: L("mixer.tick"), symbol: "metronome.fill", volume: $sounds.tickVolume, muted: $sounds.tickMuted)
            VolumeRow(title: L("mixer.ambient"), symbol: "leaf.fill", volume: $sounds.ambientVolume, muted: $sounds.ambientMuted)
            if sounds.ambient2Sound != SoundCatalog.none {
                VolumeRow(title: L("mixer.ambient2"), symbol: "leaf", volume: $sounds.ambient2Volume, muted: $sounds.ambient2Muted)
            }
            Text(L("mixer.note")).font(.caption).foregroundStyle(.secondary)
        }
        Section(L("sounds.notifications")) {
            LabeledContent(L("sounds.focusEnd")) { SoundPicker(kind: .notification, selection: $sounds.focusEndSound) }
            LabeledContent(L("sounds.shortEnd")) { SoundPicker(kind: .notification, selection: $sounds.shortBreakEndSound) }
            LabeledContent(L("sounds.longEnd")) { SoundPicker(kind: .notification, selection: $sounds.longBreakEndSound) }
        }
        Section(L("sounds.tick.title")) {
            LabeledContent(L("sounds.tick")) { SoundPicker(kind: .tick, selection: $sounds.tickSound) }
            Text(L("sounds.tick.hint")).font(.caption).foregroundStyle(.secondary)
        }
        Section(L("sounds.ambient.title")) {
            LabeledContent(L("sounds.ambient")) { SoundPicker(kind: .ambient, selection: $sounds.ambientSound) }
            LabeledContent(L("sounds.ambient2")) { SoundPicker(kind: .ambient2, selection: $sounds.ambient2Sound) }
            Text(L("sounds.ambient2.hint")).font(.caption).foregroundStyle(.secondary)
            Toggle(L("sounds.ambientInBreaks"), isOn: $sounds.ambientInBreaks)
        }
    }
}

struct SoundsSettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var library: CustomSoundLibrary
    @EnvironmentObject var actions: AppActions
    @State private var importError: String?

    var body: some View {
        SettingsPage(title: L("settings.section.sounds")) {
            SoundSettingsForm(sounds: $store.settings.sounds)
            Section(L("sounds.custom.title")) {
                if library.files.isEmpty {
                    Text(L("sounds.custom.empty")).foregroundStyle(.secondary)
                }
                ForEach(library.files, id: \.self) { f in
                    HStack {
                        Image(systemName: "music.note")
                        Text(f).lineLimit(1)
                        Spacer()
                        Button(role: .destructive) { remove(f) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).help(L("sounds.custom.remove"))
                    }
                }
                Button(L("sounds.custom.import"), action: importFiles)
                if let importError { Text(importError).font(.caption).foregroundStyle(.red) }
                if let m = actions.soundMessage { Text(m).font(.caption).foregroundStyle(.red) }
                Text(L("sounds.custom.hint")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func importFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.mp3, .wav, .mpeg4Audio]
        guard panel.runModal() == .OK else { return }
        var errors: [String] = []
        for url in panel.urls {
            do { _ = try library.importFile(at: url) } catch { errors.append(error.localizedDescription) }
        }
        importError = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    /// Removing a file that is in use falls back to silence for that slot.
    private func remove(_ file: String) {
        let id = SoundCatalog.custom(file)
        func fix(_ s: inout SoundSettings) {
            if s.focusEndSound == id { s.focusEndSound = SoundCatalog.none }
            if s.shortBreakEndSound == id { s.shortBreakEndSound = SoundCatalog.none }
            if s.longBreakEndSound == id { s.longBreakEndSound = SoundCatalog.none }
            if s.tickSound == id { s.tickSound = SoundCatalog.none }
            if s.ambientSound == id { s.ambientSound = SoundCatalog.none }
            if s.ambient2Sound == id { s.ambient2Sound = SoundCatalog.none }
        }
        fix(&store.settings.sounds)
        for i in store.settings.customPresets.indices { fix(&store.settings.customPresets[i].sounds) }
        library.remove(file)
    }
}

// MARK: Presets

struct PresetsSettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @State private var selection: UUID?
    @State private var confirmDelete = false
    @State private var newName = ""
    @State private var showingNew = false

    private var selected: Preset? { store.settings.preset(id: selection ?? store.settings.activePresetID) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: Binding(get: { selection ?? store.settings.activePresetID }, set: { selection = $0 })) {
                    Section(L("presets.builtin")) {
                        ForEach(Preset.builtins) { p in row(p) }
                    }
                    Section(L("presets.custom")) {
                        ForEach(store.settings.customPresets) { p in row(p) }
                    }
                }
                Divider()
                HStack {
                    Button { newName = L("presets.newName"); showingNew = true } label: { Label(L("presets.new"), systemImage: "plus") }
                    Spacer()
                }.padding(8)
            }
            .frame(width: 230)
            Divider()
            Group {
                if let p = selected { PresetDetail(preset: p, confirmDelete: $confirmDelete, onDeleted: { selection = nil }) }
                else { Text(L("presets.none")).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .alert(L("presets.new"), isPresented: $showingNew) {
            TextField(L("presets.name"), text: $newName)
            Button(L("action.create")) {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { selection = store.addPreset(name: name).id }
            }
            Button(L("action.cancel"), role: .cancel) {}
        } message: { Text(L("presets.new.message")) }
    }

    private func row(_ p: Preset) -> some View {
        HStack {
            Text(p.name)
            Spacer()
            if store.settings.activePresetID == p.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help(L("presets.active")) }
            Text("\(p.durations.focus)/\(p.durations.shortBreak)").font(.caption).foregroundStyle(.secondary)
        }.tag(p.id)
    }
}

private struct PresetDetail: View {
    let preset: Preset
    @Binding var confirmDelete: Bool
    var onDeleted: () -> Void
    @EnvironmentObject var store: SettingsStore

    var body: some View {
        let isCustom = !preset.isBuiltin
        let binding = Binding<Preset>(get: { store.settings.customPresets.first { $0.id == preset.id } ?? preset },
                                      set: { store.updatePreset($0) })
        VStack(spacing: 0) {
            HStack {
                if isCustom {
                    TextField(L("presets.name"), text: binding.name).textFieldStyle(.roundedBorder).font(.title3).frame(maxWidth: 280)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(preset.name).font(.title2.weight(.semibold)).lineLimit(1)
                        Text(L("presets.readonly")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
                Button(L("presets.apply")) { store.apply(preset: binding.wrappedValue) }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.settings.activePresetID == preset.id && store.settings.timer.durations == preset.durations && store.settings.sounds == preset.sounds)
                Button(L("presets.duplicate")) { _ = store.duplicate(preset) }
                if isCustom { Button(L("action.delete"), role: .destructive) { confirmDelete = true } }
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 8)
            Form {
                Section(L("timer.durations")) {
                    if isCustom {
                        MinutesField(title: L("timer.focus"), value: binding.durations.focus, unit: L("unit.min"))
                        MinutesField(title: L("timer.shortBreak"), value: binding.durations.shortBreak, unit: L("unit.min"))
                        MinutesField(title: L("timer.longBreak"), value: binding.durations.longBreak, unit: L("unit.min"))
                        MinutesField(title: L("timer.cycles"), value: binding.durations.cycles, range: 1...12)
                    } else {
                        LabeledContent(L("timer.focus"), value: L("unit.minutes", preset.durations.focus))
                        LabeledContent(L("timer.shortBreak"), value: L("unit.minutes", preset.durations.shortBreak))
                        LabeledContent(L("timer.longBreak"), value: L("unit.minutes", preset.durations.longBreak))
                        LabeledContent(L("timer.cycles"), value: "\(preset.durations.cycles)")
                    }
                }
                if isCustom { SoundSettingsForm(sounds: binding.sounds) }
                else { Section { Text(L("presets.builtin.hint")).font(.callout).foregroundStyle(.secondary) } }
            }.formStyle(.grouped)
        }
        .alert(L("presets.delete.title"), isPresented: $confirmDelete) {
            Button(L("action.delete"), role: .destructive) { store.deletePreset(id: preset.id); onDeleted() }
            Button(L("action.cancel"), role: .cancel) {}
        } message: { Text(L("presets.delete.message", preset.name)) }
    }
}
