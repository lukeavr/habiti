import Foundation

/// How a Habitify habit becomes a Habiti habit: suggestions the user can change in the preview
/// (spec 4.19.3).
public struct HabitifySuggestion: Sendable, Hashable {
    /// Simple for one-a-day counts, otherwise measured (IMP-14, FP15).
    public var isMeasured: Bool
    public var unitSingular: String
    public var unitPlural: String
    /// Nil when the habit has no Completed days, so the user has to enter one (IMP-13).
    public var target: Double?
    /// The repeat schedule suggested from the recent weekday pattern (IMP-15, FP16).
    public var frequency: Frequency

    public init(for habit: HabitifyHabit) {
        (unitSingular, unitPlural) = Self.unit(habit.unit)
        target = Self.target(habit.rows)
        isMeasured = !(habit.unit.lowercased() == "rep" && target == 1)
        frequency = Self.frequency(habit.rows)
    }

    /// IMP-12: min, rep, sec and hr become words. Any other unit is used as typed.
    public static func unit(_ unit: String) -> (singular: String, plural: String) {
        switch unit.lowercased() {
        case "min": return ("minute", "minutes")
        case "rep": return ("time", "times")
        case "sec": return ("second", "seconds")
        case "hr": return ("hour", "hours")
        default: return (unit, unit)
        }
    }

    /// IMP-13: the most common amount on Completed days in the last 90 days of rows (ties go to the
    /// smaller amount), or in the whole history if that window has none.
    public static func target(_ rows: [HabitifyRow]) -> Double? {
        guard let last = rows.last?.day else { return nil }
        let completed = rows.filter { $0.status == .completed && $0.amount > 0 }
        let recent = completed.filter { $0.day.days(until: last) < 90 }
        var tally: [Double: Int] = [:]
        for row in recent.isEmpty ? completed : recent { tally[row.amount, default: 0] += 1 }
        guard let most = tally.values.max() else { return nil }
        return tally.filter { $0.value == most }.keys.min()
    }

    /// IMP-15, from the 8 weeks that end on the habit's last row.
    public static func frequency(_ rows: [HabitifyRow]) -> Frequency {
        guard let last = rows.last?.day else { return .everyDay }
        let recent = rows.filter { $0.day.days(until: last) < 56 }
        guard recent.count >= 6 else { return .everyDay }

        // One to five weekdays that hold at least 90% of the rows, each with at least 3.
        var perWeekday: [Weekday: Int] = [:]
        for row in recent { perWeekday[row.day.weekday, default: 0] += 1 }
        let ranked = perWeekday.sorted { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }
        var chosen = Set<Weekday>()
        var held = 0
        for (weekday, count) in ranked.prefix(5) {
            guard count >= 3 else { break }
            chosen.insert(weekday)
            held += count
            if held * 10 >= recent.count * 9 { return .weekly(on: chosen) }
        }

        if recent.filter({ $0.day.days(until: last) < 28 }).count >= 20 { return .everyDay }

        // Otherwise N times a week: the median number of Completed or Failed rows in the weeks that
        // have any. Weeks are counted back from the last row, and a median between two whole
        // numbers rounds up.
        var perWeek: [Int: Int] = [:]
        for row in recent where row.status != .skipped {
            perWeek[row.day.days(until: last) / 7, default: 0] += 1
        }
        let sorted = perWeek.values.sorted()
        guard !sorted.isEmpty else { return .everyDay }
        let middle = sorted.count / 2
        let median = sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle] + 1) / 2
        return median >= 7 ? .everyDay : .quota(times: max(median, 1), per: .week)
    }
}

/// What adding Habitify days to a habit changes: the log entries to add and, when some of them come
/// before the habit's start, its earlier start and the schedule version that covers them.
public struct HabitifyMerge: Sendable {
    public var entries: [LogEntry]
    /// The new start date, when it moves back.
    public var newStart: LocalDay?
    /// A copy of the habit's earliest version, in force from the new start. The habit's own first
    /// version stays as it was, so cycles and "every N days" keep counting from the same day and
    /// Habiti's own days don't change (IMP-19).
    public var addedVersion: HabitVersion?

    /// What adding `rows` to an existing habit does.
    ///
    /// - Parameters:
    ///   - importedDays: Days that already have an imported entry. They are left as they are.
    ///   - firstOwnLog: The first day with a log made in Habiti. Only days before it are added,
    ///     because Habiti's own record always wins (IMP-25).
    ///   - ownStart: For a habit made in Habiti, its own start date. Only days before it are added
    ///     (IMP-19).
    public init(adding rows: [HabitifyRow], to rules: HabitRules, importedDays: Set<LocalDay> = [], firstOwnLog: LocalDay? = nil, ownStart: LocalDay? = nil, today: LocalDay) {
        let new = rows.filter { row in
            guard row.day <= today, !importedDays.contains(row.day) else { return false }
            if let firstOwnLog, row.day >= firstOwnLog { return false }
            if let ownStart, row.day >= ownStart { return false }
            return true
        }
        entries = new.compactMap { Self.entry(for: $0, version: rules.version(on: $0.day), today: today) }
        if let first = new.first?.day, first < rules.start {
            newStart = first
            var version = rules.versions[0]
            version.effectiveFrom = first
            addedVersion = version
        }
    }

    /// The rules for a habit made by the import (IMP-17): in force from its first row.
    public static func newRules(rows: [HabitifyRow], frequency: Frequency, tracking: Tracking, today: LocalDay, weekStart: Weekday) -> HabitRules {
        let start = rows.first?.day ?? today
        return HabitRules(start: start, versions: [HabitVersion(effectiveFrom: start, frequency: frequency, tracking: tracking)], weekStart: weekStart)
    }

    /// The habit's rules after the merge.
    public func rules(from rules: HabitRules) -> HabitRules {
        guard let newStart, let addedVersion else { return rules }
        return HabitRules(start: newStart, end: rules.end, versions: [addedVersion] + rules.versions, pauses: rules.pauses, weekStart: rules.weekStart)
    }

    /// Each row becomes one imported log entry (IMP-20). A row for today becomes an ordinary log, so
    /// today stays open and can still be added to or undone (IMP-22).
    static func entry(for row: HabitifyRow, version: HabitVersion, today: LocalDay) -> LogEntry? {
        guard row.day == today else {
            return LogEntry(day: row.day, kind: .imported, amount: row.amount, importedStatus: row.status)
        }
        guard row.amount > 0, row.status != .skipped else { return nil }
        if version.tracking.isMeasured {
            return LogEntry(day: row.day, kind: .amount, amount: row.amount)
        }
        let slots = version.slots
        return slots.count == 1 ? LogEntry(day: row.day, kind: .slotDone, slot: slots[0]) : LogEntry(day: row.day, kind: .markComplete)
    }
}

/// Whether a Habitify habit can add its history to a habit already in Habiti (IMP-19).
public enum HabitifyMatch: Sendable, Hashable {
    /// They can be combined. When `unitDiffers`, the imported amounts take the existing unit.
    case canAdd(unitDiffers: Bool)
    /// One is simple and the other measured.
    case differentTracking(existingIsMeasured: Bool)
    /// The habit ends after a number of times, so an earlier start would change when it ends.
    case endsAfterCount

    public init(suggestion: HabitifySuggestion, existing rules: HabitRules, today: LocalDay) {
        if case .afterOccurrences = rules.end {
            self = .endsAfterCount
            return
        }
        let tracking = rules.currentVersion(today: today).tracking
        guard tracking.isMeasured == suggestion.isMeasured else {
            self = .differentTracking(existingIsMeasured: tracking.isMeasured)
            return
        }
        let same = tracking.measure.map {
            $0.unitSingular.lowercased() == suggestion.unitSingular.lowercased() || $0.unitPlural.lowercased() == suggestion.unitPlural.lowercased()
        } ?? true
        self = .canAdd(unitDiffers: !same)
    }

    /// Names match ignoring case and spaces.
    public static func sameName(_ a: String, _ b: String) -> Bool {
        func key(_ name: String) -> String { name.lowercased().filter { !$0.isWhitespace } }
        return key(a) == key(b)
    }
}
