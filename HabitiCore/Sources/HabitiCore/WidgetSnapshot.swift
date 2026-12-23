import Foundation

/// What the widgets show (spec section 6). The app works it out after every change and writes it to the App
/// Group, so the widgets need no database and never repeat the app's rules.
public struct WidgetSnapshot: Sendable, Equatable, Codable {
    /// One habit row in the Today widget.
    public struct Row: Sendable, Equatable, Codable, Identifiable {
        /// What a tap on the circle does.
        public enum Tap: String, Sendable, Codable {
            /// Runs the same code as a tap in the app, without opening it (WID-02).
            case logs
            /// Opens the app on the log screen: measured habits whose tap doesn't add an amount.
            case opensLog
        }

        public var habitID: UUID
        public var name: String
        public var icon: String
        /// The row's time in minutes after midnight, or nil for an untimed row.
        public var slotMinutes: Int?
        public var isDone: Bool
        /// How full the circle is, from 0 to 1.
        public var fraction: Double
        /// "12 of 20 pages", for measured habits.
        public var detail: String?
        public var tap: Tap

        public var id: String { "\(habitID)-\(slotMinutes ?? -1)" }

        public init(habitID: UUID, name: String, icon: String, slotMinutes: Int?, isDone: Bool, fraction: Double, detail: String?, tap: Tap) {
            self.habitID = habitID
            self.name = name
            self.icon = icon
            self.slotMinutes = slotMinutes
            self.isDone = isDone
            self.fraction = fraction
            self.detail = detail
            self.tap = tap
        }
    }

    /// Today, or one of the next days, so the widgets change at the day boundary without the app (WID-01).
    public struct Day: Sendable, Equatable, Codable {
        public var day: LocalDay
        /// When the day starts, which is later than midnight with a later day boundary (DAY-01).
        public var startsAt: Date
        public var doneCount: Int
        public var dueCount: Int
        public var rows: [Row]
        /// The times habits are due at, when the widgets refresh (WID-01).
        public var refreshAt: [Date]

        public init(day: LocalDay, startsAt: Date, doneCount: Int, dueCount: Int, rows: [Row], refreshAt: [Date]) {
            self.day = day
            self.startsAt = startsAt
            self.doneCount = doneCount
            self.dueCount = dueCount
            self.rows = rows
            self.refreshAt = refreshAt
        }
    }

    /// The streaks of one habit, or of all of them together.
    public struct Streak: Sendable, Equatable, Codable, Identifiable {
        /// Nil for Overall.
        public var habitID: UUID?
        public var name: String
        public var icon: String
        public var perfect: Int
        /// "12 days".
        public var perfectText: String
        public var partialText: String

        public var id: String { habitID?.uuidString ?? Self.overallID }
        public static let overallID = "overall"

        public init(habitID: UUID?, name: String, icon: String, perfect: Int, perfectText: String, partialText: String) {
            self.habitID = habitID
            self.name = name
            self.icon = icon
            self.perfect = perfect
            self.perfectText = perfectText
            self.partialText = partialText
        }

        /// How far the streak is towards the next milestone, from 0 to 1. After the last milestone it is
        /// full.
        public var towardsMilestone: Double {
            guard let next = Milestones.values.first(where: { $0 > perfect }) else { return 1 }
            return Double(perfect) / Double(next)
        }
    }

    /// One day of the heat maps and the week's bars.
    public struct Score: Sendable, Equatable, Codable {
        /// From 0 to 1, or nil when nothing was due.
        public var score: Double?

        public init(score: Double?) { self.score = score }

        public var shading: DayScore.Shading { DayScore.shading(score) }
    }

    /// Today first, then the next days.
    public var days: [Day]
    /// Overall first, then the active habits in the user's order.
    public var streaks: [Streak]
    /// The scores from `scoresStart` up to today, one for each day.
    public var scoresStart: LocalDay
    public var scores: [Score]
    public var weekStart: Weekday
    /// The accent colour in Light and Dark mode, matched to the wallpaper if the user chose that (MBG-03).
    public var accentLight: RGBColor
    public var accentDark: RGBColor

    public init(
        days: [Day], streaks: [Streak], scoresStart: LocalDay, scores: [Score], weekStart: Weekday,
        accentLight: RGBColor, accentDark: RGBColor
    ) {
        self.days = days
        self.streaks = streaks
        self.scoresStart = scoresStart
        self.scores = scores
        self.weekStart = weekStart
        self.accentLight = accentLight
        self.accentDark = accentDark
    }

    /// Whether there is nothing to show yet (WID-04).
    public var hasNoHabits: Bool { streaks.count <= 1 }

    /// The day that `date` falls in, or the last one that is known.
    public func day(at date: Date) -> Day? {
        days.last { $0.startsAt <= date } ?? days.first
    }

    /// The score of a day, or nil for one that hasn't come yet or is too long ago.
    public func score(of day: LocalDay) -> Score? {
        let index = scoresStart.days(until: day)
        return scores.indices.contains(index) ? scores[index] : nil
    }

    /// When the widgets should be drawn again: at each habit's time and each day boundary (WID-01).
    public func refreshDates(after date: Date) -> [Date] {
        let all = Set(days.flatMap { [$0.startsAt] + $0.refreshAt })
        return all.filter { $0 > date }.sorted()
    }

    /// The rows of a widget with room for `count`: what is still to do first, then what is done. `more` is how
    /// many are left out.
    public static func shown(_ rows: [Row], count: Int) -> (rows: [Row], more: Int) {
        let ordered = rows.filter { !$0.isDone } + rows.filter(\.isDone)
        return (Array(ordered.prefix(count)), max(ordered.count - count, 0))
    }

    // MARK: Files

    public static let fileName = "widgets.json"

    public static func read(from folder: URL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    public func write(to folder: URL) throws {
        try JSONEncoder().encode(self).write(to: folder.appendingPathComponent(Self.fileName), options: .atomic)
    }
}
