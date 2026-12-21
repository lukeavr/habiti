import Foundation
import HabitiCore

// Converts between the stored SwiftData records and HabitiCore's value types, which hold the rules.

extension LocalDay {
    /// The day as stored: days since 1 January 1970.
    var number: Int { daysSinceEpoch }

    init(number: Int) {
        self.init(daysSinceEpoch: number)
    }

    /// Noon on this day in the current time zone, for date pickers and formatting.
    var date: Date {
        DayClock(timeZone: .current).instant(of: WallClockTime(hour: 12, minute: 0)!, on: self)
    }

    /// The calendar day that `date` shows in the current time zone (ignoring the day boundary).
    init(date: Date) {
        let day = DayClock(timeZone: .current).wallClock(at: date).day
        self.init(daysSinceEpoch: day.daysSinceEpoch)
    }
}

extension WallClockTime {
    /// Today at this time, for time pickers.
    var date: Date {
        DayClock(timeZone: .current).instant(of: self, on: LocalDay(date: .now))
    }

    init(date: Date) {
        let time = DayClock(timeZone: .current).wallClock(at: date).time
        self.init(hour: time.hour, minute: time.minute)!
    }

    init?(minutes: Int) {
        guard minutes >= 0 else { return nil }
        self.init(hour: minutes / 60, minute: minutes % 60)
    }

    /// The time in the device's own format, such as 07:00 or 7:00 AM.
    var formatted: String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func parseList(_ text: String) -> [WallClockTime] {
        text.split(separator: ",").compactMap { part in
            let pieces = part.split(separator: ":").compactMap { Int($0) }
            guard pieces.count == 2 else { return nil }
            return WallClockTime(hour: pieces[0], minute: pieces[1])
        }
    }

    static func listText(_ times: [WallClockTime]) -> String {
        times.map(\.description).joined(separator: ",")
    }
}

extension ScheduleVersion {
    var value: HabitVersion {
        let tracking: Tracking
        if trackingKind == "measured" {
            tracking = .measured(Measure(
                unitSingular: unitSingular,
                unitPlural: unitPlural,
                target: target,
                step: step,
                partialMinimum: partialMinimum
            ))
        } else {
            tracking = .simple
        }
        return HabitVersion(
            effectiveFrom: LocalDay(number: effectiveFromDay),
            frequency: RRule.frequency(from: rule) ?? .everyDay,
            times: WallClockTime.parseList(times),
            tracking: tracking
        )
    }

    func update(from version: HabitVersion, dayBoundary: WallClockTime) {
        effectiveFromDay = version.effectiveFrom.number
        rule = RRule.text(for: version.frequency)
        times = WallClockTime.listText(version.times)
        dayBoundaryMinutes = dayBoundary.minutesSinceMidnight
        switch version.tracking {
        case .simple:
            trackingKind = "simple"
        case .measured(let measure):
            trackingKind = "measured"
            unitSingular = measure.unitSingular
            unitPlural = measure.unitPlural
            target = measure.target
            step = measure.step
            partialMinimum = measure.partialMinimum
        }
    }
}

extension CompletionLog {
    var value: LogEntry {
        LogEntry(
            id: id,
            day: LocalDay(number: day),
            kind: LogKind(rawValue: kind) ?? .noteOnly,
            slot: WallClockTime(minutes: slotMinutes),
            amount: amount,
            note: note,
            loggedAt: loggedAt,
            actionID: actionID
        )
    }
}

extension Habit {
    var end: ScheduleEnd {
        switch endKind {
        case "date": return .onDate(LocalDay(number: endDay))
        case "count": return .afterOccurrences(max(endCount, 1))
        default: return .never
        }
    }

    func setEnd(_ end: ScheduleEnd) {
        switch end {
        case .never:
            endKind = "never"
        case .onDate(let day):
            endKind = "date"
            endDay = day.number
        case .afterOccurrences(let count):
            endKind = "count"
            endCount = count
        }
    }

    var sortedVersions: [ScheduleVersion] {
        (versions ?? []).sorted { $0.effectiveFromDay < $1.effectiveFromDay }
    }

    var rules: HabitRules {
        var values = sortedVersions.map(\.value)
        if values.isEmpty {
            let start = LocalDay(number: startDay)
            values = [HabitVersion(effectiveFrom: start, frequency: .everyDay)]
        }
        return HabitRules(start: LocalDay(number: startDay), end: end, versions: values)
    }

    var history: HabitHistory {
        HabitHistory(rules: rules, logs: (logs ?? []).map(\.value))
    }

    var isActive: Bool { archivedAt == nil }

    var planned: PlannedHabit {
        PlannedHabit(id: id, sortOrder: sortOrder, rules: rules, isActive: isActive)
    }

    var tapBehaviour: TapBehaviour? {
        tapOverride.flatMap(TapBehaviour.init(rawValue:))
    }

    var swipeBehaviour: SwipeBehaviour? {
        swipeOverride.flatMap(SwipeBehaviour.init(rawValue:))
    }

    func logs(on day: LocalDay) -> [CompletionLog] {
        (logs ?? []).filter { $0.day == day.number }
    }
}
