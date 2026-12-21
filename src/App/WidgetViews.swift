import SwiftUI
import FocusFlowCore

struct WidgetRootView: View {
    @EnvironmentObject var vm: TimerViewModel
    @EnvironmentObject var store: SettingsStore
    @Environment(\.colorScheme) private var scheme

    private var size: WidgetSize { store.settings.appearance.size }
    private var palette: Palette { .forScheme(scheme) }

    var body: some View {
        ZStack {
            palette.background.opacity(scheme == .dark ? 0.62 : 0.55)
            Group {
                switch size {
                case .mini: MiniView().transition(.opacity)
                case .compact: CompactView().transition(.opacity)
                case .full: FullView().transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.22), value: size)
        }
        .foregroundStyle(palette.text)
        .environment(\.layoutDirection, .leftToRight)
        .ignoresSafeArea()
    }
}

private struct WidgetState {
    let snap: TimerViewModel.Snapshot
    let accent: Color
    var animated: Bool { snap.isRunning }
}

private extension View {
    func tabularTime() -> some View { self.monospacedDigit() }
}

// MARK: Mini — 145 x 44 capsule

struct MiniView: View {
    @EnvironmentObject var vm: TimerViewModel
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var actions: AppActions

    var body: some View {
        let s = vm.snapshot
        let accent = store.settings.appearance.color(for: s.mode)
        ZStack(alignment: .bottom) {
            HStack(spacing: 7) {
                Circle().fill(accent).frame(width: 8, height: 8)
                    .help(s.mode.title)
                Text(Fmt.clock(s.remainingSeconds))
                    .font(.system(size: 17, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .warnPulse(s.warning)
                Spacer(minLength: 0)
                if vm.isHovering {
                    HStack(spacing: 0) {
                        IconButton(symbol: "arrow.counterclockwise", help: L("action.reset"), size: 22, fontSize: 11) { vm.reset() }
                        IconButton(symbol: "forward.end.fill", help: L("action.skip"), size: 22, fontSize: 11) { vm.skip() }
                        IconButton(symbol: "arrow.up.left.and.arrow.down.right", help: L("action.expand"), size: 22, fontSize: 10) { actions.setSize(.compact) }
                    }
                    .transition(.opacity)
                }
                PlayButton(running: s.isRunning, accent: accent, size: 26) { vm.startPause() }
            }
            .padding(.horizontal, 10)
            LinearProgress(progress: s.progress, accent: accent, height: 2, animated: s.isRunning)
                .padding(.horizontal, 18).padding(.bottom, 3)
        }
        .animation(.easeOut(duration: 0.15), value: vm.isHovering)
    }
}

// MARK: Compact — 240 x 130

struct CompactView: View {
    @EnvironmentObject var vm: TimerViewModel
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var actions: AppActions
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = vm.snapshot
        let a = store.settings.appearance
        let accent = a.color(for: s.mode)
        let p = Palette.forScheme(scheme)
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(accent).frame(width: 7, height: 7)
                Text(s.mode.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.secondaryText).lineLimit(1)
                CycleDots(completed: s.completedInSet, total: s.cycles, accent: accent, currentIsFocus: s.mode == .focus && s.isRunning)
                    .padding(.leading, 2)
                Spacer(minLength: 0)
                IconButton(symbol: "arrow.down.right.and.arrow.up.left", help: L("action.shrink"), size: 22, fontSize: 10) { actions.setSize(.mini) }
                IconButton(symbol: "arrow.up.left.and.arrow.down.right", help: L("action.expand"), size: 22, fontSize: 10) { actions.setSize(.full) }
                IconButton(symbol: "gearshape", help: L("action.settings"), size: 22, fontSize: 11) { actions.openSettings(nil) }
            }
            Text(Fmt.clock(s.remainingSeconds))
                .font(.system(size: 38, weight: .semibold)).monospacedDigit()
                .warnPulse(s.warning)
                .frame(maxWidth: .infinity).frame(height: 44)
            LinearProgress(progress: s.progress, accent: accent, height: 3, animated: s.isRunning)
                .padding(.horizontal, 4)
            HStack(spacing: 22) {
                IconButton(symbol: "arrow.counterclockwise", help: L("action.reset"), size: 28, fontSize: 13) { vm.reset() }
                PlayButton(running: s.isRunning, accent: accent, size: 30) { vm.startPause() }
                IconButton(symbol: "forward.end.fill", help: L("action.skip"), size: 28, fontSize: 13) { vm.skip() }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 12).padding(.top, 9).padding(.bottom, 5)
    }
}

// MARK: Full — 320 x 380

struct FullView: View {
    @EnvironmentObject var vm: TimerViewModel
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var actions: AppActions
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = vm.snapshot
        let a = store.settings.appearance
        let accent = a.color(for: s.mode)
        let p = Palette.forScheme(scheme)
        let goal = Double(store.settings.dailyGoalMinutes * 60)
        ZStack {
            VStack(spacing: 8) {
                ModePicker(current: s.mode, appearance: a) { vm.setMode($0) }
                TaskMenu()
                ZStack {
                    RingProgress(progress: s.progress, accent: accent, lineWidth: 9, animated: s.isRunning)
                    VStack(spacing: 4) {
                        Text(Fmt.clock(s.remainingSeconds))
                            .font(.system(size: 42, weight: .semibold)).monospacedDigit()
                            .warnPulse(s.warning)
                        Text(s.mode.title).font(.system(size: 12, weight: .medium)).foregroundStyle(accent)
                        CycleDots(completed: s.completedInSet, total: s.cycles, accent: accent, currentIsFocus: s.mode == .focus && s.isRunning)
                        Text(L("cycle.label", min(s.completedInSet + 1, s.cycles), s.cycles))
                            .font(.system(size: 10)).foregroundStyle(p.secondaryText)
                    }
                }
                .frame(width: 148, height: 148)
                HStack(spacing: 14) {
                    IconButton(symbol: "minus", help: L("action.minus5"), size: 28, fontSize: 12) { vm.adjust(minutes: -5) }
                    IconButton(symbol: "arrow.counterclockwise", help: L("action.reset"), size: 32, fontSize: 14) { vm.reset() }
                    PlayButton(running: s.isRunning, accent: accent, size: 50) { vm.startPause() }
                    IconButton(symbol: "forward.end.fill", help: L("action.skip"), size: 32, fontSize: 14) { vm.skip() }
                    IconButton(symbol: "plus", help: L("action.plus5"), size: 28, fontSize: 12) { vm.adjust(minutes: 5) }
                }
                VStack(spacing: 4) {
                    HStack {
                        Label(L("stats.today.sessions", vm.todaySessions), systemImage: "checkmark.circle")
                        Spacer()
                        Label(Fmt.duration(vm.todayFocusSeconds), systemImage: "flame")
                    }
                    .font(.system(size: 11)).foregroundStyle(p.secondaryText)
                    LinearProgress(progress: min(1, vm.todayFocusSeconds / max(1, goal)), accent: a.color(for: .focus), height: 3, animated: false)
                        .help(L("stats.goal.progress", Int(vm.todayFocusSeconds / 60), store.settings.dailyGoalMinutes))
                }
                .padding(.horizontal, 6)
                HStack {
                    IconButton(symbol: "speaker.wave.2", help: L("widget.quickSound"), tint: vm.overlay == .sound ? accent : nil) {
                        vm.overlay = vm.overlay == .sound ? .none : .sound
                    }
                    IconButton(symbol: "slider.horizontal.3", help: L("widget.quickSettings"), tint: vm.overlay == .quickSettings ? accent : nil) {
                        vm.overlay = vm.overlay == .quickSettings ? .none : .quickSettings
                    }
                    Spacer()
                    IconButton(symbol: "arrow.down.right.and.arrow.up.left", help: L("action.shrink")) { actions.setSize(.compact) }
                    IconButton(symbol: "gearshape", help: L("action.settings")) { actions.openSettings(nil) }
                }
            }
            .padding(.horizontal, 16).padding(.top, 11).padding(.bottom, 8)

            if vm.overlay != .none {
                QuickPanel().transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: vm.overlay)
    }
}

/// "What am I working on": a menu of recent tasks (the widget never takes keyboard focus, so new names are typed in a dialog).
struct TaskMenu: View {
    @EnvironmentObject var vm: TimerViewModel
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var actions: AppActions
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let current = store.settings.currentTask
        let p = Palette.forScheme(scheme)
        Menu {
            ForEach(store.settings.recentTasks, id: \.self) { t in
                Button { vm.selectTask(t) } label: {
                    if t.caseInsensitiveCompare(current) == .orderedSame { Label(t, systemImage: "checkmark") } else { Text(t) }
                }
            }
            if !store.settings.recentTasks.isEmpty { Divider() }
            Button(L("task.new")) { actions.promptTask() }
            if !current.isEmpty { Button(L("task.none")) { vm.selectTask("") } }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "tag").font(.system(size: 10))
                Text(current.isEmpty ? L("task.placeholder") : current)
                    .font(.system(size: 11, weight: current.isEmpty ? .regular : .medium)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8))
            }
            .foregroundStyle(current.isEmpty ? p.secondaryText : p.text)
            .padding(.horizontal, 9).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(p.text.opacity(0.07)))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).buttonStyle(.plain)
        .help(L("task.help"))
    }
}

/// Sound mixer and basic settings that slide over the Full widget.
struct QuickPanel: View {
    @EnvironmentObject var vm: TimerViewModel
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var actions: AppActions
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.forScheme(scheme)
        VStack(spacing: 8) {
            HStack {
                Text(vm.overlay == .sound ? L("widget.quickSound") : L("widget.quickSettings"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                IconButton(symbol: "xmark", help: L("action.close"), size: 22, fontSize: 10) { vm.overlay = .none }
            }
            if vm.overlay == .sound { soundBody } else { settingsBody }
            Spacer(minLength: 0)
            Button(L("widget.allSettings")) {
                actions.openSettings(vm.overlay == .sound ? .sounds : .timer)
            }.controlSize(.small)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(p.background))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(p.border.opacity(0.7), lineWidth: 0.5))
        .padding(6)
    }

    private var soundBody: some View {
        let sb = $store.settings.sounds
        return VStack(spacing: 6) {
            VolumeRow(title: L("mixer.master"), symbol: "speaker.wave.3.fill", volume: sb.masterVolume, muted: sb.masterMuted, compact: true)
            VolumeRow(title: L("mixer.notifications"), symbol: "bell.fill", volume: sb.notificationVolume, muted: sb.notificationMuted, compact: true)
            VolumeRow(title: L("mixer.tick"), symbol: "metronome.fill", volume: sb.tickVolume, muted: sb.tickMuted, compact: true)
            VolumeRow(title: L("mixer.ambient"), symbol: "leaf.fill", volume: sb.ambientVolume, muted: sb.ambientMuted, compact: true)
            Divider().padding(.vertical, 2)
            LabeledRow(L("sounds.tick")) { SoundPicker(kind: .tick, selection: sb.tickSound, showPreview: false) }
            LabeledRow(L("sounds.ambient")) { SoundPicker(kind: .ambient, selection: sb.ambientSound, showPreview: false) }
        }
    }

    private var settingsBody: some View {
        let d = $store.settings.timer.durations
        let t = $store.settings.timer
        return VStack(spacing: 6) {
            LabeledRow(L("presets.title")) {
                Picker("", selection: Binding(
                    get: { store.settings.activePresetID ?? UUID() },
                    set: { id in if let p = store.settings.preset(id: id) { store.apply(preset: p) } })) {
                    ForEach(store.settings.allPresets) { Text($0.name).tag($0.id) }
                }.labelsHidden()
            }
            MinutesRow(title: L("timer.focus"), value: d.focus)
            MinutesRow(title: L("timer.shortBreak"), value: d.shortBreak)
            MinutesRow(title: L("timer.longBreak"), value: d.longBreak)
            SwitchRow(title: L("timer.autoBreaks"), isOn: t.autoStartBreaks)
            SwitchRow(title: L("timer.autoFocus"), isOn: t.autoStartFocus)
            SwitchRow(title: L("general.alwaysOnTop"), isOn: $store.settings.window.alwaysOnTop)
            SwitchRow(title: L("general.lock"), isOn: $store.settings.window.locked)
            HStack {
                Text(L("appearance.opacity")).font(.system(size: 11))
                Slider(value: $store.settings.appearance.opacity, in: 0.2...1).controlSize(.small)
                Text("\(Int(store.settings.appearance.opacity * 100))%").font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 11))
    }
}

struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }
}

struct LabeledRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        HStack { Text(title).font(.system(size: 11)); Spacer(); content }
    }
}

extension SoundPicker {
    init(kind: SoundKind, selection: Binding<String>, showPreview: Bool) {
        self.init(kind: kind, selection: selection, showPreview: showPreview, title: nil)
    }
}

/// Minutes stepper (1–180).
struct MinutesRow: View {
    let title: String
    @Binding var value: Int
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(L("unit.minutes", value)).monospacedDigit().foregroundStyle(.secondary)
            Stepper("", value: Binding(get: { value }, set: { value = clampMinutes($0) }), in: 1...180).labelsHidden().controlSize(.small)
        }
    }
}
