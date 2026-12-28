import HabitiCore
import SwiftUI

/// One habit row in Day view (DV-04, DV-05), with its tap, swipe and long-press menu (spec 4.4
/// and 4.9).
struct HabitRow: View {
    let habit: Habit
    let history: HabitHistory
    let day: LocalDay
    let today: LocalDay
    /// The row's slot on the timeline (`.some(nil)` in Any time), or nil for a whole-habit row
    /// such as in "Not due today".
    let slot: WallClockTime??
    let openLog: (WallClockTime?, Bool) -> Void
    let delete: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(HabitStore.self) private var store
    @Environment(ShellState.self) private var shell
    @State private var dragOffset: CGFloat = 0
    @State private var celebration: (moment: FeedbackMoment, start: Date)?
    @State private var showPause = false

    /// How far a swipe must travel to complete the row.
    private static let swipeThreshold: CGFloat = 80

    var body: some View {
        let version = history.rules.version(on: day)
        let progress = history.progress(on: day)
        let measure = version.tracking.measure
        let quota = history.quotaProgress(containing: day)
        let rowDone = quota?.isMet ?? isRowDone(progress: progress, measure: measure)
        let fraction = quota.map { min(Double($0.doneCount) / Double(max($0.times, 1)), 1) } ?? rowFraction(progress: progress, measure: measure)
        let editable = LoggingWindow.canLog(day, today: today)

        let detail = detailText(progress: progress, measure: measure, quota: quota)

        HStack(spacing: 12) {
            HabitIconView(icon: habit.icon)
            // The amount or the streak is under the name (DV-04).
            VStack(alignment: .leading, spacing: 1) {
                Text(habit.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                if let detail {
                    Text(detail)
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(Color.habitiSecondary)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CompletionCircle(fraction: fraction, complete: rowDone)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        // Completed rows stay in place with a filled accent background (DV-05).
        .habitCard(tint: rowDone ? HabitTint.color(for: habit) : nil)
        .contentShape(.rect(cornerRadius: 16))
        .overlay {
            // The row's celebration: ring burst or glass ripple (design Figure 3).
            if let celebration {
                RowCelebration(moment: celebration.moment, startedAt: celebration.start)
            }
        }
        .opacity(editable ? 1 : 0.45)
        .offset(x: dragOffset)
        .background(alignment: .leading) {
            if dragOffset > 0 {
                Image(systemName: rowDone ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.habitiAccent)
                    .opacity(min(dragOffset / Self.swipeThreshold, 1))
                    .padding(.leading, 12)
            }
        }
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 16))
        .onTapGesture { handle(.tap, rowDone: rowDone) }
        .contextMenu { menu(measure: measure) }
        // NAV-04: the screens' swipe hands a swipe that starts on this row to the row.
        .background { RowSwipeArea(arbiter: shell.swipeArbiter, handler: swipeHandler(rowDone: rowDone)) }
        .sheet(isPresented: $showPause) {
            PauseSheet(habit: habit)
                .environment(\.isOverWallpaper, false)
        }
        .onChange(of: store.lastFeedback) { _, event in
            guard let event, event.habitID == habit.id, event.day == day else { return }
            if let eventSlot = event.slot, let slot, eventSlot != slot { return }
            celebration = (event.moment, .now)
        }
        .animation(.snappy, value: rowDone)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(rowDone: rowDone, progress: progress, measure: measure, quota: quota))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(day == today ? "row.\(habit.name)" : "row.\(habit.name).\(day)")
        // Swipes are hard to discover with VoiceOver, so rows offer the same actions (spec 4.4).
        .accessibilityAction(named: mainAction(rowDone: rowDone, measure: measure)) { handle(rowDone ? .swipeRight : .tap, rowDone: rowDone) }
        .accessibilityAction(named: Text("Log amount")) { openLog(flatSlot, false) }
        .accessibilityAction(named: Text("Details")) { shell.habitsPath = [HabitRoute(habitID: habit.id)] }
        .accessibilityAction(named: Text("Edit habit")) { shell.editor = .edit(habit) }
    }

    /// What VoiceOver calls a tap: "Undo", "Add 1 minute" (DV-15) or "Complete".
    private func mainAction(rowDone: Bool, measure: Measure?) -> Text {
        if rowDone { return Text("Undo") }
        if let measure, habit.tapBehaviour == .addAmount {
            return Text("Add \(Wording.quantity(measure.tapAmount(habit.tapAmount), measure: measure))")
        }
        return Text("Complete")
    }

    private var flatSlot: WallClockTime? {
        slot ?? nil
    }

    private func isRowDone(progress: OccurrenceProgress, measure: Measure?) -> Bool {
        if measure == nil, let slot {
            return progress.isDone(slot: slot) || progress.isComplete
        }
        return progress.isComplete
    }

    private func rowFraction(progress: OccurrenceProgress, measure: Measure?) -> Double {
        if measure == nil, let slot {
            return progress.isDone(slot: slot) || progress.isComplete ? 1 : 0
        }
        return progress.fraction(measure: measure)
    }

    /// The amount for measured habits ("12 of 20 pages"), otherwise the perfect streak when it is
    /// 2 or more ("12 days") (DV-04).
    private func detailText(progress: OccurrenceProgress, measure: Measure?, quota: QuotaProgress?) -> String? {
        // PAU-02: paused habits in "Not due today" read "Paused until 3 Jan".
        if let pause = habit.pause(on: day) {
            return Wording.paused(until: pause.endDay.map { LocalDay(number: $0) })
        }
        // DV-02: quota habits show their period's progress, "1 of 3 this week".
        if let quota {
            return Wording.quota(quota)
        }
        if let measure {
            return Wording.progress(total: progress.total, measure: measure)
        }
        guard day == today else { return nil }
        let streak = history.streaks(today: today).currentPerfect
        guard streak >= 2 else { return nil }
        return Wording.streak(streak, unit: history.streakUnit(today: today))
    }

    private func accessibilityLabel(rowDone: Bool, progress: OccurrenceProgress, measure: Measure?, quota: QuotaProgress?) -> Text {
        var parts = [habit.name]
        if let slot, let time = slot {
            parts.append(time.formatted)
        }
        if let quota {
            parts.append(Wording.quota(quota))
        }
        if let measure {
            parts.append(Wording.progress(total: progress.total, measure: measure))
        }
        parts.append(rowDone ? String(localized: "Done") : String(localized: "Not done"))
        return Text(parts.joined(separator: ", "))
    }

    /// The row's swipe to the right: it follows the finger, and past the threshold or with a flick
    /// it completes, or undoes when complete (spec 4.4, DV-14).
    private func swipeHandler(rowDone: Bool) -> RowSwipeArea.Handler {
        RowSwipeArea.Handler(
            changed: { translation in
                dragOffset = max(0, min(translation, 140))
            },
            ended: { translation, velocity in
                if translation > Self.swipeThreshold || velocity > 900 {
                    handle(.swipeRight, rowDone: rowDone)
                }
                withAnimation(.spring(duration: 0.35)) { dragOffset = 0 }
            },
            cancelled: {
                withAnimation(.spring(duration: 0.35)) { dragOffset = 0 }
            }
        )
    }

    private func handle(_ gesture: RowGesture, rowDone: Bool) {
        guard LoggingWindow.canLog(day, today: today) else {
            // DV-09: older days are dimmed and can't be changed.
            store.showOldDayMessage()
            return
        }
        // DV-14: a swipe right on a completed row undoes its newest entry, like Undo on the toast,
        // whatever the swipe setting. The row shows the undo arrow while it is swiped. A tap that
        // adds an amount does the same on a completed row (DV-15).
        let addsAmount = habit.tapBehaviour == .addAmount && history.rules.version(on: day).tracking.isMeasured
        if rowDone && (gesture == .swipeRight || addsAmount) {
            let undid = withAnimation(.snappy) {
                store.undoLatestEntry(of: habit, day: day, slot: slot)
            }
            if undid { return }
        }
        let command = RowCommands.command(
            for: gesture,
            version: history.rules.version(on: day),
            progress: history.progress(on: day),
            slot: slot,
            tap: habit.tapBehaviour ?? settings.tapDefault,
            tapAmount: habit.tapAmount,
            swipe: habit.swipeBehaviour ?? settings.swipeDefault,
            canUndoCompletion: store.canUndoCompletion(of: habit, day: day)
        )
        if command == .openLog {
            openLog(flatSlot, false)
        } else {
            withAnimation(.snappy) {
                store.perform(command, on: habit, day: day, slot: slot)
            }
        }
    }

    /// The long-press menu (spec 4.9).
    @ViewBuilder
    private func menu(measure: Measure?) -> some View {
        Button("Details", systemImage: "chart.bar") {
            shell.habitsPath = [HabitRoute(habitID: habit.id)]
        }
        Button("Edit habit", systemImage: "pencil") {
            shell.editor = .edit(habit)
        }
        Button("Add note", systemImage: "note.text") {
            openLog(flatSlot, true)
        }
        if measure != nil {
            Button("Log amount…", systemImage: "plus.forwardslash.minus") {
                openLog(flatSlot, false)
            }
        }
        // PAU-01: Pause… opens the pause sheet; it reads Resume while the habit is paused.
        if habit.currentOrFuturePause(today: today) != nil {
            Button("Resume", systemImage: "play.circle") {
                withAnimation { store.resume(habit) }
            }
        } else {
            Button("Pause…", systemImage: "pause.circle") {
                showPause = true
            }
        }
        Button("Archive", systemImage: "archivebox") {
            withAnimation { store.archive(habit) }
        }
        Button("Delete…", systemImage: "trash", role: .destructive) {
            delete()
        }
    }
}

/// The completion circle: empty, a part-filled ring for partial or in progress, or filled with a
/// tick when complete (DV-04).
struct CompletionCircle: View {
    @Environment(Appearance.self) private var appearance
    @Environment(\.isOverWallpaper) private var isOverWallpaper

    let fraction: Double
    let complete: Bool
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle()
                // Stronger over the wallpaper, where the card behind it isn't plain.
                .stroke(appearance.showsWallpaper && isOverWallpaper ? Color.primary.opacity(0.4) : Color.secondary.opacity(0.35), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: complete ? 1 : fraction)
                .stroke(Color.habitiAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if complete {
                Circle().fill(Color.habitiAccent)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(.white)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .animation(.snappy, value: fraction)
        .animation(.snappy, value: complete)
        .accessibilityHidden(true)
    }
}

/// The card behind a habit row and the row of an earlier day. Rows are content, so they use solid or frosted
/// backgrounds rather than glass (LG-1).
private struct HabitCard: ViewModifier {
    let tint: Color?

    func body(content: Content) -> some View {
        content.background { HabitFrost(shape: RoundedRectangle(cornerRadius: 16, style: .continuous), tint: tint) }
    }
}

/// The surface of that card. The top bar of Habits has it too, over the wallpaper (NAV-08).
private struct HabitFrost<S: Shape>: View {
    let shape: S
    let tint: Color?
    @Environment(Appearance.self) private var appearance

    var body: some View {
        shape
            .fill(tint != nil && !appearance.showsWallpaper ? AnyShapeStyle(.clear) : AnyShapeStyle(Color.habitiHabitCard))
            .overlay {
                if let tint {
                    shape.fill(tint.opacity(appearance.showsWallpaper ? FrostPlan.doneTint : 0.22))
                }
            }
    }
}

/// The top bar of Habits: over the wallpaper it has the frosting of a completed habit, up to the top of the
/// screen, and the text colours of the cards (NAV-08).
private struct HabitsBar: ViewModifier {
    @Environment(Appearance.self) private var appearance

    func body(content: Content) -> some View {
        content
            .background {
                if appearance.showsWallpaper {
                    HabitFrost(shape: Rectangle(), tint: .habitiAccent)
                        .ignoresSafeArea(edges: [.top, .horizontal])
                        .accessibilityHidden(true)
                }
            }
            .onCard()
    }
}

/// On iPad the screens start below the tab bar (IPD-01), and iOS cuts the top bar off there. This is the rest of
/// its frosting, up to the top of the screen.
struct HabitsBarTop: View {
    static let height: CGFloat = 150
    @Environment(Appearance.self) private var appearance
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        if appearance.showsWallpaper && horizontalSizeClass == .regular {
            HabitFrost(shape: Rectangle(), tint: .habitiAccent)
                .frame(height: Self.height)
                .offset(y: -Self.height)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// - Parameter tint: The colour laid over the card once everything is done, or nil.
    func habitCard(tint: Color?) -> some View { modifier(HabitCard(tint: tint)) }

    func habitsBar() -> some View { modifier(HabitsBar()) }
}
