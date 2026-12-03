import Foundation

public struct Statistics: Sendable {
    public struct Count: Identifiable, Equatable, Sendable {
        public let label: String
        public let value: Int
        public var id: String { label }
    }

    public var runs = 0
    public var runsWithUpdates = 0
    public var packages = 0
    public var last7Days = 0
    public var last30Days = 0
    public var lastUpdate: String?
    public var averagePerUpdate = 0.0
    public var medianSeconds: Int?
    public var longestSeconds: Int?
    public var failedRuns = 0
    /// Runs recent enough to say whether anything failed
    public var trackedRuns = 0
    public var byManager: [Count] = []
    public var mostUpdated: [Count] = []
    /// Packages per day, for the last 30 days that had a run
    public var timeline: [Count] = []
    /// Monday first
    public var byWeekday: [Count] = []
    /// Seconds taken by the last 30 runs, oldest first
    public var durations: [Count] = []

    public static func seconds(_ duration: String) -> Int? {
        guard let match = duration.wholeMatch(of: #/(?:([0-9]+)m )?([0-9]+)s/#),
              let seconds = Int(match.2) else { return nil }
        return (match.1.flatMap { Int($0) } ?? 0) * 60 + seconds
    }

    public static func format(seconds: Int?) -> String {
        guard let seconds else { return "–" }
        return seconds < 60 ? "\(seconds)s" : "\(seconds / 60)m \(seconds % 60)s"
    }

    /// `entries` are newest first, as `History` returns them.
    public init(_ entries: [HistoryEntry], now: Date = Date(), calendar: Calendar = .current) {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = calendar.timeZone
        parser.dateFormat = "yyyy-MM-dd HH:mm"

        var weekdays = [Int](repeating: 0, count: 7)
        var managers: [String: Int] = [:]
        var names: [String: Int] = [:]
        var days: [String: Int] = [:]
        var times: [(date: String, id: Int, seconds: Int)] = []

        for entry in entries.reversed() {
            let count = entry.totalUpdated
            runs += 1
            if let failed = entry.failed {
                trackedRuns += 1
                if !failed.isEmpty { failedRuns += 1 }
            }
            for package in entry.packages {
                packages += 1
                names[package, default: 0] += 1
                if let colon = package.firstIndex(of: ":") {
                    managers[String(package[..<colon]), default: 0] += 1
                }
            }
            days[String(entry.date.prefix(10)), default: 0] += count
            if let seconds = Self.seconds(entry.duration) { times.append((entry.date, entry.id, seconds)) }
            guard count > 0 else { continue }
            runsWithUpdates += 1
            averagePerUpdate += Double(count)
            guard let date = parser.date(from: entry.date) else { continue }
            // Calendar counts from Sunday = 1
            weekdays[(calendar.component(.weekday, from: date) + 5) % 7] += count
            lastUpdate = entry.date
            let age = now.timeIntervalSince(date)
            if age <= 7 * 86400 { last7Days += count }
            if age <= 30 * 86400 { last30Days += count }
        }

        if runsWithUpdates > 0 { averagePerUpdate /= Double(runsWithUpdates) }
        let sorted = times.map(\.seconds).sorted()
        if !sorted.isEmpty {
            medianSeconds = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
            longestSeconds = sorted.last
        }
        func ranked(_ counts: [String: Int]) -> [Count] {
            counts.map { Count(label: $0.key, value: $0.value) }
                .sorted { ($1.value, $0.label) < ($0.value, $1.label) }
        }
        byManager = ranked(managers)
        mostUpdated = Array(ranked(names).prefix(10))
        timeline = days.keys.sorted().suffix(30).map { Count(label: $0, value: days[$0]!) }
        byWeekday = zip(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], weekdays)
            .map { Count(label: $0, value: $1) }
        // Two runs can share a minute, so the label carries the run's number
        durations = times.suffix(30).map { Count(label: "\($0.date) #\($0.id)", value: $0.seconds) }
    }
}
