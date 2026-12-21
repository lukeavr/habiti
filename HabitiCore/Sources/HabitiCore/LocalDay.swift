import Foundation

/// A day of the week. Raw values match Foundation's `Calendar` weekday numbers (Sunday = 1).
public enum Weekday: Int, CaseIterable, Sendable, Hashable, Codable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    /// Monday to Friday.
    public static let workdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    /// Saturday and Sunday.
    public static let weekend: Set<Weekday> = [.saturday, .sunday]
}

/// A calendar date with no time and no time zone, such as "Monday 21 December 2026".
///
/// Habiti reasons about days, not instants. Arithmetic is done on a plain day count in the
/// proleptic Gregorian calendar, so it is exact, fast, and identical on every platform.
public struct LocalDay: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Creates a day. Returns nil if the date does not exist (for example 30 February).
    public init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), day >= 1, day <= LocalDay.daysIn(month: month, year: year) else {
            return nil
        }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Creates a day from a day count, where 0 is 1 January 1970.
    public init(daysSinceEpoch: Int) {
        // Howard Hinnant's civil_from_days algorithm.
        let z = daysSinceEpoch + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        self.year = yoe + era * 400 + (m <= 2 ? 1 : 0)
        self.month = m
        self.day = d
    }

    /// Days since 1 January 1970 (negative before it).
    public var daysSinceEpoch: Int {
        // Howard Hinnant's days_from_civil algorithm.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = month > 2 ? month - 3 : month + 9
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /// A day far in the future, used for pauses that run "until I resume".
    public static let distantFuture = LocalDay(year: 9999, month: 12, day: 31)!

    public var weekday: Weekday {
        // 1 January 1970 was a Thursday (raw value 5).
        let index = ((daysSinceEpoch % 7) + 7 + 4) % 7 // 0 = Sunday
        return Weekday(rawValue: index + 1)!
    }

    public func adding(days: Int) -> LocalDay {
        LocalDay(daysSinceEpoch: daysSinceEpoch + days)
    }

    public func adding(weeks: Int) -> LocalDay {
        adding(days: weeks * 7)
    }

    /// Adds calendar months. A day that doesn't exist in the target month falls on its last day
    /// (31 January + 1 month = 28 or 29 February).
    public func adding(months: Int) -> LocalDay {
        let total = year * 12 + (month - 1) + months
        let newYear = total >= 0 ? total / 12 : (total - 11) / 12
        let newMonth = total - newYear * 12 + 1
        let newDay = min(day, LocalDay.daysIn(month: newMonth, year: newYear))
        return LocalDay(year: newYear, month: newMonth, day: newDay)!
    }

    /// The number of days from this day to `other` (positive if `other` is later).
    public func days(until other: LocalDay) -> Int {
        other.daysSinceEpoch - daysSinceEpoch
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        lhs.daysSinceEpoch < rhs.daysSinceEpoch
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    public static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    /// ISO format, such as 2026-12-21.
    public var description: String {
        let y = String(year)
        let m = month < 10 ? "0\(month)" : "\(month)"
        let d = day < 10 ? "0\(day)" : "\(day)"
        return "\(y)-\(m)-\(d)"
    }
}

/// A wall-clock time with no date and no time zone ("floating"), such as 07:00 (DAY-03).
public struct WallClockTime: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let hour: Int
    public let minute: Int

    public init?(hour: Int, minute: Int) {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        self.hour = hour
        self.minute = minute
    }

    public static let midnight = WallClockTime(hour: 0, minute: 0)!

    public var minutesSinceMidnight: Int { hour * 60 + minute }

    public static func < (lhs: WallClockTime, rhs: WallClockTime) -> Bool {
        lhs.minutesSinceMidnight < rhs.minutesSinceMidnight
    }

    public var description: String {
        (hour < 10 ? "0\(hour)" : "\(hour)") + ":" + (minute < 10 ? "0\(minute)" : "\(minute)")
    }
}

/// Days can be counted through, so a range of days such as a week can be iterated.
extension LocalDay: Strideable {
    public func distance(to other: LocalDay) -> Int {
        days(until: other)
    }

    public func advanced(by n: Int) -> LocalDay {
        adding(days: n)
    }
}
