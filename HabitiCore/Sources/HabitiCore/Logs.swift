import Foundation

/// What a completion log records (spec 9.1).
public enum LogKind: String, Sendable, Hashable, Codable {
    /// A simple habit's slot marked done.
    case slotDone
    /// An amount added to a measured habit. Can be negative, to correct the total (LOG-04).
    case amount
    /// "Single tap completes": the whole occurrence marked complete. On a measured habit it
    /// carries the amount that was still needed (OUT-03).
    case markComplete
    /// A note with no change to progress (LOG-06).
    case noteOnly
}

/// One entry in a habit's log. Logs are only ever added, never edited in place (SYN-01).
public struct LogEntry: Sendable, Hashable, Identifiable {
    public var id: UUID
    /// The day of the occurrence this log belongs to (after the day boundary, DAY-01).
    public var day: LocalDay
    public var kind: LogKind
    /// The slot for slotDone logs, or nil for an untimed slot.
    public var slot: WallClockTime?
    /// The amount for amount and markComplete logs on measured habits.
    public var amount: Double
    public var note: String
    /// When the log was written.
    public var loggedAt: Date
    /// The user action that created this log. Undo removes every log of one action (DV-08).
    public var actionID: UUID

    public init(
        id: UUID = UUID(),
        day: LocalDay,
        kind: LogKind,
        slot: WallClockTime? = nil,
        amount: Double = 0,
        note: String = "",
        loggedAt: Date = Date(),
        actionID: UUID = UUID()
    ) {
        self.id = id
        self.day = day
        self.kind = kind
        self.slot = slot
        self.amount = amount
        self.note = note
        self.loggedAt = loggedAt
        self.actionID = actionID
    }
}

/// Where an occurrence stands so far (spec 3.3). An open occurrence shows "to do" or "in progress"
/// until it is complete or partial; once its window closes, `outcome` says how it ended.
public enum ProgressState: Sendable, Hashable {
    /// Nothing logged.
    case toDo
    /// Something logged, but not yet partial.
    case inProgress
    case partial
    case complete
}

/// The progress of one occurrence, worked out from its logs (OUT-01).
public struct OccurrenceProgress: Sendable, Hashable {
    public var state: ProgressState
    /// The slots that are done, for simple habits. Contains nil for a done untimed slot.
    public var doneSlots: Set<WallClockTime?>
    /// The total so far, for measured habits.
    public var total: Double
    /// The number of slots in the occurrence (1 for "Any time").
    public var slotCount: Int

    /// How the occurrence ended, once its window has closed (G4). An occurrence that isn't at least
    /// partial has failed.
    public var outcome: Outcome {
        switch state {
        case .complete: return .complete
        case .partial: return .partial
        case .toDo, .inProgress: return .failed
        }
    }

    /// The outcome so far of an open occurrence, for streaks (STK-02): nil until it is at least
    /// partial, so it never breaks a streak.
    public var openOutcome: Outcome? {
        switch state {
        case .complete: return .complete
        case .partial: return .partial
        case .toDo, .inProgress: return nil
        }
    }

    public var isComplete: Bool { state == .complete }

    /// How full the row's circle is, from 0 to 1.
    public func fraction(measure: Measure?) -> Double {
        if let measure {
            guard measure.target > 0 else { return state == .complete ? 1 : 0 }
            return min(max(total / measure.target, 0), 1)
        }
        guard slotCount > 0 else { return 0 }
        return Double(doneSlots.count) / Double(slotCount)
    }

    /// Whether one slot is done.
    public func isDone(slot: WallClockTime?) -> Bool {
        doneSlots.contains(slot)
    }

    /// The first slot not yet done, in time order, or nil if all are done.
    public func nextUndoneSlot(in slots: [WallClockTime?]) -> WallClockTime?? {
        slots.first { !doneSlots.contains($0) }
    }
}

public enum ProgressCalculator {
    /// Works out the progress of the occurrence on one day from that day's logs.
    ///
    /// - Simple habits: complete when every slot is done, partial when some are (OUT table).
    ///   Several "slot done" or "mark complete" logs for the same slot count once, so two devices
    ///   marking the same habit done offline count once (SYN-02).
    /// - Measured habits: the total of the day's amounts against the version's target. With
    ///   several times, the target applies to the whole occurrence (OUT-02).
    public static func progress(version: HabitVersion, logs: [LogEntry]) -> OccurrenceProgress {
        let slots = version.slots
        switch version.tracking {
        case .simple:
            var done = Set<WallClockTime?>()
            for log in logs {
                switch log.kind {
                case .markComplete:
                    done.formUnion(slots)
                case .slotDone:
                    // A slot that no longer exists (after an edit to the times) still counts
                    // towards the occurrence: it fills the first undone slot.
                    if slots.contains(log.slot) {
                        done.insert(log.slot)
                    } else if let free = slots.first(where: { !done.contains($0) }) {
                        done.insert(free)
                    }
                case .amount:
                    // A habit changed from measured to simple keeps its logs (EDT-03); an amount
                    // logged on a simple day counts as done.
                    if log.amount > 0, let free = slots.first(where: { !done.contains($0) }) {
                        done.insert(free)
                    }
                case .noteOnly:
                    break
                }
            }
            let state: ProgressState
            if done.count >= slots.count {
                state = .complete
            } else if done.isEmpty {
                state = .toDo
            } else {
                state = .partial
            }
            return OccurrenceProgress(state: state, doneSlots: done, total: Double(done.count), slotCount: slots.count)

        case .measured(let measure):
            var total = 0.0
            var marked = false
            for log in logs {
                switch log.kind {
                case .amount, .markComplete:
                    total += log.amount
                    if log.kind == .markComplete && log.amount == 0 { marked = true }
                case .slotDone:
                    // A habit changed from simple to measured: an old "done" counts as complete.
                    marked = true
                case .noteOnly:
                    break
                }
            }
            total = Amount.rounded(total)
            let state: ProgressState
            if marked || Amount.isAtLeast(total, measure.target) {
                state = .complete
            } else if total > 0 && Amount.isAtLeast(total, measure.partialThreshold) {
                state = .partial
            } else if total > 0 {
                state = .inProgress
            } else {
                state = .toDo
            }
            return OccurrenceProgress(state: state, doneSlots: [], total: total, slotCount: slots.count)
        }
    }

    /// The amount still needed to reach the target, logged by "single tap completes" on a measured
    /// habit so that Statistics totals stay honest (OUT-03).
    public static func amountStillNeeded(measure: Measure, progress: OccurrenceProgress) -> Double {
        max(Amount.rounded(measure.target - progress.total), 0)
    }
}

/// A habit's rules and logs together, for working out progress and streaks.
public struct HabitHistory: Sendable {
    public var rules: HabitRules
    /// Logs grouped by the day of their occurrence.
    public var logsByDay: [LocalDay: [LogEntry]]

    public init(rules: HabitRules, logs: [LogEntry]) {
        self.rules = rules
        self.logsByDay = Dictionary(grouping: logs, by: \.day)
    }

    /// The progress of the occurrence on `day`, judged with the version in force that day. Days
    /// that aren't due can still have extra logs (DV-13), and are judged the same way.
    public func progress(on day: LocalDay) -> OccurrenceProgress {
        ProgressCalculator.progress(version: rules.version(on: day), logs: logsByDay[day] ?? [])
    }

    /// Current and best streaks (spec 3.4). Every due day before today is closed; today, if due,
    /// is open and never breaks a streak. Not-due days are skipped, and extra logs on them never
    /// help or hurt (STK-03, DV-13).
    public func streaks(today: LocalDay) -> StreakSummary {
        let closed = rules.occurrences(from: rules.start, through: today.adding(days: -1))
            .map { progress(on: $0).outcome }
        let open = rules.isDue(on: today) ? progress(on: today).openOutcome : nil
        return StreakCalculator.summarize(closed: closed, open: open)
    }

    /// The unit a streak is counted in (STK-05): days for habits due every day, occurrences for
    /// the other simple presets. Quotas (weeks and months) arrive in M2.
    public func streakUnit(today: LocalDay) -> StreakUnit {
        if case .everyDay = rules.version(on: today).frequency {
            return .days
        }
        return .occurrences
    }
}

/// What a streak is counted in (STK-05).
public enum StreakUnit: Sendable, Hashable {
    case days
    case weeks
    case months
    case occurrences
}
