import HabitiCore
import SwiftUI

/// The pause sheet (spec 4.12): Until I resume, or a date range (a holiday pause for one habit).
/// While paused the habit leaves the timeline, has no reminders, and its streaks neither grow nor
/// break (PAU-02). It resumes by itself at the end of the range (PAU-03).
struct PauseSheet: View {
    let habit: Habit

    @Environment(HabitStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case untilResumed, dates
        var id: String { rawValue }
    }

    @State private var mode: Mode = .dates
    @State private var from: Date
    @State private var until: Date

    init(habit: Habit) {
        self.habit = habit
        let today = LocalDay(date: .now)
        _from = State(initialValue: today.date)
        _until = State(initialValue: today.adding(days: 7).date)
    }

    private var fromDay: LocalDay { LocalDay(date: from) }
    private var untilDay: LocalDay { LocalDay(date: until) }

    var body: some View {
        NavigationStack {
            HabitiForm {
                Section {
                    Picker("Pause", selection: $mode) {
                        Text("Until I resume").tag(Mode.untilResumed)
                        Text("Dates").tag(Mode.dates)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("pause.mode")
                } footer: {
                    Text("While paused, \(habit.name) isn't due and has no reminders. Its streaks neither grow nor break.")
                }

                if mode == .dates {
                    Section {
                        // PAU-01: the range can start today or later.
                        DatePicker("From", selection: $from, in: LocalDay(date: .now).date..., displayedComponents: .date)
                        DatePicker("Until", selection: $until, in: from..., displayedComponents: .date)
                    } footer: {
                        Text("\(habit.name) is due again from \(Wording.shortDate(untilDay.adding(days: 1))).")
                    }
                }
            }
            .navigationTitle("Pause \(habit.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        if mode == .dates {
                            store.pause(habit, from: fromDay, until: max(untilDay, fromDay))
                        } else {
                            store.pause(habit, from: store.today, until: nil)
                        }
                        dismiss()
                    }
                    .accessibilityIdentifier("pause.save")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
