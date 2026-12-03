import AppKit
import SwiftUI

/// Where the app shows itself. One of the two icons always stays, so there is
/// a way back to the window and to Quit.
enum Presence {
    static let menuIconKey = "showsMenuIcon"
    static let dockIconKey = "showsDockIcon"

    static var showsMenuIcon: Bool { UserDefaults.standard.object(forKey: menuIconKey) as? Bool ?? true }
    static var showsDockIcon: Bool { UserDefaults.standard.object(forKey: dockIconKey) as? Bool ?? true }

    @MainActor
    static func applyDockIcon() {
        // Dragging the menu bar icon away must not leave the app with neither
        if !showsMenuIcon && !showsDockIcon { UserDefaults.standard.set(true, forKey: dockIconKey) }
        let policy: NSApplication.ActivationPolicy = showsDockIcon ? .regular : .accessory
        let app = NSApplication.shared
        guard app.activationPolicy() != policy else { return }
        let wasActive = app.isActive
        app.setActivationPolicy(policy)
        // Changing this can push the window behind other apps
        if wasActive { DispatchQueue.main.async { app.activate(ignoringOtherApps: true) } }
    }
}

struct IconSettings: View {
    @AppStorage(Presence.menuIconKey) private var menuIcon = true
    @AppStorage(Presence.dockIconKey) private var dockIcon = true

    var body: some View {
        Section("Icons") {
            Toggle("Show icon in the menu bar", isOn: $menuIcon)
                .disabled(menuIcon && !dockIcon)
            Toggle("Show icon in the Dock", isOn: $dockIcon)
                .disabled(dockIcon && !menuIcon)
            Text("One of the two stays on, so you can always reach the app. Without the Dock icon, the app also leaves the app switcher and has no menus at the top of the screen.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .onChange(of: dockIcon) { Presence.applyDockIcon() }
        .onChange(of: menuIcon) { Presence.applyDockIcon() }
    }
}
