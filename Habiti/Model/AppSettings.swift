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
    }
}
