import Foundation

/// Stores a schedule as iCalendar recurrence rule text (RRULE) plus Habiti's own fields, so it can
/// be tested against known calendar results (SCH-06).
///
/// The calendar part uses standard RRULE parts (FREQ, INTERVAL, BYDAY, BYMONTH, BYMONTHDAY).
/// Habiti's own layers are written as extension parts in the same text:
///
/// - `X-HABITI-QUOTA=3` with FREQ=WEEKLY or FREQ=MONTHLY: done on any 3 days of each week or month.
/// - `X-HABITI-AFTER=4D` (or 2W): due again 4 days (2 weeks) after the last completion.
/// - `X-HABITI-PATTERN=10:1,2,3,6,7`: a 10-day pattern grid with days 1, 2, 3, 6 and 7 ticked.
/// - `X-HABITI-CYCLE=3W/1M`: active for 3 weeks, then rest for 1 month, repeating.
///
/// One Habiti rule differs from plain iCalendar: "monthly on the 29th, 30th or 31st" falls on the
/// last day of shorter months (OCC-03), where iCalendar would skip those months.
public enum RRule {
    private static let codes: [(Weekday, String)] = [
        (.monday, "MO"), (.tuesday, "TU"), (.wednesday, "WE"), (.thursday, "TH"),
        (.friday, "FR"), (.saturday, "SA"), (.sunday, "SU"),
    ]

    private static func dayList(_ days: Set<Weekday>) -> String {
        codes.filter { days.contains($0.0) }.map(\.1).joined(separator: ",")
    }

    private static func spanText(_ span: CalendarSpan) -> String {
        let unit: String
        switch span.unit {
        case .days: unit = "D"
        case .weeks: unit = "W"
        case .months: unit = "M"
        }
        return "\(span.count)\(unit)"
    }

    private static func span(from text: String) -> CalendarSpan? {
        guard let last = text.last, let count = Int(text.dropLast()), count > 0 else { return nil }
        switch last {
        case "D": return CalendarSpan(count, .days)
        case "W": return CalendarSpan(count, .weeks)
        case "M": return CalendarSpan(count, .months)
        default: return nil
        }
    }

    /// The rule text for a frequency and an optional cycle, such as
    /// "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR" or "FREQ=DAILY;INTERVAL=2;X-HABITI-CYCLE=3W/1M".
    public static func text(for frequency: Frequency, cycle: Cycle? = nil) -> String {
        var text: String
        switch frequency {
        case .everyDay:
            text = "FREQ=DAILY"
        case .weekly(let days):
            text = "FREQ=WEEKLY;BYDAY=\(dayList(days))"
        case .everyNDays(let n):
            text = n <= 1 ? "FREQ=DAILY" : "FREQ=DAILY;INTERVAL=\(n)"
        case .monthly(let day):
            text = "FREQ=MONTHLY;BYMONTHDAY=\(day)"
        case .everyNWeeks(let n, let days):
            text = n <= 1 ? "FREQ=WEEKLY;BYDAY=\(dayList(days))" : "FREQ=WEEKLY;INTERVAL=\(n);BYDAY=\(dayList(days))"
        case .everyNMonths(let n, let day):
            text = n <= 1 ? "FREQ=MONTHLY;BYMONTHDAY=\(day)" : "FREQ=MONTHLY;INTERVAL=\(n);BYMONTHDAY=\(day)"
        case .yearly(let n, let month, let day):
            text = "FREQ=YEARLY" + (n > 1 ? ";INTERVAL=\(n)" : "") + ";BYMONTH=\(month);BYMONTHDAY=\(day)"
        case .quota(let times, let per):
            text = "FREQ=\(per == .week ? "WEEKLY" : "MONTHLY");X-HABITI-QUOTA=\(times)"
        case .afterCompletion(let span):
            text = "FREQ=DAILY;X-HABITI-AFTER=\(spanText(span))"
        case .pattern(let length, let days):
            text = "FREQ=DAILY;X-HABITI-PATTERN=\(length):" + days.sorted().map(String.init).joined(separator: ",")
        }
        if let cycle {
            text += ";X-HABITI-CYCLE=\(spanText(cycle.on))/\(spanText(cycle.off))"
        }
        return text
    }

    /// Reads rule text written by `text(for:cycle:)`. Returns nil for text it doesn't understand.
    public static func parse(_ text: String) -> (frequency: Frequency, cycle: Cycle?)? {
        var parts: [String: String] = [:]
        for pair in text.split(separator: ";") {
            let sides = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard sides.count == 2 else { return nil }
            parts[sides[0].uppercased()] = sides[1].uppercased()
        }

        var cycle: Cycle?
        if let text = parts["X-HABITI-CYCLE"] {
            let sides = text.split(separator: "/").map(String.init)
            guard sides.count == 2, let on = span(from: sides[0]), let off = span(from: sides[1]) else { return nil }
            cycle = Cycle(on: on, off: off)
        }
        let interval = parts["INTERVAL"].flatMap(Int.init) ?? 1
        guard interval >= 1 else { return nil }

        func weekdays() -> Set<Weekday>? {
            guard let list = parts["BYDAY"] else { return nil }
            var days = Set<Weekday>()
            for code in list.split(separator: ",") {
                guard let match = codes.first(where: { $0.1 == code }) else { return nil }
                days.insert(match.0)
            }
            return days.isEmpty ? nil : days
        }
        func monthDay() -> Int? {
            guard let day = parts["BYMONTHDAY"].flatMap(Int.init), (1...31).contains(day) else { return nil }
            return day
        }

        let frequency: Frequency
        switch parts["FREQ"] {
        case "DAILY":
            if let after = parts["X-HABITI-AFTER"] {
                guard let span = span(from: after), span.unit != .months else { return nil }
                frequency = .afterCompletion(span)
            } else if let pattern = parts["X-HABITI-PATTERN"] {
                let sides = pattern.split(separator: ":", maxSplits: 1).map(String.init)
                guard sides.count == 2, let length = Int(sides[0]), (2...28).contains(length) else { return nil }
                let days = Set(sides[1].split(separator: ",").compactMap { Int($0) }.filter { (1...length).contains($0) })
                guard !days.isEmpty else { return nil }
                frequency = .pattern(length: length, days: days)
            } else {
                frequency = interval == 1 ? .everyDay : .everyNDays(interval)
            }
        case "WEEKLY":
            if let quota = parts["X-HABITI-QUOTA"] {
                guard let times = Int(quota), (1...7).contains(times) else { return nil }
                frequency = .quota(times: times, per: .week)
            } else {
                guard let days = weekdays() else { return nil }
                frequency = interval == 1 ? .weekly(on: days) : .everyNWeeks(interval, on: days)
            }
        case "MONTHLY":
            if let quota = parts["X-HABITI-QUOTA"] {
                guard let times = Int(quota), (1...31).contains(times) else { return nil }
                frequency = .quota(times: times, per: .month)
            } else {
                guard let day = monthDay() else { return nil }
                frequency = interval == 1 ? .monthly(onDay: day) : .everyNMonths(interval, onDay: day)
            }
        case "YEARLY":
            guard let month = parts["BYMONTH"].flatMap(Int.init), (1...12).contains(month), let day = monthDay() else { return nil }
            frequency = .yearly(every: interval, month: month, day: day)
        default:
            return nil
        }
        return (frequency, cycle)
    }

    /// Reads the frequency from rule text, ignoring any cycle.
    public static func frequency(from text: String) -> Frequency? {
        parse(text)?.frequency
    }
}

/// Which row a schedule matches in the schedule editor (SCH-01): presets first, then After last
/// completion, Pattern grid and Custom.
public enum SchedulePreset: String, Sendable, Hashable, CaseIterable {
    case everyDay
    case weekdays
    case weekends
    case weeklyOnDays
    case timesPerWeek
    case everyNDays
    case monthly
    case afterCompletion
    case pattern
    case custom

    public init(_ frequency: Frequency, cycle: Cycle? = nil) {
        if cycle != nil {
            self = .custom
            return
        }
        switch frequency {
        case .everyDay:
            self = .everyDay
        case .weekly(let days):
            if days == Weekday.workdays {
                self = .weekdays
            } else if days == Weekday.weekend {
                self = .weekends
            } else if days.count == 7 {
                self = .everyDay
            } else {
                self = .weeklyOnDays
            }
        case .everyNDays(let n):
            self = n <= 1 ? .everyDay : .everyNDays
        case .monthly:
            self = .monthly
        case .quota(_, let per):
            self = per == .week ? .timesPerWeek : .custom
        case .afterCompletion:
            self = .afterCompletion
        case .pattern:
            self = .pattern
        case .everyNWeeks, .everyNMonths, .yearly:
            self = .custom
        }
    }
}
