import Foundation
import HabitiCore

/// Text built from habit data. Plural rules live in the String Catalog (ACC-05).
enum Wording {
    /// An amount with one decimal place at most, without ".0" when whole (FP4), in the device's
    /// number format.
    static func amount(_ value: Double) -> String {
        Amount.rounded(value).formatted(.number.precision(.fractionLength(0...1)))
    }

    /// "12 of 20 pages" (DV-04, LOG-01).
    static func progress(total: Double, measure: Measure) -> String {
        let unit = measure.unit(for: measure.target)
        return String(localized: "\(amount(total)) of \(amount(measure.target)) \(unit)")
    }

    /// "of 20 pages", under the big number on the log screen (LOG-01).
    static func ofTarget(_ measure: Measure) -> String {
        String(localized: "of \(amount(measure.target)) \(measure.unit(for: measure.target))")
    }

    /// The streak shown on a row: "12 days" (DV-04, STK-05).
    static func streak(_ count: Int, unit: StreakUnit) -> String {
        switch unit {
        case .days: return String(localized: "\(count) days")
        case .weeks: return String(localized: "\(count) weeks")
        case .months: return String(localized: "\(count) months")
        case .occurrences: return String(localized: "\(count) in a row")
        }
    }

    /// The day header: "Monday 21 December" (DV-01).
    static func dayTitle(_ day: LocalDay) -> String {
        day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// A short date: "Mon 4 Jan".
    static func shortDate(_ day: LocalDay) -> String {
        day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func weekdayName(_ weekday: Weekday) -> String {
        var calendar = Calendar.current
        calendar.locale = .current
        return calendar.weekdaySymbols[weekday.rawValue - 1]
    }

    static func shortWeekdayName(_ weekday: Weekday) -> String {
        Calendar.current.shortWeekdaySymbols[weekday.rawValue - 1]
    }

    /// Weekdays in the order of the week start (DAY-05).
    static var orderedWeekdays: [Weekday] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { Weekday(rawValue: (first - 1 + $0) % 7 + 1)! }
    }

    /// A plain-English summary of a schedule, such as "Every 2 days" (spec 4.10, SCH-03).
    static func schedule(_ frequency: Frequency) -> String {
        switch frequency {
        case .everyDay:
            return String(localized: "Every day")
        case .weekly(let days):
            if days == Weekday.workdays { return String(localized: "Weekdays") }
            if days == Weekday.weekend { return String(localized: "Weekends") }
            if days.count == 7 { return String(localized: "Every day") }
            let names = orderedWeekdays.filter(days.contains).map(shortWeekdayName)
            return String(localized: "Every \(names.formatted(.list(type: .and)))")
        case .everyNDays(let n):
            return n <= 1 ? String(localized: "Every day") : String(localized: "Every \(n) days")
        case .monthly(let day):
            let ordinal = day.formatted(.number.notation(.automatic))
            return String(localized: "Monthly on day \(ordinal)")
        }
    }

    /// "Every day · 07:00 · simple"-style summary for a version.
    static func summary(_ version: HabitVersion) -> String {
        let times = version.isAnyTime
            ? String(localized: "Any time")
            : version.times.map(\.formatted).formatted(.list(type: .and))
        return [schedule(version.frequency), times].joined(separator: " · ")
    }
}
