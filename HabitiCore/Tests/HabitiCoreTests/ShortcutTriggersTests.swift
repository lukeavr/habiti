import Foundation
import Testing
@testable import HabitiCore

/// Wednesday.
private let today = d(2026, 12, 23)

private func tracked(_ frequency: Frequency = .everyDay, tracking: Tracking = .simple, times: [WallClockTime] = [], logs: [LogEntry] = []) -> TrackedHabit {
    let start = today.adding(days: -10)
    let rules = HabitRules(start: start, versions: [HabitVersion(effectiveFrom: start, frequency: frequency, times: times, tracking: tracking)], pauses: [])
    return TrackedHabit(id: UUID(), sortOrder: 0, history: HabitHistory(rules: rules, logs: logs))
}

private func done(_ day: LocalDay = today, slot: WallClockTime? = nil) -> LogEntry {
    LogEntry(day: day, kind: .slotDone, slot: slot, loggedAt: utc(day.year, day.month, day.day, 9, 0))
}

@Suite("Shortcuts triggers (TRG-01 to TRG-11)")
struct ShortcutTriggersTests {
    private let read = UUID()
    private let walk = UUID()

    private func progress(_ percentage: Int?, done: Set<UUID> = [], on day: LocalDay = today) -> TriggerProgress {
        TriggerProgress(day: day, completedHabits: done, percentage: percentage)
    }

    private func triggers(_ events: ShortcutTrigger.Event...) -> ShortcutTriggers {
        var triggers = ShortcutTriggers()
        for event in events {
            triggers.add(event, progress: progress(0)) { "\(event.code) \($0)" }
        }
        return triggers
    }

    @Test("M4-51 a habit sends one signal a day, also after undoing it and doing it again")
    func oncePerDay() {
        var triggers = triggers(.habitCompleted(read))
        #expect(triggers.completed(read, progress: progress(50, done: [read])).count == 1)
        #expect(triggers.completed(read, progress: progress(50, done: [read])).isEmpty)
        let tomorrow = today.adding(days: 1)
        #expect(triggers.completed(read, progress: progress(50, done: [read], on: tomorrow)).count == 1)
    }

    @Test("A habit's trigger only follows its own habit")
    func ownHabit() {
        var triggers = triggers(.habitCompleted(read))
        #expect(triggers.completed(walk, progress: progress(100, done: [read, walk])).isEmpty)
    }

    @Test("M4-52 one completion that passes several levels sends them all, lowest first")
    func lowestFirst() {
        var triggers = triggers(.percentageReached(100), .percentageReached(50), .habitCompleted(read), .percentageReached(25))
        #expect(triggers.completed(walk, progress: progress(12, done: [walk])).isEmpty)
        let sent = triggers.completed(read, progress: progress(50, done: [walk, read]))
        #expect(sent.map(\.event) == [.habitCompleted(read), .percentageReached(25), .percentageReached(50)])
        // The percentage drops and rises again.
        #expect(triggers.completed(walk, progress: progress(50, done: [walk])).isEmpty)
        #expect(triggers.completed(walk, progress: progress(100, done: [walk])).map(\.event) == [.percentageReached(100)])
    }

    @Test("M4-53 a trigger added, changed or switched on when it is already reached waits for the next day")
    func alreadyReached() throws {
        var triggers = ShortcutTriggers()
        let now = progress(50, done: [read])
        triggers.add(.habitCompleted(read), progress: now) { "Read \($0)" }
        let added = triggers.add(.percentageReached(25), progress: now) { "25 \($0)" }
        let level = try #require(added)
        #expect(triggers.completed(read, progress: now).isEmpty)
        triggers.change(level.id, to: .percentageReached(50), progress: now) { "50 \($0)" }
        #expect(triggers.completed(walk, progress: progress(60, done: [walk])).isEmpty)
        // One that isn't reached yet still sends today.
        triggers.change(level.id, to: .percentageReached(75), progress: progress(60)) { "75 \($0)" }
        #expect(triggers.completed(walk, progress: progress(80, done: [walk])).map(\.text) == ["75 1"])

        triggers.setOn(false, for: level.id, progress: now)
        #expect(triggers.countOn == 1)
        let tomorrow = today.adding(days: 1)
        #expect(triggers.completed(walk, progress: progress(80, done: [walk], on: tomorrow)).isEmpty)
        triggers.setOn(true, for: level.id, progress: progress(80, done: [walk], on: tomorrow))
        #expect(triggers.completed(walk, progress: progress(90, done: [walk], on: tomorrow)).isEmpty)
    }

    @Test("Deleting a trigger and adding it again doesn't send a second signal that day")
    func addedAgain() {
        var triggers = triggers(.habitCompleted(read))
        #expect(triggers.completed(read, progress: progress(10, done: [read])).count == 1)
        triggers.remove(triggers.all[0].id)
        triggers.add(.habitCompleted(read), progress: progress(0)) { "Read \($0)" }
        #expect(triggers.completed(read, progress: progress(10, done: [read])).isEmpty)
    }

    @Test("M4-56 no trigger twice, and different texts for habits with the same name")
    func texts() {
        var triggers = ShortcutTriggers()
        let name = { (number: Int) in number == 1 ? "Habiti: Read completed" : "Habiti: Read \(number) completed" }
        triggers.add(.habitCompleted(read), progress: progress(0), text: name)
        let again = triggers.add(.habitCompleted(read), progress: progress(0), text: name)
        #expect(again == nil)
        triggers.add(.habitCompleted(walk), progress: progress(0), text: name)
        #expect(triggers.all.map(\.text) == ["Habiti: Read completed", "Habiti: Read 2 completed"])
    }

    @Test("Triggers of a deleted habit go, and the others stay")
    func deletedHabit() {
        var triggers = triggers(.habitCompleted(read), .habitCompleted(walk), .percentageReached(25))
        triggers.keep(habits: [walk])
        #expect(triggers.all.map(\.event) == [.habitCompleted(walk), .percentageReached(25)])
    }

    @Test("M4-59 today's percentage is the one of Get Completion, with quotas left out")
    func samePercentage() {
        let habits = [
            tracked(logs: [done()]),
            tracked(),
            tracked(times: [t(8, 0), t(20, 0)], logs: [done(slot: t(8, 0))]),
            tracked(tracking: .measured(Measure(unitSingular: "page", unitPlural: "pages", target: 20)), logs: [
                LogEntry(day: today, kind: .amount, amount: 10, loggedAt: utc(2026, 12, 23, 9, 0)),
            ]),
            tracked(.quota(times: 3, per: .week), logs: [done()]),
        ]
        let progress = TriggerProgress(day: today, habits: habits)
        #expect(progress.percentage == 25)
        #expect(progress.percentage == Statistics.completion(of: habits, range: today...today, today: today).percentage)
        // A partial habit isn't complete, and a quota habit is complete on a day it is done.
        #expect(progress.completedHabits == [habits[0].id, habits[4].id])
    }

    @Test("Nothing due reaches no percentage")
    func nothingDue() {
        var triggers = triggers(.percentageReached(5))
        #expect(triggers.completed(read, progress: progress(nil, done: [read])).isEmpty)
    }

    @Test("M4-60 a backup keeps the triggers and their texts, and restoring sends nothing")
    func backup() throws {
        let original = triggers(.habitCompleted(read), .percentageReached(25))
        var settings = Backup.Settings()
        settings.triggers = original.all
        let file = try Backup(createdAt: utc(2026, 12, 23, 9, 0), app: "1", habits: [], holidays: [], imports: [], settings: settings).data()
        let saved = try #require(Backup.read(file).settings.triggers)
        #expect(saved == original.all)

        var restored = ShortcutTriggers()
        restored.restore(saved, progress: progress(30, done: [read]))
        #expect(restored.completed(read, progress: progress(30, done: [read])).isEmpty)
    }

    @Test("The settings can be saved and read again")
    func saved() throws {
        var triggers = triggers(.habitCompleted(read), .percentageReached(25))
        _ = triggers.completed(read, progress: progress(10, done: [read]))
        let copy = try JSONDecoder().decode(ShortcutTriggers.self, from: JSONEncoder().encode(triggers))
        #expect(copy == triggers)
        #expect(ShortcutTrigger.Event(code: "percentage:26") == nil)
        #expect(ShortcutTrigger.Event(code: "month:25") == nil)
    }
}
