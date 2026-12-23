import HabitiCore
import SwiftUI

/// The log screen (spec 4.8): records an amount for a measured habit, and a note for any habit.
/// It opens at medium height, as a glass sheet with the day still visible behind it, and can be
/// dragged to full height.
struct LogSheet: View {
    let target: LogTarget

    @Environment(HabitStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    private let measure: Measure?
    private let initialTotal: Double
    private let initialDone: Bool
    private let initialNote: String

    @State private var total: Double
    @State private var done: Bool
    @State private var note: String
    @State private var confirmDiscard = false
    @FocusState private var noteFocused: Bool

    init(target: LogTarget) {
        self.target = target
        let history = target.habit.history
        let progress = history.progress(on: target.day)
        let measure = history.rules.version(on: target.day).tracking.measure
        let note = target.habit.logs(on: target.day)
            .filter { !$0.note.isEmpty }
            .max { $0.loggedAt < $1.loggedAt }?
            .note ?? ""
        let done = progress.isDone(slot: target.slot) || progress.isComplete
        self.measure = measure
        initialTotal = progress.total
        initialDone = done
        initialNote = note
        _total = State(initialValue: progress.total)
        _done = State(initialValue: done)
        _note = State(initialValue: note)
    }

    private var hasChanges: Bool {
        Amount.rounded(total) != Amount.rounded(initialTotal) || done != initialDone || note != initialNote
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let measure {
                        amountEditor(measure)
                    } else {
                        doneEditor
                    }
                    noteField
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .navigationTitle(target.habit.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // SHT-01: the iOS 27 standard glass ✕ and tinted ✓ buttons.
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        if hasChanges {
                            confirmDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .accessibilityIdentifier("log.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        save()
                    }
                    .accessibilityIdentifier("log.save")
                }
            }
            .confirmationDialog("Discard changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // SHT-03: a sheet with unsaved changes doesn't close on a swipe down; ✕ asks first.
        .interactiveDismissDisabled(hasChanges)
        .onAppear {
            if target.focusNote { noteFocused = true }
        }
    }

    // MARK: Measured habits

    private func amountEditor(_ measure: Measure) -> some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.2), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: measure.target > 0 ? min(max(total / measure.target, 0), 1) : 0)
                    .stroke(Color.habitiAccent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.snappy, value: total)
                VStack(spacing: 2) {
                    // LOG-01: the occurrence's total so far, with "of 20 pages" below.
                    Text(Wording.amount(total))
                        .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: total))
                        .animation(.snappy, value: total)
                        .accessibilityIdentifier("log.total")
                    Text(Wording.ofTarget(measure))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 190, height: 190)
            .accessibilityElement(children: .combine)

            HStack(spacing: 32) {
                // LOG-02: − and + change the total by the habit's step. Holding either repeats.
                Button {
                    total = max(Amount.rounded(total - measure.step), 0)
                } label: {
                    Image(systemName: "minus")
                        .font(.title2.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .buttonRepeatBehavior(.enabled)
                .disabled(total <= 0)
                .accessibilityLabel(Text("Decrease"))

                Button {
                    total = Amount.rounded(total + measure.step)
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .buttonRepeatBehavior(.enabled)
                .accessibilityLabel(Text("Increase"))
                .accessibilityIdentifier("log.plus")
            }
            .onChange(of: total) { store.feedback.play(.selection, settings: settings) }

            chips(measure)
        }
    }

    /// LOG-03: quick-add chips for the unit, the Target chip, and Edit.
    private func chips(_ measure: Measure) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(settings.chips(forUnit: measure.unitPlural), id: \.self) { amount in
                    Button("+\(Wording.amount(amount))") {
                        total = Amount.rounded(total + amount)
                    }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("log.chip.\(Wording.amount(amount))")
                }
                Button("Target") {
                    total = measure.target
                }
                .buttonStyle(.glass)
                NavigationLink {
                    ChipsEditor(unit: measure.unitPlural)
                } label: {
                    Text("Edit")
                }
                .buttonStyle(.glass)
            }
            .padding(.horizontal, 4)
        }
        .scrollClipDisabled()
    }

    // MARK: Simple habits

    private var doneEditor: some View {
        VStack(spacing: 16) {
            Button {
                done.toggle()
            } label: {
                CompletionCircle(fraction: done ? 1 : 0, complete: done, size: 96)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            Toggle("Done", isOn: $done)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.habitiCard, in: .rect(cornerRadius: 14))
        }
        .onChange(of: done) { store.feedback.play(.selection, settings: settings) }
    }

    // MARK: Note

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Note")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField("Add a note", text: $note, axis: .vertical)
                .lineLimit(3...6)
                .focused($noteFocused)
                .padding(12)
                .background(Color.habitiCard, in: .rect(cornerRadius: 14))
                .accessibilityIdentifier("log.note")
        }
    }

    private func save() {
        store.saveLog(
            for: target.habit,
            day: target.day,
            newTotal: measure == nil ? nil : total,
            done: measure == nil ? done : nil,
            slot: target.slot,
            note: note
        )
        dismiss()
    }
}

/// Edits the quick-add chips for one unit (LOG-03): add, delete, drag to reorder. Chips are per
/// unit, so the chips for pages are shared by every habit measured in pages.
struct ChipsEditor: View {
    let unit: String

    @Environment(AppSettings.self) private var settings
    @State private var newAmount: Double?

    var body: some View {
        HabitiForm {
            Section {
                ForEach(settings.chips(forUnit: unit), id: \.self) { amount in
                    Text("+\(Wording.amount(amount)) \(unit)")
                }
                .onDelete { offsets in
                    var chips = settings.chips(forUnit: unit)
                    chips.remove(atOffsets: offsets)
                    settings.setChips(chips, forUnit: unit)
                }
                .onMove { from, to in
                    var chips = settings.chips(forUnit: unit)
                    chips.move(fromOffsets: from, toOffset: to)
                    settings.setChips(chips, forUnit: unit)
                }
            } footer: {
                Text("These chips are shared by every habit measured in \(unit).")
            }
            Section("Add a chip") {
                HStack {
                    TextField("Amount", value: $newAmount, format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad)
                    Button("Add") {
                        guard let amount = newAmount.map(Amount.rounded), amount > 0 else { return }
                        var chips = settings.chips(forUnit: unit)
                        if !chips.contains(amount) {
                            chips.append(amount)
                            settings.setChips(chips, forUnit: unit)
                        }
                        newAmount = nil
                    }
                    .disabled((newAmount ?? 0) <= 0)
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Quick-add chips")
        .navigationBarTitleDisplayMode(.inline)
    }
}
