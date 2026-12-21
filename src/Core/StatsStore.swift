import Foundation

public struct DayStats: Codable, Equatable, Sendable {
    public var focusSeconds: Double = 0
    public var breakSeconds: Double = 0
    public var completedSessions: Int = 0
    public init() {}
}

/// Local, file-backed statistics (one aggregate per calendar day). Plain JSON, no external dependencies.
public final class StatsStore {
    public private(set) var days: [String: DayStats] = [:]
    private let fileURL: URL?
    private var calendar: Calendar
    public private(set) var lastError: String?

    public init(fileURL: URL?, calendar: Calendar = .current) {
        self.fileURL = fileURL
        self.calendar = calendar
        load()
    }

    public static func defaultFileURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("FocusFlow", isDirectory: true).appendingPathComponent("stats.json")
    }

    // Internal key uses yyyy-MM-dd so it sorts lexicographically.
    func key(for date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public func record(_ r: SessionRecord) {
        var d = days[key(for: r.endedAt)] ?? DayStats()
        if r.mode == .focus {
            d.focusSeconds += r.seconds
            if r.completed { d.completedSessions += 1 }
        } else {
            d.breakSeconds += r.seconds
        }
        days[key(for: r.endedAt)] = d
        save()
    }

    public func stats(for date: Date) -> DayStats { days[key(for: date)] ?? DayStats() }

    /// Oldest first, ending at the day of `now`.
    public func series(days n: Int, endingAt now: Date) -> [(date: Date, stats: DayStats)] {
        let today = calendar.startOfDay(for: now)
        return (0..<n).reversed().compactMap { offset in
            guard let d = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return (d, stats(for: d))
        }
    }

    public func total(from start: Date, to end: Date) -> DayStats {
        var t = DayStats()
        var d = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        while d <= last {
            let s = stats(for: d)
            t.focusSeconds += s.focusSeconds; t.breakSeconds += s.breakSeconds; t.completedSessions += s.completedSessions
            guard let n = calendar.date(byAdding: .day, value: 1, to: d) else { break }
            d = n
        }
        return t
    }
    /// Current calendar week (locale's first weekday) up to and including today.
    public func weekTotal(containing now: Date) -> DayStats {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        return total(from: start, to: now)
    }
    public func monthTotal(containing now: Date) -> DayStats {
        let start = calendar.dateInterval(of: .month, for: now)?.start ?? now
        return total(from: start, to: now)
    }

    /// Consecutive days (ending today, or yesterday if today has no focus yet) with at least a minute of focus.
    public func streak(asOf now: Date) -> Int {
        var day = calendar.startOfDay(for: now)
        func active(_ d: Date) -> Bool { stats(for: d).focusSeconds >= 60 }
        if !active(day) {
            guard let y = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = y
        }
        var count = 0
        while active(day) {
            count += 1
            guard let p = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = p
        }
        return count
    }

    /// CSV with DD-MM-YYYY dates, oldest day first.
    public func csv(dailyGoalMinutes: Int) -> String {
        var lines = ["date,focus_minutes,break_minutes,completed_sessions,goal_reached"]
        for k in days.keys.sorted() {
            guard let d = days[k] else { continue }
            let p = k.split(separator: "-")
            let date = p.count == 3 ? "\(p[2])-\(p[1])-\(p[0])" : k
            let focus = (d.focusSeconds / 60 * 10).rounded() / 10
            let brk = (d.breakSeconds / 60 * 10).rounded() / 10
            lines.append("\(date),\(focus),\(brk),\(d.completedSessions),\(d.focusSeconds / 60 >= Double(dailyGoalMinutes) ? "yes" : "no")")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public func reset() { days = [:]; save() }

    private func load() {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return }
        do { days = try JSONDecoder().decode([String: DayStats].self, from: data) }
        catch { lastError = "Stats file unreadable: \(error.localizedDescription)" }
    }
    private func save() {
        guard let url = fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(days).write(to: url, options: .atomic)
            lastError = nil
        } catch { lastError = "Stats not saved: \(error.localizedDescription)" }
    }
}
