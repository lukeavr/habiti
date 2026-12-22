import HabitiCore
import SwiftUI

/// The add and edit habit sheet (spec 4.10).
struct HabitEditorSheet: View {
    let target: EditorTarget
    /// Called after a successful save, for onboarding.
    var onSaved: () -> Void = {}

    @Environment(HabitStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: HabitDraft
    private let original: HabitDraft
    @State private var confirmDiscard = false
    @State private var confirmDelete = false
    @State private var showPause = false

    init(target: EditorTarget, today: LocalDay? = nil, onSaved: @escaping () -> Void = {}) {
        self.target = target
        self.onSaved = onSaved
        let draft: HabitDraft
        switch target {
        case .new(let new):
            draft = new
        case .edit(let habit):
            draft = HabitDraft(habit: habit, today: today ?? LocalDay(date: .now))
        case .restart(let habit):
            let start = today ?? LocalDay(date: .now)
            var restarted = HabitDraft(habit: habit, today: start)
            restarted.start = start
            restarted.endKind = .never
            restarted.endDate = start.adding(days: 30)
            draft = restarted
        }
        original = draft
        _draft = State(initialValue: draft)
    }

    private var isEditing: Bool {
        if case .edit = target { return true }
        return false
    }

    private var title: LocalizedStringKey {
        switch target {
        case .new: return "New habit"
        case .edit: return "Edit habit"
        case .restart: return "Restart habit"
        }
    }

    private var hasChanges: Bool { draft != original }

    var body: some View {
        NavigationStack {
            HabitiForm {
                nameSection
                scheduleSection
                timesSection
                trackingSection
                gestureSection
                datesSection
                if draft.hasTimes {
                    reminderSection
                }
                if isEditing {
                    editOnlySection
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        if hasChanges && isEditing {
                            confirmDiscard = true
                        } else if hasChanges && !draft.trimmedName.isEmpty {
                            confirmDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .accessibilityIdentifier("editor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    // SHT-02: disabled until the habit is valid (it needs a name).
                    Button(role: .confirm) {
                        save()
                    }
                    .disabled(!draft.isValid)
                    .accessibilityIdentifier("editor.save")
                }
            }
            .confirmationDialog("Discard changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        }
        // SHT-03: with unsaved changes, a swipe down doesn't close the sheet; ✕ asks first.
        .interactiveDismissDisabled(hasChanges && !draft.trimmedName.isEmpty)
    }

    // MARK: Sections

    private var nameSection: some View {
        Section {
            HStack(spacing: 12) {
                NavigationLink {
                    IconPicker(icon: $draft.icon, chosen: $draft.iconChosen)
                } label: {
                    HabitIconView(icon: draft.icon, size: 24)
                }
                .fixedSize()
                .accessibilityLabel(Text("Icon"))
                TextField("Name", text: $draft.name)
                    .font(.title3.weight(.medium))
                    .submitLabel(.done)
                    .accessibilityIdentifier("editor.name")
                    .onChange(of: draft.name) { _, name in
                        if name.count > HabitDraft.maximumNameLength {
                            draft.name = String(name.prefix(HabitDraft.maximumNameLength))
                        }
                        if !draft.iconChosen {
                            draft.icon = HabitIcon.suggestion(for: name)
                        }
                    }
            }
        } footer: {
            if let problem = draft.problem, !draft.trimmedName.isEmpty {
                Text(problem)
            }
        }
    }

    private var scheduleSection: some View {
        Section {
            NavigationLink {
                ScheduleEditor(draft: $draft)
            } label: {
                LabeledContent("Repeats", value: Wording.schedule(draft.frequency, cycle: draft.cycle))
            }
            .accessibilityIdentifier("editor.repeats")
        }
    }

    @ViewBuilder
    private var timesSection: some View {
        if draft.frequency.isQuota {
            Section("Times") {
                Text("Times per week and per month habits are any time, and the evening summary reminds you.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            timesEditor
        }
    }

    private var timesEditor: some View {
        Section {
            Toggle("Any time", isOn: Binding(
                get: { draft.anyTime },
                set: { anyTime in
                    draft.anyTime = anyTime
                    if !anyTime && draft.times.isEmpty {
                        draft.times = [WallClockTime(hour: 9, minute: 0)!]
                    }
                    draft.reminderOn = !anyTime
                }
            ))
            if !draft.anyTime {
                ForEach(draft.times.indices, id: \.self) { index in
                    DatePicker(
                        "Time \(index + 1)",
                        selection: Binding(
                            get: { draft.times[index].date },
                            set: { draft.times[index] = WallClockTime(date: $0) }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                }
                .onDelete { offsets in
                    draft.times.remove(atOffsets: offsets)
                }
                if draft.times.count < HabitVersion.maximumTimes {
                    Button("Add time", systemImage: "plus") {
                        let last = draft.times.last ?? WallClockTime(hour: 8, minute: 0)!
                        let next = WallClockTime(minutes: min(last.minutesSinceMidnight + 60, 23 * 60 + 59))!
                        draft.times.append(next)
                    }
                }
            }
        } header: {
            Text("Times")
        } footer: {
            if !draft.anyTime && draft.times.count > 1 {
                Text("The habit appears in Day view at each time. Swipe left on a time to remove it.")
            }
        }
    }

    private var trackingSection: some View {
        Section {
            Picker("Tracking", selection: $draft.tracking) {
                Text("Simple").tag(HabitDraft.TrackingKind.simple)
                Text("Measured").tag(HabitDraft.TrackingKind.measured)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("editor.tracking")
            if draft.tracking == .measured {
                TextField("Unit, such as page", text: $draft.unitSingular)
                    .textInputAutocapitalization(.never)
                    .onChange(of: draft.unitSingular) { old, new in
                        // Suggest the plural while it still follows the singular.
                        if draft.unitPlural.isEmpty || draft.unitPlural == old + "s" {
                            draft.unitPlural = new.isEmpty ? "" : new + "s"
                        }
                    }
                TextField("Plural, such as pages", text: $draft.unitPlural)
                    .textInputAutocapitalization(.never)
                LabeledContent("Target") {
                    TextField("Target", value: $draft.target, format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Step") {
                    TextField("Step", value: $draft.step, format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
                VStack(alignment: .leading) {
                    LabeledContent("Partial minimum", value: draft.partialMinimum.formatted(.percent.precision(.fractionLength(0))))
                    Slider(value: $draft.partialMinimum, in: 0.1...0.9, step: 0.05)
                }
            }
        } header: {
            Text("Tracking")
        } footer: {
            if draft.tracking == .measured {
                Text("Reaching the partial minimum counts towards the partial streak. Step is how much − and + change the amount.")
            }
        }
    }

    private var gestureSection: some View {
        Section {
            Picker("Tap", selection: $draft.tapOverride) {
                Text("App default").tag(TapBehaviour?.none)
                Text("Smart").tag(TapBehaviour?.some(.smart))
                Text("Always complete").tag(TapBehaviour?.some(.alwaysComplete))
                // SET-05: only measured habits can add an amount.
                if draft.tracking == .measured || draft.tapOverride == .addAmount {
                    Text("Adds an amount").tag(TapBehaviour?.some(.addAmount))
                }
            }
            .accessibilityIdentifier("editor.tap")
            if draft.tapOverride == .addAmount, let measure = draft.trackingValue.measure {
                TapAmountRow(amount: Binding(
                    get: { measure.tapAmount(draft.tapAmount) },
                    set: { draft.tapAmount = $0 }
                ), measure: measure)
            }
            Picker("Swipe right", selection: $draft.swipeOverride) {
                Text("App default").tag(SwipeBehaviour?.none)
                Text("Complete").tag(SwipeBehaviour?.some(.complete))
                Text("Open log screen").tag(SwipeBehaviour?.some(.openLog))
            }
        } header: {
            Text("Tap and swipe")
        } footer: {
            if draft.tapOverride == .addAmount, let measure = draft.trackingValue.measure {
                TapAmountNote(name: draft.trimmedName, amount: measure.tapAmount(draft.tapAmount), measure: measure)
            } else {
                Text("Smart: a tap completes a simple habit and opens the log screen for a measured one.")
            }
        }
    }

    private var datesSection: some View {
        Section("Starts and ends") {
            DatePicker("Starts", selection: Binding(
                get: { draft.start.date },
                set: { draft.start = LocalDay(date: $0) }
            ), displayedComponents: .date)
            Picker("Ends", selection: $draft.endKind) {
                Text("Never").tag(HabitDraft.EndKind.never)
                Text("On a date").tag(HabitDraft.EndKind.onDate)
                if draft.allowsEndCount {
                    Text("After a number of times").tag(HabitDraft.EndKind.afterCount)
                }
            }
            switch draft.endKind {
            case .never:
                EmptyView()
            case .onDate:
                DatePicker("End date", selection: Binding(
                    get: { draft.endDate.date },
                    set: { draft.endDate = LocalDay(date: $0) }
                ), in: draft.start.date..., displayedComponents: .date)
            case .afterCount where draft.allowsEndCount:
                Stepper(value: $draft.endCount, in: 1...999) {
                    Text("After \(draft.endCount) times")
                }
                // OCC-02: the end date is known in advance.
                if let last = draft.rules.lastDay {
                    LabeledContent("Ends on", value: Wording.shortDate(last))
                }
            case .afterCount:
                EmptyView()
            }
        }
    }

    private var reminderSection: some View {
        Section {
            Toggle("Reminder", isOn: $draft.reminderOn)
        } footer: {
            Text("A notification at each time, with Done and Snooze buttons.")
        }
    }

    private var editOnlySection: some View {
        Section {
            if case .edit(let habit) = target {
                if habit.currentOrFuturePause(today: store.today) != nil {
                    Button("Resume", systemImage: "play.circle") {
                        store.resume(habit)
                        dismiss()
                    }
                } else {
                    Button("Pause…", systemImage: "pause.circle") {
                        showPause = true
                    }
                    .sheet(isPresented: $showPause) {
                        PauseSheet(habit: habit)
                    }
                }
            }
            Button("Archive", systemImage: "archivebox") {
                if case .edit(let habit) = target {
                    store.archive(habit)
                    dismiss()
                }
            }
            // SHT-04: destructive actions are red text buttons and always confirm first.
            Button("Delete…", systemImage: "trash", role: .destructive) {
                confirmDelete = true
            }
            .confirmationDialog(
                "Delete \(draft.trimmedName)?",
                isPresented: $confirmDelete,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if case .edit(let habit) = target {
                        dismiss()
                        store.delete(habit)
                    }
                }
                Button("Archive instead") {
                    if case .edit(let habit) = target {
                        store.archive(habit)
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its history will be deleted on all your devices. Archive keeps the history.")
            }
        } footer: {
            // ADD-02: schedule changes apply from today (spec 3.7).
            Text("Changes to the schedule, times or tracking apply from today. Earlier days keep the settings they had.")
        }
    }

    private func save() {
        guard draft.isValid else { return }
        switch target {
        case .new:
            store.create(from: draft)
        case .edit(let habit):
            store.update(habit, from: draft)
        case .restart(let habit):
            store.restart(habit, from: draft)
        }
        dismiss()
        onSaved()
    }
}
