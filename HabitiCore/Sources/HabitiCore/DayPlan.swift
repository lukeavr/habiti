import Foundation

/// The input the day planner needs about one habit.
public struct PlannedHabit: Sendable, Hashable {
    public var id: UUID
    public var sortOrder: Int
    public var rules: HabitRules
    /// False once the habit is archived or has ended.
    public var isActive: Bool
    /// The day the habit was archived. It is still shown on the days before it, when it was active
    /// (STA-05).
    public var archivedOn: LocalDay?

    public init(id: UUID, sortOrder: Int, rules: HabitRules, isActive: Bool = true, archivedOn: LocalDay? = nil) {
        self.id = id
        self.sortOrder = sortOrder
        self.rules = rules
        self.isActive = isActive
        self.archivedOn = archivedOn
    }
}

/// Habits due at one time on the timeline, stacked in sort order (DV-03).
public struct TimedGroup: Sendable, Hashable {
    public var time: WallClockTime
    public var habitIDs: [UUID]
}

/// What Day view shows for one day (spec 4.4).
public struct DayPlan: Sendable, Hashable {
    /// Untimed habits, in sort order (DV-02).
    public var anyTime: [UUID]
    /// Timed habits at their times, in day order. A habit with several times appears once per
    /// time (DV-03).
    public var timed: [TimedGroup]
    /// Today only: the other active habits, which can still be logged (DV-12). Empty for other days.
    public var notDue: [UUID]
    /// Every habit due on the day, in sort order, except quota habits. Counts for the header
    /// progress and perfect days (DV-01, PRF-01, PRF-05).
    public var due: [UUID]

    public var isEmpty: Bool { due.isEmpty }
}

public enum DayPlanner {
    /// Plans one day.
    ///
    /// - Habits that haven't started, have ended or are archived don't appear (OCC-01, ADD-01).
    /// - Past days show only the habits that were due (DV-09, FD4).
    /// - `dayStart` is the day boundary, so a 01:00 habit with a 03:00 boundary comes last.
    public static func plan(day: LocalDay, today: LocalDay, habits: [PlannedHabit], dayStart: WallClockTime = .midnight) -> DayPlan {
        let ordered = habits.sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
        var anyTime: [UUID] = []
        var byTime: [WallClockTime: [UUID]] = [:]
        var notDue: [UUID] = []
        var due: [UUID] = []

        for habit in ordered {
            // An archived habit keeps its history: on past days it still shows if it was due.
            let wasDue = habit.rules.isDue(on: day)
            if wasDue && (habit.isActive || day < min(habit.archivedOn ?? today, today)) {
                let version = habit.rules.version(on: day)
                // Quota habits sit in Any time with their period's progress, but are left out of
                // the day's due habits and perfect days (DV-02, PRF-05).
                if !version.frequency.isQuota {
                    due.append(habit.id)
                }
                if version.isAnyTime {
                    anyTime.append(habit.id)
                } else {
                    for time in version.times {
                        byTime[time, default: []].append(habit.id)
                    }
                }
            } else if day == today && habit.isActive && !habit.rules.startsLater(than: today) && !hasEnded(habit.rules, today: today) {
                notDue.append(habit.id)
            }
        }

        let timed = byTime.keys
            .sorted { minutesIntoDay($0, dayStart: dayStart) < minutesIntoDay($1, dayStart: dayStart) }
            .map { TimedGroup(time: $0, habitIDs: byTime[$0]!) }
        return DayPlan(anyTime: anyTime, timed: timed, notDue: notDue, due: due)
    }

    static func hasEnded(_ rules: HabitRules, today: LocalDay) -> Bool {
        guard let last = rules.lastDay else { return false }
        return last < today
    }

    /// Minutes from the start of the Habiti day (the day boundary) to `time`.
    public static func minutesIntoDay(_ time: WallClockTime, dayStart: WallClockTime) -> Int {
        (time.minutesSinceMidnight - dayStart.minutesSinceMidnight + 1_440) % 1_440
    }
}

/// One piece of the Day view timeline, top to bottom (DV-03, DV-11).
public enum TimelineItem: Sendable, Hashable {
    /// The habits due at one time.
    case group(WallClockTime)
    /// Empty time between two points, in minutes. The view gives it a height that grows with the
    /// gap, so rows never overlap or shrink.
    case gap(minutes: Int)
    /// A squeezed stretch of 2 hours or more with nothing due, shown as "3 quiet hours". `key` is
    /// the minute the stretch starts at, used to expand it.
    case quiet(key: Int, hours: Int, containsNow: Bool)
    /// The dotted line and text above a stretch that the user tapped open. Its gaps follow, and a tap on
    /// the text closes it again.
    case openQuiet(key: Int, hours: Int)
    /// The current time line.
    case now(WallClockTime)
}

public enum TimelineLayout {
    /// Gaps of this many minutes or more with nothing due are squeezed (DV-11).
    public static let quietMinimumMinutes = 120

    /// Lays out the timeline for a day from the day boundary to the next one.
    ///
    /// - Parameters:
    ///   - times: The times with habits due, in day order.
    ///   - dayStart: The day boundary.
    ///   - now: The current time, on today only.
    ///   - expanded: Quiet stretches the user tapped open, by their key.
    public static func layout(times: [WallClockTime], dayStart: WallClockTime, now: WallClockTime?, expanded: Set<Int> = []) -> [TimelineItem] {
        guard !times.isEmpty else { return now.map { [.now($0)] } ?? [] }
        let offsets = times.map { DayPlanner.minutesIntoDay($0, dayStart: dayStart) }
        let nowOffset = now.map { DayPlanner.minutesIntoDay($0, dayStart: dayStart) }
        var items: [TimelineItem] = []
        var previous = 0
        var nowPlaced = false

        func addSpace(from start: Int, to end: Int) {
            let length = end - start
            let nowInside = nowOffset.map { $0 >= start && $0 < end } ?? false
            if length >= quietMinimumMinutes {
                guard expanded.contains(start) else {
                    items.append(.quiet(key: start, hours: length / 60, containsNow: nowInside && !nowPlaced))
                    if nowInside { nowPlaced = true }
                    return
                }
                items.append(.openQuiet(key: start, hours: length / 60))
            }
            if nowInside, !nowPlaced, let nowOffset, let now {
                if nowOffset > start { items.append(.gap(minutes: nowOffset - start)) }
                items.append(.now(now))
                nowPlaced = true
                if end > nowOffset { items.append(.gap(minutes: end - nowOffset)) }
            } else if length > 0 {
                items.append(.gap(minutes: length))
            }
        }

        for (index, offset) in offsets.enumerated() {
            addSpace(from: previous, to: offset)
            items.append(.group(times[index]))
            previous = offset
        }
        addSpace(from: previous, to: 1_440)
        return items
    }
}

/// What a tap or swipe on a habit row does (spec 4.4, "Tap and swipe on a row").
public enum RowCommand: Sendable, Hashable {
    /// Mark a slot done (nil for an untimed slot).
    case markSlot(WallClockTime?)
    /// Undo a done slot.
    case unmarkSlot(WallClockTime?)
    /// Log the amount still needed to reach the target (OUT-03).
    case logRemaining(Double)
    /// Add the habit's own tap amount (DV-15).
    case addAmount(Double)
    /// Undo the newest entry, as a swipe right on a completed row does (DV-14, DV-15).
    case undoLatest
    /// Undo a "single tap completes" on a measured habit.
    case undoCompletion
    /// Open the log screen.
    case openLog
    /// Nothing to do (for example swiping a measured habit that is already complete).
    case none
}

public enum RowGesture: Sendable, Hashable {
    case tap
    case swipeRight
}

public enum RowCommands {
    /// Decides what a gesture on a row does.
    ///
    /// - Parameters:
    ///   - slot: The row's slot on the timeline (`.some(nil)` for the Any time strip), or nil for a
    ///     row that stands for the whole habit, such as in "Not due today". A whole-habit row marks
    ///     the next undone slot, or undoes the last one when all are done.
    ///   - tapAmount: The amount a tap adds, when `tap` is `.addAmount`. Nil means the habit's step.
    ///   - canUndoCompletion: Whether the occurrence has a "single tap completes" log to undo.
    public static func command(
        for gesture: RowGesture,
        version: HabitVersion,
        progress: OccurrenceProgress,
        slot: WallClockTime??,
        tap: TapBehaviour,
        tapAmount: Double? = nil,
        swipe: SwipeBehaviour,
        canUndoCompletion: Bool
    ) -> RowCommand {
        if gesture == .swipeRight && swipe == .openLog {
            return .openLog
        }
        switch version.tracking {
        case .simple:
            if let slot {
                return progress.isDone(slot: slot) ? .unmarkSlot(slot) : .markSlot(slot)
            }
            if let next = progress.nextUndoneSlot(in: version.slots) {
                return .markSlot(next)
            }
            let last = version.slots.last(where: { progress.isDone(slot: $0) }) ?? nil
            return .unmarkSlot(last)

        case .measured(let measure):
            let needed = ProgressCalculator.amountStillNeeded(measure: measure, progress: progress)
            if gesture == .tap && tap == .smart {
                return .openLog
            }
            if gesture == .tap && tap == .addAmount {
                return progress.isComplete ? .undoLatest : .addAmount(measure.tapAmount(tapAmount))
            }
            if progress.isComplete || needed <= 0 {
                if gesture == .tap {
                    return canUndoCompletion ? .undoCompletion : .openLog
                }
                return .none
            }
            return .logRemaining(needed)
        }
    }
}
