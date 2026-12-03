import Foundation

/// Updates still waiting, as of one manager's latest check.
public struct PendingGroup: Identifiable, Equatable, Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        public let name: String
        public let from: String
        public let to: String
        public var id: String { "\(name) \(from) \(to)" }
    }

    public let id: String
    public let title: String
    public let items: [Item]
    public let note: String?
    public let checked: Date

    /// The files the engine writes, in the order they are shown.
    static let files: [(id: String, title: String)] = [
        ("brew", "Homebrew"), ("brew-apps", "Self-updating apps"), ("mas", "App Store"),
        ("pip", "pip"), ("gem", "RubyGems"), ("npm", "npm"), ("macos", "macOS"),
    ]

    static func parse(id: String, title: String, contents: String, checked: Date) -> PendingGroup {
        var items: [Item] = []
        var note: String?
        for line in contents.split(separator: "\n") {
            if line.hasPrefix("!") {
                note = String(line.dropFirst())
            } else {
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                items.append(Item(name: fields[0],
                                  from: fields.count > 1 ? fields[1] : "",
                                  to: fields.count > 2 ? fields[2] : ""))
            }
        }
        return PendingGroup(id: id, title: title, items: items, note: note, checked: checked)
    }

    public static func load(from directory: URL) -> [PendingGroup] {
        files.compactMap { file in
            let url = directory.appendingPathComponent(file.id)
            guard let data = try? Data(contentsOf: url) else { return nil }
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            return parse(id: file.id, title: file.title,
                         contents: String(decoding: data, as: UTF8.self),
                         checked: attributes?[.modificationDate] as? Date ?? .distantPast)
        }
    }
}
