import Foundation

/// The period of a flexible quota, such as "3 times per week" (spec 3.2).
public enum QuotaPeriod: String, Sendable, Hashable, Codable, CaseIterable {
    case week
    case month
}

/// The base rule of a schedule: which days a habit can be due (spec sections 3.2 and 4.11).
///
/// The first four cases are the simple presets from M1. The rest arrive with the full schedule
/// engine in M2: the Custom editor's base rules (every N weeks, months or years), flexible quotas,
/// "after last completion" and the pattern grid.
public enum Frequency: Sendable, Hashable, Codable {
    /// Every day.
    case everyDay
    /// On chosen weekdays, every week. Use `Weekday.workdays` for the Weekdays preset and
    /// `Weekday.weekend` for Weekends.
    case weekly(on: Set<Weekday>)
    /// Every N days, counted from the start date (N = 1 is every day).
    case everyNDays(Int)
    /// Monthly on a date. The 29th, 30th or 31st falls on the last day of shorter months (OCC-03).
    case monthly(onDay: Int)
    /// On chosen weekdays, every N calendar weeks, counted from the week containing the start date.
    case everyNWeeks(Int, on: Set<Weekday>)
    /// On a date, every N calendar months, counted from the start date's month (OCC-03 applies).
    case everyNMonths(Int, onDay: Int)
    /// On a date every N years, counted from the start date's year. 29 February falls on
    /// 28 February in other years.
    case yearly(every: Int, month: Int, day: Int)
    /// A flexible quota: done on at least `times` different days in each week or month. One
    /// occurrence is the whole period (spec 3.2).
    case quota(times: Int, per: QuotaPeriod)
    /// Due again a number of days or weeks after the last completion (design section 4.5).
    case afterCompletion(CalendarSpan)
    /// A repeating grid of `length` days (2 to 28), starting on the start date. `days` holds the
    /// ticked days, counted from 1 (SCH-05).
    case pattern(length: Int, days: Set<Int>)

    public static let weekdays = Frequency.weekly(on: Weekday.workdays)
    public static let weekends = Frequency.weekly(on: Weekday.weekend)

    /// The quota, for "times per week" and "times per month" habits.
    public var quota: (times: Int, per: QuotaPeriod)? {
        if case .quota(let times, let per) = self { return (times, per) }
        return nil
    }

    public var isQuota: Bool { quota != nil }

    public var isAfterCompletion: Bool {
        if case .afterCompletion = self { return true }
        return false
    }
}

/// A length of time in calendar units, such as "3 weeks" or "1 month".
public struct CalendarSpan: Sendable, Hashable, Codable {
    public enum Unit: String, Sendable, Hashable, Codable, CaseIterable {
        case days, weeks, months
    }

    public let count: Int
    public let unit: Unit

    public init(_ count: Int, _ unit: Unit) {
        precondition(count > 0, "A span must be at least one unit long")
        self.count = count
        self.unit = unit
    }

    public func added(to day: LocalDay) -> LocalDay {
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
    public func isOn(_ day: LocalDay, start: LocalDay) -> Bool {
        guard day >= start else { return false }
        // Skip whole cycles quickly when both parts are in days or weeks.
        var cycleStart = start
        if let length = fixedLengthInDays {
            cycleStart = start.adding(days: (start.days(until: day) / length) * length)
        }
        while true {
            let onEnd = on.added(to: cycleStart)
            if day < onEnd { return true }
            let offEnd = off.added(to: onEnd)
            if day < offEnd { return false }
            cycleStart = offEnd
        }
    }

    private var fixedLengthInDays: Int? {
        func days(_ span: CalendarSpan) -> Int? {
            switch span.unit {
            case .days: return span.count
            case .weeks: return span.count * 7
            case .months: return nil
            }
        }
        guard let a = days(on), let b = days(off) else { return nil }
        return a + b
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

/// A habit schedule for one set of rules: which days the habit is due (spec sections 3.2 and 4.11).
public struct Schedule: Sendable, Hashable, Codable {
    public var frequency: Frequency
    public var start: LocalDay
    public var end: ScheduleEnd
    public var cycle: Cycle?
    /// Days on which the habit is paused, or Holiday mode is on. Inclusive ranges.
    public var pauses: [ClosedRange<LocalDay>]
    /// The first day of the week (DAY-05), for every N weeks and weekly quotas.
    public var weekStart: Weekday
    /// Days on which the habit was completed. Only "after last completion" schedules use them,
    /// because their next due day depends on the last completion.
    public var completedDays: Set<LocalDay>
    /// Single days that are not due because they were skipped in Habitify (IMP-20).
    public var skippedDays: Set<LocalDay>

    /// How far ahead to look for occurrences before deciding a schedule never ends.
    static let searchLimitInDays = 366 * 200

    public init(
        frequency: Frequency,
        start: LocalDay,
        end: ScheduleEnd = .never,
        cycle: Cycle? = nil,
        pauses: [ClosedRange<LocalDay>] = [],
        weekStart: Weekday = .monday,
        completedDays: Set<LocalDay> = [],
        skippedDays: Set<LocalDay> = []
    ) {
        self.frequency = frequency
        self.start = start
        self.end = end
        self.cycle = cycle
        self.pauses = pauses
        self.weekStart = weekStart
        self.completedDays = completedDays
        self.skippedDays = skippedDays
    }

    /// Whether the habit has an occurrence on `day` (OCC-01). Days that return false are "not due"
    /// and never affect streaks. For quota habits this is every active day of a due period.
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

    /// Whether the habit is running on `day`: started, not paused and not resting in a cycle
    /// (OCC-01). The base rule then decides whether the day is due.
    public func isActive(_ day: LocalDay) -> Bool {
        guard day >= start else { return false }
        if pauses.contains(where: { $0.contains(day) }) || skippedDays.contains(day) { return false }
        if let cycle, !cycle.isOn(day, start: start) { return false }
        return true
    }

    func isScheduledIgnoringEnd(_ day: LocalDay) -> Bool {
        guard isActive(day) else { return false }
        switch frequency {
        case .everyDay:
            return true
        case .weekly(let days):
            return days.contains(day.weekday)
        case .everyNDays(let n):
            return n > 0 && start.days(until: day) % n == 0
        case .monthly(let date):
            return day.day == Self.monthDay(date, in: day)
        case .everyNWeeks(let n, let days):
            guard n > 0, days.contains(day.weekday) else { return false }
            let week = WeekStart.fixed(weekStart)
            let weeks = week.startOfWeek(containing: start).days(until: week.startOfWeek(containing: day)) / 7
            return weeks % n == 0
        case .everyNMonths(let n, let date):
            guard n > 0 else { return false }
            let months = (day.year * 12 + day.month) - (start.year * 12 + start.month)
            return months % n == 0 && day.day == Self.monthDay(date, in: day)
        case .yearly(let n, let month, let date):
            guard n > 0, day.month == month else { return false }
            return (day.year - start.year) % n == 0 && day.day == Self.monthDay(date, in: day)
        case .quota(let times, let per):
            return periodIsDue(QuotaPeriods.period(containing: day, per: per, weekStart: weekStart), times: times)
        case .afterCompletion(let span):
            // An early completion counts as the completion and restarts the count (DV-13).
            if completedDays.contains(day) { return true }
            let last = completedDays.filter { $0 < day && $0 >= start }.max()
            let target = last.map { span.added(to: $0) } ?? start
            return day >= target
        case .pattern(let length, let days):
            guard length > 0 else { return false }
            return days.contains(start.days(until: day) % length + 1)
        }
    }

    /// A quota period is due when it has enough active days to reach the quota, so a pause or a
    /// late start never fails a period that couldn't be met.
    func periodIsDue(_ period: ClosedRange<LocalDay>, times: Int) -> Bool {
        var active = 0
        var day = period.lowerBound
        while day <= period.upperBound {
            if isActive(day) {
                active += 1
                if active >= times { return true }
            }
            day = day.adding(days: 1)
        }
        return false
    }

    /// A day of the month that falls on the last day of shorter months (OCC-03).
    static func monthDay(_ date: Int, in day: LocalDay) -> Int {
        min(date, LocalDay.daysIn(month: day.month, year: day.year))
    }
}

/// Weeks and months for quota habits (spec 3.2).
public enum QuotaPeriods {
    /// The week (by the week start setting) or calendar month that contains `day`.
    public static func period(containing day: LocalDay, per: QuotaPeriod, weekStart: Weekday) -> ClosedRange<LocalDay> {
        switch per {
        case .week:
            let first = WeekStart.fixed(weekStart).startOfWeek(containing: day)
            return first...first.adding(days: 6)
        case .month:
            let first = LocalDay(year: day.year, month: day.month, day: 1)!
            let last = LocalDay(year: day.year, month: day.month, day: LocalDay.daysIn(month: day.month, year: day.year))!
            return first...last
        }
    }

    /// The number of done days that makes a quota period partial: the partial minimum share of
    /// the quota, rounded up (spec 3.3).
    public static func partialDays(times: Int, partialMinimum: Double) -> Int {
        max(1, Int((Double(times) * partialMinimum - 0.000_1).rounded(.up)))
    }
}
