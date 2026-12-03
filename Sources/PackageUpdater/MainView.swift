import SwiftUI

struct MainView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: Binding(get: { model.page }, set: { model.page = $0 ?? .dashboard })) { page in
                Label(page.rawValue, systemImage: page.symbol).tag(page)
            }
            .navigationSplitViewColumnWidth(170)
        } detail: {
            Group {
                switch model.page {
                case .dashboard: DashboardView(model: model)
                case .history: HistoryView(model: model)
                case .statistics: StatisticsView(statistics: model.statistics)
                case .schedule: ScheduleView(model: model)
                }
            }
            .navigationTitle(model.page.rawValue)
            .navigationSubtitle(model.statusText)
            .toolbar { RunButtons(model: model) }
        }
        .frame(minWidth: 940, minHeight: 520)
        // A scheduled or Terminal run may have finished since the last look
        .onChange(of: model.page) { model.reload() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.reload()
        }
    }
}

struct RunButtons: ToolbarContent {
    @ObservedObject var model: AppModel

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if model.isRunning {
                ProgressView().controlSize(.small)
                Button("Stop", systemImage: "stop.fill") { model.stop() }
                    .labelStyle(.titleAndIcon)
            } else {
                Button("Check", systemImage: "magnifyingglass") { model.start(check: true) }
                    .labelStyle(.titleAndIcon)
                    .help("Look for updates without installing anything")
                    .disabled(model.selected.isEmpty)
                Button("Run Updates", systemImage: "play.fill") { model.start(check: false) }
                    .labelStyle(.titleAndIcon)
                    .help("Install updates for the selected package managers")
                    .disabled(model.selected.isEmpty)
            }
        }
    }
}
