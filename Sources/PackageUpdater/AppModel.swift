import AppKit
import UpdaterCore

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
    @Published var excluded: Set<String> {
        didSet { UserDefaults.standard.set(Array(excluded), forKey: "excludedManagers") }
    }

    private let paths: EnginePaths
    private let script: URL
    private let environment: [String: String]
    private var run: EngineRun?
    private var stopRequested = false
    private var lineCount = 0

    init() {
        var environment = ProcessInfo.processInfo.environment
        // PU_HOME and PU_ENGINE point the app at a test setup
        let home = URL(fileURLWithPath: environment["PU_HOME"] ?? NSHomeDirectory())
        environment["HOME"] = home.path
        environment["PATH"] = EnginePaths.searchPath(from: environment["PATH"], home: home)
        environment["TERM"] = "xterm-256color"
        script = environment["PU_ENGINE"].map { URL(fileURLWithPath: $0) }
            ?? Bundle.main.url(forResource: "update-all-packages", withExtension: "sh")
            ?? URL(fileURLWithPath: "Engine/update-all-packages.sh")
        self.environment = environment
        paths = EnginePaths(home: home)
        excluded = Set(UserDefaults.standard.stringArray(forKey: "excludedManagers") ?? [])
        reload()
    }

    var isRunning: Bool {
        if case .running = state { true } else { false }
    }

    var selected: [Manager] { managers.filter { !excluded.contains($0.id) } }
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
        managers = Manager.installed(searchPath: environment["PATH"] ?? "")
        pending = PendingGroup.load(from: paths.pending)
    }

    func start(check: Bool) {
        guard !isRunning, !selected.isEmpty else { return }
        lines = []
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
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.finish(code, check: check) } }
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

    private func finish(_ code: Int32, check: Bool) {
        run = nil
        if stopRequested { state = .stopped }
        else if code == 0 { state = .done(check: check) }
        else if code == 75 { state = .failed("Another update is already running") }
        else { state = .failed("Finished with errors. See the output.") }
        reload()
    }
}
