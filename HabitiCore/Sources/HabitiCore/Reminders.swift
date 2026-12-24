import Foundation

/// What the reminder planner needs to know about one habit.
public struct ReminderHabit: Sendable {
    public var id: UUID
    public var sortOrder: Int
    public var history: HabitHistory
    /// The habit's own reminder switch (spec 4.10).
    public var reminderOn: Bool
    /// False once the habit is archived or has ended.
    public var isActive: Bool

    public init(id: UUID, sortOrder: Int, history: HabitHistory, reminderOn: Bool, isActive: Bool) {
        self.id = id
        self.sortOrder = sortOrder
        self.history = history
        self.reminderOn = reminderOn
        self.isActive = isActive
    }
}

/// One local notification to schedule (spec 5.1).
public struct PlannedReminder: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        /// "Time to Meditate." for one timed slot (NTF-01).
        case slot(habitID: UUID, day: LocalDay, time: WallClockTime)
        /// "2 habits left today." (EVE-01). `names` holds up to 3 habit IDs, in sort order.
        case summary(day: LocalDay, left: Int, habitIDs: [UUID])
    }

    /// Built from habit, date and slot, so rescheduling replaces rather than duplicates (NTF-03).
    public var id: String
    public var kind: Kind
    public var fireAt: Date

    public init(id: String, kind: Kind, fireAt: Date) {
        self.id = id
        self.kind = kind
        self.fireAt = fireAt
    }
}

/// Works out which reminders to schedule (spec 5.1 and 5.3). Reminders are local notifications
/// scheduled on the device; no server is involved.
public enum ReminderPlanner {
    /// iOS allows 64 pending notifications per app: the soonest 60 reminders plus up to 4 evening
    /// summaries (NTF-02).
    public static let maximumSlots = 60
    public static let maximumSummaries = 4
    /// Reminders are scheduled up to 7 days ahead (NTF-02).
    public static let daysAhead = 7

    /// The notification ID for a slot: habit, date and slot (NTF-03).
    public static func slotID(habitID: UUID, day: LocalDay, time: WallClockTime) -> String {
        "slot.\(habitID.uuidString).\(day).\(time)"
    }

    /// The prefix shared by every slot reminder of one habit on one day, for auto-clear (5.4).
    public static func slotPrefix(habitID: UUID, day: LocalDay) -> String {
        "slot.\(habitID.uuidString).\(day)."
    }

    public static func summaryID(day: LocalDay) -> String {
        "summary.\(day)"
    }

    /// Plans every reminder from `now`.
    ///
    /// - Each timed slot of a due occurrence gets one reminder, unless the habit's reminder is off,
    ///   the habit is archived or paused, or the slot is already done (NTF-01, PAU-02).
    /// - Quota habits are always "any time", so they have no slot reminders.
    /// - The evening summary for a day counts the due habits not yet complete. It isn't planned if
    ///   nothing is left or nothing was due (EVE-01). Quota habits are left out, as in the day's
    ///   progress (PRF-05).
    public static func plan(
        habits: [ReminderHabit],
        now: Date,
        clock: DayClock,
        summaryTime: WallClockTime?
    ) -> [PlannedReminder] {
        let today = clock.habitDay(containing: now)
        let ordered = habits.filter(\.isActive).sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
        var slots: [PlannedReminder] = []
        var summaries: [PlannedReminder] = []

        for offset in 0...daysAhead {
            let day = today.adding(days: offset)
            var left: [UUID] = []
            for habit in ordered {
                let rules = habit.history.rules
                guard rules.isDue(on: day), !rules.isQuota(on: day) else { continue }
                let progress = habit.history.progress(on: day)
                if !progress.isComplete {
                    left.append(habit.id)
                }
                guard habit.reminderOn else { continue }
                let version = rules.version(on: day)
                for time in version.times {
                    if progress.isComplete || progress.isDone(slot: time) { continue }
                    let fireAt = clock.instant(ofSlot: time, onHabitDay: day)
                    guard fireAt > now else { continue }
                    slots.append(PlannedReminder(
                        id: slotID(habitID: habit.id, day: day, time: time),
                        kind: .slot(habitID: habit.id, day: day, time: time),
                        fireAt: fireAt
                    ))
                }
            }
            if let summaryTime, !left.isEmpty, summaries.count < maximumSummaries {
                let fireAt = clock.instant(ofSlot: summaryTime, onHabitDay: day)
                if fireAt > now {
                    summaries.append(PlannedReminder(
                        id: summaryID(day: day),
                        kind: .summary(day: day, left: left.count, habitIDs: Array(left.prefix(3))),
                        fireAt: fireAt
                    ))
                }
            }
        }

        let soonest = slots.sorted { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }.prefix(maximumSlots)
        return Array(soonest) + summaries
    }

    /// When a snoozed reminder comes back (spec 5.2): 10 minutes, 1 hour, or the evening summary
    /// time today. "This evening" is offered only before that time.
    public enum Snooze: String, Sendable, Hashable, CaseIterable {
        case tenMinutes
        case oneHour
        case thisEvening

        public func fireDate(after now: Date, clock: DayClock, summaryTime: WallClockTime) -> Date? {
            switch self {
            case .tenMinutes: return now.addingTimeInterval(10 * 60)
            case .oneHour: return now.addingTimeInterval(60 * 60)
            case .thisEvening:
                let evening = clock.instant(ofSlot: summaryTime, onHabitDay: clock.habitDay(containing: now))
                return evening > now ? evening : nil
            }
        }
    }
}
