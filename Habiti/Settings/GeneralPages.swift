import HabitiCore
import SwiftData
import SwiftUI

/// Settings › Profile: the name for the greeting (ONB-02).
struct ProfilePage: View {
    @Environment(AppSettings.self) private var settings
    private static let maximumLength = 30

    var body: some View {
        @Bindable var settings = settings
        HabitiForm {
            Section {
                TextField("Your name", text: $settings.userName)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .onChange(of: settings.userName) { _, name in
                        if name.count > Self.maximumLength { settings.userName = String(name.prefix(Self.maximumLength)) }
                    }
                    .accessibilityIdentifier("profile.name")
            } header: {
                Text("Name")
            } footer: {
                Text("Optional. It's only used in the greeting: \"\(settings.greeting)\"")
            }
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Settings › Habits: every habit in sort order, with Archived and Ended below. Drag to reorder, tap to
/// edit, and swipe left for Archive and Delete.
struct HabitsSettingsPage: View {
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @State private var deleteTarget: Habit?

    var body: some View {
        let active = habits.filter(\.isActive)
        let archived = habits.filter { !$0.isActive }
        HabitiForm {
            Section {
                if active.isEmpty {
                    Text("No active habits.").foregroundStyle(.secondary)
                }
                ForEach(active) { habit in
                    Button {
                        shell.editor = .edit(habit)
                    } label: {
                        row(habit, detail: detail(habit))
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Delete", systemImage: "trash", role: .destructive) { deleteTarget = habit }
                            .tint(.red)
                        Button("Archive", systemImage: "archivebox") {
                            withAnimation { store.archive(habit) }
                        }
                        .tint(.orange)
                    }
                    .accessibilityIdentifier("habits.\(habit.name)")
                }
                .onMove { from, to in
                    var ordered = active
                    ordered.move(fromOffsets: from, toOffset: to)
                    store.reorder(ordered)
                }
            } footer: {
                if active.count > 1 {
                    Text("Hold a habit and drag to reorder. Swipe left to archive or delete.")
                }
            }

            if !archived.isEmpty {
                Section {
                    ForEach(archived) { habit in
                        let ended = habit.archivedReason == "ended"
                        HStack {
                            row(habit, detail: ended ? String(localized: "Ended") : String(localized: "Archived"))
                            Button(ended ? "Restart…" : "Restore") {
                                if ended {
                                    shell.editor = .restart(habit)
                                } else {
                                    withAnimation { store.unarchive(habit) }
                                }
                            }
                            .buttonStyle(.borderless)
                            .font(.subheadline.weight(.semibold))
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash", role: .destructive) { deleteTarget = habit }
                                .tint(.red)
                        }
                    }
                } header: {
                    Text("Archived and ended")
                } footer: {
                    Text("These keep their history and best streaks. Restored habits are due again from today, and the time in between counts as a pause.")
                }
            }
        }
        .navigationTitle("Habits")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            deleteTarget.map { String(localized: "Delete \($0.name)?") } ?? "",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible,
            presenting: deleteTarget
        ) { habit in
            Button("Delete", role: .destructive) { withAnimation { store.delete(habit) } }
            if habit.isActive {
                Button("Archive instead") { withAnimation { store.archive(habit) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its history will be deleted on all your devices. Archive keeps the history.")
        }
    }

    private func row(_ habit: Habit, detail: String) -> some View {
        HStack(spacing: 10) {
            HabitIconView(icon: habit.icon, size: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.name).foregroundStyle(.primary)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private func detail(_ habit: Habit) -> String {
        let rules = store.history(of: habit).rules
        // ADD-01: a habit that starts later says when.
        if rules.startsLater(than: store.today) {
            return String(localized: "Starts \(Wording.shortDate(rules.start))")
        }
        if let pause = habit.pause(on: store.today) {
            return Wording.paused(until: pause.endDay.map { LocalDay(number: $0) })
        }
        return Wording.summary(rules.currentVersion(today: store.today))
    }
}

/// Settings › Holiday mode: dates, and the habits that keep going (spec 4.17, SET-02).
struct HolidayPage: View {
    @Environment(HabitStore.self) private var store
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]

    /// Noon today, like the earliest day the picker allows. The current time would be before it in the
    /// morning.
    @State private var from = LocalDay(date: .now).date
    @State private var until = LocalDay(date: .now).adding(days: 7).date
    @State private var keepGoing: Set<UUID> = []

    var body: some View {
        let holiday = store.holiday
        let active = habits.filter(\.isActive)
        let today = store.today
        let started = holiday.map { $0.startDay < today.number } ?? false
        HabitiForm {
            Section {
                Toggle("Holiday mode", isOn: Binding(
                    get: { store.holiday != nil },
                    set: { on in
                        withAnimation(.snappy) {
                            if on { apply() } else { store.endHoliday() }
                        }
                    }
                ))
                .accessibilityIdentifier("holiday.toggle")
                DatePicker("From", selection: date($from), in: started ? Date.distantPast...Date.distantFuture : today.date...Date.distantFuture, displayedComponents: .date)
                    .disabled(started)
                DatePicker("Until", selection: date($until), in: max(from, today.date)..., displayedComponents: .date)
            } footer: {
                Text("Pauses every habit. Reminders stop, and streaks neither grow nor break. Habits are due again the day after.")
            }

            if !active.isEmpty {
                Section {
                    ForEach(active) { habit in
                        Toggle(isOn: Binding(
                            get: { keepGoing.contains(habit.id) },
                            set: { on in
                                if on { keepGoing.insert(habit.id) } else { keepGoing.remove(habit.id) }
                                if store.holiday != nil { apply() }
                            }
                        )) {
                            HStack(spacing: 10) {
                                HabitIconView(icon: habit.icon, size: 18)
                                Text(habit.name)
                            }
                        }
                        .accessibilityIdentifier("holiday.keep.\(habit.name)")
                    }
                } header: {
                    Text("Keep going during the holiday")
                } footer: {
                    Text("Habits switched on here stay due, with their reminders.")
                }
            }
        }
        .navigationTitle("Holiday mode")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard let holiday else { return }
            from = LocalDay(number: holiday.startDay).date
            until = LocalDay(number: holiday.endDay ?? holiday.startDay).date
            keepGoing = Set(active.filter { store.keepsGoing($0) }.map(\.id))
        }
    }

    /// Changing a date while Holiday mode is on applies straight away.
    private func date(_ date: Binding<Date>) -> Binding<Date> {
        Binding(get: { date.wrappedValue }, set: { new in
            date.wrappedValue = new
            if until < from { until = from }
            if store.holiday != nil { apply() }
        })
    }

    private func apply() {
        store.setHoliday(from: LocalDay(date: from), until: LocalDay(date: until), keepGoing: keepGoing)
    }
}

/// Settings › Logging: what a tap and a swipe do, and the quick-add chips by unit (LOG-03).
struct LoggingPage: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Query private var habits: [Habit]

    var body: some View {
        @Bindable var settings = settings
        HabitiForm {
            Section {
                Picker("Tap", selection: $settings.tapDefault) {
                    Text("Smart").tag(TapBehaviour.smart)
                    Text("Always complete").tag(TapBehaviour.alwaysComplete)
                }
                Picker("Swipe right", selection: $settings.swipeDefault) {
                    Text("Complete").tag(SwipeBehaviour.complete)
                    Text("Open log screen").tag(SwipeBehaviour.openLog)
                }
            } header: {
                Text("Tap and swipe")
            } footer: {
                Text("Smart: a tap completes a simple habit and opens the log screen for a measured one.")
            }

            Section {
                NavigationLink {
                    TapsByHabitPage()
                } label: {
                    LabeledContent("Taps by habit", value: customTaps == 0 ? String(localized: "None") : String(localized: "\(customTaps) custom taps"))
                }
                .accessibilityIdentifier("logging.taps")
            } footer: {
                Text("Give a measured habit its own tap, such as one that adds 1 minute.")
            }

            Section {
                if units.isEmpty {
                    Text("Measured habits have quick-add chips.").foregroundStyle(.secondary)
                }
                ForEach(units, id: \.self) { unit in
                    NavigationLink {
                        ChipsEditor(unit: unit)
                    } label: {
                        LabeledContent(unit, value: settings.chips(forUnit: unit).map { "+" + Wording.amount($0) }.joined(separator: "  "))
                    }
                }
            } header: {
                Text("Quick-add chips")
            } footer: {
                Text("Chips are shared by every habit with the same unit.")
            }
        }
        .navigationTitle("Logging")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// How many active measured habits have a tap of their own (SET-05).
    private var customTaps: Int {
        TapsByHabitPage.measured(habits, store: store).count { $0.habit.tapBehaviour != nil }
    }

    /// The units of measured habits, and any other unit whose chips were changed.
    private var units: [String] {
        let used = habits.filter(\.isActive).compactMap { store.history(of: $0).rules.currentVersion(today: store.today).tracking.measure?.unitPlural }
        var seen = Set<String>()
        return (used + settings.unitsWithChips).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.sorted()
    }
}

/// Settings › Calendar: the first day of the week, and when a day ends (DAY-01, DAY-05).
struct CalendarPage: View {
    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ReminderScheduler.self) private var reminders

    /// 00:00 to 04:00, in 30-minute steps.
    private static let dayEnds = stride(from: 0, through: 240, by: 30).compactMap { WallClockTime(minutes: $0) }

    var body: some View {
        HabitiForm {
            Section {
                Picker("First day of the week", selection: Binding(
                    get: { settings.weekStart },
                    set: { weekday in
                        settings.weekStart = weekday
                        // Weekly quotas and streaks depend on it.
                        store.invalidate()
                        reminders.refresh()
                    }
                )) {
                    Text("Automatic").tag(Weekday?.none)
                    ForEach([Weekday.monday, .saturday, .sunday], id: \.self) { weekday in
                        Text(Wording.weekdayName(weekday)).tag(Weekday?.some(weekday))
                    }
                }
            } footer: {
                Text("Automatic follows your iPhone's region (\(Wording.weekdayName(WeekStart.region(.current).firstWeekday))). Weekly habits count each week from this day.")
            }

            Section {
                Picker("A day ends at", selection: Binding(
                    get: { settings.chosenDayEnd },
                    set: { time in
                        settings.chosenDayEnd = time
                        store.invalidate()
                        reminders.refresh()
                    }
                )) {
                    ForEach(Self.dayEnds, id: \.self) { time in
                        Text(time.formatted).tag(time)
                    }
                }
                .accessibilityIdentifier("calendar.dayEnd")
            } footer: {
                Text("For night owls: if a day ends at 03:00, something you log at 01:30 counts for the day before. A change applies from tomorrow.")
            }
        }
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Settings › iCloud sync, which arrives in M4b.
struct SyncPage: View {
    var body: some View {
        HabitiForm {
            Section {
                LabeledContent("Status", value: String(localized: "Not syncing"))
            } footer: {
                Text("Your habits are stored on this iPhone only. Syncing between your devices with iCloud arrives in the next version of Habiti. Until then, make a backup now and then in Settings › Data.")
            }
        }
        .navigationTitle("iCloud sync")
        .navigationBarTitleDisplayMode(.inline)
    }
}
