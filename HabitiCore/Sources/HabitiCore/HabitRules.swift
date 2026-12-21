import Foundation

/// One version of a habit's schedule, times and tracking, in force from a given day (spec 3.7).
///
/// Every habit keeps a list of versions. Each past day is judged with the version in force that
/// day, so editing a habit never rewrites its history (EDT-01).
public struct HabitVersion: Sendable, Hashable, Codable {
    /// The first day this version applies to.
    public var effectiveFrom: LocalDay
    /// Which days the habit is due.
    public var frequency: Frequency
    /// Reminder times within the day, in order. Empty means "Any time".
    public var times: [WallClockTime]
    public var tracking: Tracking

    /// The most times one occurrence can have (spec 4.10).
    public static let maximumTimes = 12

    public init(effectiveFrom: LocalDay, frequency: Frequency, times: [WallClockTime] = [], tracking: Tracking = .simple) {
        self.effectiveFrom = effectiveFrom
        self.frequency = frequency
        self.times = Array(Set(times)).sorted().prefix(Self.maximumTimes).map { $0 }
        self.tracking = tracking
    }

    /// The slots of one occurrence: one per time, or a single untimed slot (nil) for "Any time".
    public var slots: [WallClockTime?] {
        times.isEmpty ? [nil] : times.map { $0 }
    }

    public var isAnyTime: Bool { times.isEmpty }

    /// Whether `other` changes anything that is judged per day (EDT-01): schedule, times,
    /// tracking, unit, target, step or partial minimum.
    public func hasSameRules(as other: HabitVersion) -> Bool {
        frequency == other.frequency && times == other.times && tracking == other.tracking
    }
}

/// Everything that decides when a habit is due: its start and end, its versions and its pauses.
public struct HabitRules: Sendable, Hashable {
    public var start: LocalDay
    public var end: ScheduleEnd
    /// Versions, oldest first. Never empty.
    public private(set) var versions: [HabitVersion]
    /// Days on which the habit is paused (arrives in M2). Inclusive ranges.
    public var pauses: [ClosedRange<LocalDay>]

    public init(start: LocalDay, end: ScheduleEnd = .never, versions: [HabitVersion], pauses: [ClosedRange<LocalDay>] = []) {
        precondition(!versions.isEmpty, "A habit needs at least one version")
        self.start = start
        self.end = end
        self.versions = versions.sorted { $0.effectiveFrom < $1.effectiveFrom }
        self.pauses = pauses
    }

    /// The version in force on `day`. Days before the first version use the first version.
    public func version(on day: LocalDay) -> HabitVersion {
        versions.last(where: { $0.effectiveFrom <= day }) ?? versions[0]
    }

    /// The version in force today, as shown in the edit sheet.
    public func currentVersion(today: LocalDay) -> HabitVersion {
        version(on: today)
    }

    /// Saves an edit made today (EDT-01). If the new rules differ, they apply from today: an
    /// existing version that starts today is replaced, and later ones are dropped. Today's
    /// occurrence is then judged by the new version, even if it already has logs (EDT-02).
    public mutating func apply(_ edited: HabitVersion, today: LocalDay) {
        // A habit that hasn't started yet has no history to protect, so the change applies from
        // its start.
        let effective = max(today, start)
        var new = edited
        new.effectiveFrom = effective
        if version(on: effective).hasSameRules(as: new) {
            return
        }
        versions.removeAll { $0.effectiveFrom >= effective }
        versions.append(new)
    }

    /// The day-by-day schedule for one version. Every N days counts from the later of the habit's
    /// start and the day the version took effect, so "Every 2 days" chosen today is due today.
    func schedule(for version: HabitVersion) -> Schedule {
        let anchor = version == versions[0] ? start : max(start, version.effectiveFrom)
        var schedule = Schedule(frequency: version.frequency, start: anchor, pauses: pauses)
        schedule.end = .never
        return schedule
    }

    private func isScheduledIgnoringEnd(_ day: LocalDay) -> Bool {
        guard day >= start else { return false }
        return schedule(for: version(on: day)).isScheduledIgnoringEnd(day)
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
        let lower = max(first, start)
        guard lower <= last else { return [] }
        return (0...lower.days(until: last)).map { lower.adding(days: $0) }.filter(isDue(on:))
    }

    /// The last day the habit can be due, or nil if it never ends. For "Ends after N times" this
    /// counts scheduled occurrences whatever their outcome, so it is known in advance (OCC-02).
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
            for _ in 0..<Schedule.searchLimitInDays {
                if isScheduledIgnoringEnd(day) {
                    found += 1
                    if found == count { return day }
                }
                day = day.adding(days: 1)
            }
            return nil
        }
    }

    /// Whether the habit hasn't started yet on `today` (ADD-01).
    public func startsLater(than today: LocalDay) -> Bool {
        start > today
    }
}

/// How far back a day can be logged or undone (G6, DV-09).
public enum LoggingWindow {
    /// Days older than this many days before today can't be changed.
    public static let daysBack = 7

    /// Whether `day` can be logged on `today`: today, or up to 7 days back. Future days can't.
    public static func canLog(_ day: LocalDay, today: LocalDay) -> Bool {
        day <= today && day.days(until: today) <= daysBack
    }
}
