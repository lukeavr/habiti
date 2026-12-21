import Foundation

/// The base rule of a daily-based schedule: the simple presets in the schedule editor (SCH-01).
///
/// Quotas, "after last completion", pattern grids and the full Custom editor arrive in M2.
public enum Frequency: Sendable, Hashable, Codable {
    /// Every day.
    case everyDay
    /// On chosen weekdays. Use `Weekday.workdays` for the Weekdays preset and `Weekday.weekend`
    /// for Weekends.
    case weekly(on: Set<Weekday>)
    /// Every N days, counted from the start date (N = 1 is every day).
    case everyNDays(Int)
    /// Monthly on a date. The 29th, 30th or 31st falls on the last day of shorter months (OCC-03).
    case monthly(onDay: Int)

    public static let weekdays = Frequency.weekly(on: Weekday.workdays)
    public static let weekends = Frequency.weekly(on: Weekday.weekend)
}

/// A length of time in calendar units, such as "3 weeks" or "1 month".
public struct CalendarSpan: Sendable, Hashable, Codable {
    public enum Unit: String, Sendable, Hashable, Codable {
        case days, weeks, months
    }

    public let count: Int
    public let unit: Unit

    public init(_ count: Int, _ unit: Unit) {
        precondition(count > 0, "A span must be at least one unit long")
        self.count = count
        self.unit = unit
    }

    func added(to day: LocalDay) -> LocalDay {
        switch unit {
        case .days: return day.adding(days: count)
        case .weeks: return day.adding(weeks: count)
        case .months: return day.adding(months: count)
        }
    }
}

/// An on/off cycle, such as "3 weeks on, 1 month off". Cycles count calendar units from the
/// habit's start date (OCC-04). During the "off" part the habit rests and is not due.
public struct Cycle: Sendable, Hashable, Codable {
    public let on: CalendarSpan
    public let off: CalendarSpan

    public init(on: CalendarSpan, off: CalendarSpan) {
        self.on = on
        self.off = off
    }

    /// Whether `day` falls in an "on" part of the cycle that starts on `start`.
    func isOn(_ day: LocalDay, start: LocalDay) -> Bool {
        guard day >= start else { return false }
        var cycleStart = start
        while true {
            let onEnd = on.added(to: cycleStart)
            if day < onEnd { return true }
            let offEnd = off.added(to: onEnd)
            if day < offEnd { return false }
            cycleStart = offEnd
        }
    }
}

/// When a habit stops.
public enum ScheduleEnd: Sendable, Hashable, Codable {
    case never
    /// The last day on which the habit can be due.
    case onDate(LocalDay)
    /// After N scheduled occurrences, whatever their outcome (OCC-02).
    case afterOccurrences(Int)
}

/// A daily-based habit schedule: which days the habit is due (spec sections 3.2 and 4.11).
public struct Schedule: Sendable, Hashable, Codable {
    public var frequency: Frequency
    public var start: LocalDay
    public var end: ScheduleEnd
    public var cycle: Cycle?
    /// Days on which the habit is paused, or Holiday mode is on. Inclusive ranges.
    public var pauses: [ClosedRange<LocalDay>]

    /// How far ahead to look for occurrences before deciding a schedule never ends.
    static let searchLimitInDays = 366 * 200

    public init(
        frequency: Frequency,
        start: LocalDay,
        end: ScheduleEnd = .never,
        cycle: Cycle? = nil,
        pauses: [ClosedRange<LocalDay>] = []
    ) {
        self.frequency = frequency
        self.start = start
        self.end = end
        self.cycle = cycle
        self.pauses = pauses
    }

    /// Whether the habit has an occurrence on `day` (OCC-01). Days that return false are "not due"
    /// and never affect streaks.
    public func isDue(on day: LocalDay) -> Bool {
        guard isScheduledIgnoringEnd(day) else { return false }
        switch end {
        case .never:
            return true
        case .onDate(let last):
            return day <= last
        case .afterOccurrences:
            guard let last = lastDay else { return false }
            return day <= last
        }
    }

    /// The due days from `first` to `last`, inclusive, in order.
    public func occurrences(from first: LocalDay, through last: LocalDay) -> [LocalDay] {
        guard first <= last else { return [] }
        let lower = max(first, start)
        guard lower <= last else { return [] }
        return (0...lower.days(until: last))
            .map { lower.adding(days: $0) }
            .filter(isDue(on:))
    }

    /// The last day the habit can be due, or nil if it never ends (or is never due).
    /// For "Ends after N times" this is the date shown in the sheet ("Ends on Fri 12 Mar", OCC-02).
    public var lastDay: LocalDay? {
        switch end {
        case .never:
            return nil
        case .onDate(let date):
            return date
        case .afterOccurrences(let count):
            guard count > 0 else { return nil }
            var found = 0
            var day = start
            for _ in 0..<Self.searchLimitInDays {
                if isScheduledIgnoringEnd(day) {
                    found += 1
                    if found == count { return day }
                }
                day = day.adding(days: 1)
            }
            return nil
        }
    }

    /// The day after the last occurrence, when the habit moves to Archived as "Ended" (FP3).
    public var endedOn: LocalDay? {
        lastDay.map { $0.adding(days: 1) }
    }

    private func isScheduledIgnoringEnd(_ day: LocalDay) -> Bool {
        guard day >= start else { return false }
        if pauses.contains(where: { $0.contains(day) }) { return false }
        if let cycle, !cycle.isOn(day, start: start) { return false }
        switch frequency {
        case .everyDay:
            return true
        case .weekly(let days):
            return days.contains(day.weekday)
        case .everyNDays(let n):
            return n > 0 && start.days(until: day) % n == 0
        case .monthly(let date):
            return day.day == min(date, LocalDay.daysIn(month: day.month, year: day.year))
        }
    }
}
