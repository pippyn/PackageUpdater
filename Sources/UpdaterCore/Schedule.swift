import Foundation

/// When the app starts an update by itself.
public struct Schedule: Equatable, Sendable {
    public var enabled: Bool
    public var hour: Int
    public var minute: Int
    public var weekdaysOnly: Bool

    public init(enabled: Bool = false, hour: Int = 9, minute: Int = 0, weekdaysOnly: Bool = true) {
        self.enabled = enabled
        self.hour = hour
        self.minute = minute
        self.weekdaysOnly = weekdaysOnly
    }

    private func slot(onDayOf date: Date, offset: Int, calendar: Calendar) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)),
              !(weekdaysOnly && calendar.isDateInWeekend(day)) else { return nil }
        // On the night clocks jump forward, this gives the next time that exists
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
    }

    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        (0...7).lazy.compactMap { slot(onDayOf: date, offset: $0, calendar: calendar) }.first { $0 > date }
    }

    public func latest(atOrBefore date: Date, calendar: Calendar = .current) -> Date? {
        (0...7).lazy.compactMap { slot(onDayOf: date, offset: -$0, calendar: calendar) }.first { $0 <= date }
    }

    /// True when a planned time has passed since `handled`. Several missed
    /// times, after sleep for example, still mean a single run.
    public func isDue(handled: Date, now: Date, calendar: Calendar = .current) -> Bool {
        guard enabled, let slot = latest(atOrBefore: now, calendar: calendar) else { return false }
        return slot > handled
    }
}
