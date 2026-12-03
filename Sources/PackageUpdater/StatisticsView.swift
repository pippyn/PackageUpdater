import Charts
import SwiftUI
import UpdaterCore

struct StatisticsView: View {
    let statistics: Statistics

    var body: some View {
        if statistics.runs == 0 {
            ContentUnavailableView("No statistics yet", systemImage: "chart.bar",
                                   description: Text("They appear after the first run."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    figures
                    HStack(alignment: .top, spacing: 16) {
                        panel("By package manager") { BarList(counts: statistics.byManager, label: { ManagerStyle($0).title }) }
                        panel("Most updated") { BarList(counts: statistics.mostUpdated) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 16) {
                        panel("Packages per day") {
                            CountChart(counts: statistics.timeline, unit: "packages") { String($0.suffix(5)) }
                        }
                        panel("Packages by weekday") {
                            CountChart(counts: statistics.byWeekday, unit: "packages") { $0 }
                        }
                    }
                    panel("Run duration, last 30 runs") {
                        CountChart(counts: statistics.durations, unit: "seconds", showsAxisLabels: false) {
                            String($0.prefix(16))
                        }
                    }
                    Text("Based on \(statistics.runs) saved runs.").font(.caption).foregroundStyle(.secondary)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var figures: some View {
        let rows: [(String, String)] = [
            ("Packages updated", "\(statistics.packages)"),
            ("Last 7 days", "\(statistics.last7Days)"),
            ("Last 30 days", "\(statistics.last30Days)"),
            ("Packages per update run",
             statistics.averagePerUpdate.formatted(.number.precision(.fractionLength(0...1)))),
            ("Runs", "\(statistics.runs), \(statistics.runsWithUpdates) with updates"),
            ("Last update", statistics.lastUpdate ?? "–"),
            ("Median run time", Statistics.format(seconds: statistics.medianSeconds)),
            ("Longest run", Statistics.format(seconds: statistics.longestSeconds)),
        ]
        return panel("Summary") {
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                ForEach(rows, id: \.0) { row in
                    GridRow {
                        Text(row.0).foregroundStyle(.secondary)
                        Text(row.1).monospacedDigit()
                    }
                }
                GridRow {
                    Text("Failed runs").foregroundStyle(.secondary)
                    Text("\(statistics.failedRuns) of \(statistics.trackedRuns) tracked").monospacedDigit()
                        .foregroundStyle(statistics.failedRuns > 0 ? Color.red : .primary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func panel(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: title)
            content()
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }
}

/// Ranked counts as labelled horizontal bars; long package names stay readable.
struct BarList: View {
    let counts: [Statistics.Count]
    var label: (String) -> String = { $0 }

    var body: some View {
        let most = max(counts.map(\.value).max() ?? 1, 1)
        VStack(spacing: 6) {
            if counts.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
            ForEach(counts) { count in
                HStack {
                    Text(label(count.label)).lineLimit(1).truncationMode(.middle)
                        .frame(width: 150, alignment: .leading).help(count.label)
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 2).fill(Color.accentColor)
                            .frame(width: max(space.size.width * Double(count.value) / Double(most), 3))
                    }
                    .frame(height: 8)
                    Text("\(count.value)").monospacedDigit().frame(width: 36, alignment: .trailing)
                }
            }
        }
    }
}

@MainActor
final class ChartSelection: ObservableObject {
    @Published var label: String?
}

/// A single-series bar chart that shows the value under the pointer.
struct CountChart: View {
    let counts: [Statistics.Count]
    let unit: String
    var showsAxisLabels = true
    let name: (String) -> String
    @StateObject private var selection = ChartSelection()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let chosen = counts.first { $0.label == selection.label }
            Text(chosen.map { "\(name($0.label)): \($0.value) \(unit)" } ?? "Point at a bar for its value")
                .font(.caption).foregroundStyle(.secondary)
            Chart(counts) { count in
                BarMark(x: .value("When", count.label), y: .value(unit, count.value))
                    .cornerRadius(2)
                    .foregroundStyle(Color.accentColor)
                    .opacity(chosen == nil || chosen == count ? 1 : 0.45)
            }
            .chartXAxis {
                if showsAxisLabels {
                    // Only as many labels as fit without overlapping
                    let every = max(counts.count / 7, 1)
                    AxisMarks(values: counts.indices.filter { $0 % every == every / 2 }.map { counts[$0].label }) { value in
                        AxisValueLabel { Text(name(value.as(String.self) ?? "")) }
                    }
                }
            }
            .chartXSelection(value: $selection.label)
            .frame(height: 180)
        }
    }
}
