import AppKit
import Combine
import UpdaterCore

enum Page: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard", history = "History", statistics = "Statistics", schedule = "Schedule"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .dashboard: "arrow.triangle.2.circlepath"
        case .history: "clock"
        case .statistics: "chart.bar"
        case .schedule: "calendar"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    enum State: Equatable {
        case idle
        case running(check: Bool)
        case done(check: Bool)
        case stopped
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lines: [(id: Int, line: LogLine)] = []
    @Published private(set) var pending: [PendingGroup] = []
    @Published private(set) var managers: [Manager] = []
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var statistics = Statistics([])
    @Published private(set) var warnings: [RunWarning] = []
    @Published var page: Page = .dashboard
    @Published private(set) var holds: [Hold] = []
    @Published private(set) var holdProblem: String?
    @Published private(set) var notificationsRefused = false
    @Published var schedule: Schedule {
        didSet {
            guard schedule != oldValue else { return }
            saveSchedule()
            // A time that has already passed today must not start a run right now
            handled = Date()
            if schedule.enabled && notifies { askToNotify() }
        }
    }
    @Published var notifies: Bool {
        didSet {
            UserDefaults.standard.set(notifies, forKey: "notifies")
            if notifies { askToNotify() }
        }
    }
    let notifier = Notifier()
    let updates: UpdateCheck
    /// Set by the menu bar icon, which exists as long as the app does
    var openWindow: () -> Void = {}
    @Published var excluded: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(excluded), forKey: "excludedManagers")
            findWarnings()
        }
    }

    private let paths: EnginePaths
    private let script: URL
    private let environment: [String: String]
    private var run: EngineRun?
    private var stopRequested = false
    private var lineCount = 0
    private var historyStamp: Date?
    private var historyTask: Task<Void, Never>?
    private var timer: AnyCancellable?
    private var wake: AnyCancellable?
    private var updatesChanged: AnyCancellable?

    private var handled: Date {
        get { Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "scheduleHandled")) }
        set { UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: "scheduleHandled") }
    }

    init() {
        var environment = ProcessInfo.processInfo.environment
        // PU_HOME and PU_ENGINE point the app at a test setup
        let home = URL(fileURLWithPath: environment["PU_HOME"] ?? NSHomeDirectory())
        environment["HOME"] = home.path
        environment["PATH"] = EnginePaths.searchPath(from: environment["PATH"], home: home)
        environment["TERM"] = "xterm-256color"
        // The app shows its own notifications
        environment["PACKAGE_UPDATER_APP"] = "1"
        script = environment["PU_ENGINE"].map { URL(fileURLWithPath: $0) }
            ?? Bundle.main.url(forResource: "update-all-packages", withExtension: "sh")
            ?? URL(fileURLWithPath: "Engine/update-all-packages.sh")
        self.environment = environment
        updates = UpdateCheck(environment: environment)
        paths = EnginePaths(home: home)
        let defaults = UserDefaults.standard
        excluded = Set(defaults.stringArray(forKey: "excludedManagers") ?? [])
        schedule = Schedule(enabled: defaults.bool(forKey: "scheduleEnabled"),
                            hour: defaults.object(forKey: "scheduleHour") as? Int ?? 9,
                            minute: defaults.object(forKey: "scheduleMinute") as? Int ?? 0,
                            weekdaysOnly: defaults.object(forKey: "scheduleWeekdays") as? Bool ?? true)
        notifies = defaults.object(forKey: "notifies") as? Bool ?? true
        reload()
        notifier.onClick = { [weak self] in self?.show() }
        updates.mayRestart = { [weak self] in self?.isRunning == false }
        updates.onNewVersion = { [weak self] release in
            guard let self, self.notifies, !NSApplication.shared.isActive else { return }
            self.notifier.send("Package Updater \(release.version) is available.")
        }
        // Views that show the model also follow the update check
        updatesChanged = updates.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    /// Called once the app has finished launching.
    func startBackgroundWork() {
        notifier.start()
        timer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.runIfDue()
                    self?.updates.checkIfDue()
                    // A week without runs passes without anything else changing
                    self?.findWarnings()
                }
            }
        wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            // The network needs a moment after waking
            .delay(for: .seconds(20), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.runIfDue() } }
        runIfDue()
        updates.checkIfDue()
    }

    func show() {
        openWindow()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var hasTerminalSchedule: Bool { FileManager.default.fileExists(atPath: paths.terminalSchedule.path) }

    private func saveSchedule() {
        let defaults = UserDefaults.standard
        defaults.set(schedule.enabled, forKey: "scheduleEnabled")
        defaults.set(schedule.hour, forKey: "scheduleHour")
        defaults.set(schedule.minute, forKey: "scheduleMinute")
        defaults.set(schedule.weekdaysOnly, forKey: "scheduleWeekdays")
    }

    private func runIfDue() {
        let now = Date()
        guard !isRunning, !updates.installing, schedule.isDue(handled: handled, now: now) else { return }
        reload()
        guard !selected.isEmpty else { return }
        handled = now
        start(check: false, scheduled: true)
    }

    private func askToNotify() {
        Task { notificationsRefused = !(await notifier.allowed()) }
    }

    func hold(_ hold: Hold) { saveHolds(Holds.adding(hold, to: Holds.load(paths.holds))) }
    func release(_ hold: Hold) { saveHolds(Holds.load(paths.holds).filter { $0 != hold }) }

    func isHeld(manager: String, name: String) -> Bool {
        holds.contains { $0.covers(manager: manager, name: name) }
    }

    private func saveHolds(_ new: [Hold]) {
        do {
            try Holds.save(new, to: paths.holds)
            holdProblem = nil
        } catch {
            holdProblem = "Could not save: \(error.localizedDescription)"
        }
        holds = Holds.load(paths.holds)
    }

    var isRunning: Bool {
        if case .running = state { true } else { false }
    }

    var selected: [Manager] { managers.filter { !excluded.contains($0.id) } }

    /// The part of a run being worked on
    var currentSection: String? {
        lines.last { $0.line.kind == .section }?.line.text.trimmingCharacters(in: CharacterSet(charactersIn: "▸ "))
    }

    /// How far a run is, once the script reports one manager after another
    var progress: Double? {
        guard isRunning, !selected.isEmpty else { return nil }
        let done = lines.filter { $0.line.kind == .section }.count
        return done == 0 ? nil : min(Double(done) / Double(selected.count + 1), 0.95)
    }
    var waitingCount: Int { pending.reduce(0) { $0 + $1.items.count } }

    var statusText: String {
        switch state {
        case .idle: "Ready"
        case .running(let check): check ? "Checking…" : "Updating…"
        case .done(let check): check ? "Check complete" : "Update complete"
        case .stopped: "Stopped"
        case .failed(let reason): reason
        }
    }

    func reload() {
        managers = Manager.installed(script: script, environment: environment)
        pending = PendingGroup.load(from: paths.pending)
        holds = Holds.load(paths.holds)
        findWarnings()
        reloadHistory()
    }

    private func findWarnings() {
        let found = RunWarning.find(in: history, managers: selected.map(\.id), now: Date())
        if found != warnings { warnings = found }
    }

    func openAppStoreUpdates() {
        if let url = URL(string: "macappstore://showUpdatesPage") { NSWorkspace.shared.open(url) }
    }

    /// The history can grow large, so it is read in the background and only
    /// when the file has changed.
    private func reloadHistory() {
        let url = paths.history
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let stamp = attributes?[.modificationDate] as? Date
        guard stamp != historyStamp else { return }
        historyStamp = stamp
        let previous = historyTask
        historyTask = Task { [weak self] in
            await previous?.value
            let (entries, statistics) = await Task.detached {
                let entries = History.load(url)
                return (entries, Statistics(entries))
            }.value
            self?.history = entries
            self?.statistics = statistics
            self?.findWarnings()
        }
    }

    func runLog(_ name: String) -> [LogLine]? {
        History.runLog(named: name, in: paths.runLogs)
    }

    func start(check: Bool, scheduled: Bool = false) {
        guard !isRunning, !updates.installing, !selected.isEmpty else { return }
        lines = []
        if !scheduled { page = .dashboard }
        let previousLog = History.load(paths.history).first?.log
        stopRequested = false
        do {
            // The main queue keeps the lines and the exit in the order they happened
            run = try EngineRun(
                script: script,
                arguments: EngineRun.arguments(check: check, managers: selected.map(\.id)),
                environment: environment,
                onLine: { [weak self] raw in
                    guard let line = LogLine.parse(raw) else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.append(line) } }
                },
                onExit: { [weak self] code in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            self?.finish(code, check: check, scheduled: scheduled, previousLog: previousLog)
                        }
                    }
                })
            state = .running(check: check)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func stop() {
        stopRequested = true
        run?.stop()
    }

    private func append(_ line: LogLine) {
        lineCount += 1
        lines.append((lineCount, line))
    }

    private func finish(_ code: Int32, check: Bool, scheduled: Bool, previousLog: String?) {
        run = nil
        if stopRequested { state = .stopped }
        else if code == 0 { state = .done(check: check) }
        else if code == 75 { state = .failed("Another update is already running") }
        else { state = .failed("Finished with errors. See the output.") }
        reload()
        // Someone watching the app has already seen the result
        guard notifies, !stopRequested, scheduled || !NSApplication.shared.isActive else { return }
        let newest = History.load(paths.history).first
        let entry = !check && newest?.log != previousLog ? newest : nil
        notifier.send(RunSummary.message(check: check, exitCode: code, entry: entry, waiting: waitingCount))
    }
}
