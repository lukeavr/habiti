import Foundation
import HabitiCore
import SwiftData
import Testing
import UIKit
@testable import Habiti

/// Shortcuts actions (section 7), taps in the Today widget (WID-02) and the daily wallpaper (BG-03 to BG-05).
@MainActor
@Suite(.serialized)
struct ShortcutTests {
    private func add(_ name: String, to store: HabitStore, target: Double? = nil, tap: TapBehaviour? = nil, change: (inout HabitDraft) -> Void = { _ in }) -> Habit {
        var draft = HabitDraft(today: store.today)
        draft.name = name
        draft.start = store.today.adding(days: -30)
        if let target {
            draft.tracking = .measured
            draft.unitSingular = "page"
            draft.unitPlural = "pages"
            draft.target = target
            draft.tapOverride = tap
        }
        change(&draft)
        return store.create(from: draft)
    }

    // MARK: Log Habit and Get Habit Status (M4-11)

    @Test func logsAnAmountAndAddsItToTheTotal() throws {
        let store = try TestStore.make()
        let habit = add("Read", to: store, target: 20)
        let first = try store.shortcutLog(habit.id, amount: 12, on: store.today)
        #expect(first.status.state == "Partial")
        #expect(first.status.amount == 12)
        #expect(first.status.target == 20)
        #expect(first.status.unit == "pages")
        #expect(first.message == "Logged 12 pages of Read. 12 of 20 pages today.")
        // No amount completes what is left, and a second time changes nothing.
        let second = try store.shortcutLog(habit.id, amount: nil, on: store.today)
        #expect(second.status.state == "Complete")
        #expect(second.status.amount == 20)
        #expect(second.status.perfectStreak == 1)
        let third = try store.shortcutLog(habit.id, amount: nil, on: store.today)
        #expect(third.message == "Read is already complete.")
        #expect(habit.logs(on: store.today).allSatisfy { $0.source == LogSource.shortcut.rawValue })
    }

    @Test func refusesDaysThatCannotBeLogged() throws {
        let store = try TestStore.make()
        let habit = add("Read", to: store, target: 20)
        #expect(throws: ShortcutProblem.tooOld) { try store.shortcutLog(habit.id, amount: 1, on: store.today.adding(days: -8)) }
        #expect(throws: ShortcutProblem.inFuture) { try store.shortcutLog(habit.id, amount: 1, on: store.today.adding(days: 1)) }
        #expect(throws: ShortcutProblem.noAmount) { try store.shortcutLog(habit.id, amount: 0, on: store.today) }
        #expect(throws: ShortcutProblem.habitGone) { try store.shortcutLog(UUID(), amount: 1, on: store.today) }
        store.archive(habit)
        #expect(throws: ShortcutProblem.habitGone) { try store.shortcutStatus(of: habit.id, on: store.today) }
    }

    // MARK: Get Completion (SC-04, M4-42 to M4-44)

    @Test func getsTheCompletionOfAPeriod() async throws {
        let store = try TestStore.make()
        let nothing = try await store.shortcutCompletion(of: nil, period: .today)
        #expect(nothing.completion.percentage == nil)
        #expect(nothing.message == "Today: Nothing was due.")

        let habits = (1...6).map { add("Habit \($0)", to: store) }
        for habit in habits.prefix(3) { _ = try store.shortcutLog(habit.id, amount: nil, on: store.today) }
        let all = try await store.shortcutCompletion(of: nil, period: .today)
        #expect(all.completion == Completion(completed: 3, due: 6))
        #expect(all.message == "Today: 50%. 3 of 6 done.")
        let one = try await store.shortcutCompletion(of: habits[0].id, period: .last7Days)
        #expect(one.completion == Completion(completed: 1, due: 7))
        #expect(one.message == "Habit 1, Last 7 days: 14%. 1 of 7 done.")

        let tomorrow = store.today.adding(days: 1)
        await #expect(throws: ShortcutProblem.notYet) { try await store.shortcutCompletion(of: nil, period: .custom(from: tomorrow, to: tomorrow)) }
        await #expect(throws: ShortcutProblem.habitGone) { try await store.shortcutCompletion(of: UUID(), period: .today) }
    }

    // MARK: Taps in the Today widget (WID-02, CT6)

    @Test func aWidgetTapLogsLikeATapInTheApp() throws {
        let store = try TestStore.make()
        let simple = add("Vitamins", to: store)
        store.tapFromWidget(habitID: simple.id, day: store.today, slot: -1)
        #expect(store.history(of: simple).progress(on: store.today).isComplete)

        let adds = add("Teeth", to: store, target: 2, tap: .addAmount)
        store.tapFromWidget(habitID: adds.id, day: store.today, slot: -1)
        #expect(store.history(of: adds).progress(on: store.today).total == 1)

        // Any other measured habit opens the app instead, so a tap that comes anyway changes nothing.
        let opens = add("Read", to: store, target: 20)
        store.tapFromWidget(habitID: opens.id, day: store.today, slot: -1)
        #expect(store.history(of: opens).progress(on: store.today).total == 0)
    }

    @Test func theWidgetsShowTodayAndTheStreaks() async throws {
        let store = try TestStore.make()
        let appearance = TestStore.appearance()
        let writer = WidgetWriter(store: store, appearance: appearance)
        let empty = try #require(await writer.snapshot())
        #expect(empty.hasNoHabits)

        let habit = add("Vitamins", to: store)
        _ = add("Read", to: store, target: 20)
        store.tapFromWidget(habitID: habit.id, day: store.today, slot: -1)
        let snapshot = try #require(await writer.snapshot())
        let today = try #require(snapshot.day(at: .now))
        #expect(today.day == store.today)
        #expect(today.doneCount == 1)
        #expect(today.dueCount == 2)
        #expect(today.rows.first { $0.habitID == habit.id }?.isDone == true)
        #expect(today.rows.first { $0.name == "Read" }?.tap == .opensLog)
        #expect(today.rows.first { $0.name == "Read" }?.detail == "0 of 20 pages")
        #expect(snapshot.streaks.map(\.name) == ["Overall", "Vitamins", "Read"])
        #expect(snapshot.score(of: store.today)?.score == 0.5)
        // Tomorrow starts with nothing done.
        #expect(snapshot.days[1].doneCount == 0)
        withExtendedLifetime(appearance) {}
    }

    // MARK: Links from the widgets

    @Test func linksOpenTheRightScreen() throws {
        let store = try TestStore.make()
        let habit = add("Read", to: store, target: 20)
        let shell = ShellState()
        shell.open(WidgetLink.detail(habit.id), store: store)
        #expect(shell.selection == .statistics)
        #expect(shell.statisticsPath == [HabitRoute(habitID: habit.id)])
        shell.open(WidgetLink.month, store: store)
        #expect(shell.selection == .habits)
        #expect(shell.period == .month)
        shell.open(WidgetLink.log(habit.id, day: store.today), store: store)
        #expect(shell.pendingLog == PendingLog(habitID: habit.id, day: store.today, slot: nil))
        #expect(shell.period == .day)
        shell.open(WidgetLink.detail(nil), store: store)
        #expect(shell.statisticsPath.isEmpty)
        #expect(shell.openedFromNotification)
    }

    // MARK: Set Habiti Background and the daily update

    private var picture: Data { picture(of: .systemTeal) }

    private func picture(of colour: UIColor) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 80)).pngData { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 80))
        }
    }

    /// MBG-06, M4-49.
    @Test func matchBackgroundStaysOnWhenAShortcutChangesTheBackground() async throws {
        let defaults = UserDefaults(suiteName: "habiti.tests.\(UUID().uuidString)")!
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        func opened() -> Appearance { Appearance(defaults: defaults, directory: folder, changesIcon: false) }

        // A shortcut that switches the wallpaper on switches Match background on too.
        let first = opened()
        first.choose(.pink)
        try await first.setBackgroundFromShortcut(picture(of: .systemRed))
        #expect(first.matchesBackground)
        let red = RGBColor(first.accentUIColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))

        // A new image, with the app opened again in between, keeps it on and brings a new colour.
        let second = opened()
        try await second.setBackgroundFromShortcut(picture(of: .systemBlue))
        #expect(second.matchesBackground)
        let blue = RGBColor(second.accentUIColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))
        #expect(red.red > red.blue)
        #expect(blue.blue > blue.red)
        #expect(opened().matchesBackground)

        // A preset chosen since then is kept.
        second.choose(.green)
        try await second.setBackgroundFromShortcut(picture(of: .systemRed))
        #expect(!second.matchesBackground)
    }

    /// MBG-05, M4-61.
    @Test func theIconFollowsTheWallpaperUntilAPresetIsPicked() async throws {
        let defaults = UserDefaults(suiteName: "habiti.tests.\(UUID().uuidString)")!
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        func opened() -> Appearance { Appearance(defaults: defaults, directory: folder, changesIcon: false) }
        let appearance = opened()
        appearance.choose(.pink)
        #expect(appearance.iconPreset == .pink)
        try await appearance.setBackgroundFromShortcut(picture(of: .systemBlue))
        #expect(appearance.iconPreset == .blue)
        // It is still so when Habiti opens again, which is when the icon changes.
        #expect(opened().iconPreset == .blue)
        try await appearance.setBackgroundFromShortcut(picture(of: .gray))
        #expect(appearance.iconPreset == .graphite)

        // A preset stays, also with a new wallpaper, until Match background is chosen.
        appearance.choose(.green)
        try await appearance.setBackgroundFromShortcut(picture(of: .systemBlue))
        #expect(appearance.iconPreset == .green)
        appearance.chooseMatchBackground()
        #expect(appearance.iconPreset == .blue)
        appearance.useWallpaper(false)
        #expect(appearance.iconPreset == .green)

        // Switching the wallpaper on in Settings does the same as the shortcut.
        appearance.useWallpaper(true)
        #expect(appearance.iconPreset == .green, "no photo yet")
        try await appearance.setBackground(picture(of: .systemBlue))
        #expect(appearance.iconPreset == .blue)
    }

    @Test func aShortcutSetsTheBackgroundAndSwitchesItOn() async throws {
        let appearance = TestStore.appearance()
        try await appearance.setBackgroundFromShortcut(picture)
        #expect(appearance.usesWallpaper)
        #expect(appearance.image != nil)
        await #expect(throws: (any Error).self) { try await appearance.setBackgroundFromShortcut(Data("not a picture".utf8)) }
        #expect(appearance.image != nil)
    }

    @Test func missedDailyUpdatesAreNoticedAfterThreeDays() async throws {
        let appearance = TestStore.appearance()
        try await appearance.setBackgroundFromShortcut(picture)
        let days: (Double) -> Date = { Date.now.addingTimeInterval($0 * 24 * 60 * 60) }
        #expect(appearance.missedUpdatesSince(now: days(10)) == nil)
        appearance.updatesDaily = true
        #expect(appearance.missedUpdatesSince(now: days(2.9)) == nil)
        #expect(appearance.missedUpdatesSince(now: days(3.1)) != nil)
        appearance.updatesDaily = false
        #expect(appearance.missedUpdatesSince(now: days(10)) == nil)
    }
}
