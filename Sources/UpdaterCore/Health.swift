import Foundation

/// Trouble that is easy to miss when updates run on their own.
public enum RunWarning: Equatable, Identifiable, Sendable {
    /// A manager failed in each of its latest runs
    case failing(manager: String, runs: Int)
    /// Nothing has run for this many days
    case stale(days: Int)

    public static let failureLimit = 3
    public static let staleDays = 7

    public var id: String {
        switch self {
        case .failing(let manager, _): "failing-\(manager)"
        case .stale: "stale"
        }
    }

    public var message: String {
        switch self {
        case .failing(let manager, let runs):
            "\(Manager.all.first { $0.id == manager }?.title ?? manager) failed in the last \(runs) runs"
        case .stale(let days): "No updates have run for \(days) days"
        }
    }

    /// The history is newest first, as History.load gives it.
    public static func find(in history: [HistoryEntry], managers: [String],
                            now: Date, calendar: Calendar = .current) -> [RunWarning] {
        var warnings: [RunWarning] = []
        if let last = history.first.flatMap({ date(of: $0, calendar: calendar) }),
           let days = calendar.dateComponents([.day], from: last, to: now).day, days >= staleDays {
            warnings.append(.stale(days: days))
        }
        for manager in managers {
            // Runs that left this manager out say nothing about it. Runs saved
            // before the managers were recorded count as having included it.
            let runs = history.lazy.filter { $0.managers?.contains(manager) ?? true }
                .prefix { $0.failed?.contains(manager) == true }
                .reduce(0) { count, _ in count + 1 }
            if runs >= failureLimit { warnings.append(.failing(manager: manager, runs: runs)) }
        }
        return warnings
    }

    private static func date(of entry: HistoryEntry, calendar: Calendar) -> Date? {
        let parts = entry.date.split { "- :".contains($0) }.compactMap { Int($0) }
        guard parts.count == 5 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2],
                                                  hour: parts[3], minute: parts[4]))
    }
}
