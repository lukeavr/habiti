import Foundation
import Testing
@testable import HabitiCore

@Suite("Week numbers (NAV-10, M4-21)")
struct WeekNumberTests {
    private func number(_ day: LocalDay, _ first: Weekday) -> [Int] {
        let (week, year) = WeekStart.fixed(first).weekNumber(containing: day)
        return [week, year]
    }

    @Test("Weeks from Monday follow the ISO standard")
    func monday() {
        #expect(number(d(2026, 12, 22), .monday) == [52, 2026])
        #expect(number(d(2026, 12, 31), .monday) == [53, 2026])
        #expect(number(d(2027, 1, 3), .monday) == [53, 2026])
        #expect(number(d(2027, 1, 4), .monday) == [1, 2027])
        #expect(number(d(2025, 12, 28), .monday) == [52, 2025])
        #expect(number(d(2025, 12, 29), .monday) == [1, 2026])
    }

    @Test("Every year matches the ISO calendar")
    func isoCalendar() {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = TimeZone(identifier: "UTC")!
        for offset in stride(from: 0, to: 40 * 365, by: 3) {
            let day = d(2000, 1, 1).adding(days: offset)
            let parts = iso.dateComponents([.weekOfYear, .yearForWeekOfYear], from: Date(timeIntervalSince1970: Double(day.daysSinceEpoch) * 86_400))
            #expect(number(day, .monday) == [parts.weekOfYear!, parts.yearForWeekOfYear!])
        }
    }

    @Test("Weeks from Sunday and Saturday: week 1 has at least four days in the year", arguments: [Weekday.sunday, .saturday])
    func otherStarts(first: Weekday) {
        let week = WeekStart.fixed(first)
        for year in 2000...2040 {
            let one = (0..<14).map { d(year, 1, 1).adding(days: $0 - 6) }.first { number($0, first) == [1, year] }!
            let days = week.week(containing: one)
            #expect(days.filter { $0.year == year }.count >= 4)
            #expect(week.week(containing: one.adding(days: -7)).filter { $0.year == year }.count < 4)
        }
    }
}

@Suite("The period the heading names (NAV-09)")
struct PeriodInViewTests {
    private func choose(_ places: [(Int, Double, Double)], atStart: Bool = false) -> Int? {
        PeriodInView.choose(places.map { .init(id: $0.0, top: $0.1, bottom: $0.2) }, top: 100, bottom: 700, atStart: atStart)
    }

    @Test func fillsMost() {
        #expect(choose([(1, -200, 300), (2, 320, 820)]) == 2)
        #expect(choose([(1, -100, 450), (2, 470, 970)]) == 1)
        #expect(choose([(1, -900, 50)]) == nil)
    }

    @Test func equalNamesTheLaterOneExceptAtTheStart() {
        let equal = [(1, 110.0, 310.0), (2, 330.0, 530.2)]
        #expect(choose(equal) == 2)
        #expect(choose(equal, atStart: true) == 1)
    }
}

@Suite("Taps that add an amount (DV-15, M4-22)")
struct TapAmountTests {
    private let teeth = HabitVersion(
        effectiveFrom: d(2026, 1, 1), frequency: .everyDay,
        tracking: .measured(Measure(unitSingular: "minute", unitPlural: "minutes", target: 2))
    )

    private func command(_ total: Double, tap: TapBehaviour = .addAmount, amount: Double? = 1, version: HabitVersion? = nil) -> RowCommand {
        let version = version ?? teeth
        let logs = total == 0 ? [] : [LogEntry(day: d(2026, 1, 2), kind: .amount, amount: total)]
        return RowCommands.command(
            for: .tap, version: version, progress: ProgressCalculator.progress(version: version, logs: logs), slot: .some(nil),
            tap: tap, tapAmount: amount, swipe: .complete, canUndoCompletion: false
        )
    }

    @Test func addsUntilCompleteThenUndoes() {
        #expect(command(0) == .addAmount(1))
        #expect(command(1) == .addAmount(1))
        #expect(command(2) == .undoLatest)
        #expect(command(3) == .undoLatest)
    }

    @Test func addsTheFullAmountPastTheTarget() {
        #expect(command(1, amount: 5) == .addAmount(5))
    }

    @Test func startsAtTheStep() {
        #expect(command(0, amount: nil) == .addAmount(1))
        #expect(command(0, amount: 0) == .addAmount(1))
    }

    @Test func otherHabitsKeepTheirTap() {
        #expect(command(0, tap: .smart) == .openLog)
        // A habit that became simple ignores its amount (SET-05).
        let simple = HabitVersion(effectiveFrom: d(2026, 1, 1), frequency: .everyDay)
        #expect(command(0, version: simple) == .markSlot(nil))
    }

    @Test func countsTaps() {
        let measure = teeth.tracking.measure!
        #expect(measure.taps(adding: 1) == 2)
        #expect(measure.taps(adding: 0.5) == 4)
        #expect(measure.taps(adding: 1.5) == 2)
        #expect(measure.taps(adding: 0.1) == 20)
        #expect(measure.taps(adding: 5) == 1)
    }
}

@Suite("Accent text is readable (NAV-08, M4-18)")
struct ReadableAccentTests {
    @Test("Every preset reaches 4.5 to 1", arguments: AccentPreset.allCases)
    func presets(preset: AccentPreset) {
        for background in [RGBColor.white, .black] {
            #expect(preset.reference.readable(on: background).contrast(with: background) >= 4.5)
        }
    }

    @Test func readableColoursStay() {
        let navy = RGBColor(red: 0, green: 0, blue: 0.5)
        #expect(navy.readable(on: .white) == navy)
    }

    @Test func findsTheBackgroundUnderTheCards() {
        let grey = RGBColor(red: 0.3, green: 0.4, blue: 0.5)
        let plan = FrostPlan(pixels: Array(repeating: grey, count: 64), width: 8, level: .standard)
        let light = RGBColor.white.over(grey, opacity: plan.lightTint)
        #expect(abs(plan.lightBackground.red - light.red) < 0.001)
        let dark = RGBColor.black.over(grey, opacity: plan.darkTint)
        #expect(abs(plan.darkBackground.blue - dark.blue) < 0.001)
    }
}

@Suite("Backup files (9.7, M4-30, M4-32)")
struct BackupTests {
    private func sample() -> Backup {
        let id = UUID()
        let logs = (0..<5).map {
            Backup.Log(id: UUID(), day: 20_000 + $0, kind: "amount", amount: 1.5, note: $0 == 2 ? "Ünïcode \"note\"" : nil,
                       loggedAt: Date(timeIntervalSinceReferenceDate: 800_000_000.123456 + Double($0)), source: "app", actionID: UUID())
        }
        let habit = Backup.Habit(
            id: id, name: "Teeth", icon: "emoji:🪥", sortOrder: 0, createdAt: .now, startDay: 20_000, endKind: "never", reminderOn: true,
            tap: "addAmount", tapAmount: 1,
            versions: [.init(from: 20_000, rule: "FREQ=DAILY", times: "", tracking: "measured", unitSingular: "minute", unitPlural: "minutes",
                             target: 2, step: 1, partialMinimum: 0.5, dayBoundaryMinutes: 0)],
            logs: logs, pauses: [.init(id: UUID(), startDay: 20_010, kind: "habit", createdAt: .now)],
            milestones: [.init(value: 7, streakStartDay: 20_000, shownAt: .now)]
        )
        var settings = Backup.Settings()
        settings.userName = "Alex"
        settings.timeframe = .custom(from: d(2026, 1, 1), to: d(2026, 2, 1))
        settings.dayBoundaries = DayBoundaryHistory(changes: [.init(effectiveFrom: d(2026, 3, 1), boundary: t(3, 0))])
        settings.chips = ["minutes": [1, 2.5]]
        return Backup(createdAt: .now, app: "0.5.0", habits: [habit], holidays: [], imports: [], settings: settings)
    }

    private func edited(_ change: (inout [String: Any]) -> Void) throws -> Data {
        var json = try JSONSerialization.jsonObject(with: sample().data()) as! [String: Any]
        change(&json)
        return try JSONSerialization.data(withJSONObject: json)
    }

    @Test func comesBackTheSame() throws {
        let backup = sample()
        #expect(try Backup.read(backup.data()) == backup)
        #expect(backup.loggedDays == LocalDay(daysSinceEpoch: 20_000)...LocalDay(daysSinceEpoch: 20_004))
        #expect(Backup.fileName(for: d(2026, 12, 22)) == "Habiti backup 2026-12-22.habiti")
    }

    @Test func refusesOtherFiles() {
        for text in ["", "Habit;Date\nRead;2026-01-01", "{}", "[1, 2]", "{\"format\":\"other\",\"version\":1}"] {
            #expect(throws: Backup.ReadError.notABackup) { try Backup.read(Data(text.utf8)) }
        }
    }

    @Test func refusesDamagedFiles() throws {
        let data = try sample().data()
        #expect(throws: Backup.ReadError.damaged) { try Backup.read(data.dropLast(20)) }
        #expect(throws: Backup.ReadError.damaged) { try Backup.read(edited { $0["logCount"] = 9 }) }
        #expect(throws: Backup.ReadError.damaged) { try Backup.read(edited { $0["habits"] = nil }) }
        #expect(throws: Backup.ReadError.damaged) {
            try Backup.read(edited { json in
                var habits = json["habits"] as! [[String: Any]]
                habits[0]["startDay"] = 9_000_000_000_000
                json["habits"] = habits
            })
        }
    }

    @Test func refusesNewerVersionsAndIgnoresUnknownFields() throws {
        #expect(throws: Backup.ReadError.newerVersion) { try Backup.read(edited { $0["version"] = 2; $0["habits"] = "changed" }) }
        #expect(throws: Never.self) { try Backup.read(edited { $0["extra"] = true }) }
    }
}
