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
            .safeAreaInset(edge: .top) { brand }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            Group {
                switch model.page {
                case .dashboard: DashboardView(model: model)
                case .history: HistoryView(model: model)
                case .statistics: StatisticsView(model: model, statistics: model.statistics)
                case .schedule: ScheduleView(model: model).scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .pageBackground()
            .navigationTitle(model.page.rawValue)
            .navigationSubtitle(model.statusText)
            // The dashboard has its own, larger buttons
            .toolbar { if model.page != .dashboard { RunButtons(model: model) } }
        }
        .tint(Theme.accent)
        // Needed to bring the window back when the menu bar icon is hidden
        .onAppear { model.openWindow = { openWindow(id: "main") } }
        .frame(minWidth: 960, minHeight: 580)
        // A scheduled or Terminal run may have finished since the last look
        .onChange(of: model.page) { model.reload() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.reload()
        }
    }

    private var brand: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 0) {
                Text("Package").font(.headline)
                Text("Updater").font(.headline).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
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
