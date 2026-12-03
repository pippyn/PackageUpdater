import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    // Closing the window leaves the menu bar icon, and any run, going
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isRunning else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "An update is still running"
        alert.informativeText = "Quitting stops it, which can leave a package half installed."
        alert.addButton(withTitle: "Keep Running")
        alert.addButton(withTitle: "Stop and Quit")
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        model.stop()
        return .terminateNow
    }
}

@main
struct PackageUpdaterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Package Updater", id: "main") {
            DashboardView(model: delegate.model)
        }
        .defaultSize(width: 960, height: 620)

        MenuBarExtra {
            MenuContent(model: delegate.model)
        } label: {
            MenuIcon(model: delegate.model)
        }
    }
}

struct MenuIcon: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Image(systemName: model.isRunning ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
        if model.waitingCount > 0 { Text("\(model.waitingCount)") }
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.statusText)
        Text(model.waitingCount == 1 ? "1 update waiting" : "\(model.waitingCount) updates waiting")
        Divider()
        if model.isRunning {
            Button("Stop") { model.stop() }
        } else {
            Button("Check for Updates") { show(); model.start(check: true) }
            Button("Run Updates") { show(); model.start(check: false) }
        }
        Button("Open Package Updater") { show() }
        Divider()
        Button("Quit") { NSApplication.shared.terminate(nil) }
    }

    private func show() {
        openWindow(id: "main")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
