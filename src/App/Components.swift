import SwiftUI
import FocusFlowCore

struct HoverButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @State private var hover = false
    var size: CGFloat = 24
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: size, height: size)
            .background(Circle().fill(Palette.forScheme(scheme).text.opacity(configuration.isPressed ? 0.18 : hover ? 0.10 : 0)))
            .contentShape(Circle())
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 24
    var fontSize: CGFloat = 12
    var tint: Color? = nil
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: fontSize, weight: .medium))
                .foregroundStyle(tint ?? Palette.forScheme(scheme).secondaryText)
        }
        .buttonStyle(HoverButtonStyle(size: size))
        .help(help)
        .accessibilityLabel(help)
    }
}

struct PlayButton: View {
    let running: Bool
    let accent: Color
    var size: CGFloat = 28
    var filled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: running ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(filled ? Color.white : accent)
                .offset(x: running ? 0 : size * 0.03)
                .frame(width: size, height: size)
                .background(Circle().fill(filled ? accent : accent.opacity(0.16)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(running ? L("action.pause") : L("action.start"))
        .accessibilityLabel(running ? L("action.pause") : L("action.start"))
    }
}

struct LinearProgress: View {
    let progress: Double
    let accent: Color
    var height: CGFloat = 3
    var animated: Bool
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.forScheme(scheme).text.opacity(0.12))
                Capsule().fill(accent).frame(width: max(height, g.size.width * progress))
                    .opacity(progress > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .animation(animated ? nil : .easeInOut(duration: 0.25), value: progress)   // running: one cheap step per second, no 60 fps animation
    }
}

struct RingProgress: View {
    let progress: Double
    let accent: Color
    var lineWidth: CGFloat = 10
    var animated: Bool
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Circle().stroke(Palette.forScheme(scheme).text.opacity(0.10), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.0001, progress))
                .stroke(accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0 ? 1 : 0)
        }
        .animation(animated ? nil : .easeInOut(duration: 0.3), value: progress)
    }
}

struct CycleDots: View {
    let completed: Int
    let total: Int
    let accent: Color
    let currentIsFocus: Bool
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<min(total, 12), id: \.self) { i in
                Circle()
                    .fill(i < completed ? accent : Palette.forScheme(scheme).text.opacity(0.16))
                    .overlay(Circle().stroke(accent, lineWidth: currentIsFocus && i == completed ? 1.2 : 0))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L("cycle.accessibility", min(completed + 1, total), total))
    }
}

/// Segmented control for the three session modes.
struct ModePicker: View {
    let current: SessionMode
    let appearance: AppearanceSettings
    let select: (SessionMode) -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 2) {
            ForEach(SessionMode.allCases, id: \.self) { m in
                let on = m == current
                Button { select(m) } label: {
                    Text(m.title).font(.system(size: 10.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(on ? Color.white : Palette.forScheme(scheme).secondaryText)
                        .frame(maxWidth: .infinity).frame(height: 24)
                        .background(Capsule().fill(on ? appearance.color(for: m) : .clear))
                        .contentShape(Capsule())
                }.buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Palette.forScheme(scheme).text.opacity(0.07)))
        .animation(.easeInOut(duration: 0.18), value: current)
    }
}

/// One mixer channel: label, slider and its own mute button.
struct VolumeRow: View {
    let title: String
    let symbol: String
    @Binding var volume: Double
    @Binding var muted: Bool
    var compact = false
    var body: some View {
        HStack(spacing: 8) {
            Button { muted.toggle() } label: {
                Image(systemName: muted ? "speaker.slash.fill" : symbol)
                    .font(.system(size: 12)).frame(width: 18)
                    .foregroundStyle(muted ? Color.red.opacity(0.85) : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(muted ? L("mixer.unmute", title) : L("mixer.mute", title))
            .accessibilityLabel(muted ? L("mixer.unmute", title) : L("mixer.mute", title))
            Text(title).font(.system(size: compact ? 11 : 13)).frame(width: compact ? 68 : 120, alignment: .leading)
            Slider(value: $volume, in: 0...1).controlSize(compact ? .small : .regular).disabled(muted).opacity(muted ? 0.45 : 1)
            Text("\(Int((volume * 100).rounded()))%").font(.system(size: compact ? 10 : 12).monospacedDigit())
                .foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
        }
    }
}

/// Picker for a sound category including imported files, with an optional preview button.
struct SoundPicker: View {
    let kind: SoundKind
    @Binding var selection: String
    @EnvironmentObject var library: CustomSoundLibrary
    @EnvironmentObject var audio: AudioService
    var showPreview = true
    var title: String? = nil

    private var customIDs: [String] { library.files.map(SoundCatalog.custom) }
    private func name(_ id: String) -> String {
        if let f = SoundCatalog.customFileName(of: id) { return f }
        return L("sound.\(id)")
    }
    var body: some View {
        HStack(spacing: 6) {
            Picker(title ?? "", selection: $selection) {
                ForEach(SoundCatalog.builtin(for: kind).filter { $0 != SoundCatalog.none } + [SoundCatalog.none], id: \.self) {
                    Text(name($0)).tag($0)
                }
                if !customIDs.isEmpty { Divider() }
                ForEach(customIDs, id: \.self) { Text(name($0)).tag($0) }
                if SoundCatalog.customFileName(of: selection) != nil && !customIDs.contains(selection) {
                    Text(L("sounds.missing", name(selection))).tag(selection)
                }
            }
            .labelsHidden()
            if showPreview {
                let key = "\(kind.rawValue):\(selection)"
                Button { audio.togglePreview(kind, id: selection) } label: {
                    Image(systemName: audio.previewing == key ? "stop.fill" : "play.fill").frame(width: 14)
                }
                .disabled(selection == SoundCatalog.none)
                .help(audio.previewing == key ? L("sounds.preview.stop") : L("sounds.preview"))
                .accessibilityLabel(L("sounds.preview"))
            }
        }
    }
}

/// Gentle pulse used on the time display during the last seconds of a focus session.
struct WarnPulse: ViewModifier {
    let active: Bool
    @State private var dim = false
    func body(content: Content) -> some View {
        content
            .foregroundStyle(active ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.foreground))
            .opacity(dim ? 0.45 : 1)
            .animation(active ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .default, value: dim)
            .onAppear { dim = active }
            .onChange(of: active) { _, now in dim = now }
    }
}
extension View { func warnPulse(_ active: Bool) -> some View { modifier(WarnPulse(active: active)) } }
