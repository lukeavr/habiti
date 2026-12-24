import Foundation
import HabitiCore
import SwiftData
import Testing
@testable import Habiti

/// Tests of the stored data: the upgrade from M2, import and undo, Holiday mode, archiving and export.
@MainActor
@Suite(.serialized)
struct StoreTests {
    private func makeStore() throws -> HabitStore { try TestStore.make() }

    private func addHabit(_ store: HabitStore, _ name: String, from start: LocalDay, measured: Bool = false) -> Habit {
        var draft = HabitDraft(today: store.today)
        draft.name = name
        draft.start = start
        if measured {
            draft.tracking = .measured
            draft.unitSingular = "glass"
            draft.unitPlural = "glasses"
            draft.target = 8
        }
        return store.create(from: draft)
    }

    /// A small export: Teeth every day for 10 days up to yesterday, and Drink Water for 20 days.
    private func export(today: LocalDay, teethDays: ClosedRange<Int> = 1...10) -> Data {
        var lines = ["Habit;Date;Total log;Unit;Status;Habit ID"]
        for back in teethDays.reversed() {
            lines.append("Teeth;\(today.adding(days: -back));2;min;Completed;TEETH")
        }
        for back in (1...20).reversed() {
            lines.append("Drink Water;\(today.adding(days: -back));8;rep;Completed;WATER")
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func importer(_ store: HabitStore, _ data: Data) throws -> HabitifyImporter {
        HabitifyImporter(fileName: "export.csv", file: try HabitifyFile.read(data, today: store.today), store: store)
    }

    // MARK: Upgrading

    /// Data saved by M2 opens in M3 with nothing lost.
    @Test func upgradesFromM2() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Habiti.store")
        let id = UUID()
        do {
            let schema = Schema(versionedSchema: HabitiSchemaV2.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration("Habiti", schema: schema, url: url, cloudKitDatabase: .none))
            let context = ModelContext(old)
            let habit = HabitiSchemaV2.Habit(id: id, name: "Read", icon: "sf:book.fill", sortOrder: 0, startDay: 20_000)
            context.insert(habit)
            let version = HabitiSchemaV2.ScheduleVersion()
            version.effectiveFromDay = 20_000
            context.insert(version)
            version.habit = habit
            let log = HabitiSchemaV2.CompletionLog()
            log.day = 20_001
            log.note = "Chapter 1"
            context.insert(log)
            log.habit = habit
            try context.save()
        }
        let container = try Persistence.open(ModelConfiguration("Habiti", schema: Schema(versionedSchema: HabitiSchemaV4.self), url: url, cloudKitDatabase: .none))
        let habits = try container.mainContext.fetch(FetchDescriptor<Habit>())
        #expect(habits.map(\.id) == [id])
        #expect(habits.first?.logs?.first?.note == "Chapter 1")
        #expect(habits.first?.versions?.count == 1)
        #expect(habits.first?.habitifyID == nil)
    }

    /// Data saved by M3 opens in M4a with nothing lost, and with no tap amounts yet (SET-05).
    @Test func upgradesFromM3() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Habiti.store")
        let id = UUID()
        do {
            let schema = Schema(versionedSchema: HabitiSchemaV3.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration("Habiti", schema: schema, url: url, cloudKitDatabase: .none))
            let context = ModelContext(old)
            let habit = HabitiSchemaV3.Habit(id: id, name: "Teeth", icon: "sf:mouth.fill", sortOrder: 0, startDay: 20_000)
            habit.habitifyID = "A"
            context.insert(habit)
            let log = HabitiSchemaV3.CompletionLog()
            log.day = 20_001
            log.note = "Slow"
            context.insert(log)
            log.habit = habit
            let pause = HabitiSchemaV3.Pause()
            pause.startDay = 20_005
            context.insert(pause)
            pause.habit = habit
            try context.save()
        }
        let container = try Persistence.open(ModelConfiguration("Habiti", schema: Schema(versionedSchema: HabitiSchemaV4.self), url: url, cloudKitDatabase: .none))
        let habit = try #require(try container.mainContext.fetch(FetchDescriptor<Habit>()).first)
        #expect(habit.id == id && habit.habitifyID == "A")
        #expect(habit.logs?.first?.note == "Slow")
        #expect(habit.pauses?.first?.startDay == 20_005)
        #expect(habit.tapAmount == nil)
    }

    // MARK: Import (M3-16, M3-21, M3-23, M3-24)

    @Test func importsThenAddsNothingThenUndoes() async throws {
        let store = try makeStore()
        let data = export(today: store.today, teethDays: 1...30)
        let first = try importer(store, data)
        #expect(first.canImport)
        await first.run()
        #expect(first.phase == .finished(habits: 2, days: 50))

        let teeth = try #require(store.allHabits().first { $0.name == "Teeth" })
        #expect(teeth.icon == "sf:mouth.fill")
        #expect(store.history(of: teeth).streaks(today: store.today).currentPerfect == 30)
        #expect(teeth.isImported(store.today.adding(days: -1)))
        // Milestones already passed aren't celebrated (IMP-24).
        #expect(store.celebrations.isEmpty)

        let again = try importer(store, data)
        await again.run()
        #expect(again.phase == .finished(habits: 0, days: 0))
        #expect(store.allHabits().count == 2)

        store.undoLastImport()
        #expect(store.allHabits().isEmpty)
        #expect(store.lastImport == nil)
        #expect(try store.context.fetchCount(FetchDescriptor<CompletionLog>()) == 0)
    }

    @Test func addsNewDaysFromALaterExport() async throws {
        let store = try makeStore()
        await (try importer(store, export(today: store.today, teethDays: 6...10))).run()
        let later = try importer(store, export(today: store.today, teethDays: 1...10))
        await later.run()
        #expect(later.phase == .finished(habits: 1, days: 5))
        let teeth = try #require(store.allHabits().first { $0.name == "Teeth" })
        #expect(store.history(of: teeth).streaks(today: store.today).currentPerfect == 10)

        // Undoing the later import leaves the first one alone.
        store.undoLastImport()
        #expect(store.allHabits().count == 2)
        #expect(store.history(of: teeth).logsByDay.count == 5)
    }

    @Test func addsToAnExistingHabitAndRestoresItsStart() async throws {
        let store = try makeStore()
        let start = store.today.adding(days: -5)
        let water = addHabit(store, "Drink water", from: start, measured: true)
        store.saveLog(for: water, day: store.today, newTotal: 3, done: nil, slot: nil, note: "")
        let before = store.history(of: water).progress(on: store.today).total

        let preview = try importer(store, export(today: store.today))
        let item = try #require(preview.items.first { $0.source.name == "Drink Water" })
        #expect(item.target?.id == water.id)
        await preview.run()

        #expect(store.allHabits().count == 2)
        #expect(LocalDay(number: water.startDay) == store.today.adding(days: -20))
        #expect(water.isImported(store.today.adding(days: -6)))
        #expect(!water.isImported(start))
        #expect(store.history(of: water).progress(on: store.today).total == before)

        store.undoLastImport()
        #expect(store.allHabits().map(\.id) == [water.id])
        #expect(LocalDay(number: water.startDay) == start)
        #expect(water.versions?.count == 1)
        #expect(!water.isImported(store.today.adding(days: -6)))
        #expect(store.history(of: water).progress(on: store.today).total == before)
    }

    @Test func needsATargetWhenNothingWasCompleted() throws {
        let store = try makeStore()
        let data = Data("Habit,Date,Total log,Unit,Status,Habit ID\nWater,\(store.today.adding(days: -1)),2,rep,Failed,W\n".utf8)
        let preview = try importer(store, data)
        #expect(preview.habitsNeedingTarget == 1)
        #expect(!preview.canImport)
        preview.items[0].draft.target = 3
        preview.items[0].hasTarget = true
        #expect(preview.canImport)
        preview.items[0].hasTarget = false
        preview.items[0].included = false
        #expect(!preview.canImport)
    }

    /// Imported days are read-only (IMP-20).
    @Test func importedDaysCannotBeChanged() async throws {
        let store = try makeStore()
        await (try importer(store, export(today: store.today))).run()
        let teeth = try #require(store.allHabits().first { $0.name == "Teeth" })
        let yesterday = store.today.adding(days: -1)
        store.saveLog(for: teeth, day: yesterday, newTotal: 9, done: nil, slot: nil, note: "")
        #expect(store.history(of: teeth).progress(on: yesterday).total == 2)
    }

    // MARK: Holiday mode (M3-08)

    @Test func holidayLeavesOnlyKeptHabitsDue() throws {
        let store = try makeStore()
        let today = store.today
        let water = addHabit(store, "Drink water", from: today)
        let read = addHabit(store, "Read", from: today)
        store.setHoliday(from: today.adding(days: 1), until: today.adding(days: 7), keepGoing: [water.id])

        for offset in 1...7 {
            #expect(water.rules.isDue(on: today.adding(days: offset)))
            #expect(!read.rules.isDue(on: today.adding(days: offset)))
        }
        #expect(read.rules.isDue(on: today))
        #expect(read.rules.isDue(on: today.adding(days: 8)))
        #expect(store.keepsGoing(water) && !store.keepsGoing(read))

        // Moving it to start today, and swapping which habit keeps going.
        store.setHoliday(from: today, until: today.adding(days: 3), keepGoing: [read.id])
        #expect(!water.rules.isDue(on: today))
        #expect(read.rules.isDue(on: today))
        #expect(water.rules.isDue(on: today.adding(days: 4)))

        store.endHoliday()
        #expect(store.holiday == nil)
        #expect(water.rules.isDue(on: today))
    }

    // MARK: Archive and restart

    @Test func restoringPausesTheTimeInArchived() throws {
        let store = try makeStore()
        let today = store.today
        let read = addHabit(store, "Read", from: today.adding(days: -10))
        read.archivedAt = today.adding(days: -4).date
        read.archivedReason = "archived"
        store.save()
        store.unarchive(read)
        #expect(read.rules.isDue(on: today.adding(days: -5)))
        #expect(!read.rules.isDue(on: today.adding(days: -4)))
        #expect(!read.rules.isDue(on: today.adding(days: -1)))
        #expect(read.rules.isDue(on: today))
    }

    @Test func restartKeepsTheHistoryOfAnEndedHabit() throws {
        let store = try makeStore()
        let today = store.today
        let read = addHabit(store, "Read", from: today.adding(days: -20))
        read.setEnd(.onDate(today.adding(days: -10)))
        store.save()
        store.archiveEndedHabits()
        #expect(read.archivedReason == "ended")

        var draft = HabitDraft(habit: read, today: today)
        draft.start = today
        draft.endKind = .never
        store.restart(read, from: draft)
        #expect(read.isActive)
        #expect(read.rules.isDue(on: today.adding(days: -10)))
        #expect(!read.rules.isDue(on: today.adding(days: -9)))
        #expect(!read.rules.isDue(on: today.adding(days: -1)))
        #expect(read.rules.isDue(on: today))
    }

    // MARK: Export and delete (M3-10, M3-11)

    @Test func exportsAZipWithTwoFiles() async throws {
        let store = try makeStore()
        await (try importer(store, export(today: store.today))).run()
        let read = addHabit(store, "Read; \"slowly\"", from: store.today)
        store.saveLog(for: read, day: store.today, newTotal: nil, done: true, slot: nil, note: "Chapter 1")

        let zip = try DataExport.makeZip(store: store)
        let data = try Data(contentsOf: zip)
        #expect(data.prefix(2) == Data("PK".utf8))
        // File names are stored as plain text in a zip.
        #expect(data.range(of: Data("habits.csv".utf8)) != nil)
        #expect(data.range(of: Data("logs.csv".utf8)) != nil)

        let logs = DataExport.logsCSV(store.allHabits()).split(separator: "\r\n")
        #expect(logs.count == 32)
        #expect(logs.last?.contains("\"Read; \"\"slowly\"\"\"") == true)
        #expect(logs[1].hasPrefix(store.today.adding(days: -20).description))
    }

    @Test func deleteAllLeavesNothingBehind() async throws {
        let store = try makeStore()
        let water = addHabit(store, "Drink water", from: store.today)
        store.setHoliday(from: store.today, until: store.today.adding(days: 3), keepGoing: [])
        await (try importer(store, export(today: store.today))).run()
        store.archive(water)
        store.deleteAllHabits()
        #expect(store.allHabits().isEmpty)
        #expect(store.holiday == nil)
        #expect(store.lastImport == nil)
        #expect(try store.context.fetchCount(FetchDescriptor<CompletionLog>()) == 0)
        #expect(try store.context.fetchCount(FetchDescriptor<Pause>()) == 0)
    }

    // MARK: Appearance (M3-13, M3-18)

    @Test func backgroundIsFrostedAndMatched() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let appearance = Appearance(defaults: UserDefaults(suiteName: "habiti.tests.\(UUID().uuidString)")!, directory: folder, changesIcon: false)
        appearance.useWallpaper(true)
        try await appearance.setBackground(SampleWallpaper.data())
        #expect(appearance.image != nil && appearance.frosted != nil && appearance.clear != nil && appearance.middle != nil)
        // BG-09: each level of frosting is a picture of its own.
        for dark in [false, true] {
            let levels = [FrostDepth.habits, .celebration, .main, .page].map { appearance.wallpaper($0, dark: dark) }
            #expect(levels.allSatisfy { $0 != nil })
            #expect(Set(levels.map { $0.map(ObjectIdentifier.init) }).count == 4)
        }
        #expect(!appearance.usesWhiteText(.light))
        appearance.chooseMatchBackground()
        #expect(appearance.matchesBackground)
        // Turning the wallpaper off deletes the image and brings back the preset (BG-07, MBG-01).
        appearance.useWallpaper(false)
        #expect(!appearance.matchesBackground)
        #expect(appearance.image == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    /// PRF-06: the last habit of today brings the perfect day celebration, every time.
    @Test func perfectDayIsCelebratedEveryTime() throws {
        let store = try makeStore()
        for name in ["Read", "Walk"] {
            var draft = HabitDraft(today: store.today)
            draft.name = name
            _ = store.create(from: draft)
        }
        let habits = store.allHabits()
        store.perform(.markSlot(nil), on: habits[0], day: store.today)
        #expect(store.celebrations.isEmpty && store.lastFeedback?.moment != .perfectDay)
        store.perform(.markSlot(nil), on: habits[1], day: store.today)
        #expect(store.isPerfectDay(store.today))
        #expect(store.overview(of: store.today, today: store.today).isPerfect)
        #expect(store.celebrations.map(\.isPerfectDay) == [true] && store.celebrations.first?.value == 2)
        // Opening Habiti again doesn't repeat it. Undoing a habit and doing it again does.
        store.checkMilestones()
        #expect(store.celebrations.count == 1)
        store.perform(.unmarkSlot(nil), on: habits[1], day: store.today)
        store.perform(.markSlot(nil), on: habits[1], day: store.today)
        #expect(store.celebrations.map(\.isPerfectDay) == [true, true])
    }

    /// MIL-06: a milestone is celebrated every time it is reached, also after an undo.
    @Test func milestoneIsCelebratedEveryTime() throws {
        let store = try makeStore()
        store.loadMilestoneTestHabit()
        let habit = try #require(store.allHabits().first)
        func milestones() -> [Int] { store.celebrations.filter { !$0.isPerfectDay }.map(\.value) }
        store.perform(.markSlot(nil), on: habit, day: store.today)
        #expect(milestones() == [7])
        store.perform(.unmarkSlot(nil), on: habit, day: store.today)
        store.perform(.markSlot(nil), on: habit, day: store.today)
        #expect(milestones() == [7, 7])
        store.checkMilestones()
        #expect(milestones() == [7, 7])
        // Done again from a widget: the next time Habiti opens, once.
        store.celebrations = []
        store.perform(.unmarkSlot(nil), on: habit, day: store.today)
        store.perform(.markSlot(nil), on: habit, day: store.today, source: .widget)
        #expect(store.celebrations.isEmpty)
        store.checkMilestones()
        store.checkMilestones()
        #expect(store.celebrations.map(\.isPerfectDay) == [false, true])
    }

    /// PRF-06: finished from a reminder or a widget, it waits until Habiti opens.
    @Test func perfectDayFromAReminderWaits() throws {
        let store = try makeStore()
        var draft = HabitDraft(today: store.today)
        draft.name = "Read"
        let habit = store.create(from: draft)
        store.perform(.markSlot(nil), on: habit, day: store.today, source: .notification)
        #expect(store.celebrations.isEmpty)
        store.checkMilestones()
        #expect(store.celebrations.map(\.isPerfectDay) == [true])
    }

    /// BG-10: text on Habits is white over a dark wallpaper, in Light mode too.
    @Test func textIsWhiteOverADarkWallpaper() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = UserDefaults(suiteName: "habiti.tests.\(UUID().uuidString)")!
        let appearance = Appearance(defaults: defaults, directory: folder, changesIcon: false)
        appearance.useWallpaper(true)
        try await appearance.setBackground(SampleWallpaper.darkData())
        #expect(appearance.usesWhiteText(.light) && appearance.usesWhiteText(.dark))
        appearance.useWallpaper(false)
        #expect(!appearance.usesWhiteText(.light))
    }

    /// NAV-15: the screens follow the finger, and a new swipe takes over from where they are.
    @Test func screensFollowTheFinger() {
        let motion = PagerMotion()
        #expect(motion.beginDrag(moved: 12))
        motion.drag(to: 12, width: 400)
        #expect(motion.statistics == 0)
        motion.drag(to: 212, width: 400)
        #expect(abs(motion.statistics - 0.5) < 0.0001 && motion.settings == 0)
        motion.drag(to: -88, width: 400)
        #expect(motion.statistics == 0 && abs(motion.settings - 0.25) < 0.0001)
        motion.drag(to: 212, width: 400)
        motion.settle(to: .statistics)
        #expect(motion.beginDrag(moved: 0))
        motion.drag(to: 40, width: 400)
        #expect(abs(motion.statistics - 0.6) < 0.0001)
        motion.jump(to: .statistics)
        #expect(motion.statistics == 1 && motion.destination == .statistics)
        // Past the last screen only the contents give way.
        motion.beginDrag(moved: 0)
        motion.drag(to: 100, width: 400)
        #expect(motion.statistics == 1 && motion.pull > 0 && motion.pull < 48)
        motion.jump(to: .habits)
        #expect(motion.statistics == 0 && motion.pull == 0)
    }

    /// The layout and timeframe are still there after a relaunch (M3-04).
    @Test func statisticsLayoutIsRemembered() {
        let suite = "habiti.tests.\(UUID().uuidString)"
        let settings = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        settings.summaryCards.setHidden("partialStreak", true, available: SummaryCard.all)
        settings.timeframe = .last90Days
        let relaunched = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        #expect(!relaunched.summaryCards.visible(SummaryCard.all).contains("partialStreak"))
        #expect(relaunched.timeframe == .last90Days)
    }
}
