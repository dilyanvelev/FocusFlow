import Foundation

public enum SessionMode: String, Codable, CaseIterable, Sendable {
    case focus, shortBreak, longBreak
    public var isBreak: Bool { self != .focus }
}

public enum WidgetSize: String, Codable, CaseIterable, Sendable {
    case mini, compact, full

    /// Content size in points.
    public var points: (width: Double, height: Double) {
        switch self {
        case .mini: return (145, 44)
        case .compact: return (240, 130)
        case .full: return (320, 380)
        }
    }
    public var next: WidgetSize {
        switch self {
        case .mini: return .compact
        case .compact: return .full
        case .full: return .mini
        }
    }
}

public enum ThemeMode: String, Codable, CaseIterable, Sendable { case system, light, dark }

public enum SoundKind: String, Codable, CaseIterable, Sendable { case notification, tick, ambient }

/// Sound identifiers are plain strings: a built-in id, "none", or "custom:<file name>".
public enum SoundCatalog {
    public static let none = "none"
    public static let customPrefix = "custom:"

    public static let notification = ["classicBell", "digitalAlarm", "softBell", "zenBell", "tibetanBowl",
                                      "crystalChime", "woodenKnock", "marimba", "minimalBeep", "meditationGong", "none"]
    public static let tick = ["mechanicalClock", "kitchenTimer", "metronome", "digitalTick", "none"]
    public static let ambient = ["rain", "thunderstorm", "fireplace", "forest", "ocean", "cafe",
                                 "whiteNoise", "brownNoise", "pinkNoise", "none"]

    public static func builtin(for kind: SoundKind) -> [String] {
        switch kind {
        case .notification: return notification
        case .tick: return tick
        case .ambient: return ambient
        }
    }
    public static func custom(_ fileName: String) -> String { customPrefix + fileName }
    public static func customFileName(of id: String) -> String? {
        id.hasPrefix(customPrefix) ? String(id.dropFirst(customPrefix.count)) : nil
    }
    public static func isBuiltin(_ id: String, kind: SoundKind) -> Bool { builtin(for: kind).contains(id) }
}

public enum HotkeyAction: String, Codable, CaseIterable, Sendable {
    case startPause, reset, skip, toggleVisibility, cycleSize
}

public extension KeyedDecodingContainer {
    /// Decodes a value or falls back to a default, so older saved settings keep loading.
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}

public func clampMinutes(_ value: Int) -> Int { min(180, max(1, value)) }
