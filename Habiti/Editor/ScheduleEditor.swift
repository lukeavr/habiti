import HabitiCore
import SwiftUI

/// The schedule editor with the simple presets (SCH-01). Times per week, After last completion,
/// Pattern grid and the layered Custom editor arrive in M2.
struct ScheduleEditor: View {
    @Binding var draft: HabitDraft

    var body: some View {
        Form {
            Section {
                // SCH-03: a plain-English summary and a 14-day preview of due days.
                VStack(alignment: .leading, spacing: 12) {
                    Text(Wording.schedule(draft.frequency))
                        .font(.headline)
                    PreviewStrip(rules: draft.rules, from: max(draft.start, LocalDay(date: .now)))
                }
                .padding(.vertical, 4)
            }

            Section("Repeats") {
                presetRow(.everyDay, "Every day")
                presetRow(.weekdays, "Weekdays")
                presetRow(.weekends, "Weekends")
                presetRow(.weeklyOnDays, "Weekly on chosen days")
                presetRow(.everyNDays, "Every N days")
                presetRow(.monthly, "Monthly")
            }

            switch draft.preset {
            case .weeklyOnDays:
                Section("Days") {
                    WeekdayPicker(selection: $draft.weekdays)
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

            Section {
                EmptyView()
            } footer: {
                Text("Times per week, repeat after last completion, the pattern grid and custom schedules arrive in a later build.")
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
                        .foregroundStyle(Color.accentColor)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(draft.preset == preset ? .isSelected : [])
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
                        .background(on ? Color.accentColor : Color(.tertiarySystemFill), in: .circle)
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
                        .fill(due ? Color.accentColor : Color(.tertiarySystemFill))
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
