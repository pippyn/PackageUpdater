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
        List {
            if matches.isEmpty {
                Text(model.history.isEmpty ? "No updates yet." : screen.query.isEmpty
                     ? "No run has changed anything yet. Turn on Show all to see every run." : "No matching runs.")
                    .foregroundStyle(.secondary)
            }
            ForEach(matches.prefix(screen.limit)) { entry in
                row(entry)
            }
            if matches.count > screen.limit {
                Button("Load more (\(screen.limit) of \(matches.count))") { screen.limit += HistoryScreen.step }
            }
        }
        .searchable(text: $screen.query, prompt: "Search package or date")
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Toggle("Show all runs", isOn: $screen.showAll)
                    .toggleStyle(.switch).controlSize(.small)
                    .help("Include runs that changed nothing")
                Spacer()
                Text("\(matches.count) of \(model.history.count) runs").foregroundStyle(.secondary)
            }
            .padding(.horizontal).padding(.vertical, 8)
            .background(.bar)
        }
        .sheet(item: $screen.output) { output in
            VStack(spacing: 0) {
                OutputView(lines: output.lines, followsEnd: false)
                Divider()
                HStack {
                    Spacer()
                    Button("Close") { screen.output = nil }.keyboardShortcut(.cancelAction)
                }
                .padding(10)
            }
            .frame(width: 620, height: 480)
        }
    }

    private func row(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.date).font(.headline)
                Text(entry.duration).foregroundStyle(.secondary)
                Spacer()
                Text("\(entry.totalUpdated) updated")
                    .foregroundStyle(entry.totalUpdated > 0 ? .primary : .secondary)
                if let log = entry.log {
                    Button("Show output") { show(log) }.controlSize(.small)
                }
            }
            if let failed = entry.failed, !failed.isEmpty {
                Label("Failed: \(failed.joined(separator: ", "))", systemImage: "xmark.octagon")
                    .foregroundStyle(.red)
            }
            ForEach(entry.packages, id: \.self) { package in
                HStack {
                    Text(package)
                    Spacer()
                    Text(entry.versionText(for: package)).foregroundStyle(.secondary)
                }
                .font(.callout.monospaced())
            }
        }
        .padding(.vertical, 6)
        .textSelection(.enabled)
    }

    private func show(_ name: String) {
        let lines = model.runLog(name) ?? [LogLine(kind: .text, text: "The saved output is no longer there.")]
        screen.output = .init(id: name, lines: lines.enumerated().map { ($0.offset, $0.element) })
    }
}
