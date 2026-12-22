import Foundation

/// Minimal runtime localization. Strings live in Resources/<lang>.lproj/Localizable.strings.
/// To add a language: create Resources/<lang>.lproj/Localizable.strings with the same keys; it appears in
/// the language picker automatically (see `availableLanguages`).
enum L10n {
    static let fallback = "bg"
    private(set) static var language = fallback
    private static var table: [String: String] = load(fallback)
    private static var fallbackTable: [String: String] = load(fallback)

    static var availableLanguages: [String] {
        let dirs = (try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.resourcePath ?? "")) ?? []
        return dirs.filter { $0.hasSuffix(".lproj") && $0 != "Base.lproj" }.map { String($0.dropLast(6)) }.sorted()
    }

    static func setLanguage(_ code: String) {
        guard code != language else { return }
        language = code
        table = load(code)
    }

    private static func load(_ code: String) -> [String: String] {
        guard let path = Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: code),
              let dict = NSDictionary(contentsOfFile: path) as? [String: String] else { return [:] }
        return dict
    }

    static func string(_ key: String) -> String { table[key] ?? fallbackTable[key] ?? key }
}

func L(_ key: String) -> String { L10n.string(key) }
func L(_ key: String, _ args: CVarArg...) -> String { String(format: L10n.string(key), arguments: args) }

enum Fmt {
    /// mm:ss, or h:mm:ss for an hour or more.
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
    /// "1 ч 15 мин" style duration.
    static func duration(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        if m >= 60 { return m % 60 == 0 ? L("unit.hours", m / 60) : L("unit.hoursMinutes", m / 60, m % 60) }
        return L("unit.minutes", m)
    }
}
