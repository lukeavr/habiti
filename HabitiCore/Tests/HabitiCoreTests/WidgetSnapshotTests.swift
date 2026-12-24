import Foundation
import Testing
@testable import HabitiCore

@Suite("Widget snapshot (section 6)")
struct WidgetSnapshotTests {
    private func row(_ name: String, done: Bool) -> WidgetSnapshot.Row {
        .init(habitID: UUID(), name: name, icon: "sf:circle", slotMinutes: nil, isDone: done, fraction: done ? 1 : 0, detail: nil, tap: .logs)
    }

    private func sample() -> WidgetSnapshot {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let days = (0..<3).map { offset in
            WidgetSnapshot.Day(
                day: d(2026, 12, 22).adding(days: offset), startsAt: start.addingTimeInterval(Double(offset) * 86_400), doneCount: 0, dueCount: 1,
                rows: [row("Read", done: false)], refreshAt: [start.addingTimeInterval(Double(offset) * 86_400 + 3_600)]
            )
        }
        return WidgetSnapshot(
            days: days, streaks: [.init(habitID: nil, name: "Overall", icon: "sf:flame", perfect: 10, perfectText: "10 days", partialText: "12 days")],
            scoresStart: d(2026, 1, 1), scores: [.init(score: nil), .init(score: 0.5)], weekStart: .monday, accentLight: .black, accentDark: .white
        )
    }

    @Test func comesBackFromItsFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(WidgetSnapshot.read(from: folder) == nil)
        let snapshot = sample()
        try snapshot.write(to: folder)
        #expect(WidgetSnapshot.read(from: folder) == snapshot)
    }

    @Test func changesAtTheDayBoundary() {
        let snapshot = sample()
        let start = snapshot.days[0].startsAt
        #expect(snapshot.day(at: start.addingTimeInterval(86_399))?.day == d(2026, 12, 22))
        #expect(snapshot.day(at: start.addingTimeInterval(86_400))?.day == d(2026, 12, 23))
        // The app hasn't run for a week: the last known day stays.
        #expect(snapshot.day(at: start.addingTimeInterval(700_000))?.day == d(2026, 12, 24))
        #expect(snapshot.refreshDates(after: start).count == 5)
    }

    @Test func scoresByDay() {
        #expect(sample().score(of: d(2026, 1, 2))?.shading == .most)
        #expect(sample().score(of: d(2026, 1, 1))?.score == nil)
        #expect(sample().score(of: d(2026, 1, 3)) == nil)
        #expect(sample().score(of: d(2025, 12, 31)) == nil)
    }

    @Test func showsWhatIsLeftFirst() {
        let rows = [row("A", done: true), row("B", done: false), row("C", done: true), row("D", done: false)]
        let shown = WidgetSnapshot.shown(rows, count: 3)
        #expect(shown.rows.map(\.name) == ["B", "D", "A"])
        #expect(shown.more == 1)
    }

    @Test func ringFillsTowardsTheNextMilestone() {
        func share(_ perfect: Int) -> Double {
            WidgetSnapshot.Streak(habitID: nil, name: "", icon: "", perfect: perfect, perfectText: "", partialText: "").towardsMilestone
        }
        #expect(share(0) == 0)
        #expect(share(7) == 7.0 / 30)
        #expect(share(15) == 0.5)
        #expect(share(150) == 0.75)
        #expect(share(10_000) == 1)
    }
}
