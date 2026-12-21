import HabitiCore
import SwiftUI

/// The schedule editor (spec 4.11, Figure 3): presets first, then After last completion, Pattern
/// grid and the layered Custom editor.
struct ScheduleEditor: View {
    @Binding var draft: HabitDraft

    var body: some View {
        HabitiForm {
            ScheduleSummarySection(draft: draft)

            Section("Presets") {
                presetRow(.everyDay, "Every day")
                presetRow(.weekdays, "Weekdays")
                presetRow(.weekends, "Weekends")
                presetRow(.weeklyOnDays, "Weekly on chosen days")
                presetRow(.timesPerWeek, "Times per week")
                presetRow(.everyNDays, "Every N days")
                presetRow(.monthly, "Monthly")
            }

            switch draft.preset {
            case .weeklyOnDays:
                Section("Days") {
                    WeekdayPicker(selection: $draft.weekdays)
                }
            case .timesPerWeek:
                Section {
                    Stepper(value: $draft.quotaTimes, in: 1...6) {
                        Text("\(draft.quotaTimes) times a week")
                    }
                    .accessibilityIdentifier("schedule.quotaTimes")
                } footer: {
                    Text("Any days of the week count. Each week is one occurrence, so the streak counts weeks.")
                }
            case .everyNDays:
                Section {
                    Stepper(value: $draft.everyN, in: 2...365) {
                        Text("Every \(draft.everyN) days")
                    }
                } footer: {
                    Text("Counted from the start date.")
                }
            case .monthly:
                Section {
                    Picker("Day of the month", selection: $draft.monthDay) {
                        ForEach(1...31, id: \.self) { day in
                            Text("\(day)").tag(day)
                        }
                    }
                } footer: {
                    if draft.monthDay >= 29 {
                        Text("In shorter months, the habit is due on the last day of the month.")
                    }
                }
            default:
                EmptyView()
            }

            Section("More") {
                moreRow(.afterCompletion, "After last completion") {
                    AfterCompletionEditor(draft: $draft)
                }
                moreRow(.pattern, "Pattern grid") {
                    PatternGridEditor(draft: $draft)
                }
                moreRow(.custom, "Custom") {
                    CustomScheduleEditor(draft: $draft)
                }
                .accessibilityIdentifier("schedule.custom")
            }
        }
        .navigationTitle("Repeats")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func presetRow(_ preset: SchedulePreset, _ title: LocalizedStringKey) -> some View {
        Button {
            draft.preset = preset
        } label: {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                if draft.preset == preset {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.habitiAccent)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(draft.preset == preset ? .isSelected : [])
    }

    private func moreRow<Destination: View>(_ preset: SchedulePreset, _ title: LocalizedStringKey, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
                .onAppear { draft.preset = preset }
        } label: {
            HStack {
                Text(title)
                Spacer()
                if draft.preset == preset {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.habitiAccent)
                        .fontWeight(.semibold)
                }
            }
        }
        .accessibilityAddTraits(draft.preset == preset ? .isSelected : [])
    }
}

/// SCH-03 and SCH-04: a plain-English summary and a 14-day preview of due days, updated as the
/// user edits, or "This schedule is never due".
struct ScheduleSummarySection: View {
    let draft: HabitDraft

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text(Wording.schedule(draft.frequency, cycle: draft.cycle) + ".")
                    .font(.headline)
                    .accessibilityIdentifier("schedule.summary")
                if draft.neverDue {
                    Label("This schedule is never due.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                } else if draft.frequency.isQuota {
                    Text("Done on any days in each period.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else if draft.frequency.isAfterCompletion {
                    Text("Due on the start date, then again after each completion.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    PreviewStrip(rules: draft.rules, from: max(draft.start, LocalDay(date: .now)))
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Next 14 days")
        }
    }
}

/// After last completion (design 4.5): due again N days or weeks after the habit was last done,
/// and each following day until it is done.
struct AfterCompletionEditor: View {
    @Binding var draft: HabitDraft

    var body: some View {
        HabitiForm {
            ScheduleSummarySection(draft: draft)
            Section {
                Stepper(value: $draft.afterCount, in: 1...99) {
                    LabeledContent("Due again after", value: Wording.span(CalendarSpan(max(draft.afterCount, 1), draft.afterUnit)))
                }
                Picker("Counted in", selection: $draft.afterUnit) {
                    Text("Days").tag(CalendarSpan.Unit.days)
                    Text("Weeks").tag(CalendarSpan.Unit.weeks)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Example: water the plants 4 days after the last watering. If it isn't done on the day, that day counts as missed and it stays due each day until done. Doing it early counts, and restarts the count.")
            }
        }
        .navigationTitle("After last completion")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The pattern grid (SCH-05): 2 to 28 days from the start date; tap a day to toggle it.
struct PatternGridEditor: View {
    @Binding var draft: HabitDraft

    var body: some View {
        HabitiForm {
            ScheduleSummarySection(draft: draft)
            Section {
                Stepper(value: $draft.patternLength, in: 2...28) {
                    LabeledContent("Pattern length", value: Wording.span(CalendarSpan(draft.patternLength, .days)))
                }
                LabeledContent("Starts", value: Wording.shortDate(draft.start))
            }
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(1...draft.patternLength, id: \.self) { day in
                        let on = draft.patternDays.contains(day)
                        Button {
                            if on { draft.patternDays.remove(day) } else { draft.patternDays.insert(day) }
                        } label: {
                            Text("\(day)")
                                .font(.body.weight(.semibold).monospacedDigit())
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(on ? Color.habitiAccent : Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
                                .foregroundStyle(on ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Day \(day)"))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Tap the days the habit is due")
            } footer: {
                Text("At least one day must be ticked. The pattern repeats from the start date.")
            }
        }
        .navigationTitle("Pattern grid")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The layered Custom editor (SCH-02, design Figure 8): base rule, cycle and target mode. Times and
/// Start / End stay on the main sheet, so they aren't edited in two places.
struct CustomScheduleEditor: View {
    @Binding var draft: HabitDraft

    var body: some View {
        HabitiForm {
            ScheduleSummarySection(draft: draft)

            if draft.custom.targetMode == .fixedDays {
                Section("1 · Base rule") {
                    Stepper(value: $draft.custom.interval, in: 1...99) {
                        LabeledContent("Every", value: intervalText)
                    }
                    Picker("Unit", selection: $draft.custom.unit) {
                        Text("Days").tag(CustomSchedule.Unit.days)
                        Text("Weeks").tag(CustomSchedule.Unit.weeks)
                        Text("Months").tag(CustomSchedule.Unit.months)
                        Text("Years").tag(CustomSchedule.Unit.years)
                    }
                    .pickerStyle(.segmented)
                    switch draft.custom.unit {
                    case .days:
                        LabeledContent("On", value: String(localized: "Any day"))
                    case .weeks:
                        WeekdayPicker(selection: $draft.custom.weekdays)
                    case .months:
                        Picker("On day", selection: $draft.custom.monthDay) {
                            ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                        }
                    case .years:
                        Picker("Month", selection: $draft.custom.month) {
                            ForEach(1...12, id: \.self) { month in
                                Text(Calendar.current.monthSymbols[month - 1]).tag(month)
                            }
                        }
                        Picker("Day", selection: $draft.custom.monthDay) {
                            ForEach(1...LocalDay.daysIn(month: draft.custom.month, year: 2028), id: \.self) { Text("\($0)").tag($0) }
                        }
                    }
                }
            }

            Section {
                Toggle("Rest periods", isOn: $draft.custom.cycleOn)
                    .accessibilityIdentifier("custom.cycle")
                if draft.custom.cycleOn {
                    spanEditor("Active for", count: $draft.custom.activeCount, unit: $draft.custom.activeUnit)
                    spanEditor("Then rest", count: $draft.custom.restCount, unit: $draft.custom.restUnit)
                }
            } header: {
                Text("2 · Cycle")
            } footer: {
                if draft.custom.cycleOn {
                    Text("The cycle counts from the start date and repeats. During a rest, the habit isn't due.")
                }
            }

            Section("3 · Target mode") {
                Picker("Target mode", selection: $draft.custom.targetMode) {
                    Text("Fixed days").tag(CustomSchedule.TargetMode.fixedDays)
                    Text("Quota").tag(CustomSchedule.TargetMode.quota)
                }
                .pickerStyle(.segmented)
                if draft.custom.targetMode == .quota {
                    Stepper(value: $draft.custom.quotaTimes, in: 1...(draft.custom.quotaPer == .week ? 7 : 31)) {
                        Text("\(draft.custom.quotaTimes) times")
                    }
                    Picker("Per", selection: $draft.custom.quotaPer) {
                        Text("Week").tag(QuotaPeriod.week)
                        Text("Month").tag(QuotaPeriod.month)
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
        .navigationTitle("Custom")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var intervalText: String {
        let n = draft.custom.interval
        switch draft.custom.unit {
        case .days: return Wording.span(CalendarSpan(n, .days))
        case .weeks: return Wording.span(CalendarSpan(n, .weeks))
        case .months: return Wording.span(CalendarSpan(n, .months))
        case .years: return String(localized: "\(n) years")
        }
    }

    private func spanEditor(_ title: LocalizedStringKey, count: Binding<Int>, unit: Binding<CalendarSpan.Unit>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Stepper(value: count, in: 1...99) {
                LabeledContent(title, value: Wording.span(CalendarSpan(max(count.wrappedValue, 1), unit.wrappedValue)))
            }
            Picker(title, selection: unit) {
                Text("Days").tag(CalendarSpan.Unit.days)
                Text("Weeks").tag(CalendarSpan.Unit.weeks)
                Text("Months").tag(CalendarSpan.Unit.months)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

/// Seven toggle circles for choosing weekdays, in week order.
struct WeekdayPicker: View {
    @Binding var selection: Set<Weekday>

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Wording.orderedWeekdays, id: \.self) { weekday in
                let on = selection.contains(weekday)
                Button {
                    if on { selection.remove(weekday) } else { selection.insert(weekday) }
                } label: {
                    Text(Wording.shortWeekdayName(weekday).prefix(2))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Color.habitiAccent : Color(.tertiarySystemFill), in: .circle)
                        .foregroundStyle(on ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(Wording.weekdayName(weekday)))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// The next 14 days, with due days filled (SCH-03).
struct PreviewStrip: View {
    let rules: HabitRules
    let from: LocalDay

    var body: some View {
        let days = (0..<14).map { from.adding(days: $0) }
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in
                let due = rules.isDue(on: day)
                VStack(spacing: 4) {
                    Text(Wording.shortWeekdayName(day.weekday).prefix(1))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Circle()
                        .fill(due ? Color.habitiAccent : Color(.tertiarySystemFill))
                        .frame(width: 14, height: 14)
                    Text("\(day.day)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Due on \(days.filter(rules.isDue(on:)).count) of the next 14 days"))
    }
}
