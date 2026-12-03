import Foundation
import UserNotifications

/// Notifications that bring the app forward when clicked.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var onClick: () -> Void = {}

    /// Notifications only work from inside an app bundle, not from `swift run`.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    func start() { center?.delegate = self }

    /// Asks for permission the first time; afterwards it only reports the answer.
    func allowed() async -> Bool {
        guard let center else { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func send(_ message: String) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = "Package Updater"
        content.body = message
        center.add(UNNotificationRequest(identifier: "run-finished", content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        await MainActor.run { onClick() }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list] }
}
