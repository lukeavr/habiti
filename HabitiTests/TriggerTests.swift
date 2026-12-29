import Foundation
import HabitiCore
import Testing
import UserNotifications
@testable import Habiti

/// Shortcuts triggers with the stored data (spec 7.1). The rules themselves are tested in HabitiCore.
@MainActor
@Suite(.serialized)
struct TriggerTests {
    /// The texts of the signals a store has sent.
    private final class Sent {
        var texts: [String] = []
    }

    private func make() throws -> (store: HabitStore, sent: Sent) {
        let store = try TestStore.make()
        let sent = Sent()
        store.onSignals = { sent.texts += $0.map(\.text) }
        return (store, sent)
    }

    private func add(_ name: String, to store: HabitStore, target: Double? = nil) -> Habit {
        var draft = HabitDraft(today: store.today)
        draft.name = name
        draft.start = store.today.adding(days: -3)
        if let target {
            draft.tracking = .measured
            draft.unitSingular = "page"
            draft.unitPlural = "pages"
            draft.target = target
        }
        return store.create(from: draft)
    }

    private func complete(_ habit: Habit, in store: HabitStore, daysAgo: Int = 0, source: LogSource = .app) {
        store.perform(.markSlot(nil), on: habit, day: store.today.adding(days: -daysAgo), slot: .some(nil), source: source)
    }

    /// M4-51, M4-52, and TRG-05: from every place a habit can be completed.
    @Test func completingSendsItsSignalOnceADay() throws {
        let (store, sent) = try make()
        let habits = ["Read", "Walk", "Gym", "Water"].map { add($0, to: store) }
        store.addTrigger(.habitCompleted(habits[0].id))
        for percentage in [100, 50, 25] { store.addTrigger(.percentageReached(percentage)) }

        complete(habits[0], in: store)
        #expect(sent.texts == ["Habiti: Read completed", "Habiti: Today reached 25%"])
        // Undone and done again.
        store.undoLatestEntry(of: habits[0], day: store.today, slot: .some(nil))
        complete(habits[0], in: store)
        #expect(sent.texts.count == 2)

        complete(habits[1], in: store, source: .widget)
        #expect(sent.texts.last == "Habiti: Today reached 50%")
        store.completeFromNotification(habitID: habits[2].id, day: store.today, slot: nil)
        #expect(sent.texts.count == 3)
        _ = try store.shortcutLog(habits[3].id, amount: nil, on: store.today)
        #expect(sent.texts.last == "Habiti: Today reached 100%")
        #expect(sent.texts.count == 4)
    }

    /// M4-53.
    @Test func otherChangesSendNothing() throws {
        let (store, sent) = try make()
        let read = add("Read", to: store, target: 20)
        let walk = add("Walk", to: store)
        let gym = add("Gym", to: store)
        store.addTrigger(.habitCompleted(read.id))
        store.addTrigger(.habitCompleted(walk.id))
        store.addTrigger(.percentageReached(60))

        store.perform(.addAmount(10), on: read, day: store.today)
        complete(walk, in: store, daysAgo: 1)
        #expect(sent.texts.isEmpty)
        complete(gym, in: store)
        #expect(sent.texts.isEmpty, "1.5 of 3 is 50%")
        // Now 1.5 of 2 is done, but only because of the pause.
        store.pause(walk, from: store.today, until: nil)
        #expect(store.trackedHabits().filter { $0.counts(on: store.today, today: store.today) }.count == 2)
        #expect(sent.texts.isEmpty)
        store.archive(read)
        #expect(sent.texts.isEmpty)
    }

    /// M4-115, M4-116.
    @Test func partOfAHabitCountsForItsPart() throws {
        let (store, sent) = try make()
        let simple = ["Walk", "Gym", "Water", "Stretch"].map { add($0, to: store) }
        let read = add("Read", to: store, target: 20)
        store.addTrigger(.habitCompleted(read.id))
        for percentage in [80, 90, 100] { store.addTrigger(.percentageReached(percentage)) }

        simple.forEach { complete($0, in: store) }
        #expect(sent.texts == ["Habiti: Today reached 80%"])
        store.perform(.addAmount(9), on: read, day: store.today)
        #expect(sent.texts.count == 1)
        store.perform(.addAmount(1), on: read, day: store.today)
        #expect(sent.texts.last == "Habiti: Today reached 90%")
        // Less, and then more again.
        store.saveLog(for: read, day: store.today, newTotal: 5, done: nil, slot: nil, note: "")
        store.saveLog(for: read, day: store.today, newTotal: 15, done: nil, slot: nil, note: "")
        #expect(sent.texts.count == 2)
        #expect(Statistics.completion(of: store.trackedHabits(), range: store.today...store.today, today: store.today).percentage == 80, "Everything else counts completed habits")
        store.perform(.addAmount(5), on: read, day: store.today)
        #expect(Array(sent.texts.dropFirst(2)) == ["Habiti: Read completed", "Habiti: Today reached 100%"])
    }

    /// TRG-06, M4-56, TRG-11.
    @Test func textsStayAndTriggersGoWithTheirHabit() throws {
        let (store, sent) = try make()
        let read = add("Read", to: store)
        let other = add("Read", to: store)
        store.addTrigger(.habitCompleted(read.id))
        store.addTrigger(.habitCompleted(other.id))
        #expect(store.settings.triggers.all.map(\.text) == ["Habiti: Read completed", "Habiti: Read 2 completed"])

        read.name = "Read a book"
        store.save()
        complete(read, in: store)
        #expect(sent.texts == ["Habiti: Read completed"])

        store.delete(other)
        #expect(store.settings.triggers.all.map(\.habitID) == [read.id])
        store.deleteAllHabits()
        #expect(store.settings.triggers.all.isEmpty)
    }

    /// M4-60.
    @Test func aBackupBringsTheTriggersBack() throws {
        let (store, _) = try make()
        let read = add("Read", to: store)
        let walk = add("Walk", to: store)
        store.addTrigger(.habitCompleted(read.id))
        store.addTrigger(.percentageReached(50))
        complete(read, in: store)
        let saved = store.settings.triggers.all
        let backup = try Backup.read(store.makeBackup(appearance: TestStore.appearance()).data())

        let (other, sent) = try make()
        try other.restore(backup, appearance: TestStore.appearance())
        #expect(other.settings.triggers.all == saved)
        #expect(sent.texts.isEmpty)
        // Half was reached in the backup, so it doesn't count again today.
        complete(try #require(other.habit(id: walk.id)), in: other)
        #expect(sent.texts.isEmpty)
    }

    /// NTF-08: with iOS's own dictionaries.
    @Test(arguments: [("Brush teeth", "brush teeth"), ("Meditate", "meditate"), ("Drink water", "drink water"),
                      ("Duolingo", "Duolingo"), ("Spanish", "Spanish"), ("YouTube", "YouTube")])
    func namesInReminders(name: String, expected: String) {
        #expect(ReminderScheduler.inSentence(name) == expected)
    }

    /// TRG-06: iOS seems to run an automation with a title filter for a notification without a title.
    @Test func remindersHaveATitle() throws {
        let (store, _) = try make()
        let read = add("Read", to: store)
        let scheduler = ReminderScheduler()
        func content(_ kind: PlannedReminder.Kind) -> UNNotificationContent? {
            let reminder = PlannedReminder(id: "test", kind: kind, fireAt: .now)
            return scheduler.makeRequest(reminder, habits: [read.id: read], settings: store.settings)?.content
        }
        let time = try #require(WallClockTime(hour: 8, minute: 0))
        let reminder = content(.slot(habitID: read.id, day: store.today, time: time))
        #expect(reminder?.title == "Habiti")
        #expect(reminder?.body == "Time to read.")
        #expect(content(.summary(day: store.today, left: 2, habitIDs: [read.id]))?.title == "2 habits left today.")
        #expect(content(.summary(day: store.today, left: 2, habitIDs: [read.id]))?.body == "read")
    }
}
