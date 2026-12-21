import Foundation

/// Stores a schedule as iCalendar recurrence rule text (RRULE), so it can be tested against known
/// calendar results (SCH-06).
///
/// M1 covers the simple presets. Habiti's own fields for cycles, quotas, pattern grids and "after
/// last completion" are added with the full schedule engine in M2.
///
/// One Habiti rule differs from plain iCalendar: "monthly on the 29th, 30th or 31st" falls on the
/// last day of shorter months (OCC-03), where iCalendar would skip those months.
public enum RRule {
    private static let codes: [(Weekday, String)] = [
        (.monday, "MO"), (.tuesday, "TU"), (.wednesday, "WE"), (.thursday, "TH"),
        (.friday, "FR"), (.saturday, "SA"), (.sunday, "SU"),
    ]

    /// The rule text for a frequency, such as "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR".
    public static func text(for frequency: Frequency) -> String {
        switch frequency {
        case .everyDay:
            return "FREQ=DAILY"
        case .weekly(let days):
            let list = codes.filter { days.contains($0.0) }.map(\.1).joined(separator: ",")
            return "FREQ=WEEKLY;BYDAY=\(list)"
        case .everyNDays(let n):
            return n <= 1 ? "FREQ=DAILY" : "FREQ=DAILY;INTERVAL=\(n)"
        case .monthly(let day):
            return "FREQ=MONTHLY;BYMONTHDAY=\(day)"
        }
    }

    /// Reads rule text written by `text(for:)`. Returns nil for text it doesn't understand.
    public static func frequency(from text: String) -> Frequency? {
        var parts: [String: String] = [:]
        for pair in text.split(separator: ";") {
            let sides = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard sides.count == 2 else { return nil }
            parts[sides[0].uppercased()] = sides[1].uppercased()
        }
        switch parts["FREQ"] {
        case "DAILY":
            let interval = parts["INTERVAL"].flatMap(Int.init) ?? 1
            guard interval >= 1 else { return nil }
            return interval == 1 ? .everyDay : .everyNDays(interval)
        case "WEEKLY":
            guard let list = parts["BYDAY"] else { return nil }
            var days = Set<Weekday>()
            for code in list.split(separator: ",") {
                guard let match = codes.first(where: { $0.1 == code }) else { return nil }
                days.insert(match.0)
            }
            guard !days.isEmpty else { return nil }
            return .weekly(on: days)
        case "MONTHLY":
            guard let day = parts["BYMONTHDAY"].flatMap(Int.init), (1...31).contains(day) else { return nil }
            return .monthly(onDay: day)
        default:
            return nil
        }
    }
}

/// Which preset a frequency matches in the schedule editor (SCH-01). M1 has the simple presets.
public enum SchedulePreset: String, Sendable, Hashable, CaseIterable {
    case everyDay
    case weekdays
    case weekends
    case weeklyOnDays
    case everyNDays
    case monthly

    public init(_ frequency: Frequency) {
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
        }
    }
}
