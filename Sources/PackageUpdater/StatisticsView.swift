import Charts
import SwiftUI
import UpdaterCore

struct StatisticsView: View {
    let statistics: Statistics

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if statistics.runs == 0 {
                    Text("Statistics appear after the first run.").foregroundStyle(.secondary)
                } else {
                    tiles
                    Text("Based on \(statistics.runs) saved runs.").font(.caption).foregroundStyle(.secondary)
                    HStack(alignment: .top, spacing: 16) {
                        card("By package manager") { BarList(counts: statistics.byManager) }
                        card("Most updated") { BarList(counts: statistics.mostUpdated) }
                    }
                    HStack(alignment: .top, spacing: 16) {
                        card("Packages per day") {
                            CountChart(counts: statistics.timeline, unit: "packages") { String($0.suffix(5)) }
                        }
                        card("Packages by weekday") {
                            CountChart(counts: statistics.byWeekday, unit: "packages") { $0 }
                        }
                    }
                    card("Run duration, last 30 runs") {
                        CountChart(counts: statistics.durations, unit: "seconds", showsAxisLabels: false) {
                            String($0.prefix(16))
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var tiles: some View {
        let last = (statistics.lastUpdate ?? "–").split(separator: " ").map(String.init)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            tile("Packages updated", "\(statistics.packages)")
            tile("Last 7 days", "\(statistics.last7Days)", "packages")
            tile("Last 30 days", "\(statistics.last30Days)", "packages")
            tile("Runs", "\(statistics.runs)", "\(statistics.runsWithUpdates) with updates")
            tile("Per update run", statistics.averagePerUpdate.formatted(.number.precision(.fractionLength(0...1))),
                 "packages on average")
            tile("Last update", last.first ?? "–", last.count > 1 ? last[1] : "")
            tile("Typical run", Statistics.format(seconds: statistics.medianSeconds), "median")
            tile("Longest run", Statistics.format(seconds: statistics.longestSeconds))
            tile("Failed runs", "\(statistics.failedRuns)", "of \(statistics.trackedRuns) with failure tracking")
        }
    }

    private func tile(_ title: String, _ value: String, _ detail: String = "") -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title2.bold())
                Text(detail.isEmpty ? " " : detail).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }

    private func card(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        GroupBox(title) {
            content().padding(8).frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

/// Ranked counts as labelled horizontal bars; long package names stay readable.
struct BarList: View {
    let counts: [Statistics.Count]

    var body: some View {
        let most = max(counts.map(\.value).max() ?? 1, 1)
        VStack(spacing: 6) {
            if counts.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
            ForEach(counts) { count in
                HStack {
                    Text(count.label).lineLimit(1).truncationMode(.middle)
                        .frame(width: 150, alignment: .leading).help(count.label)
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 3).fill(.tint)
                            .frame(width: max(space.size.width * Double(count.value) / Double(most), 3))
                    }
                    .frame(height: 10)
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
                    .cornerRadius(3)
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
