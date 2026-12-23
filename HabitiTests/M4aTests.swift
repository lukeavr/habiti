import Foundation
import HabitiCore
import SwiftData
import Testing
@testable import Habiti

/// Tests of M4a that need the stored data: custom taps, and backup and restore.
@MainActor
@Suite(.serialized)
struct M4aTests {
    private func teeth(in store: HabitStore, from start: LocalDay) -> Habit {
        var draft = HabitDraft(today: store.today)
        draft.name = "Teeth"
        draft.start = start
        draft.tracking = .measured
        draft.unitSingular = "minute"
        draft.unitPlural = "minutes"
        draft.target = 2
        draft.tapOverride = .addAmount
        return store.create(from: draft)
    }

    // MARK: Custom taps (DV-15, M4-22)

    private func tap(_ habit: Habit, in store: HabitStore) {
        let history = store.history(of: habit)
        let command = RowCommands.command(
            for: .tap, version: history.rules.version(on: store.today), progress: history.progress(on: store.today), slot: .some(nil),
            tap: habit.tapBehaviour ?? store.settings.tapDefault, tapAmount: habit.tapAmount, swipe: .complete, canUndoCompletion: false
        )
        store.perform(command, on: habit, day: store.today, slot: .some(nil))
    }

    @Test func aTapAddsAnAmountAndAThirdUndoes() throws {
        let store = try TestStore.make()
        let habit = teeth(in: store, from: store.today)
        // It starts at the habit's step (SET-05).
        #expect(habit.tapAmount == 1)
        func total() -> Double { store.history(of: habit).progress(on: store.today).total }

        tap(habit, in: store)
        #expect(total() == 1)
        #expect(store.history(of: habit).displayState(on: store.today) == .partial)
        #expect(store.toast?.message == "Teeth: 1 minute added")
        tap(habit, in: store)
        #expect(total() == 2)
        #expect(store.history(of: habit).progress(on: store.today).isComplete)
        tap(habit, in: store)
        #expect(total() == 1)

        // Undo on the toast removes only the latest tap.
        tap(habit, in: store)
        let toast = try #require(store.toast)
        store.undo(toast)
        #expect(total() == 1)
    }

    @Test func theTapIsOneSettingInTwoPlaces() throws {
        let store = try TestStore.make()
        let habit = teeth(in: store, from: store.today)
        store.setTap(.addAmount, amount: 1.5, for: habit)
        #expect(HabitDraft(habit: habit, today: store.today).tapAmount == 1.5)
        var draft = HabitDraft(habit: habit, today: store.today)
        draft.tapOverride = .smart
        store.update(habit, from: draft)
        #expect(habit.tapBehaviour == .smart)
        #expect(habit.tapAmount == nil)
    }

    // MARK: Backup and restore (M4-30 to M4-32)

    /// A store with a bit of everything in it.
    private func filledStore() async throws -> HabitStore {
        let store = try TestStore.make()
        let today = store.today
        let habit = teeth(in: store, from: today.adding(days: -6))
        for offset in 1...6 { store.saveLog(for: habit, day: today.adding(days: -offset), newTotal: 2, done: nil, slot: nil, note: offset == 2 ? "Slow" : "") }
        var draft = HabitDraft(habit: habit, today: today)
        draft.target = 3
        store.update(habit, from: draft)

        var read = HabitDraft(today: today)
        read.name = "Read"
        read.anyTime = false
        read.times = [WallClockTime(hour: 7, minute: 0)!, WallClockTime(hour: 21, minute: 30)!]
        read.endKind = .onDate
        read.endDate = today.adding(days: 40)
        let reading = store.create(from: read)
        store.pause(reading, from: today.adding(days: 10), until: nil)
        store.setHoliday(from: today.adding(days: 1), until: today.adding(days: 3), keepGoing: [habit.id])
        store.archive(store.create(from: { var old = HabitDraft(today: today); old.name = "Old"; return old }()))

        let csv = (1...30).map { "Floss;\(today.adding(days: -$0));2;min;Completed;F" }
        let file = try HabitifyFile.read(Data((["Habit;Date;Total log;Unit;Status;Habit ID"] + csv).joined(separator: "\n").utf8), today: today)
        await HabitifyImporter(fileName: "export.csv", file: file, store: store).run()

        store.settings.userName = "Alex"
        store.settings.weekStart = .sunday
        store.settings.chosenDayEnd = WallClockTime(hour: 3, minute: 0)!
        store.settings.setChips([2, 4], forUnit: "minutes")
        store.settings.timeframe = .last90Days
        store.settings.soundsOn = false
        return store
    }

    /// The parts of a backup that must match after a restore. The date it was made isn't one.
    private func contents(_ store: HabitStore, _ appearance: Appearance) -> Backup {
        var backup = store.makeBackup(appearance: appearance)
        backup.createdAt = .distantPast
        backup.habits.sort { $0.id.uuidString < $1.id.uuidString }
        for index in backup.habits.indices { backup.habits[index].logs.sort { $0.id.uuidString < $1.id.uuidString } }
        return backup
    }

    @Test func aRestoreBringsEverythingBack() async throws {
        defer { HabitCalendar.setWeekStart(nil) }
        let store = try await filledStore()
        let appearance = TestStore.appearance()
        let original = contents(store, appearance)
        let backup = try Backup.read(store.makeBackup(appearance: appearance).data())

        let other = try TestStore.make()
        let look = TestStore.appearance()
        for _ in 1...2 {
            // Twice gives the same as once.
            try other.restore(backup, appearance: look)
            #expect(contents(other, look) == original)
        }
        #expect(other.celebrations.isEmpty)
        #expect(other.settings.userName == "Alex")
        #expect(other.settings.dayStart(of: other.today.adding(days: 2)) == WallClockTime(hour: 3, minute: 0))
        #expect(other.lastImport != nil)
        #expect(other.holiday != nil)
        for habit in store.allHabits() {
            let copy = try #require(other.habit(id: habit.id))
            #expect(other.history(of: copy).streaks(today: other.today) == store.history(of: habit).streaks(today: store.today))
            #expect(copy.rules == habit.rules)
        }
        // Undo last import still works.
        other.undoLastImport()
        #expect(!other.allHabits().contains { $0.name == "Floss" })
    }

    @Test func aRestoreReplacesWhatIsThere() async throws {
        defer { HabitCalendar.setWeekStart(nil) }
        let store = try await filledStore()
        let backup = store.makeBackup(appearance: TestStore.appearance())
        let other = try TestStore.make()
        let extra = teeth(in: other, from: other.today).id
        try other.restore(backup, appearance: TestStore.appearance())
        #expect(other.habit(id: extra) == nil)
        #expect(other.allHabits().count == backup.habits.count)
        #expect(try other.context.fetchCount(FetchDescriptor<CompletionLog>()) == backup.logCount)
        #expect(try other.context.fetchCount(FetchDescriptor<ScheduleVersion>()) == backup.habits.reduce(0) { $0 + $1.versions.count })
    }

    @Test func backsUpToADatedFile() async throws {
        let store = try TestStore.make()
        _ = teeth(in: store, from: store.today)
        let url = try await store.writeBackup(appearance: TestStore.appearance())
        #expect(url.lastPathComponent == "Habiti backup \(LocalDay(date: .now)).habiti")
        #expect(try Backup.read(Data(contentsOf: url)).habits.map(\.name) == ["Teeth"])
    }

    // MARK: Headings (NAV-08, NAV-10)

    @Test func headingsNameThePeriod() {
        let today = LocalDay(year: 2026, month: 12, day: 22)!
        HabitCalendar.setWeekStart(.monday)
        defer { HabitCalendar.setWeekStart(nil) }
        #expect(OverviewPeriod(.week, containing: today).title(today: today) == "Week 52")
        #expect(OverviewPeriod(.week, containing: today.adding(days: -371)).title(today: today) == "Week 51, 2025")
        #expect(OverviewPeriod(.month, containing: today).title(today: today) == "December 2026")
        #expect(OverviewPeriod(.year, containing: today).title(today: today) == "2026")
        #expect(CalendarMonth(today).label == "Dec 2026")
        #expect(OverviewPeriod(.month, containing: today).days.upperBound == LocalDay(year: 2026, month: 12, day: 31))
    }
}
