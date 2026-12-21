import SwiftUI
import AppKit
import FocusFlowCore

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, opacity: 1)
    }
    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

/// Dark values follow the brief exactly; light values are the matching inverse palette.
struct Palette {
    let background: Color, secondary: Color, text: Color, secondaryText: Color, border: Color
    static let dark = Palette(background: Color(hex: "#18181B"), secondary: Color(hex: "#27272A"),
                              text: Color(hex: "#FAFAFA"), secondaryText: Color(hex: "#A1A1AA"), border: Color(hex: "#3F3F46"))
    static let light = Palette(background: Color(hex: "#FAFAFA"), secondary: Color(hex: "#F4F4F5"),
                               text: Color(hex: "#18181B"), secondaryText: Color(hex: "#71717A"), border: Color(hex: "#E4E4E7"))
    static func forScheme(_ s: ColorScheme) -> Palette { s == .dark ? .dark : .light }
}

extension AppearanceSettings {
    func color(for mode: SessionMode) -> Color { Color(hex: colorHex(for: mode)) }
}

extension ThemeMode {
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

extension SessionMode { var title: String { L("mode.\(rawValue)") } }
extension WidgetSize { var title: String { L("size.\(rawValue)") } }
