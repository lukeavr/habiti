import HabitiCore
import SwiftUI

/// The import preview (IMP-03, Figure 9): what the file holds, and each habit with a switch and its
/// settings. Nothing is saved until ✓.
struct ImportPreview: View {
    @Bindable var importer: HabitifyImporter

    @Environment(HabitStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch importer.phase {
                case .preview, .failed:
                    preview
                case .importing(let progress):
                    importing(progress)
                case .finished(let habits, let days):
                    finished(habits: habits, days: days)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .habitiBackground(list: true, grouped: true)
            .navigationTitle("Import from Habitify")
            .navigationBarTitleDisplayMode(.inline)
        }
        // Nothing is lost by accident: ✕ closes the preview, and an import runs to its end (IMP-04).
        .interactiveDismissDisabled()
    }

    private var preview: some View {
        HabitiForm {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(importer.fileName).font(.headline)
                    Text(fileSummary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("import.summary")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if importer.phase == .failed {
                        Text("The import didn't finish, so nothing was saved. Check that your iPhone has free space and try again.")
                            .foregroundStyle(.red)
                    }
                    if importer.file.unreadableRows > 0 {
                        Text("\(importer.file.unreadableRows) rows couldn't be read")
                    }
                    if importer.file.duplicateRows > 0 {
                        Text("\(importer.file.duplicateRows) duplicate rows ignored")
                    }
                    if importer.habitsNeedingTarget > 0 {
                        Text("\(importer.habitsNeedingTarget) habits need a target before importing.")
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("import.needsTarget")
                    }
                }
            }

            Section {
                ForEach($importer.items) { $item in
                    ImportRow(item: $item, today: store.today)
                }
            } header: {
                Text("Habits to import")
            } footer: {
                Text("Tap a habit to check its target and schedule. Skipped days count as not due, and due days with nothing logged count as failed.")
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) { dismiss() }
                    .accessibilityIdentifier("import.cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) {
                    Task { await importer.run() }
                }
                .disabled(!importer.canImport)
                .accessibilityIdentifier("import.save")
            }
        }
    }

    private var fileSummary: String {
        let file = importer.file
        var parts = [String(localized: "\(file.habits.count) habits"), String(localized: "\(file.dayCount) days")]
        if let first = file.firstDay, let last = file.lastDay { parts.append(Wording.longRange(first, last)) }
        return parts.joined(separator: " · ")
    }

    private func importing(_ progress: Double) -> some View {
        VStack(spacing: 16) {
            Text("Importing…").font(.headline)
            ProgressView(value: progress)
                .frame(maxWidth: 240)
        }
        .padding()
    }

    private func finished(habits: Int, days: Int) -> some View {
        ContentUnavailableView {
            Label(habits == 0 ? "Nothing new to import" : "Import finished", systemImage: "checkmark.circle.fill")
        } description: {
            if habits == 0 {
                Text("Every day in this file is already in Habiti.")
            } else {
                // IMP-04
                Text("Imported \(String(localized: "\(habits) habits")) and \(String(localized: "\(days) days")).")
            }
        } actions: {
            Button("Done") { dismiss() }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("import.done")
        }
        .accessibilityIdentifier("import.finished")
    }
}

/// One habit in the preview.
private struct ImportRow: View {
    @Binding var item: ImportItem
    let today: LocalDay

    var body: some View {
        HStack(spacing: 8) {
            NavigationLink {
                ImportHabitPage(item: $item, today: today)
            } label: {
                HStack(spacing: 10) {
                    HabitIconView(icon: item.draft.icon, size: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.source.name)
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if let note {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(Color.habitiAccent)
                        }
                        // IMP-18
                        if item.source.lastDay.days(until: today) > 30 {
                            Text("Last check-in \(item.source.lastDay.date.formatted(.dateTime.day().month(.abbreviated)))")
                                .font(.footnote)
                                .foregroundStyle(Color.habitiAccent)
                        }
                    }
                    Spacer(minLength: 0)
                    if item.included && item.needsTarget {
                        Text("Set target")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                }
                .opacity(item.included ? 1 : 0.5)
            }
            .accessibilityIdentifier("import.item.\(item.source.name)")
            Toggle("Import \(item.source.name)", isOn: $item.included)
                .labelsHidden()
        }
    }

    private var detail: String {
        var parts = [String(localized: "\(item.source.rows.count) days")]
        guard item.target == nil else { return parts[0] }
        if item.draft.tracking == .simple {
            parts.append(String(localized: "Simple"))
        } else if item.hasTarget {
            parts.append(Wording.amount(item.draft.target) + " " + (item.draft.target == 1 ? item.draft.unitSingular : item.draft.unitPlural))
        } else {
            parts.append(String(localized: "Measured"))
        }
        parts.append(Wording.schedule(item.draft.frequency, cycle: item.draft.cycle))
        return parts.joined(separator: " · ")
    }

    private var note: String? {
        if item.known != nil {
            // IMP-05
            return String(localized: "Imported before: \(item.merge(today: today).entries.count) new days")
        }
        if let target = item.target {
            return String(localized: "Adds to your \(target.name)")
        }
        return nil
    }
}

/// One habit's settings in the preview: import as, tracking, target and repeat, with the streak that
/// results (IMP-12 to IMP-19).
private struct ImportHabitPage: View {
    @Binding var item: ImportItem
    let today: LocalDay

    var body: some View {
        HabitiForm {
            if let known = item.known {
                Section {
                    Text("Adds only new days to \(known.name), which was imported before. Its settings stay as they are.")
                }
            } else {
                if let existing = item.sameName {
                    importAs(existing)
                }
                if item.target == nil {
                    tracking
                    schedule
                }
            }
            history
        }
        .navigationTitle(item.source.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// IMP-19
    private func importAs(_ existing: ImportItem.Existing) -> some View {
        Section {
            Picker("Import as", selection: $item.destination) {
                Text("New habit").tag(ImportItem.Destination.new)
                if item.canAddToExisting {
                    Text("Add to existing").tag(ImportItem.Destination.addToExisting)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Import as")
        } footer: {
            Text(matchNote(existing))
        }
    }

    private func matchNote(_ existing: ImportItem.Existing) -> String {
        switch item.match {
        case .canAdd(let unitDiffers):
            var note = String(localized: "Adds the days before \(Wording.shortDate(existing.ownStart ?? existing.rules.start)) to your \(existing.name). Its settings and its own days stay as they are.")
            if unitDiffers, let measure = existing.rules.currentVersion(today: today).tracking.measure {
                note += " " + String(localized: "The amounts count as \(measure.unitPlural).")
            }
            return note
        case .differentTracking(let measured):
            return measured
                ? String(localized: "\(existing.name) in Habiti is a measured habit, so this can only be a new habit.")
                : String(localized: "\(existing.name) in Habiti is a simple habit, so this can only be a new habit.")
        case .endsAfterCount:
            return String(localized: "\(existing.name) in Habiti ends after a number of times, so this can only be a new habit.")
        case nil:
            return ""
        }
    }

    private var tracking: some View {
        Section {
            Picker("Tracking", selection: $item.draft.tracking) {
                Text("Simple").tag(HabitDraft.TrackingKind.simple)
                Text("Measured").tag(HabitDraft.TrackingKind.measured)
            }
            .pickerStyle(.segmented)
            if item.draft.tracking == .measured {
                TextField("Unit, such as page", text: $item.draft.unitSingular)
                    .textInputAutocapitalization(.never)
                TextField("Plural, such as pages", text: $item.draft.unitPlural)
                    .textInputAutocapitalization(.never)
                LabeledContent("Target") {
                    TextField("Set target", value: Binding<Double?>(
                        get: { item.hasTarget ? item.draft.target : nil },
                        set: { value in
                            let target = Amount.rounded(value ?? 0)
                            item.hasTarget = target > 0
                            if target > 0 { item.draft.target = target }
                        }
                    ), format: .number.precision(.fractionLength(0...1)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("import.target")
                }
            }
        } header: {
            Text("Tracking")
        } footer: {
            if item.draft.tracking == .measured {
                Text("Habitify doesn't export targets. Your highest day was \(highestDay).")
            }
        }
    }

    private var highestDay: String {
        let highest = item.source.rows.map(\.amount).max() ?? 0
        return Wording.amount(highest) + " " + (highest == 1 ? item.draft.unitSingular : item.draft.unitPlural)
    }

    private var schedule: some View {
        Section("Repeats") {
            NavigationLink {
                ScheduleEditor(draft: $item.draft)
            } label: {
                LabeledContent(
                    Wording.schedule(item.draft.frequency, cycle: item.draft.cycle),
                    value: item.scheduleIsSuggested ? String(localized: "Suggested") : ""
                )
            }
            .accessibilityIdentifier("import.repeats")
        }
    }

    private var history: some View {
        let rows = item.source.rows
        let counts = [
            (rows.filter { $0.status == .completed }.count, String(localized: "completed")),
            (rows.filter { $0.status == .failed }.count, String(localized: "failed")),
            (rows.filter { $0.status == .skipped }.count, String(localized: "skipped")),
        ].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        return Section {
            LabeledContent(Wording.longRange(item.source.firstDay, item.source.lastDay), value: counts.joined(separator: " · "))
            if !item.needsTarget {
                // IMP-13: updates as the target and schedule change.
                let streaks = item.historyAfter(today: today).streaks(today: today)
                LabeledContent("Perfect streak after import", value: String(localized: "\(streaks.currentPerfect) · best \(streaks.bestPerfect)"))
                    .accessibilityIdentifier("import.streak")
            }
        } header: {
            Text("History from Habitify")
        } footer: {
            Text("Habitify's Completed and Failed marks aren't used, as in Habitify itself: each day is judged by its amount against the target.")
        }
    }
}
