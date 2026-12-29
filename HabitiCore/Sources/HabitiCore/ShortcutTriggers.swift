import Foundation

/// One Shortcuts trigger (spec 7.1): what it waits for, and the text that an automation looks for.
public struct ShortcutTrigger: Sendable, Hashable, Identifiable, Codable {
    /// What a trigger waits for (TRG-01).
    public enum Event: Sendable, Hashable, Codable {
        /// The habit becomes complete for today.
        case habitCompleted(UUID)
        /// This percentage of today's habits is done.
        case percentageReached(Int)

        /// The percentages to choose from: 5% to 100% in steps of 5.
        public static let percentages = Array(stride(from: 5, through: 100, by: 5))

        /// "habit:<ID>" or "percentage:25", as saved in the settings and in a backup.
        public var code: String {
            switch self {
            case .habitCompleted(let id): return "habit:\(id.uuidString)"
            case .percentageReached(let percentage): return "percentage:\(percentage)"
            }
        }

        public init?(code: String) {
            let parts = code.split(separator: ":").map(String.init)
            guard parts.count == 2 else { return nil }
            switch parts[0] {
            case "habit":
                guard let id = UUID(uuidString: parts[1]) else { return nil }
                self = .habitCompleted(id)
            case "percentage":
                guard let percentage = Int(parts[1]), Self.percentages.contains(percentage) else { return nil }
                self = .percentageReached(percentage)
            default:
                return nil
            }
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            let code = try container.decode(String.self)
            guard let event = Self(code: code) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown trigger: \(code)")
            }
            self = event
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(code)
        }
    }

    public var id: UUID
    public fileprivate(set) var event: Event
    /// The title of the signal, such as "Habiti: Read completed". It stays the same when the habit is
    /// renamed, so the automation keeps working (TRG-06).
    public fileprivate(set) var text: String
    public fileprivate(set) var isOn: Bool

    public init(id: UUID = UUID(), event: Event, text: String, isOn: Bool = true) {
        self.id = id
        self.event = event
        self.text = text
        self.isOn = isOn
    }

    public var habitID: UUID? {
        if case .habitCompleted(let id) = event { return id }
        return nil
    }

    public var percentage: Int? {
        if case .percentageReached(let percentage) = event { return percentage }
        return nil
    }
}

/// What has been reached today, which decides what a trigger still has to wait for.
public struct TriggerProgress: Sendable, Equatable {
    public var day: LocalDay
    /// The habits that are complete today.
    public var completedHabits: Set<UUID>
    /// The share of today that is done, with partly done habits counted for their part (TRG-04). Only the
    /// triggers use it: everything else counts completed habits. Nil when nothing is due.
    public var percentage: Int?

    public init(day: LocalDay, completedHabits: Set<UUID>, percentage: Int?) {
        self.day = day
        self.completedHabits = completedHabits
        self.percentage = percentage
    }

    /// Works out today from every habit's history.
    public init(day: LocalDay, habits: [TrackedHabit]) {
        self.init(
            day: day,
            completedHabits: Set(habits.filter { $0.history.progress(on: day).isComplete }.map(\.id)),
            percentage: Self.percentage(of: habits.filter { $0.counts(on: day, today: day) }.map { habit in
                habit.history.progress(on: day).share(measure: habit.history.rules.version(on: day).tracking.measure)
            })
        )
    }

    /// The average share as a whole percentage. It rounds as Get Completion does, so completed habits alone
    /// give the same number, but it is 100 only when everything is complete.
    static func percentage(of shares: [Double]) -> Int? {
        guard !shares.isEmpty else { return nil }
        let exact = 100 * shares.reduce(0, +) / Double(shares.count)
        // Takes out the tiny errors of adding fractions, such as 3 × 1/3, before rounding.
        let rounded = Int(((exact * 1_000_000).rounded() / 1_000_000).rounded(.toNearestOrEven))
        return shares.allSatisfy { $0 >= 1 } ? 100 : min(rounded, 99)
    }

    func hasReached(_ event: ShortcutTrigger.Event) -> Bool {
        switch event {
        case .habitCompleted(let id): return completedHabits.contains(id)
        case .percentageReached(let level): return (percentage ?? 0) >= level
        }
    }
}

/// Every Shortcuts trigger, and which events have counted today (spec 7.1).
public struct ShortcutTriggers: Sendable, Equatable, Codable {
    public private(set) var all: [ShortcutTrigger] = []
    /// The events that have counted on `day`. It holds events rather than triggers, so that switching a
    /// trigger off and on, or deleting it and adding it again, never sends a second signal that day.
    private var counted: Set<ShortcutTrigger.Event> = []
    private var day: LocalDay?

    public init() {}

    public var countOn: Int { all.filter(\.isOn).count }

    public func trigger(_ id: UUID) -> ShortcutTrigger? { all.first { $0.id == id } }

    /// Whether there is already a trigger for this event. There can't be two (TRG-01).
    public func contains(_ event: ShortcutTrigger.Event) -> Bool { all.contains { $0.event == event } }

    // MARK: Sending

    /// Called when more of a habit has been done today. Returns the triggers to send a signal for: the habit's
    /// own first, if it has just become complete, then the percentages from low to high. Each event counts
    /// once a day (TRG-02, TRG-03).
    ///
    /// - Parameter completes: Whether the habit has just become complete, rather than partly done.
    public mutating func logged(_ habit: UUID, completes: Bool, progress: TriggerProgress) -> [ShortcutTrigger] {
        startDay(progress.day)
        let reached = all
            .filter { $0.isOn && !counted.contains($0.event) && progress.hasReached($0.event) }
            .filter { $0.habitID == nil || (completes && $0.habitID == habit) }
            .sorted { ($0.percentage ?? 0) < ($1.percentage ?? 0) }
        counted.formUnion(reached.map(\.event))
        return reached
    }

    /// Days end at the set time (DAY-01), so the caller says which day it is.
    private mutating func startDay(_ day: LocalDay) {
        guard self.day != day else { return }
        self.day = day
        counted = []
    }

    /// What was already reached when a trigger starts to wait counts as sent until the next day (TRG-03).
    private mutating func skipReached(_ progress: TriggerProgress) {
        startDay(progress.day)
        counted.formUnion(all.filter { $0.isOn && progress.hasReached($0.event) }.map(\.event))
    }

    // MARK: Changing

    /// Adds a trigger, unless there is one for the event already.
    ///
    /// - Parameter text: Makes the text for a number: 1 gives "Habiti: Read completed", and 2 "Habiti: Read 2
    ///   completed", for a second habit with the same name (TRG-06).
    @discardableResult
    public mutating func add(_ event: ShortcutTrigger.Event, progress: TriggerProgress, text: (Int) -> String) -> ShortcutTrigger? {
        guard !contains(event) else { return nil }
        let trigger = ShortcutTrigger(event: event, text: unusedText(text, except: nil))
        all.append(trigger)
        skipReached(progress)
        return trigger
    }

    /// Lets a trigger wait for something else, which gives it another text.
    public mutating func change(_ id: UUID, to event: ShortcutTrigger.Event, progress: TriggerProgress, text: (Int) -> String) {
        guard let index = all.firstIndex(where: { $0.id == id }), !contains(event) else { return }
        all[index].text = unusedText(text, except: id)
        all[index].event = event
        skipReached(progress)
    }

    public mutating func setOn(_ on: Bool, for id: UUID, progress: TriggerProgress) {
        guard let index = all.firstIndex(where: { $0.id == id }), all[index].isOn != on else { return }
        all[index].isOn = on
        if on { skipReached(progress) }
    }

    public mutating func remove(_ id: UUID) {
        all.removeAll { $0.id == id }
    }

    /// Removes the triggers of habits that are gone (TRG-11).
    public mutating func keep(habits: Set<UUID>) {
        all.removeAll { trigger in trigger.habitID.map { !habits.contains($0) } ?? false }
    }

    /// Puts back the triggers of a backup. What has been reached counts as sent, and so does what was
    /// sent earlier today (TRG-11).
    public mutating func restore(_ saved: [ShortcutTrigger], progress: TriggerProgress) {
        all = saved
        skipReached(progress)
    }

    private func unusedText(_ text: (Int) -> String, except id: UUID?) -> String {
        let used = Set(all.filter { $0.id != id }.map(\.text))
        var number = 1
        while used.contains(text(number)) { number += 1 }
        return text(number)
    }
}
