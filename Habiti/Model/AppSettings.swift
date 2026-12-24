import Foundation
import HabitiCore
import Observation

/// Settings kept on the device for now. In M4 the shared ones (name, logging defaults, chips,
/// Statistics layout and so on) move to iCloud's key-value store (FP7); their keys stay the same.
@MainActor
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        userName = defaults.string(forKey: Keys.userName) ?? ""
        onboardingDone = defaults.bool(forKey: Keys.onboardingDone)
        perfectDayShown = defaults.object(forKey: Keys.perfectDayShown) as? Int
        tapDefault = defaults.string(forKey: Keys.tapDefault).flatMap(TapBehaviour.init(rawValue:)) ?? .smart
        swipeDefault = defaults.string(forKey: Keys.swipeDefault).flatMap(SwipeBehaviour.init(rawValue:)) ?? .complete
        if let data = defaults.data(forKey: Keys.dayBoundaries),
           let stored = try? JSONDecoder().decode(DayBoundaryHistory.self, from: data) {
            boundaries = stored
        } else {
            boundaries = DayBoundaryHistory()
        }
        weekStart = (defaults.object(forKey: Keys.weekStart) as? Int).flatMap(Weekday.init(rawValue:))
        timeframe = Self.decode(StatisticsTimeframe.self, defaults.data(forKey: Keys.timeframe)) ?? .last30Days
        summaryCards = Self.decode(CardLayout.self, defaults.data(forKey: Keys.summaryCards)) ?? CardLayout()
        habitCards = Self.decode(CardLayout.self, defaults.data(forKey: Keys.habitCards)) ?? CardLayout()
        if let data = defaults.data(forKey: Keys.chips),
           let stored = try? JSONDecoder().decode([String: [Double]].self, from: data) {
            chipsByUnit = stored
        } else {
            chipsByUnit = [:]
        }
        hapticsOn = defaults.object(forKey: Keys.haptics) as? Bool ?? true
        soundsOn = defaults.object(forKey: Keys.sounds) as? Bool ?? true
        soundStyle = defaults.string(forKey: Keys.soundStyle).flatMap(SoundStyle.init(rawValue:)) ?? .marimba
        eveningSummaryOn = defaults.object(forKey: Keys.eveningSummary) as? Bool ?? true
        eveningSummaryMinutes = defaults.object(forKey: Keys.eveningSummaryTime) as? Int ?? 20 * 60
        let snoozes = defaults.stringArray(forKey: Keys.snoozeOptions) ?? ReminderPlanner.Snooze.allCases.map(\.rawValue)
        snoozeOptions = Set(snoozes.compactMap(ReminderPlanner.Snooze.init(rawValue:)))
        triggers = Self.decode(ShortcutTriggers.self, defaults.data(forKey: Keys.triggers)) ?? ShortcutTriggers()
        if let id = defaults.string(forKey: Keys.deviceID) {
            deviceID = id
        } else {
            deviceID = UUID().uuidString
            defaults.set(deviceID, forKey: Keys.deviceID)
        }
        HabitCalendar.setWeekStart(weekStart)
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, _ data: Data?) -> Value? {
        data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private enum Keys {
        static let userName = "profile.name"
        static let onboardingDone = "onboarding.done"
        static let perfectDayShown = "celebration.perfectDay"
        static let tapDefault = "logging.tap"
        static let swipeDefault = "logging.swipe"
        static let dayBoundaries = "calendar.dayBoundaries"
        static let weekStart = "calendar.weekStart"
        static let timeframe = "statistics.timeframe"
        static let summaryCards = "statistics.summaryCards"
        static let habitCards = "statistics.habitCards"
        static let chips = "logging.chips"
        static let deviceID = "device.id"
        static let haptics = "feedback.haptics"
        static let sounds = "feedback.sounds"
        static let soundStyle = "feedback.soundStyle"
        static let eveningSummary = "notifications.eveningSummary"
        static let eveningSummaryTime = "notifications.eveningSummaryMinutes"
        static let snoozeOptions = "notifications.snooze"
        static let triggers = "shortcuts.triggers"
    }

    // MARK: Haptics and sound (device settings, FP7)

    /// Habiti's own haptics switch. iOS's System Haptics setting also applies (HAP-03).
    var hapticsOn: Bool {
        didSet { defaults.set(hapticsOn, forKey: Keys.haptics) }
    }

    var soundsOn: Bool {
        didSet { defaults.set(soundsOn, forKey: Keys.sounds) }
    }

    var soundStyle: SoundStyle {
        didSet { defaults.set(soundStyle.rawValue, forKey: Keys.soundStyle) }
    }

    // MARK: Notifications (spec 4.17, 5.2, 5.3)

    var eveningSummaryOn: Bool {
        didSet { defaults.set(eveningSummaryOn, forKey: Keys.eveningSummary) }
    }

    /// The evening summary time, in minutes after midnight (default 20:00).
    var eveningSummaryMinutes: Int {
        didSet { defaults.set(eveningSummaryMinutes, forKey: Keys.eveningSummaryTime) }
    }

    var eveningSummaryTime: WallClockTime {
        WallClockTime(minutes: eveningSummaryMinutes) ?? WallClockTime(hour: 20, minute: 0)!
    }

    /// Which snooze options reminders offer.
    var snoozeOptions: Set<ReminderPlanner.Snooze> {
        didSet { defaults.set(ReminderPlanner.Snooze.allCases.filter(snoozeOptions.contains).map(\.rawValue), forKey: Keys.snoozeOptions) }
    }

    /// The Shortcuts triggers, and which have sent their signal today (spec 7.1). `HabitStore` changes them,
    /// because what they wait for depends on the habits.
    var triggers: ShortcutTriggers {
        didSet { defaults.set(try? JSONEncoder().encode(triggers), forKey: Keys.triggers) }
    }

    /// The name used in the greeting, 0 to 30 characters (ONB-02).
    var userName: String {
        didSet { defaults.set(userName, forKey: Keys.userName) }
    }

    var onboardingDone: Bool {
        didSet { defaults.set(onboardingDone, forKey: Keys.onboardingDone) }
    }

    /// The day number of the last perfect day that was celebrated on this device, so that opening Habiti
    /// doesn't celebrate it again (PRF-06).
    @ObservationIgnored var perfectDayShown: Int? {
        didSet { defaults.set(perfectDayShown, forKey: Keys.perfectDayShown) }
    }

    /// The app default for taps (Settings › Logging).
    var tapDefault: TapBehaviour {
        didSet { defaults.set(tapDefault.rawValue, forKey: Keys.tapDefault) }
    }

    var swipeDefault: SwipeBehaviour {
        didSet { defaults.set(swipeDefault.rawValue, forKey: Keys.swipeDefault) }
    }

    // MARK: Calendar (spec 4.17)

    /// When days end, with every change (DAY-01, DAY-02).
    private(set) var boundaries: DayBoundaryHistory {
        didSet { defaults.set(try? JSONEncoder().encode(boundaries), forKey: Keys.dayBoundaries) }
    }

    /// When a day ends, as chosen in Settings. A change applies from the next day onwards.
    var chosenDayEnd: WallClockTime {
        get { boundaries.boundary(startingDay: .distantFuture) }
        set { boundaries.change(to: newValue, today: today) }
    }

    /// The time that starts `day`.
    func dayStart(of day: LocalDay) -> WallClockTime {
        boundaries.boundary(startingDay: day)
    }

    /// The first day of the week, or nil to follow the device's region (DAY-05).
    var weekStart: Weekday? {
        didSet {
            defaults.set(weekStart?.rawValue, forKey: Keys.weekStart)
            HabitCalendar.setWeekStart(weekStart)
        }
    }

    // MARK: Statistics (STA-01, SED-03)

    var timeframe: StatisticsTimeframe {
        didSet { defaults.set(try? JSONEncoder().encode(timeframe), forKey: Keys.timeframe) }
    }

    var summaryCards: CardLayout {
        didSet { defaults.set(try? JSONEncoder().encode(summaryCards), forKey: Keys.summaryCards) }
    }

    var habitCards: CardLayout {
        didSet { defaults.set(try? JSONEncoder().encode(habitCards), forKey: Keys.habitCards) }
    }

    /// Quick-add chips per unit, shared by every habit measured in that unit (LOG-03).
    private(set) var chipsByUnit: [String: [Double]] {
        didSet {
            if let data = try? JSONEncoder().encode(chipsByUnit) {
                defaults.set(data, forKey: Keys.chips)
            }
        }
    }

    /// Identifies this device in the log (spec 9.1).
    let deviceID: String

    /// The time that started today.
    var dayBoundary: WallClockTime { dayStart(of: today) }

    /// The clock for the device's current time zone and the day boundary (DAY-01, DAY-03).
    var clock: DayClock {
        DayClock(timeZone: .current, boundaries: boundaries)
    }

    /// Today, as defined by the day boundary.
    var today: LocalDay {
        clock.habitDay(containing: .now)
    }

    /// The greeting shown at launch (LCH-01, ONB-02).
    var greeting: String {
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            return String(localized: "Welcome back.")
        }
        return String(localized: "Welcome back, \(name).")
    }

    static let defaultChips: [Double] = [1, 5, 10]

    func chips(forUnit unit: String) -> [Double] {
        chipsByUnit[Self.unitKey(unit)] ?? Self.defaultChips
    }

    func setChips(_ chips: [Double], forUnit unit: String) {
        chipsByUnit[Self.unitKey(unit)] = chips
    }

    private static func unitKey(_ unit: String) -> String {
        unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Every unit that has its own chips, for Settings › Logging.
    var unitsWithChips: [String] { chipsByUnit.keys.sorted() }

    // MARK: Backup (BAK-03)

    /// The settings that go in a backup: everything except what belongs to this device, such as its ID.
    func backup(appearance: Appearance) -> Backup.Settings {
        var saved = Backup.Settings()
        saved.userName = userName
        saved.weekStart = weekStart
        saved.dayBoundaries = boundaries
        saved.tap = tapDefault.rawValue
        saved.swipe = swipeDefault.rawValue
        saved.chips = chipsByUnit
        saved.timeframe = timeframe
        saved.summaryCards = summaryCards
        saved.habitCards = habitCards
        saved.haptics = hapticsOn
        saved.sounds = soundsOn
        saved.soundStyle = soundStyle.rawValue
        saved.eveningSummary = eveningSummaryOn
        saved.eveningSummaryMinutes = eveningSummaryMinutes
        saved.snoozeOptions = ReminderPlanner.Snooze.allCases.filter(snoozeOptions.contains).map(\.rawValue)
        saved.triggers = triggers.all
        saved.appearanceMode = appearance.mode.rawValue
        saved.accent = appearance.preset.rawValue
        return saved
    }

    /// Puts back the settings of a backup. One that is missing or unknown goes back to its default.
    /// `HabitStore.restoreTriggers` does the Shortcuts triggers.
    func restore(_ saved: Backup.Settings, appearance: Appearance) {
        userName = saved.userName ?? ""
        weekStart = saved.weekStart
        boundaries = saved.dayBoundaries ?? DayBoundaryHistory()
        let tap = saved.tap.flatMap(TapBehaviour.init(rawValue:)) ?? .smart
        tapDefault = tap == .addAmount ? .smart : tap
        swipeDefault = saved.swipe.flatMap(SwipeBehaviour.init(rawValue:)) ?? .complete
        chipsByUnit = saved.chips ?? [:]
        timeframe = saved.timeframe ?? .last30Days
        summaryCards = saved.summaryCards ?? CardLayout()
        habitCards = saved.habitCards ?? CardLayout()
        hapticsOn = saved.haptics ?? true
        soundsOn = saved.sounds ?? true
        soundStyle = saved.soundStyle.flatMap(SoundStyle.init(rawValue:)) ?? .marimba
        eveningSummaryOn = saved.eveningSummary ?? true
        eveningSummaryMinutes = saved.eveningSummaryMinutes.flatMap { (0..<1440).contains($0) ? $0 : nil } ?? 20 * 60
        snoozeOptions = saved.snoozeOptions.map { Set($0.compactMap(ReminderPlanner.Snooze.init(rawValue:))) } ?? Set(ReminderPlanner.Snooze.allCases)
        appearance.restore(
            mode: saved.appearanceMode.flatMap(AppearanceMode.init(rawValue:)) ?? .system,
            preset: saved.accent.flatMap(AccentPreset.init(rawValue:)) ?? .teal
        )
    }

    /// Back to the first-launch settings, for Delete all data (SET-01).
    func reset() {
        userName = ""
        boundaries = DayBoundaryHistory()
        weekStart = nil
        timeframe = .last30Days
        summaryCards = CardLayout()
        habitCards = CardLayout()
        tapDefault = .smart
        swipeDefault = .complete
        chipsByUnit = [:]
        hapticsOn = true
        soundsOn = true
        soundStyle = .marimba
        eveningSummaryOn = true
        eveningSummaryMinutes = 20 * 60
        snoozeOptions = Set(ReminderPlanner.Snooze.allCases)
        triggers = ShortcutTriggers()
        perfectDayShown = nil
        // Last, because it brings onboarding back.
        onboardingDone = false
    }
}

/// The three sound styles (design section 2.3). The raw value is the file name prefix of the
/// style's sounds in Feedback/Sounds.
enum SoundStyle: String, CaseIterable, Identifiable {
    case marimba
    case synth
    case natural

    var id: String { rawValue }

    var title: String {
        switch self {
        case .marimba: return String(localized: "Marimba")
        case .synth: return String(localized: "Soft synth")
        case .natural: return String(localized: "Natural")
        }
    }

    var detail: String {
        switch self {
        case .marimba: return String(localized: "Warm and wooden")
        case .synth: return String(localized: "Bright and electronic")
        case .natural: return String(localized: "Water drops and chimes")
        }
    }
}
