import Foundation
import HabitiCore
import Observation

/// Settings kept on the device for now. In M4 the shared ones (name, logging defaults, chips and
/// so on) move to iCloud's key-value store (FP7); their keys stay the same.
@MainActor
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        userName = defaults.string(forKey: Keys.userName) ?? ""
        onboardingDone = defaults.bool(forKey: Keys.onboardingDone)
        tapDefault = defaults.string(forKey: Keys.tapDefault).flatMap(TapBehaviour.init(rawValue:)) ?? .smart
        swipeDefault = defaults.string(forKey: Keys.swipeDefault).flatMap(SwipeBehaviour.init(rawValue:)) ?? .complete
        dayBoundaryMinutes = defaults.integer(forKey: Keys.dayBoundary)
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
        if let id = defaults.string(forKey: Keys.deviceID) {
            deviceID = id
        } else {
            deviceID = UUID().uuidString
            defaults.set(deviceID, forKey: Keys.deviceID)
        }
    }

    private enum Keys {
        static let userName = "profile.name"
        static let onboardingDone = "onboarding.done"
        static let tapDefault = "logging.tap"
        static let swipeDefault = "logging.swipe"
        static let dayBoundary = "calendar.dayBoundaryMinutes"
        static let chips = "logging.chips"
        static let deviceID = "device.id"
        static let haptics = "feedback.haptics"
        static let sounds = "feedback.sounds"
        static let soundStyle = "feedback.soundStyle"
        static let eveningSummary = "notifications.eveningSummary"
        static let eveningSummaryTime = "notifications.eveningSummaryMinutes"
        static let snoozeOptions = "notifications.snooze"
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

    /// The name used in the greeting, 0 to 30 characters (ONB-02).
    var userName: String {
        didSet { defaults.set(userName, forKey: Keys.userName) }
    }

    var onboardingDone: Bool {
        didSet { defaults.set(onboardingDone, forKey: Keys.onboardingDone) }
    }

    /// The app default for taps (Settings › Logging arrives in M3).
    var tapDefault: TapBehaviour {
        didSet { defaults.set(tapDefault.rawValue, forKey: Keys.tapDefault) }
    }

    var swipeDefault: SwipeBehaviour {
        didSet { defaults.set(swipeDefault.rawValue, forKey: Keys.swipeDefault) }
    }

    /// When a day ends, in minutes after midnight (Settings › Calendar arrives in M3).
    var dayBoundaryMinutes: Int {
        didSet { defaults.set(dayBoundaryMinutes, forKey: Keys.dayBoundary) }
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

    var dayBoundary: WallClockTime {
        WallClockTime(minutes: dayBoundaryMinutes) ?? .midnight
    }

    /// The clock for the device's current time zone and the day boundary (DAY-01, DAY-03).
    var clock: DayClock {
        DayClock(timeZone: .current, boundaries: DayBoundaryHistory(initial: dayBoundary))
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

    /// Clears everything, for UI tests.
    func reset() {
        userName = ""
        onboardingDone = false
        tapDefault = .smart
        swipeDefault = .complete
        dayBoundaryMinutes = 0
        chipsByUnit = [:]
        hapticsOn = true
        soundsOn = true
        soundStyle = .marimba
        eveningSummaryOn = true
        eveningSummaryMinutes = 20 * 60
        snoozeOptions = Set(ReminderPlanner.Snooze.allCases)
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
