import Foundation

/// The day boundary over time (DAY-01, DAY-02).
///
/// A day runs from its boundary time to the boundary time of the next day. Each change takes
/// effect from a given day, and earlier days keep the boundary they had.
public struct DayBoundaryHistory: Sendable, Hashable, Codable {
    public struct Change: Sendable, Hashable, Codable {
        public let effectiveFrom: LocalDay
        public let boundary: WallClockTime
    }

    /// The boundary used for every day before the first change.
    public let initial: WallClockTime
    /// Changes, oldest first.
    public private(set) var changes: [Change]

    public init(initial: WallClockTime = .midnight, changes: [Change] = []) {
        self.initial = initial
        self.changes = changes.sorted { $0.effectiveFrom < $1.effectiveFrom }
    }

    /// The boundary that starts `day`.
    public func boundary(startingDay day: LocalDay) -> WallClockTime {
        changes.last(where: { $0.effectiveFrom <= day })?.boundary ?? initial
    }

    /// Records a change made by the user today. It applies from tomorrow onwards (DAY-02).
    public mutating func change(to boundary: WallClockTime, today: LocalDay) {
        let effective = today.adding(days: 1)
        changes.removeAll { $0.effectiveFrom >= effective }
        changes.append(Change(effectiveFrom: effective, boundary: boundary))
    }
}

/// Converts between instants (`Date`) and Habiti's days and floating times, for one time zone.
///
/// The device's current time zone decides what "today" is (DAY-03). Create a new clock when the
/// time zone changes.
public struct DayClock: Sendable {
    public let timeZone: TimeZone
    public var boundaries: DayBoundaryHistory

    public init(timeZone: TimeZone, boundaries: DayBoundaryHistory = DayBoundaryHistory()) {
        self.timeZone = timeZone
        self.boundaries = boundaries
    }

    /// The calendar date and wall-clock time that `instant` shows in this time zone.
    public func wallClock(at instant: Date) -> (day: LocalDay, time: WallClockTime) {
        let seconds = Int(instant.timeIntervalSince1970.rounded(.down)) + timeZone.secondsFromGMT(for: instant)
        let dayCount = Self.floorDiv(seconds, 86_400)
        let secondOfDay = seconds - dayCount * 86_400
        let time = WallClockTime(hour: secondOfDay / 3_600, minute: (secondOfDay % 3_600) / 60)!
        return (LocalDay(daysSinceEpoch: dayCount), time)
    }

    /// The Habiti day that `instant` belongs to (DAY-01). With a 03:00 boundary, 01:30 on Tuesday
    /// counts for Monday.
    public func habitDay(containing instant: Date) -> LocalDay {
        let (date, time) = wallClock(at: instant)
        return time < boundaries.boundary(startingDay: date) ? date.adding(days: -1) : date
    }

    /// The instant at which a floating time happens on a calendar date (DAY-03, DAY-04).
    ///
    /// - If the time doesn't exist because the clocks go forward, the result is the first valid
    ///   minute after it (01:30 on a 01:00 to 02:00 jump gives 02:00).
    /// - If the time happens twice because the clocks go back, the result is the first time.
    public func instant(of time: WallClockTime, on date: LocalDay) -> Date {
        let local = date.daysSinceEpoch * 86_400 + time.minutesSinceMidnight * 60
        let offsets = Set([-86_400, 0, 86_400].map { timeZone.secondsFromGMT(for: Self.date(local + $0)) })
        let valid = offsets
            .map { local - $0 }
            .filter { timeZone.secondsFromGMT(for: Self.date($0)) == local - $0 }
        if let first = valid.min() {
            return Self.date(first)
        }
        // A gap: the time was skipped. The transition lies between the instant the time would be
        // with the new (larger) offset and the instant with the old (smaller) offset.
        let sorted = offsets.sorted()
        var low = local - sorted.last! // before the transition
        var high = local - sorted.first! // after the transition
        let lowOffset = timeZone.secondsFromGMT(for: Self.date(low))
        while high - low > 1 {
            let mid = low + (high - low) / 2
            if timeZone.secondsFromGMT(for: Self.date(mid)) == lowOffset {
                low = mid
            } else {
                high = mid
            }
        }
        return Self.date(high)
    }

    /// The instant of a slot time on a Habiti day. With a 03:00 boundary, a 01:30 slot on Monday
    /// happens on the calendar date Tuesday (DAY-01).
    public func instant(ofSlot time: WallClockTime, onHabitDay day: LocalDay) -> Date {
        let boundary = boundaries.boundary(startingDay: day)
        let date = time < boundary ? day.adding(days: 1) : day
        return instant(of: time, on: date)
    }

    private static func date(_ seconds: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }
}

/// Which day weeks start on (DAY-05). Affects Week view, weekly quotas and weekly streak units.
public enum WeekStart: Sendable, Hashable {
    /// Follow the region of the given locale (the default: Monday in the UK, Sunday in the US).
    case region(Locale)
    /// A day chosen in Settings › Calendar.
    case fixed(Weekday)

    public var firstWeekday: Weekday {
        switch self {
        case .fixed(let weekday):
            return weekday
        case .region(let locale):
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = locale
            return Weekday(rawValue: calendar.firstWeekday) ?? .monday
        }
    }

    /// The first day of the week that contains `day`.
    public func startOfWeek(containing day: LocalDay) -> LocalDay {
        let back = (day.weekday.rawValue - firstWeekday.rawValue + 7) % 7
        return day.adding(days: -back)
    }

    /// The number of the week that contains `day`, and the year it belongs to (NAV-10). Week 1 is the
    /// first week with at least four days in the new year. With weeks from Monday this is the ISO
    /// standard.
    public func weekNumber(containing day: LocalDay) -> (week: Int, year: Int) {
        // The week belongs to the year that holds its fourth day.
        let middle = startOfWeek(containing: day).adding(days: 3)
        let dayOfYear = LocalDay(year: middle.year, month: 1, day: 1)!.days(until: middle)
        return (dayOfYear / 7 + 1, middle.year)
    }

    /// The seven days of the week that contains `day`, in order.
    public func week(containing day: LocalDay) -> [LocalDay] {
        let start = startOfWeek(containing: day)
        return (0..<7).map { start.adding(days: $0) }
    }
}
