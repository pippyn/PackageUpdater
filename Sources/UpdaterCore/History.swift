import Foundation

/// One finished run, as the engine writes it: one JSON object per line.
public struct HistoryEntry: Decodable, Identifiable, Sendable {
    public var id = 0
    public let date: String
    public let duration: String
    public let totalUpdated: Int
    public let packages: [String]
    public let versions: [String: [String]]
    /// nil for runs saved before failures were recorded
    public let failed: [String]?
    public let log: String?
    /// nil for runs saved before the included managers were recorded
    public let managers: [String]?

    enum CodingKeys: String, CodingKey {
        case date, duration, packages, versions, failed, log, managers
        case totalUpdated = "total_updated"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        date = try values.decode(String.self, forKey: .date)
        duration = try values.decodeIfPresent(String.self, forKey: .duration) ?? ""
        totalUpdated = try values.decodeIfPresent(Int.self, forKey: .totalUpdated) ?? 0
        packages = try values.decodeIfPresent([String].self, forKey: .packages) ?? []
        versions = (try? values.decodeIfPresent([String: [String]].self, forKey: .versions)) ?? [:]
        failed = try values.decodeIfPresent([String].self, forKey: .failed)
        log = try values.decodeIfPresent(String.self, forKey: .log)
        managers = try values.decodeIfPresent([String].self, forKey: .managers)
    }

    public func versionText(for package: String) -> String {
        (versions[package] ?? []).filter { !$0.isEmpty }.joined(separator: " → ")
    }
}

public enum History {
    /// Newest first. Lines that cannot be read are skipped.
    public static func parse(_ data: Data) -> [HistoryEntry] {
        let decoder = JSONDecoder()
        var entries: [HistoryEntry] = []
        for line in data.split(separator: 10) {
            guard var entry = try? decoder.decode(HistoryEntry.self, from: Data(line)) else { continue }
            entry.id = entries.count
            entries.append(entry)
        }
        return entries.reversed()
    }

    public static func load(_ url: URL) -> [HistoryEntry] {
        (try? Data(contentsOf: url)).map(parse) ?? []
    }

    /// A search looks through every run. Otherwise runs that changed nothing
    /// are hidden unless asked for, while failed ones stay visible.
    public static func filter(_ entries: [HistoryEntry], query: String, showAll: Bool) -> [HistoryEntry] {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !query.isEmpty {
            return entries.filter { entry in
                entry.date.lowercased().contains(query) || entry.packages.contains { $0.lowercased().contains(query) }
            }
        }
        if showAll { return entries }
        return entries.filter { $0.totalUpdated > 0 || !($0.failed ?? []).isEmpty }
    }

    /// The saved output of a run. Only names the engine itself creates are read.
    public static func runLog(named name: String, in directory: URL) -> [LogLine]? {
        guard name.wholeMatch(of: #/[0-9]{8}-[0-9]{6}-[0-9]+\.log/#) != nil,
              let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { return nil }
        var splitter = LineSplitter()
        let lines = splitter.add(data) + splitter.finish()
        return lines.compactMap(LogLine.parse)
    }
}
