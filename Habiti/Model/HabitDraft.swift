import Foundation
import HabitiCore

/// The fields of the add and edit habit sheet (spec 4.10), before they are saved.
struct HabitDraft: Equatable {
    enum TrackingKind: String, CaseIterable, Identifiable {
        case simple, measured
        var id: String { rawValue }
    }

    enum EndKind: String, CaseIterable, Identifiable {
        case never, onDate, afterCount
        var id: String { rawValue }
    }

    var name = ""
    var icon = HabitIcon.defaultIcon
    /// True once the user picks an icon, so typing the name stops suggesting one.
    var iconChosen = false

    var preset: SchedulePreset = .everyDay
    var weekdays: Set<Weekday> = [.monday]
    var everyN = 2
    var monthDay = 1

    var anyTime = true
    var times: [WallClockTime] = []

    var tracking: TrackingKind = .simple
    var unitSingular = ""
    var unitPlural = ""
    var target: Double = 1
    var step: Double = 1
    var partialMinimum: Double = 0.5

    var tapOverride: TapBehaviour?
    var swipeOverride: SwipeBehaviour?

    var start: LocalDay
    var endKind: EndKind = .never
    var endDate: LocalDay
    var endCount = 30

    var reminderOn = true

    init(today: LocalDay) {
        start = today
        endDate = today.adding(days: 30)
        monthDay = today.day
        weekdays = [today.weekday]
    }

    static let maximumNameLength = 40

    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var frequency: Frequency {
        switch preset {
        case .everyDay: return .everyDay
        case .weekdays: return .weekdays
        case .weekends: return .weekends
        case .weeklyOnDays: return .weekly(on: weekdays)
        case .everyNDays: return .everyNDays(max(everyN, 2))
        case .monthly: return .monthly(onDay: monthDay)
        }
    }

    var trackingValue: Tracking {
        switch tracking {
        case .simple:
            return .simple
        case .measured:
            let singular = unitSingular.trimmingCharacters(in: .whitespacesAndNewlines)
            let plural = unitPlural.trimmingCharacters(in: .whitespacesAndNewlines)
            return .measured(Measure(
                unitSingular: singular,
                unitPlural: plural.isEmpty ? singular : plural,
                target: target,
                step: step,
                partialMinimum: partialMinimum
            ))
        }
    }

    func version(effectiveFrom day: LocalDay) -> HabitVersion {
        HabitVersion(effectiveFrom: day, frequency: frequency, times: anyTime ? [] : times, tracking: trackingValue)
    }

    var end: ScheduleEnd {
        switch endKind {
        case .never: return .never
        case .onDate: return .onDate(endDate)
        case .afterCount: return .afterOccurrences(max(endCount, 1))
        }
    }

    /// The rules this draft would save, for the computed end date (OCC-02).
    var rules: HabitRules {
        HabitRules(start: start, end: end, versions: [version(effectiveFrom: start)])
    }

    /// Why the ✓ button is disabled, or nil when the draft can be saved (SHT-02).
    var problem: String? {
        if trimmedName.isEmpty {
            return String(localized: "Give the habit a name.")
        }
        if trimmedName.count > Self.maximumNameLength {
            return String(localized: "Names can be up to 40 characters.")
        }
        if preset == .weeklyOnDays && weekdays.isEmpty {
            return String(localized: "Choose at least one day.")
        }
        if !anyTime && times.isEmpty {
            return String(localized: "Add a time, or choose Any time.")
        }
        if tracking == .measured {
            if unitSingular.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return String(localized: "Enter a unit, such as pages.")
            }
            if Amount.rounded(target) <= 0 {
                return String(localized: "The target must be more than 0.")
            }
            if Amount.rounded(step) <= 0 {
                return String(localized: "The step must be more than 0.")
            }
        }
        if endKind == .onDate && endDate < start {
            return String(localized: "The end date is before the start date.")
        }
        return nil
    }

    var isValid: Bool { problem == nil }

    /// Fills the draft from a saved habit, using the version in force today.
    init(habit: Habit, today: LocalDay) {
        self.init(today: today)
        let rules = habit.rules
        let version = rules.currentVersion(today: today)
        name = habit.name
        icon = habit.icon
        iconChosen = true
        preset = SchedulePreset(version.frequency)
        switch version.frequency {
        case .weekly(let days): weekdays = days
        case .everyNDays(let n): everyN = n
        case .monthly(let day): monthDay = day
        case .everyDay: break
        }
        anyTime = version.isAnyTime
        times = version.times
        if let measure = version.tracking.measure {
            tracking = .measured
            unitSingular = measure.unitSingular
            unitPlural = measure.unitPlural
            target = measure.target
            step = measure.step
            partialMinimum = measure.partialMinimum
        }
        tapOverride = habit.tapBehaviour
        swipeOverride = habit.swipeBehaviour
        start = rules.start
        switch rules.end {
        case .never: endKind = .never
        case .onDate(let day): endKind = .onDate; endDate = day
        case .afterOccurrences(let count): endKind = .afterCount; endCount = count
        }
        reminderOn = habit.reminderOn
    }
}

/// The six first-habit suggestions in onboarding (ONB-04), each with a sensible icon, schedule
/// and (for Drink water and Read) a measured target.
enum HabitSuggestion: String, CaseIterable, Identifiable {
    case drinkWater, read, meditate, walk, stretch, sleepBy11

    var id: String { rawValue }

    var title: String {
        switch self {
        case .drinkWater: return String(localized: "Drink water")
        case .read: return String(localized: "Read")
        case .meditate: return String(localized: "Meditate")
        case .walk: return String(localized: "Walk")
        case .stretch: return String(localized: "Stretch")
        case .sleepBy11: return String(localized: "Sleep by 11")
        }
    }

    var icon: String {
        switch self {
        case .drinkWater: return "sf:drop.fill"
        case .read: return "sf:book.fill"
        case .meditate: return "sf:figure.mind.and.body"
        case .walk: return "sf:figure.walk"
        case .stretch: return "sf:figure.flexibility"
        case .sleepBy11: return "sf:bed.double.fill"
        }
    }

    func draft(today: LocalDay) -> HabitDraft {
        var draft = HabitDraft(today: today)
        draft.name = title
        draft.icon = icon
        draft.iconChosen = true
        switch self {
        case .drinkWater:
            draft.tracking = .measured
            draft.unitSingular = String(localized: "glass")
            draft.unitPlural = String(localized: "glasses")
            draft.target = 8
        case .read:
            draft.tracking = .measured
            draft.unitSingular = String(localized: "page")
            draft.unitPlural = String(localized: "pages")
            draft.target = 20
            draft.anyTime = false
            draft.times = [WallClockTime(hour: 21, minute: 0)!]
        case .meditate:
            draft.anyTime = false
            draft.times = [WallClockTime(hour: 7, minute: 0)!]
        case .walk:
            draft.anyTime = false
            draft.times = [WallClockTime(hour: 12, minute: 30)!]
        case .stretch:
            draft.anyTime = false
            draft.times = [WallClockTime(hour: 7, minute: 30)!]
        case .sleepBy11:
            draft.anyTime = false
            draft.times = [WallClockTime(hour: 23, minute: 0)!]
        }
        return draft
    }
}
