import Darwin
import Foundation

/// One run of the engine script inside a pseudo-terminal, so it behaves as it
/// does in Terminal. It gets its own session, so stopping it stops everything it
/// started and nothing else, and no input, so a password prompt cannot hang it.
public final class EngineRun: @unchecked Sendable {
    public enum StartError: LocalizedError {
        case terminal
        case launch(String)

        public var errorDescription: String? {
            switch self {
            case .terminal: "Could not open a terminal for the update."
            case .launch(let reason): "Could not start the update: \(reason)"
            }
        }
    }

    private let lock = NSLock()
    private var processID: pid_t = 0
    private var exited = false

    public static func arguments(check: Bool, managers: [String]) -> [String] {
        (check ? ["--check"] : []) + ["--only", managers.joined(separator: ",")]
    }

    /// `onLine` and `onExit` are called on a background queue, in order.
    public init(script: URL, arguments: [String], environment: [String: String],
                onLine: @escaping @Sendable (String) -> Void,
                onExit: @escaping @Sendable (Int32) -> Void) throws {
        var primary: Int32 = 0
        var secondary: Int32 = 0
        var size = winsize(ws_row: 40, ws_col: 100, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&primary, &secondary, nil, nil, &size) == 0 else { throw StartError.terminal }
        _ = fcntl(primary, F_SETFD, FD_CLOEXEC)

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, secondary, 1)
        posix_spawn_file_actions_adddup2(&actions, secondary, 2)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // The app's threads block and ignore signals the script needs, such as Stop's
        var unblocked = sigset_t()
        sigemptyset(&unblocked)
        posix_spawnattr_setsigmask(&attributes, &unblocked)
        var standard = sigset_t()
        sigfillset(&standard)
        posix_spawnattr_setsigdefault(&attributes, &standard)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT
            | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))

        let argv = (["/bin/bash", script.path] + arguments).map { strdup($0) }
        let envp = environment.map { strdup("\($0.key)=\($0.value)") }
        defer { (argv + envp).forEach { free($0) } }

        var pid: pid_t = 0
        let status = posix_spawn(&pid, "/bin/bash", &actions, &attributes, argv + [nil], envp + [nil])
        close(secondary)
        guard status == 0 else {
            close(primary)
            throw StartError.launch(String(cString: strerror(status)))
        }
        processID = pid

        DispatchQueue.global(qos: .userInitiated).async {
            self.follow(primary, onLine: onLine, onExit: onExit)
        }
    }

    private func follow(_ terminal: Int32, onLine: (String) -> Void, onExit: (Int32) -> Void) {
        var splitter = LineSplitter()
        var chunk = [UInt8](repeating: 0, count: 4096)
        var status: Int32 = 0
        var finished = false
        while true {
            var request = pollfd(fd: terminal, events: Int16(POLLIN), revents: 0)
            if poll(&request, 1, 100) > 0 {
                let count = read(terminal, &chunk, chunk.count)
                if count <= 0 { break }
                splitter.add(Data(chunk[0..<count])).forEach(onLine)
            } else if reap(&status) {
                // The script has ended; something it left running may hold the terminal
                finished = true
                break
            }
        }
        splitter.finish().forEach(onLine)
        close(terminal)
        while !finished && !reap(&status) { usleep(20_000) }
        let signal = status & 0x7f
        onExit(signal == 0 ? (status >> 8) & 0xff : 128 + signal)
    }

    private func reap(_ status: inout Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard waitpid(processID, &status, WNOHANG) != 0 else { return false }
        exited = true
        return true
    }

    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        if !exited { kill(-processID, SIGTERM) }
    }
}
