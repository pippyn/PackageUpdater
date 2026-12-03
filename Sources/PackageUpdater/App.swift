import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationWillFinishLaunching(_ notification: Notification) {
        Presence.applyDockIcon()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // For looking at both appearances in a test setup
        if let name = ProcessInfo.processInfo.environment["PU_APPEARANCE"] {
            NSApplication.shared.appearance = NSAppearance(named: name == "light" ? .aqua : .darkAqua)
        }
        LoginItem.agent.follow(app: Bundle.main.bundleURL)
        // SwiftUI may have reset this while it finished starting
        Presence.applyDockIcon()
        model.startBackgroundWork()
    }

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
    @AppStorage(Presence.menuIconKey) private var menuIcon = true

    var body: some Scene {
        Window("Package Updater", id: "main") {
            MainView(model: delegate.model)
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for a New Version…") {
                    delegate.model.show()
                    delegate.model.page = .schedule
                    delegate.model.updates.check()
                }
            }
        }

        MenuBarExtra(isInserted: Binding(get: { menuIcon }, set: { shown in
            menuIcon = shown
            Presence.applyDockIcon()
        })) {
            MenuContent(model: delegate.model)
        } label: {
            MenuIcon(model: delegate.model)
        }
    }
}

struct MenuIcon: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.isRunning ? "arrow.triangle.2.circlepath.circle.fill"
              : model.warnings.isEmpty ? "arrow.triangle.2.circlepath" : "exclamationmark.triangle")
            .onAppear { model.openWindow = { openWindow(id: "main") } }
        if model.waitingCount > 0 { Text("\(model.waitingCount)") }
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Text(model.statusText)
        Text(model.waitingCount == 1 ? "1 update waiting" : "\(model.waitingCount) updates waiting")
        if model.schedule.enabled, let next = model.schedule.next(after: Date()) {
            Text("Next run \(next.formatted(date: .abbreviated, time: .shortened))")
        }
        ForEach(model.warnings) { Text("⚠️ \($0.message)") }
        Divider()
        if model.isRunning {
            Button("Stop") { model.stop() }
        } else {
            Button("Check for Updates") { model.show(); model.start(check: true) }
            Button("Run Updates") { model.show(); model.start(check: false) }
        }
        Button("Open Package Updater") { model.show() }
        if let release = model.updates.available {
            if model.updates.manualReason == nil {
                Button("Install Version \(release.version) and Restart") { model.show(); model.updates.install() }
                    .disabled(model.isRunning || model.updates.installing)
            } else {
                Button("Get Version \(release.version)…") { model.updates.openDownload() }
            }
        }
        Divider()
        Button("Quit") { NSApplication.shared.terminate(nil) }
    }
}
