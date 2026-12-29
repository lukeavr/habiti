import Foundation
import HabitiCore
import SwiftData

// Shortcuts triggers (spec 7.1). The rules are in HabitiCore's `ShortcutTriggers`; this gives them the
// habits, and hands the signals to send to `ReminderScheduler`.

extension HabitStore {
    /// What has been reached today, for the triggers.
    private var triggerProgress: TriggerProgress {
        TriggerProgress(day: today, habits: trackedHabits())
    }

    /// Called after each log. A habit that has just become complete for today sends its own signal (TRG-02).
    /// A log that does more of a habit, also a part of it, sends those of the percentages it has reached
    /// (TRG-03). A log that takes something away, or is for an earlier day, sends none.
    func checkTriggers(_ habit: Habit, day: LocalDay, before: HabitHistory) {
        guard day == today, settings.triggers.countOn > 0 else { return }
        let after = history(of: habit)
        let measure = after.rules.version(on: day).tracking.measure
        let old = before.progress(on: day), new = after.progress(on: day)
        guard new.share(measure: measure) > old.share(measure: measure) else { return }
        var triggers = settings.triggers
        let reached = triggers.logged(habit.id, completes: new.isComplete, progress: triggerProgress)
        settings.triggers = triggers
        if !reached.isEmpty { onSignals(reached) }
    }

    @discardableResult
    func addTrigger(_ event: ShortcutTrigger.Event) -> ShortcutTrigger? {
        let progress = triggerProgress
        return settings.triggers.add(event, progress: progress) { text(for: event, number: $0) }
    }

    func changeTrigger(_ id: UUID, to event: ShortcutTrigger.Event) {
        let progress = triggerProgress
        settings.triggers.change(id, to: event, progress: progress) { text(for: event, number: $0) }
    }

    func setTrigger(_ id: UUID, on: Bool) {
        let progress = triggerProgress
        settings.triggers.setOn(on, for: id, progress: progress)
    }

    /// The triggers of a backup, once its habits are in place (TRG-11).
    func restoreTriggers(_ saved: [ShortcutTrigger]) {
        let progress = triggerProgress
        settings.triggers.restore(saved, progress: progress)
        removeTriggersOfDeletedHabits()
    }

    /// Deleting a habit deletes its trigger (TRG-11).
    func removeTriggersOfDeletedHabits() {
        guard settings.triggers.all.contains(where: { $0.habitID != nil }),
              let habits = try? context.fetch(FetchDescriptor<Habit>()) else { return }
        var triggers = settings.triggers
        triggers.keep(habits: Set(habits.map(\.id)))
        if triggers != settings.triggers { settings.triggers = triggers }
    }

    /// The text an automation looks for (TRG-06). It starts with "Habiti:", so that a habit called Read
    /// doesn't match one called Proofread.
    private func text(for event: ShortcutTrigger.Event, number: Int) -> String {
        switch event {
        case .habitCompleted(let id):
            let name = habit(id: id)?.name ?? ""
            return number == 1
                ? String(localized: "Habiti: \(name) completed")
                : String(localized: "Habiti: \(name) \(number.formatted()) completed")
        case .percentageReached(let percentage):
            return String(localized: "Habiti: Today reached \(Wording.percent(Double(percentage) / 100))")
        }
    }
}
