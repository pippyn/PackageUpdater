import SwiftUI
import UpdaterCore

@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var problem: String?

    static var agent: LoginAgent {
        // PU_HOME points the app at a test setup
        let home = ProcessInfo.processInfo.environment["PU_HOME"] ?? NSHomeDirectory()
        return LoginAgent(home: URL(fileURLWithPath: home),
                          identifier: Bundle.main.bundleIdentifier ?? "local.package-updater")
    }

    init() { refresh() }

    func refresh() { enabled = Self.agent.enabled }

    func set(_ on: Bool) {
        problem = nil
        let app = Bundle.main.bundleURL
        do {
            if !on {
                try Self.agent.disable()
            } else if let obstacle = Installer.obstacle(for: app) {
                problem = obstacle
            } else {
                try Self.agent.enable(app: app)
            }
        } catch {
            problem = "Could not change this: \(error.localizedDescription)"
        }
        refresh()
    }
}

struct AppVersionSection: View {
    @ObservedObject var updates: UpdateCheck
    let busy: Bool

    var body: some View {
        Section("Package Updater \(updates.version)") {
            Toggle("Look for a new version every day", isOn: $updates.automatic)
            LabeledContent(updates.summary) {
                if updates.available != nil {
                    InstallButtons(updates: updates, busy: busy)
                } else {
                    Button("Check Now") { updates.check() }
                        .disabled(updates.result == .checking)
                }
            }
            if let note = updates.installProblem ?? updates.manualReason {
                Text(note).foregroundStyle(.orange)
            }
            Text("This asks GitHub for the newest release. Nothing about your packages is sent.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct ScheduleView: View {
    @ObservedObject var model: AppModel
    @StateObject private var login = LoginItem()

    var body: some View {
        Form {
            Section("Automatic updates") {
                Toggle("Update on a schedule", isOn: $model.schedule.enabled)
                DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                    .disabled(!model.schedule.enabled)
                Toggle("Weekdays only", isOn: $model.schedule.weekdaysOnly)
                    .disabled(!model.schedule.enabled)
                if model.schedule.enabled, let next = model.schedule.next(after: Date()) {
                    LabeledContent("Next run", value: next.formatted(date: .complete, time: .shortened))
                }
                Text("Runs update the selected package managers while the app is open, also when only the menu bar icon is left. A missed run starts when the Mac wakes or the app opens again.")
                    .font(.callout).foregroundStyle(.secondary)
                if model.schedule.enabled && model.hasTerminalSchedule {
                    Label("This Mac also has the older scheduled job (com.user.update-packages). Both will run until that one is turned off.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            Section("Background") {
                Toggle("Open at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                if let problem = login.problem { Text(problem).foregroundStyle(.orange) }
            }
            IconSettings()
            Section("Notifications") {
                Toggle("Notify when a run finishes in the background", isOn: $model.notifies)
                if model.notificationsRefused {
                    Text("Notifications are switched off for this app in System Settings → Notifications.")
                        .foregroundStyle(.orange)
                }
            }
            AppVersionSection(updates: model.updates, busy: model.isRunning)
        }
        .formStyle(.grouped)
        .onAppear { login.refresh() }
    }

    private var time: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: model.schedule.hour, minute: model.schedule.minute,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                var schedule = model.schedule
                schedule.hour = parts.hour ?? 9
                schedule.minute = parts.minute ?? 0
                model.schedule = schedule
            })
    }
}
