import SwiftUI

struct MainView: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: Binding(get: { model.page }, set: { model.page = $0 ?? .dashboard })) { page in
                Label(page.rawValue, systemImage: page.symbol)
                    .badge(page == .dashboard ? model.waitingCount : 0)
                    .padding(.vertical, 3)
                    .tag(page)
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            Group {
                switch model.page {
                case .dashboard: DashboardView(model: model)
                case .history: HistoryView(model: model)
                case .statistics: StatisticsView(statistics: model.statistics)
                case .schedule: ScheduleView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(model.page.rawValue)
            .navigationSubtitle(model.statusText)
            // The dashboard has its own, larger buttons
            .toolbar { if model.page != .dashboard { RunButtons(model: model) } }
        }
        // Needed to bring the window back when the menu bar icon is hidden
        .onAppear { model.openWindow = { openWindow(id: "main") } }
        .frame(minWidth: 960, minHeight: 580)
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
