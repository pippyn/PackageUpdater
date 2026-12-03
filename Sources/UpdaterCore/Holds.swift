import Foundation

/// A package the engine must not upgrade: one "manager:name" line in its file.
public struct Hold: Identifiable, Hashable, Sendable {
    public let manager: String
    public let name: String
    public var id: String { "\(manager):\(name)" }

    /// Managers whose packages the engine can hold back
    public static let managers = ["brew", "mas", "pip", "gem", "npm", "pipx"]

    /// nil when the manager cannot hold packages or the name is unusable.
    public init?(manager: String, name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // A leading dash could be mistaken for a command option
        guard Self.managers.contains(manager), !name.isEmpty, name.count <= 100, !name.hasPrefix("-"),
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.union(.newlines).contains($0) })
        else { return nil }
        self.manager = manager
        self.name = name
    }

    /// Python package names ignore case and treat "-", "_" and "." alike.
    public func covers(manager: String, name: String) -> Bool {
        guard manager == self.manager else { return false }
        guard manager == "pip" || manager == "pipx" else { return name == self.name }
        func normal(_ text: String) -> String {
            String(text.lowercased().map { $0 == "_" || $0 == "." ? "-" : $0 })
        }
        return normal(name) == normal(self.name)
    }
}

public enum Holds {
    public static func load(_ url: URL) -> [Hold] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: ":", maxSplits: 1)
            return parts.count == 2 ? Hold(manager: String(parts[0]), name: String(parts[1])) : nil
        }
    }

    public static func adding(_ hold: Hold, to holds: [Hold]) -> [Hold] {
        (holds.filter { $0 != hold } + [hold])
            .sorted { ($0.manager, $0.name.lowercased()) < ($1.manager, $1.name.lowercased()) }
    }

    public static func save(_ holds: [Hold], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try holds.map { "\($0.id)\n" }.joined().write(to: url, atomically: true, encoding: .utf8)
    }
}
