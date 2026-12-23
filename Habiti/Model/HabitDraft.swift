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
    /// Times per week (1 to 6).
    var quotaTimes = 3
    /// After last completion: due again this many days or weeks after it.
    var afterCount = 4
    var afterUnit: CalendarSpan.Unit = .days
    /// Pattern grid: 2 to 28 days, with the ticked days counted from 1 (SCH-05).
    var patternLength = 10
    var patternDays: Set<Int> = [1]
    var custom = CustomSchedule()

    var anyTime = true
    var times: [WallClockTime] = []

    var tracking: TrackingKind = .simple
    var unitSingular = ""
    var unitPlural = ""
    var target: Double = 1
    var step: Double = 1
    var partialMinimum: Double = 0.5

    var tapOverride: TapBehaviour?
    /// The amount one tap adds, for "Adds an amount" (SET-05). Nil means the step.
    var tapAmount: Double?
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
        custom = CustomSchedule(today: today)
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
        case .timesPerWeek: return .quota(times: min(max(quotaTimes, 1), 7), per: .week)
        case .everyNDays: return .everyNDays(max(everyN, 2))
        case .monthly: return .monthly(onDay: monthDay)
        case .afterCompletion: return .afterCompletion(CalendarSpan(max(afterCount, 1), afterUnit))
        case .pattern: return .pattern(length: patternLength, days: patternDays.filter { $0 <= patternLength })
        case .custom: return custom.frequency
        }
    }

    /// The Custom editor's cycle, if switched on.
    var cycle: Cycle? {
        preset == .custom ? custom.cycle : nil
    }

    /// Quota habits are always any time, so they have no times or reminders (spec 4.10).
    var hasTimes: Bool {
        !anyTime && !frequency.isQuota
    }

    /// "Ends after N times" needs occurrences that are known in advance (OCC-02), so quotas and
    /// "after last completion" offer only Never and On a date.
    var allowsEndCount: Bool {
        !frequency.isQuota && !frequency.isAfterCompletion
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
        HabitVersion(effectiveFrom: day, frequency: frequency, times: hasTimes ? times : [], tracking: trackingValue, cycle: cycle)
    }

    var end: ScheduleEnd {
        switch endKind {
        case .never: return .never
        case .onDate: return .onDate(endDate)
        case .afterCount: return allowsEndCount ? .afterOccurrences(max(endCount, 1)) : .never
        }
    }

    /// The rules this draft would save, for the computed end date (OCC-02).
    var rules: HabitRules {
        HabitRules(start: start, end: end, versions: [version(effectiveFrom: start)], weekStart: HabitCalendar.weekStart)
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
        if preset == .pattern && patternDays.filter({ $0 <= patternLength }).isEmpty {
            return String(localized: "Tick at least one day.")
        }
        if preset == .custom && custom.unit == .weeks && custom.targetMode == .fixedDays && custom.weekdays.isEmpty {
            return String(localized: "Choose at least one day.")
        }
        if hasTimes && times.isEmpty {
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
            if tapOverride == .addAmount, let tapAmount, Amount.rounded(tapAmount) <= 0 {
                return String(localized: "The amount a tap adds must be more than 0.")
            }
        }
        if endKind == .onDate && endDate < start {
            return String(localized: "The end date is before the start date.")
        }
        if neverDue {
            return String(localized: "This schedule is never due.")
        }
        return nil
    }

    /// SCH-04: rules that can never be due disable ✓.
    var neverDue: Bool {
        rules.firstDueDay(onOrAfter: start) == nil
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
        preset = SchedulePreset(version.frequency, cycle: version.cycle)
        switch version.frequency {
        case .weekly(let days): weekdays = days
        case .everyNDays(let n): everyN = n
        case .monthly(let day): monthDay = day
        case .quota(let times, _): quotaTimes = times
        case .afterCompletion(let span):
            afterCount = span.count
            afterUnit = span.unit
        case .pattern(let length, let days):
            patternLength = length
            patternDays = days
        case .everyDay, .everyNWeeks, .everyNMonths, .yearly: break
        }
        if preset == .custom {
            custom = CustomSchedule(frequency: version.frequency, cycle: version.cycle, today: today)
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
        tapAmount = habit.tapAmount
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

/// The layered Custom editor's fields (SCH-02, design Figure 8): base rule, cycle and target mode.
/// Times and Start / End stay on the main sheet.
struct CustomSchedule: Equatable {
    enum Unit: String, CaseIterable, Identifiable {
        case days, weeks, months, years
        var id: String { rawValue }
    }

    enum TargetMode: String, CaseIterable, Identifiable {
        case fixedDays, quota
        var id: String { rawValue }
    }

    // 1 · Base rule: every N days, weeks, months or years, on chosen weekdays or dates.
    var interval = 2
    var unit: Unit = .days
    var weekdays: Set<Weekday> = [.monday]
    var monthDay = 1
    var month = 1

    // 2 · Cycle (off by default): active for X units, then rest for Y units.
    var cycleOn = false
    var activeCount = 3
    var activeUnit: CalendarSpan.Unit = .weeks
    var restCount = 1
    var restUnit: CalendarSpan.Unit = .months

    // 3 · Target mode: fixed days, or a quota of any days in each week or month.
    var targetMode: TargetMode = .fixedDays
    var quotaTimes = 3
    var quotaPer: QuotaPeriod = .week

    init() {}

    init(today: LocalDay) {
        weekdays = [today.weekday]
        monthDay = today.day
        month = today.month
    }

    init(frequency: Frequency, cycle: Cycle?, today: LocalDay) {
        self.init(today: today)
        switch frequency {
        case .everyDay:
            interval = 1; unit = .days
        case .everyNDays(let n):
            interval = n; unit = .days
        case .weekly(let days):
            interval = 1; unit = .weeks; weekdays = days
        case .everyNWeeks(let n, let days):
            interval = n; unit = .weeks; weekdays = days
        case .monthly(let day):
            interval = 1; unit = .months; monthDay = day
        case .everyNMonths(let n, let day):
            interval = n; unit = .months; monthDay = day
        case .yearly(let n, let m, let day):
            interval = n; unit = .years; month = m; monthDay = day
        case .quota(let times, let per):
            targetMode = .quota; quotaTimes = times; quotaPer = per
        case .afterCompletion, .pattern:
            break
        }
        if let cycle {
            cycleOn = true
            activeCount = cycle.on.count
            activeUnit = cycle.on.unit
            restCount = cycle.off.count
            restUnit = cycle.off.unit
        }
    }

    var frequency: Frequency {
        if targetMode == .quota {
            let limit = quotaPer == .week ? 7 : 31
            return .quota(times: min(max(quotaTimes, 1), limit), per: quotaPer)
        }
        let n = max(interval, 1)
        switch unit {
        case .days: return n == 1 ? .everyDay : .everyNDays(n)
        case .weeks: return n == 1 ? .weekly(on: weekdays) : .everyNWeeks(n, on: weekdays)
        case .months: return n == 1 ? .monthly(onDay: monthDay) : .everyNMonths(n, onDay: monthDay)
        case .years: return .yearly(every: n, month: month, day: min(monthDay, LocalDay.daysIn(month: month, year: 2028)))
        }
    }

    var cycle: Cycle? {
        guard cycleOn else { return nil }
        return Cycle(on: CalendarSpan(max(activeCount, 1), activeUnit), off: CalendarSpan(max(restCount, 1), restUnit))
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
