import HabitiCore
import SwiftData
import SwiftUI

/// Settings › Logging › Taps by habit: the active measured habits, and what a tap does for each
/// (SET-05). Simple habits aren't listed, because a tap always marks them done.
struct TapsByHabitPage: View {
    @Environment(HabitStore.self) private var store
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]

    @MainActor
    static func measured(_ habits: [Habit], store: HabitStore) -> [(habit: Habit, measure: Measure)] {
        habits.filter(\.isActive).compactMap { habit in
            store.history(of: habit).rules.currentVersion(today: store.today).tracking.measure.map { (habit, $0) }
        }
    }

    var body: some View {
        let listed = Self.measured(habits, store: store)
        HabitiForm {
            Section {
                if listed.isEmpty {
                    Text("Habits with an amount, such as 20 pages, appear here.").foregroundStyle(.secondary)
                }
                ForEach(listed, id: \.habit.id) { habit, measure in
                    NavigationLink {
                        HabitTapPage(habit: habit, measure: measure)
                    } label: {
                        LabeledContent {
                            Text(Wording.tap(habit.tapBehaviour, amount: habit.tapAmount, measure: measure))
                        } label: {
                            HStack(spacing: 12) {
                                HabitIconView(icon: habit.icon)
                                Text(habit.name)
                            }
                        }
                    }
                    .accessibilityIdentifier("taps.\(habit.name)")
                }
            } footer: {
                Text("A tap always marks other habits done.")
            }
        }
        .navigationTitle("Taps by habit")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What a tap does for one habit: the same setting as Tap in the edit sheet (SET-05).
struct HabitTapPage: View {
    let habit: Habit
    let measure: Measure
    @Environment(HabitStore.self) private var store

    var body: some View {
        HabitiForm {
            Section {
                choice(nil, "App default")
                choice(.smart, "Opens the log screen")
                choice(.alwaysComplete, "Always completes")
                choice(.addAmount, "Adds an amount")
                if habit.tapBehaviour == .addAmount {
                    TapAmountRow(amount: Binding(
                        get: { measure.tapAmount(habit.tapAmount) },
                        set: { store.setTap(.addAmount, amount: $0, for: habit) }
                    ), measure: measure)
                }
            } header: {
                Text("A tap on \(habit.name)")
            } footer: {
                if habit.tapBehaviour == .addAmount {
                    TapAmountNote(name: habit.name, amount: measure.tapAmount(habit.tapAmount), measure: measure)
                }
            }
        }
        .navigationTitle(habit.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choice(_ tap: TapBehaviour?, _ title: LocalizedStringKey) -> some View {
        Button {
            withAnimation { store.setTap(tap, for: habit) }
        } label: {
            HStack {
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                if habit.tapBehaviour == tap {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.habitiAccent)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(habit.tapBehaviour == tap ? .isSelected : [])
    }
}

/// The amount one tap adds: − and + change it by the habit's step, and it can be typed (SET-05).
struct TapAmountRow: View {
    @Binding var amount: Double
    let measure: Measure

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                TextField("Amount", value: Binding(
                    get: { amount },
                    // One decimal place, and always more than 0.
                    set: { amount = max(Amount.rounded($0), 0.1) }
                ), format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 44)
                .accessibilityLabel(Text("Amount a tap adds"))
                .accessibilityIdentifier("tap.amount")
                Text(measure.unit(for: amount)).foregroundStyle(.secondary)
                Stepper("Amount a tap adds") {
                    amount = Amount.rounded(amount + step)
                } onDecrement: {
                    // Stop above 0: one step lower would be nothing.
                    if Amount.rounded(amount - step) > 0 { amount = Amount.rounded(amount - step) }
                }
                .labelsHidden()
                .accessibilityValue(Text(Wording.quantity(amount, measure: measure)))
            }
        } label: {
            Text("Amount")
        }
    }

    private var step: Double { measure.tapAmount(nil) }
}

/// "Target: 2 minutes, so 2 taps complete Teeth." (spec Figure 11).
struct TapAmountNote: View {
    let name: String
    let amount: Double
    let measure: Measure

    var body: some View {
        let taps = measure.taps(adding: amount)
        let habit = name.isEmpty ? String(localized: "the habit") : name
        // Two parts, so that "1 tap completes" and "2 taps complete" follow the plural rules.
        let result = String(localized: "\(taps) taps complete \(habit).")
        Text("Target: \(Wording.quantity(measure.target, measure: measure)), so \(result)")
    }
}
