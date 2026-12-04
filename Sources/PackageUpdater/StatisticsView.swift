import Charts
import SwiftUI
import UpdaterCore

struct StatisticsView: View {
    let model: AppModel
    let statistics: Statistics

    var body: some View {
        if statistics.runs == 0 {
            ContentUnavailableView("No statistics yet", systemImage: "chart.bar",
                                   description: Text("They appear after the first run."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    tiles
                    HStack(alignment: .top, spacing: 16) {
                        panel("By package manager") { BarList(counts: statistics.byManager, label: { ManagerStyle($0).title }) }
                        panel("Most updated") { BarList(counts: statistics.mostUpdated, packagesOf: model) }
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

    private var tiles: some View {
        let last = (statistics.lastUpdate ?? "–").split(separator: " ").map(String.init)
        // Nine tiles, so three columns leave no tile on its own row
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            tile("shippingbox.fill", "Packages updated", "\(statistics.packages)")
            tile("calendar", "Last 7 days", "\(statistics.last7Days)", "packages")
            tile("calendar.badge.clock", "Last 30 days", "\(statistics.last30Days)", "packages")
            tile("play.circle.fill", "Runs", "\(statistics.runs)", "\(statistics.runsWithUpdates) with updates")
            tile("divide.circle.fill", "Per update run",
                 statistics.averagePerUpdate.formatted(.number.precision(.fractionLength(0...1))), "packages on average")
            tile("clock.arrow.circlepath", "Last update", last.first ?? "–", last.count > 1 ? last[1] : "")
            tile("timer", "Typical run", Statistics.format(seconds: statistics.medianSeconds), "median")
            tile("hourglass", "Longest run", Statistics.format(seconds: statistics.longestSeconds))
            tile("exclamationmark.triangle.fill", "Failed runs", "\(statistics.failedRuns)",
                 "of \(statistics.trackedRuns) tracked runs", statistics.failedRuns > 0 ? .red : Theme.accent)
        }
    }

    private func tile(_ symbol: String, _ title: String, _ value: String, _ detail: String = "",
                      _ color: Color = Theme.accent) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.caption.weight(.medium))
            Text(value).font(.system(size: 26, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail.isEmpty ? " " : detail).font(.caption).foregroundStyle(.secondary)
        }
        .card(padding: 14)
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
    /// Set when the labels are "manager:name" packages, so each gets an info button
    var packagesOf: AppModel?

    var body: some View {
        let most = max(counts.map(\.value).max() ?? 1, 1)
        VStack(spacing: 6) {
            if counts.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
            ForEach(counts) { count in
                HStack {
                    Text(label(count.label)).lineLimit(1).truncationMode(.middle)
                        .frame(width: 150, alignment: .leading).help(count.label)
                    if let packagesOf { PackageInfoButton(model: packagesOf, package: PackageRef(key: count.label)) }
                    GeometryReader { space in
                        Capsule().fill(Theme.gradient)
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
                    .cornerRadius(4)
                    .foregroundStyle(Theme.accent.gradient)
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
