import Foundation

/// A package manager the engine knows, by the name its --only option takes.
public struct Manager: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let command: String

    public static let all: [Manager] = [
        Manager(id: "brew", title: "Homebrew", command: "brew"),
        Manager(id: "mas", title: "App Store", command: "mas"),
        Manager(id: "pip", title: "pip", command: "pip3"),
        Manager(id: "gem", title: "RubyGems", command: "gem"),
        Manager(id: "npm", title: "npm", command: "npm"),
        Manager(id: "yarn", title: "yarn", command: "yarn"),
        Manager(id: "pnpm", title: "pnpm", command: "pnpm"),
        Manager(id: "pipx", title: "pipx", command: "pipx"),
        Manager(id: "macos", title: "macOS", command: "softwareupdate"),
    ]

    public static func installed(searchPath: String,
                                 isExecutable: (String) -> Bool = FileManager.default.isExecutableFile) -> [Manager] {
        let directories = searchPath.split(separator: ":")
        return all.filter { manager in
            guard let found = directories.map({ "\($0)/\(manager.command)" }).first(where: isExecutable)
            else { return false }
            // As in the engine: macOS's own pip3 and gem cannot be used
            return found != "/usr/bin/pip3" && found != "/usr/bin/gem"
        }
    }
}
