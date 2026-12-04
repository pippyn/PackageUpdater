import SwiftUI
import UpdaterCore

@MainActor
final class HistoryScreen: ObservableObject {
    static let step = 100
    @Published var query = "" { didSet { limit = Self.step } }
    @Published var showAll = false { didSet { limit = Self.step } }
    @Published var limit = step
    @Published var output: Output?

    struct Output: Identifiable {
        let id: String
        let lines: [(id: Int, line: LogLine)]
    }
}

struct HistoryView: View {
    @ObservedObject var model: AppModel
    @StateObject private var screen = HistoryScreen()

    var body: some View {
        let matches = History.filter(model.history, query: screen.query, showAll: screen.showAll)
        VStack(spacing: 0) {
            HStack {
                Toggle("Show all runs", isOn: $screen.showAll)
                    .toggleStyle(.switch).controlSize(.small)
                    .help("Include runs that changed nothing")
                Spacer()
                Text("\(matches.count) of \(model.history.count) runs").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
            if matches.isEmpty {
                ContentUnavailableView(
                    model.history.isEmpty ? "No updates yet" : screen.query.isEmpty ? "No changes yet" : "No matching runs",
                    systemImage: "clock",
                    description: Text(model.history.isEmpty ? "Finished runs appear here." : screen.query.isEmpty
                                      ? "Turn on Show all runs to see every run." : "Try another package name or date."))
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(matches.prefix(screen.limit)) { entry in card(entry) }
                        if matches.count > screen.limit {
                            Button("Load more (\(screen.limit) of \(matches.count))") { screen.limit += HistoryScreen.step }
                                .controlSize(.large)
                        }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 20)
                    .frame(maxWidth: 860)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .searchable(text: $screen.query, prompt: "Search package or date")
        .sheet(item: $screen.output) { output in
            VStack(spacing: 0) {
                OutputView(model: model, lines: output.lines, followsEnd: false)
                Divider()
                HStack {
                    Spacer()
                    Button("Close") { screen.output = nil }.keyboardShortcut(.cancelAction)
                }
                .padding(10)
            }
            .frame(width: 640, height: 500)
        }
    }

    private func card(_ entry: HistoryEntry) -> some View {
        let failed = entry.failed ?? []
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: !failed.isEmpty ? "xmark.circle.fill"
                      : entry.totalUpdated > 0 ? "checkmark.circle.fill" : "minus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(!failed.isEmpty ? Color.red : entry.totalUpdated > 0 ? .green : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.title(entry.date)).font(.headline)
                    Text("Took \(entry.duration)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Pill(text: "\(entry.totalUpdated) updated", color: entry.totalUpdated > 0 ? Theme.accent : .secondary)
                if let log = entry.log {
                    Button("Show output") { show(log) }.controlSize(.small)
                }
            }
            if !failed.isEmpty {
                Label("Failed: \(failed.map { ManagerStyle($0).title }.joined(separator: ", "))",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.red)
            }
            if !entry.packages.isEmpty {
                Divider()
                VStack(spacing: 6) {
                    ForEach(entry.packages, id: \.self) { package in row(package, entry) }
                }
            }
        }
        .textSelection(.enabled)
        .card()
    }

    private func row(_ package: String, _ entry: HistoryEntry) -> some View {
        let parts = package.split(separator: ":", maxSplits: 1).map(String.init)
        let versions = entry.versions[package] ?? []
        return HStack(spacing: 8) {
            if parts.count == 2 { ManagerBadge(id: parts[0], size: 18) }
            Text(parts.last ?? package).font(.callout)
            PackageInfoButton(model: model, package: PackageRef(key: package))
            Spacer()
            VersionChange(from: versions.first ?? "", to: versions.count > 1 ? versions[1] : "")
        }
    }

    /// "Thursday 3 December, 09:03" in the Mac's own language.
    private static func title(_ date: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd HH:mm"
        guard let value = parser.date(from: date) else { return date }
        return value.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
    }

    private func show(_ name: String) {
        let lines = model.runLog(name) ?? [LogLine(kind: .text, text: "The saved output is no longer there.")]
        screen.output = .init(id: name, lines: lines.enumerated().map { ($0.offset, $0.element) })
    }
}
