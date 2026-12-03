import Foundation

/// A package manager the engine knows, by the name its --only option takes.
public struct Manager: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String

    public static let all: [Manager] = [
        Manager(id: "brew", title: "Homebrew"),
        Manager(id: "mas", title: "App Store"),
        Manager(id: "pip", title: "pip"),
        Manager(id: "gem", title: "RubyGems"),
        Manager(id: "npm", title: "npm"),
        Manager(id: "yarn", title: "yarn"),
        Manager(id: "pnpm", title: "pnpm"),
        Manager(id: "pipx", title: "pipx"),
        Manager(id: "macos", title: "macOS"),
    ]

    /// Asks the engine which managers this Mac has. It sets up the places to
    /// look (Homebrew, nvm, Ruby) itself, so the app must not guess.
    public static func installed(script: URL, environment: [String: String]) -> [Manager] {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, "--list-managers"]
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return listed(String(decoding: data, as: UTF8.self))
    }

    static func listed(_ output: String) -> [Manager] {
        let ids = Set(output.split(separator: "\n").map(String.init))
        return all.filter { ids.contains($0.id) }
    }
}
