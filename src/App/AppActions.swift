import Foundation
import FocusFlowCore

/// Closures the views call for things only the app controller can do.
@MainActor
final class AppActions: ObservableObject {
    var openSettings: (SettingsSection?) -> Void = { _ in }
    var setSize: (WidgetSize) -> Void = { _ in }
    var quit: () -> Void = {}
    /// Asks what I am working on in a small dialog (the widget itself never takes keyboard focus).
    var promptTask: () -> Void = {}
    /// Messages shown in Settings when macOS or the audio system refuses something.
    @Published var loginItemMessage: String?
    @Published var soundMessage: String?
    @Published var selectedSection: SettingsSection = .general
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, timer, sounds, appearance, hotkeys, presets, stats, about
    var id: String { rawValue }
    var title: String { L("settings.section.\(rawValue)") }
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .timer: return "timer"
        case .sounds: return "speaker.wave.2"
        case .appearance: return "paintpalette"
        case .hotkeys: return "command"
        case .presets: return "slider.horizontal.3"
        case .stats: return "chart.bar"
        case .about: return "info.circle"
        }
    }
}
