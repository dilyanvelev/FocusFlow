import SwiftUI
import Charts
import AppKit
import FocusFlowCore

extension Fmt {
    static func date(_ d: Date, short: Bool = false) -> String {
        let c = Calendar.current.dateComponents([.day, .month, .year], from: d)
        return short ? String(format: "%02d-%02d", c.day ?? 0, c.month ?? 0)
                     : String(format: "%02d-%02d-%04d", c.day ?? 0, c.month ?? 0, c.year ?? 0)
    }
}

struct StatsSettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var vm: TimerViewModel
    @Environment(\.statsStore) private var stats
    @State private var range = 7
    @State private var confirmReset = false
    @State private var exportMessage: String?
    @State private var refresh = 0

    var body: some View {
        let now = Date()
        let goal = store.settings.dailyGoalMinutes
        SettingsPage(title: L("settings.section.stats")) {
            if let stats {
                let today = stats.stats(for: now), week = stats.weekTotal(containing: now), month = stats.monthTotal(containing: now)
                Section(L("stats.today")) {
                    HStack(spacing: 12) {
                        StatCard(title: L("stats.sessions"), value: "\(today.completedSessions)", symbol: "checkmark.circle", tint: .green)
                        StatCard(title: L("stats.focus"), value: Fmt.duration(today.focusSeconds), symbol: "flame", tint: Color(hex: store.settings.appearance.focusColor))
                        StatCard(title: L("stats.break"), value: Fmt.duration(today.breakSeconds), symbol: "cup.and.saucer", tint: Color(hex: store.settings.appearance.shortBreakColor))
                        StatCard(title: L("stats.streak"), value: L("unit.days", stats.streak(asOf: now)), symbol: "calendar.badge.checkmark", tint: .orange)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L("stats.goal"))
                            Spacer()
                            Text("\(Int(today.focusSeconds / 60)) / \(goal) \(L("unit.min"))").monospacedDigit().foregroundStyle(.secondary)
                        }
                        ProgressView(value: min(1, today.focusSeconds / 60 / Double(max(1, goal))))
                            .tint(Color(hex: store.settings.appearance.focusColor))
                        MinutesField(title: L("stats.goal.set"), value: $store.settings.dailyGoalMinutes, range: 5...1440, unit: L("unit.min"))
                    }
                }
                Section(L("stats.chart")) {
                    Picker("", selection: $range) {
                        Text(L("stats.range.week")).tag(7)
                        Text(L("stats.range.month")).tag(30)
                    }.pickerStyle(.segmented).labelsHidden()
                    let series = stats.series(days: range, endingAt: now)
                    Chart {
                        ForEach(series, id: \.date) { item in
                            BarMark(x: .value("Day", item.date, unit: .day), y: .value("Min", item.stats.focusSeconds / 60))
                                .foregroundStyle(Color(hex: store.settings.appearance.focusColor).gradient)
                                .cornerRadius(3)
                        }
                        RuleMark(y: .value("Goal", goal))
                            .foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .annotation(position: .top, alignment: .trailing) { Text(L("stats.goal")).font(.caption2).foregroundStyle(.secondary) }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: range == 7 ? 1 : 5)) { v in
                            AxisGridLine()
                            AxisValueLabel { if let d = v.as(Date.self) { Text(Fmt.date(d, short: true)).font(.caption2) } }
                        }
                    }
                    .chartYAxisLabel(L("unit.min"))
                    .frame(height: 190)
                    .accessibilityLabel(L("stats.chart"))
                }
                Section(L("stats.tasks")) {
                    let totals = stats.taskTotals(days: range, endingAt: now)
                    if totals.isEmpty || totals.allSatisfy({ $0.name == nil }) {
                        Text(L("stats.tasks.empty")).font(.callout).foregroundStyle(.secondary)
                    } else {
                        let top = Array(totals.prefix(10))
                        Chart(top, id: \.name) { item in
                            BarMark(x: .value("Min", item.seconds / 60), y: .value("Task", item.name ?? L("stats.tasks.none")))
                                .foregroundStyle(item.name == nil ? Color.gray.opacity(0.5) : Color(hex: store.settings.appearance.focusColor))
                                .cornerRadius(3)
                                .annotation(position: .trailing) { Text(Fmt.duration(item.seconds)).font(.caption2).foregroundStyle(.secondary) }
                        }
                        .chartYAxis { AxisMarks { _ in AxisValueLabel().font(.caption) } }
                        .chartXAxis(.hidden)
                        .frame(height: CGFloat(top.count) * 28 + 8)
                        .accessibilityLabel(L("stats.tasks"))
                    }
                }
                Section(L("stats.totals")) {
                    LabeledContent(L("stats.thisWeek")) { Text("\(Fmt.duration(week.focusSeconds)) · \(L("stats.today.sessions", week.completedSessions))") }
                    LabeledContent(L("stats.thisMonth")) { Text("\(Fmt.duration(month.focusSeconds)) · \(L("stats.today.sessions", month.completedSessions))") }
                }
                Section(L("stats.data")) {
                    HStack {
                        Button(L("stats.export"), action: { export(stats) })
                        Button(L("stats.exportTasks"), action: { export(stats, byTask: true) })
                        Button(L("stats.reset"), role: .destructive) { confirmReset = true }
                    }
                    if let exportMessage { Text(exportMessage).font(.caption).foregroundStyle(.secondary) }
                    if let e = stats.lastError { Text(e).font(.caption).foregroundStyle(.red) }
                }
            }
        }
        .id(refresh)
        .onReceive(vm.$todayFocusSeconds) { _ in refresh += 1 }
        .alert(L("stats.reset.title"), isPresented: $confirmReset) {
            Button(L("stats.reset"), role: .destructive) { stats?.reset(); vm.refreshToday(); refresh += 1 }
            Button(L("action.cancel"), role: .cancel) {}
        } message: { Text(L("stats.reset.message")) }
    }

    private func export(_ stats: StatsStore, byTask: Bool = false) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "FocusFlow \(byTask ? "tasks" : "stats") \(Fmt.date(Date())).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try (byTask ? stats.csvByTask() : stats.csv(dailyGoalMinutes: store.settings.dailyGoalMinutes)).write(to: url, atomically: true, encoding: .utf8)
            exportMessage = L("stats.export.done", url.lastPathComponent)
        } catch { exportMessage = L("stats.export.failed", error.localizedDescription) }
    }
}

private struct StatCard: View {
    let title: String, value: String, symbol: String, tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))
    }
}
