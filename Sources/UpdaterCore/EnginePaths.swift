import Foundation

/// Where the engine script keeps its files, and the environment it runs in.
public struct EnginePaths: Sendable {
    public let home: URL

    public init(home: URL) { self.home = home }

    public var logs: URL { home.appendingPathComponent(".local/logs") }
    public var pending: URL { logs.appendingPathComponent("pending") }
    public var history: URL { logs.appendingPathComponent("package-updates-history.json") }
    public var runLogs: URL { logs.appendingPathComponent("update-runs") }
    public var holds: URL { home.appendingPathComponent(".config/update-packages/held.txt") }
    /// The weekday job some setups have that runs the engine without the app
    public var terminalSchedule: URL {
        home.appendingPathComponent("Library/LaunchAgents/com.user.update-packages.plist")
    }

    /// Apps started from Finder get a very short PATH, so add the usual places.
    /// The engine itself puts Homebrew, nvm and Homebrew's Ruby in front.
    public static func searchPath(from current: String?, home: URL) -> String {
        var directories = (current ?? "").split(separator: ":").map(String.init)
        let extra = ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin",
                     "/usr/bin", "/bin", "/usr/sbin", "/sbin",
                     home.appendingPathComponent(".local/bin").path]
        for directory in extra where !directories.contains(directory) {
            directories.append(directory)
        }
        return directories.joined(separator: ":")
    }
}
