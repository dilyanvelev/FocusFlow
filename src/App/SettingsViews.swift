import SwiftUI
import AppKit
import Carbon.HIToolbox
import FocusFlowCore

struct SettingsRootView: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var actions: AppActions
    var body: some View {
        HStack(spacing: 0) {
            List(SettingsSection.allCases, selection: $actions.selectedSection) { s in
                Label(s.title, systemImage: s.symbol).tag(s)
            }
            .listStyle(.sidebar)
            .frame(width: 200)
            Divider()
            Group {
                switch actions.selectedSection {
                case .general: GeneralSettingsView()
                case .timer: TimerSettingsView()
                case .sounds: SoundsSettingsView()
                case .appearance: AppearanceSettingsView()
                case .hotkeys: HotkeySettingsView()
                case .presets: PresetsSettingsView()
                case .stats: StatsSettingsView()
                case .about: AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .id(store.settings.language)   // rebuild every text after a language change
    }
}

private struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title2.weight(.semibold))
            if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 4)
    }
}

/// Page scaffold: header + grouped form.
struct SettingsPage<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(title: title, subtitle: subtitle)
            Form { content }.formStyle(.grouped)
        }
    }
}

// MARK: General

struct GeneralSettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var actions: AppActions
    var body: some View {
        SettingsPage(title: L("settings.section.general")) {
            Section(L("general.window")) {
                Toggle(L("general.alwaysOnTop"), isOn: $store.settings.window.alwaysOnTop)
                Toggle(L("general.lock"), isOn: $store.settings.window.locked)
                Toggle(L("general.snap"), isOn: $store.settings.window.snapToEdges)
                Toggle(L("general.hideDock"), isOn: $store.settings.window.hideDockIcon)
                Text(L("general.window.hint")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("general.system")) {
                Toggle(L("general.launchAtLogin"), isOn: $store.settings.window.launchAtLogin)
                if let m = actions.loginItemMessage {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(m).font(.caption).foregroundStyle(.orange)
                        Button(L("general.login.openSettings")) {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                        }.controlSize(.small)
                    }
                }
                Toggle(L("general.notifications"), isOn: $store.settings.window.notificationsEnabled)
                Toggle(L("general.menubarTime"), isOn: $store.settings.appearance.showTimeInMenuBar)
            }
            Section(L("general.size")) {
                Picker(L("general.size"), selection: $store.settings.appearance.size) {
                    ForEach(WidgetSize.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            if L10n.availableLanguages.count > 1 {
                Section(L("general.language")) {
                    Picker(L("general.language"), selection: $store.settings.language) {
                        ForEach(L10n.availableLanguages, id: \.self) { code in
                            Text(Locale(identifier: code).localizedString(forLanguageCode: code)?.capitalized ?? code).tag(code)
                        }
                    }
                }
            }
        }
    }
}

// MARK: Timer

struct MinutesField: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int> = 1...180
    var unit: String? = nil
    var body: some View {
        let b = Binding(get: { value }, set: { value = min(range.upperBound, max(range.lowerBound, $0)) })
        HStack {
            Text(title)
            Spacer()
            TextField("", value: b, format: .number).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 60)
            if let unit { Text(unit).foregroundStyle(.secondary) }
            Stepper("", value: b, in: range).labelsHidden()
        }
    }
}

struct TimerSettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var vm: TimerViewModel
    var body: some View {
        SettingsPage(title: L("settings.section.timer"), subtitle: L("timer.subtitle")) {
            Section(L("timer.durations")) {
                MinutesField(title: L("timer.focus"), value: $store.settings.timer.durations.focus, unit: L("unit.min"))
                MinutesField(title: L("timer.shortBreak"), value: $store.settings.timer.durations.shortBreak, unit: L("unit.min"))
                MinutesField(title: L("timer.longBreak"), value: $store.settings.timer.durations.longBreak, unit: L("unit.min"))
                MinutesField(title: L("timer.cycles"), value: $store.settings.timer.durations.cycles, range: 1...12)
            }
            Section(L("timer.automation")) {
                Toggle(L("timer.autoBreaks"), isOn: $store.settings.timer.autoStartBreaks)
                Toggle(L("timer.autoFocus"), isOn: $store.settings.timer.autoStartFocus)
            }
            Section(L("timer.task")) {
                TextField(L("timer.task.field"), text: $store.settings.currentTask, prompt: Text(L("task.placeholder")))
                    .onSubmit { vm.selectTask(store.settings.currentTask) }
                Text(L("timer.task.hint")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("timer.task.list")) {
                if store.settings.recentTasks.isEmpty {
                    Text(L("timer.task.list.empty")).font(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(store.settings.recentTasks, id: \.self) { t in
                        HStack {
                            Image(systemName: "tag").foregroundStyle(.secondary)
                            Text(t).lineLimit(1)
                            Spacer()
                            Button(role: .destructive) { store.settings.forget(task: t) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).help(L("timer.task.remove"))
                                .accessibilityLabel(L("timer.task.remove"))
                        }
                    }
                    Button(L("timer.task.clear"), role: .destructive) { store.settings.forgetAllTasks() }
                }
                Text(L("timer.task.list.hint")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("timer.partial.section")) {
                Toggle(L("timer.partial"), isOn: $store.settings.timer.countPartialSessions)
                if store.settings.timer.countPartialSessions {
                    Stepper(value: $store.settings.timer.partialThresholdPercent, in: 50...95, step: 5) {
                        LabeledContent(L("timer.partial.threshold")) {
                            Text("\(store.settings.timer.partialThresholdPercent) %").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                Text(L("timer.partial.hint")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("timer.warn.section")) {
                Picker(L("timer.warn"), selection: $store.settings.timer.warnBeforeEndSeconds) {
                    ForEach(TimerSettings.warnChoices, id: \.self) { Text(L($0 == 0 ? "timer.warn.off" : "timer.warn.\($0)")).tag($0) }
                }
                if store.settings.timer.warnBeforeEndSeconds > 0 {
                    Toggle(L("timer.warnSound"), isOn: $store.settings.timer.warnSound)
                }
                Text(L("timer.warn.hint")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("timer.away.section")) {
                Toggle(L("timer.away"), isOn: $store.settings.timer.pauseWhenAway)
                Text(L("timer.away.hint")).font(.caption).foregroundStyle(.secondary)
                Text(L("timer.sleepNote")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Appearance

struct AppearanceSettingsView: View {
    @EnvironmentObject var store: SettingsStore
    private func colorBinding(_ keyPath: WritableKeyPath<AppearanceSettings, String>) -> Binding<Color> {
        Binding(get: { Color(hex: store.settings.appearance[keyPath: keyPath]) },
                set: { store.settings.appearance[keyPath: keyPath] = $0.hexString })
    }
    var body: some View {
        SettingsPage(title: L("settings.section.appearance")) {
            Section(L("appearance.theme")) {
                Picker(L("appearance.theme"), selection: $store.settings.appearance.theme) {
                    ForEach(ThemeMode.allCases, id: \.self) { Text(L("theme.\($0.rawValue)")).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
            Section(L("appearance.colors")) {
                ColorPicker(L("mode.focus"), selection: colorBinding(\.focusColor), supportsOpacity: false)
                ColorPicker(L("mode.shortBreak"), selection: colorBinding(\.shortBreakColor), supportsOpacity: false)
                ColorPicker(L("mode.longBreak"), selection: colorBinding(\.longBreakColor), supportsOpacity: false)
                Button(L("appearance.resetColors")) {
                    store.settings.appearance.focusColor = AppearanceSettings.defaultFocusColor
                    store.settings.appearance.shortBreakColor = AppearanceSettings.defaultShortBreakColor
                    store.settings.appearance.longBreakColor = AppearanceSettings.defaultLongBreakColor
                }
            }
            if LiquidGlass.isAvailable {
                Section(L("appearance.glass.section")) {
                    Toggle(L("appearance.glass"), isOn: $store.settings.appearance.liquidGlass)
                    if store.settings.appearance.liquidGlass {
                        HStack {
                            Text(L("appearance.glass.clear")).font(.caption).foregroundStyle(.secondary)
                            Slider(value: $store.settings.appearance.glassDensity, in: 0...1)
                            Text(L("appearance.glass.dense")).font(.caption).foregroundStyle(.secondary)
                            Text("\(Int((store.settings.appearance.glassDensity * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                        }
                        .accessibilityLabel(L("appearance.glass.density"))
                    }
                    Text(L("appearance.glass.hint")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section(L("appearance.opacity")) {
                HStack {
                    Slider(value: $store.settings.appearance.opacity, in: 0.2...1)
                    Text("\(Int((store.settings.appearance.opacity * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                Text(L("appearance.opacity.hint")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Hotkeys

struct HotkeySettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var hotkeys: HotkeyService
    var body: some View {
        SettingsPage(title: L("settings.section.hotkeys"), subtitle: L("hotkeys.subtitle")) {
            Section {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    HotkeyRow(action: action)
                }
            }
            Section {
                Toggle(L("hotkeys.mediaKey"), isOn: $store.settings.mediaKeyControlsTimer)
                Text(L("hotkeys.mediaKey.hint")).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button(L("hotkeys.resetAll")) { store.settings.hotkeys = HotkeyBinding.defaults() }
                Text(L("hotkeys.note")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct HotkeyRow: View {
    let action: HotkeyAction
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var hotkeys: HotkeyService
    var body: some View {
        let binding = Binding(get: { store.settings.hotkeys[action] ?? HotkeyBinding.defaults()[action]! },
                              set: { store.settings.hotkeys[action] = $0 })
        let status = hotkeys.statuses[action] ?? .disabled
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L("hotkey.\(action.rawValue)"))
                Spacer()
                KeyRecorder(binding: binding).frame(width: 130, height: 24)
                Toggle("", isOn: binding.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                Button { store.settings.hotkeys[action] = HotkeyBinding.defaults()[action] } label: {
                    Image(systemName: "arrow.uturn.backward")
                }.buttonStyle(.borderless).help(L("hotkeys.reset"))
            }
            if status == .taken { Text(L("hotkeys.taken")).font(.caption).foregroundStyle(.red) }
            if status == .duplicate { Text(L("hotkeys.duplicate")).font(.caption).foregroundStyle(.red) }
        }
    }
}

/// Click, then press the new combination. Esc cancels. At least one of ⌘ ⌥ ⌃ is required.
struct KeyRecorder: NSViewRepresentable {
    @Binding var binding: HotkeyBinding
    func makeNSView(context: Context) -> RecorderButton {
        let b = RecorderButton()
        b.onRecord = { context.coordinator.set($0) }
        return b
    }
    func updateNSView(_ v: RecorderButton, context: Context) {
        context.coordinator.parent = self
        v.onRecord = { context.coordinator.set($0) }
        v.display = binding.label
        v.dimmed = !binding.enabled
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator {
        var parent: KeyRecorder
        init(_ p: KeyRecorder) { parent = p }
        func set(_ b: HotkeyBinding) { var n = b; n.enabled = true; parent.binding = n }
    }
}

final class RecorderButton: NSButton {
    var onRecord: ((HotkeyBinding) -> Void)?
    var dimmed = false { didSet { alphaValue = dimmed ? 0.5 : 1 } }
    var display = "" { didSet { if !recording { title = display } } }
    private var recording = false { didSet { title = recording ? L("hotkeys.recording") : display } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        bezelStyle = .rounded; setButtonType(.momentaryPushIn)
        target = self; action = #selector(begin)
        setAccessibilityLabel(L("hotkeys.recorder"))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    @objc private func begin() { recording = true; window?.makeFirstResponder(self) }
    override func resignFirstResponder() -> Bool { recording = false; return super.resignFirstResponder() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if recording { keyDown(with: event); return true }
        return super.performKeyEquivalent(with: event)
    }
    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        if event.keyCode == UInt16(kVK_Escape) { recording = false; window?.makeFirstResponder(nil); return }
        let f = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard f.contains(.command) || f.contains(.option) || f.contains(.control) else { NSSound.beep(); return }
        var mods: UInt32 = 0
        var label = ""
        if f.contains(.control) { mods |= HotkeyBinding.control; label += "⌃" }
        if f.contains(.option) { mods |= HotkeyBinding.option; label += "⌥" }
        if f.contains(.shift) { mods |= HotkeyBinding.shift; label += "⇧" }
        if f.contains(.command) { mods |= HotkeyBinding.command; label += "⌘" }
        label += Self.keyName(event)
        recording = false
        window?.makeFirstResponder(nil)
        onRecord?(HotkeyBinding(keyCode: UInt32(event.keyCode), modifiers: mods, label: label))
    }
    private static func keyName(_ e: NSEvent) -> String {
        let special: [Int: String] = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_LeftArrow: "←",
            kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
            kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        if let s = special[Int(e.keyCode)] { return s }
        return (e.charactersIgnoringModifiers ?? "?").uppercased()
    }
}
extension HotkeyBinding { static var command: UInt32 { cmd } }

// MARK: About

@MainActor private func confirmUninstall() {
    let a = NSAlert()
    a.alertStyle = .warning
    a.messageText = L("uninstall.title")
    a.informativeText = L("uninstall.message")
    a.addButton(withTitle: L("uninstall.confirm"))
    a.addButton(withTitle: L("action.cancel"))
    guard a.runModal() == .alertFirstButtonReturn else { return }
    if let err = Uninstaller.uninstallEverything() {
        let e = NSAlert(); e.messageText = L("uninstall.failed"); e.informativeText = err; e.runModal()
    }
}

struct AboutView: View {
    var body: some View {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        ScrollView {
            VStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                Text("FocusFlow").font(.largeTitle.weight(.semibold))
                Text(L("about.version", version, build)).foregroundStyle(.secondary)
                Text(L("about.tagline")).multilineTextAlignment(.center).frame(maxWidth: 420)
                Divider().frame(width: 300)
                Button(role: .destructive) { confirmUninstall() } label: { Label(L("uninstall.button"), systemImage: "trash") }
                Text(L("uninstall.hint")).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                VStack(alignment: .leading, spacing: 6) {
                    Label(L("about.offline"), systemImage: "wifi.slash")
                    Label(L("about.sounds"), systemImage: "waveform")
                    Label(L("about.data"), systemImage: "internaldrive")
                    Label(L("about.signing"), systemImage: "checkmark.seal")
                }.font(.callout).foregroundStyle(.secondary).frame(maxWidth: 460, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("about.credits.title")).font(.caption.bold())
                    Text(L("about.credits")).font(.caption).textSelection(.enabled)
                }.foregroundStyle(.secondary).frame(maxWidth: 460, alignment: .leading)
            }.padding(24).frame(maxWidth: .infinity)
        }
    }
}
