import Foundation
import HabitiCore

/// Why a Shortcuts action couldn't do what was asked. Shortcuts and Siri show the message (SC-02, SC-03).
enum ShortcutProblem: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case habitGone
    case notDue(habit: String)
    case tooOld
    case inFuture
    case imported
    case noAmount
    case notYet

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .habitGone: return "That habit isn't in Habiti any more. Choose another one."
        case .notDue(let habit): return "\(habit) wasn't due on that day."
        case .tooOld: return "Days older than a week can't be changed."
        case .inFuture: return "That day hasn't come yet."
        case .imported: return "Days imported from Habitify can't be changed."
        case .noAmount: return "The amount must be more than 0."
        case .notYet: return "Those days haven't come yet."
        }
    }
}

/// What Get Habit Status and Log Habit report about one habit on one day (section 7).
struct HabitDayStatus: Equatable {
    var habit: String
    /// "Complete", "Partial", "Not done" or "Not due".
    var state: String
    var amount: Double?
    var target: Double?
    var unit: String?
    var perfectStreak: Int
    var partialStreak: Int
    /// "12 of 20 pages", "1 of 3 this week", or nil for a habit that is simply done or not.
    var progress: String?
    var streakText: String
}

extension HabitStore {
    /// Get Completion (SC-04): for all habits, or for one.
    func shortcutCompletion(of id: UUID?, period: CompletionPeriod) async throws -> (completion: Completion, message: String) {
        let habit = try id.map(shortcutHabit)
        let tracked = trackedHabits().filter { habit == nil || $0.id == habit?.id }
        let today = self.today
        guard let range = period.range(today: today, weekStart: .fixed(HabitCalendar.weekStart), firstDay: Overviews.firstDay(of: tracked)) else {
            throw ShortcutProblem.notYet
        }
        // Years of history take a moment, so they are counted away from the main thread, as on Statistics.
        let completion = await Task.detached(priority: .userInitiated) {
            Statistics.completion(of: tracked, range: range, today: today)
        }.value
        let title = Wording.completionPeriod(period, range: range)
        let name = habit.map { String(localized: "\($0.name), \(title)") } ?? title
        guard let percentage = completion.percentage else {
            return (completion, String(localized: "\(name): Nothing was due."))
        }
        let percent = Wording.percent(Double(percentage) / 100)
        return (completion, String(localized: "\(name): \(percent). \(completion.completed) of \(completion.due) done."))
    }

    /// Finds a habit that a shortcut names. Archived habits can't be logged.
    private func shortcutHabit(_ id: UUID) throws -> Habit {
        guard let habit = habit(id: id), habit.isActive else { throw ShortcutProblem.habitGone }
        return habit
    }

    /// Get Habit Status.
    func shortcutStatus(of id: UUID, on day: LocalDay) throws -> HabitDayStatus {
        let habit = try shortcutHabit(id)
        let history = self.history(of: habit)
        let progress = history.progress(on: day)
        let quota = history.quotaProgress(containing: day)
        let measure = history.rules.version(on: day).tracking.measure
        let state: String
        switch history.displayState(on: day) {
        case .complete: state = String(localized: "Complete")
        case .partial: state = String(localized: "Partial")
        case .toDo, .inProgress:
            state = habit.rules.isDue(on: day) ? String(localized: "Not done") : String(localized: "Not due")
        }
        let streaks = history.streaks(today: today)
        var text: String?
        if let measure {
            text = Wording.progress(total: progress.total, measure: measure)
        } else if let quota {
            text = Wording.quota(quota)
        } else if progress.slotCount > 1 {
            text = String(localized: "\(progress.doneSlots.count) of \(progress.slotCount) done")
        }
        return HabitDayStatus(
            habit: habit.name, state: state,
            amount: measure == nil ? nil : progress.total, target: measure?.target, unit: measure?.unit(for: measure?.target ?? 0),
            perfectStreak: streaks.currentPerfect, partialStreak: streaks.currentPartial, progress: text,
            streakText: Wording.streak(streaks.currentPerfect, unit: history.streakUnit(today: today))
        )
    }

    /// Log Habit: adds an amount, or marks the habit complete when there is none (OUT-03). Returns the new
    /// status and what to say.
    func shortcutLog(_ id: UUID, amount: Double?, on day: LocalDay) throws -> (status: HabitDayStatus, message: String) {
        let habit = try shortcutHabit(id)
        guard day <= today else { throw ShortcutProblem.inFuture }
        guard LoggingWindow.canLog(day, today: today) else { throw ShortcutProblem.tooOld }
        let history = self.history(of: habit)
        let due = history.rules.isDue(on: day)
        // SC-02: a habit that isn't due today can still be logged (DV-12), but not on a past day.
        guard due || day == today else { throw ShortcutProblem.notDue(habit: habit.name) }
        guard !habit.isImported(day) else { throw ShortcutProblem.imported }
        let version = history.rules.version(on: day)
        let progress = history.progress(on: day)

        var logged: String?
        if let measure = version.tracking.measure {
            if let amount {
                guard Amount.rounded(amount) > 0 else { throw ShortcutProblem.noAmount }
                perform(.addAmount(Amount.rounded(amount)), on: habit, day: day, source: .shortcut)
                logged = String(localized: "Logged \(Wording.quantity(Amount.rounded(amount), measure: measure)) of \(habit.name).")
            } else {
                let needed = ProgressCalculator.amountStillNeeded(measure: measure, progress: progress)
                if needed > 0 {
                    perform(.logRemaining(needed), on: habit, day: day, source: .shortcut)
                    logged = String(localized: "Logged \(Wording.quantity(needed, measure: measure)) of \(habit.name).")
                }
            }
        } else if !progress.isComplete {
            perform(.markSlot(progress.nextUndoneSlot(in: version.slots) ?? nil), on: habit, day: day, source: .shortcut)
            logged = String(localized: "Logged \(habit.name).")
        }

        let status = try shortcutStatus(of: id, on: day)
        guard let logged else { return (status, String(localized: "\(habit.name) is already complete.")) }
        // SC-02: "Meditate isn't due today. Logged anyway."
        guard due else { return (status, String(localized: "\(habit.name) isn't due today. Logged anyway.")) }
        guard let progress = status.progress else { return (status, logged) }
        let total = day == today ? String(localized: "\(progress) today.") : String(localized: "\(progress) on \(Wording.shortDate(day)).")
        // A quota already says which week or month it is for.
        let ending = version.frequency.isQuota && version.tracking.measure == nil ? progress + "." : total
        return (status, logged + " " + ending)
    }
}
