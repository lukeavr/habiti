import AppIntents
import HabitiCore
import SwiftUI
import WidgetKit

// What each widget draws (spec section 6). The app compiles this file too, for the page of widgets that
// the screen tests photograph.

/// The accent colour the user chose in the app, or the one matched to the wallpaper (MBG-03).
struct WidgetAccent {
    let color: Color

    init(_ snapshot: WidgetSnapshot, _ scheme: ColorScheme) {
        let value = scheme == .dark ? snapshot.accentDark : snapshot.accentLight
        color = Color(red: value.red, green: value.green, blue: value.blue)
    }

    /// The four shading steps, the same as in the app (PRF-03).
    func fill(_ score: WidgetSnapshot.Score) -> Color {
        guard score.score != nil else { return Color.primary.opacity(0.08) }
        switch score.shading {
        case .none: return color.opacity(0.12)
        case .some: return color.opacity(0.35)
        case .most: return color.opacity(0.65)
        case .all: return color
        }
    }
}

/// A habit's icon, which is stored as "sf:book.fill" or "emoji:📚".
private struct WidgetIcon: View {
    let icon: String
    var size: CGFloat = 13

    var body: some View {
        Group {
            if icon.hasPrefix("emoji:") {
                Text(icon.dropFirst(6))
            } else {
                Image(systemName: String(icon.dropFirst(3)))
            }
        }
        .font(.system(size: size, weight: .semibold))
        .accessibilityHidden(true)
    }
}

/// "No habits yet" (WID-04). A tap opens the app, as on any widget.
struct WidgetEmpty: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle").font(.title2).foregroundStyle(.secondary)
            Text("No habits yet").font(.footnote.weight(.medium)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Today

struct TodayWidgetView: View {
    let snapshot: WidgetSnapshot
    let date: Date
    let family: WidgetFamily

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if snapshot.hasNoHabits {
            WidgetEmpty()
        } else if let day = snapshot.day(at: date) {
            let accent = WidgetAccent(snapshot, scheme).color
            if family == .systemMedium { medium(day, accent) } else { small(day, accent) }
        }
    }

    /// A ring with "3 of 6" and the next 3 habits.
    private func small(_ day: WidgetSnapshot.Day, _ accent: Color) -> some View {
        let shown = WidgetSnapshot.shown(day.rows, count: 3)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressRing(share: share(day), accent: accent, width: 5).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(count(day)).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                    if shown.more > 0 { more(shown.more) }
                }
            }
            Spacer(minLength: 0)
            ForEach(shown.rows) { WidgetRow(row: $0, day: day.day, accent: accent, showsDetail: false) }
            if shown.rows.isEmpty { Text("Nothing due today.").font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Up to 6 habits in two columns.
    private func medium(_ day: WidgetSnapshot.Day, _ accent: Color) -> some View {
        let shown = WidgetSnapshot.shown(day.rows, count: 6)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressRing(share: share(day), accent: accent, width: 4).frame(width: 22, height: 22)
                Text(count(day)).font(.subheadline.weight(.bold))
                Spacer(minLength: 0)
                if shown.more > 0 { more(shown.more) }
            }
            if shown.rows.isEmpty {
                Text("Nothing due today.").font(.subheadline).foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                ForEach(0..<3, id: \.self) { line in
                    GridRow {
                        ForEach([line, line + 3], id: \.self) { index in
                            if shown.rows.indices.contains(index) {
                                WidgetRow(row: shown.rows[index], day: day.day, accent: accent, showsDetail: true)
                            } else {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func share(_ day: WidgetSnapshot.Day) -> Double {
        day.dueCount == 0 ? 0 : Double(day.doneCount) / Double(day.dueCount)
    }

    private func count(_ day: WidgetSnapshot.Day) -> String {
        String(localized: "\(day.doneCount) of \(day.dueCount)")
    }

    private func more(_ count: Int) -> some View {
        Text("+\(count) more").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
    }
}

/// A habit with its circle. Tapping the circle completes it, or opens the app on the log screen for a
/// measured habit (WID-02).
private struct WidgetRow: View {
    let row: WidgetSnapshot.Row
    let day: LocalDay
    let accent: Color
    let showsDetail: Bool

    var body: some View {
        HStack(spacing: 7) {
            if row.tap == .logs {
                Button(intent: TapHabitIntent(row: row, day: day)) { circle }.buttonStyle(.plain)
            } else {
                Link(destination: WidgetLink.log(row.habitID, day: day)) { circle }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(row.isDone ? .secondary : .primary)
                if showsDetail, let detail = row.detail {
                    Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var circle: some View {
        ZStack {
            ProgressRing(share: row.isDone ? 1 : row.fraction, accent: accent, width: 2.5)
            if row.isDone {
                Circle().fill(accent).widgetAccentable()
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            } else {
                WidgetIcon(icon: row.icon, size: 10).foregroundStyle(accent).widgetAccentable()
            }
        }
        .frame(width: 24, height: 24)
        // A larger area to tap than the circle itself.
        .contentShape(.rect.inset(by: -6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(row.isDone ? "\(row.name), Done" : "\(row.name), Not done"))
        .accessibilityAddTraits(.isButton)
    }
}

private struct ProgressRing: View {
    let share: Double
    let accent: Color
    let width: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.14), lineWidth: width)
            Circle()
                .trim(from: 0, to: share)
                .stroke(accent, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
        .padding(width / 2)
        .accessibilityHidden(true)
    }
}

// MARK: - Streak

struct StreakWidgetView: View {
    let streak: WidgetSnapshot.Streak?
    let snapshot: WidgetSnapshot
    let family: WidgetFamily

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let streak, !snapshot.hasNoHabits {
            switch family {
            case .accessoryCircular: circular(streak)
            case .accessoryRectangular: rectangular(streak)
            default: small(streak)
            }
        } else if family == .accessoryCircular {
            Image(systemName: "flame").font(.title2).accessibilityLabel(Text("No habits yet"))
        } else if family == .accessoryRectangular {
            Text("No habits yet").font(.headline)
        } else {
            WidgetEmpty()
        }
    }

    private func small(_ streak: WidgetSnapshot.Streak) -> some View {
        let accent = WidgetAccent(snapshot, scheme).color
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                WidgetIcon(icon: streak.icon).foregroundStyle(accent).widgetAccentable()
                Text(streak.name).font(.footnote.weight(.semibold)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(streak.perfectText)
                .font(.title.bold().monospacedDigit())
                .foregroundStyle(accent)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("Perfect streak").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text("Partial: \(streak.partialText)").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The perfect streak in a ring that fills towards the next milestone.
    private func circular(_ streak: WidgetSnapshot.Streak) -> some View {
        Gauge(value: streak.towardsMilestone) {
            WidgetIcon(icon: streak.icon, size: 11)
        } currentValueLabel: {
            Text(streak.perfect.formatted()).font(.title2.bold().monospacedDigit()).minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
        .accessibilityLabel(Text("\(streak.name), perfect streak \(streak.perfectText)"))
    }

    private func rectangular(_ streak: WidgetSnapshot.Streak) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                WidgetIcon(icon: streak.icon, size: 12)
                Text(streak.name).font(.headline).lineLimit(1)
            }
            .widgetAccentable()
            Text("Perfect: \(streak.perfectText)").font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            Text("Partial: \(streak.partialText)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Week, Month and Year

/// Reads the scores for the calendars.
private struct ScoreReader {
    let snapshot: WidgetSnapshot
    let accent: WidgetAccent
    let today: LocalDay

    /// The fill of a day, or nil for one that hasn't come yet.
    func fill(_ day: LocalDay) -> Color? {
        if day > today { return nil }
        // The day boundary has passed since the app last ran: nothing is done yet.
        return accent.fill(snapshot.score(of: day) ?? .init(score: day >= snapshot.scoresStart ? 0 : nil))
    }
}

struct WeekWidgetView: View {
    let snapshot: WidgetSnapshot
    let date: Date

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if snapshot.hasNoHabits {
            WidgetEmpty()
        } else if let today = snapshot.day(at: date)?.day {
            let reader = ScoreReader(snapshot: snapshot, accent: WidgetAccent(snapshot, scheme), today: today)
            HStack(spacing: 8) {
                ForEach(WeekStart.fixed(snapshot.weekStart).week(containing: today), id: \.self) { day in
                    VStack(spacing: 5) {
                        bar(day, reader)
                        Text(Self.letter(day.weekday))
                            .font(.caption2.weight(day == today ? .bold : .medium))
                            .foregroundStyle(day == today ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("This week"))
        }
    }

    private func bar(_ day: LocalDay, _ reader: ScoreReader) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let score = snapshot.score(of: day)?.score ?? 0
        return GeometryReader { geometry in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(reader.fill(day) ?? .clear)
                    .frame(height: day <= reader.today ? geometry.size.height * score : 0)
                    .widgetAccentable()
            }
        }
        .background(day > reader.today ? Color.clear : Color.primary.opacity(0.06))
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(day == reader.today ? AnyShapeStyle(reader.accent.color) : AnyShapeStyle(Color.primary.opacity(0.15)), lineWidth: day == reader.today ? 2 : 1)
        }
    }

    static func letter(_ weekday: Weekday) -> String {
        Calendar.current.veryShortStandaloneWeekdaySymbols[weekday.rawValue - 1]
    }
}

struct MonthWidgetView: View {
    let snapshot: WidgetSnapshot
    let date: Date

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if snapshot.hasNoHabits {
            WidgetEmpty()
        } else if let today = snapshot.day(at: date)?.day {
            let first = LocalDay(year: today.year, month: today.month, day: 1)!
            let count = LocalDay.daysIn(month: today.month, year: today.year)
            let blanks = WeekStart.fixed(snapshot.weekStart).startOfWeek(containing: first).days(until: first)
            let reader = ScoreReader(snapshot: snapshot, accent: WidgetAccent(snapshot, scheme), today: today)
            VStack(alignment: .leading, spacing: 8) {
                Text(date, format: .dateTime.month(.wide).year()).font(.headline)
                HStack(spacing: 5) {
                    ForEach(WeekStart.fixed(snapshot.weekStart).week(containing: today), id: \.self) { day in
                        Text(WeekWidgetView.letter(day.weekday)).font(.caption2.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                }
                VStack(spacing: 5) {
                    ForEach(0..<((blanks + count + 6) / 7), id: \.self) { week in
                        HStack(spacing: 5) {
                            ForEach(0..<7, id: \.self) { column in
                                let index = week * 7 + column - blanks
                                if (0..<count).contains(index) {
                                    cell(first.adding(days: index), reader)
                                } else {
                                    Color.clear
                                }
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("This month"))
        }
    }

    private func cell(_ day: LocalDay, _ reader: ScoreReader) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let full = snapshot.score(of: day)?.shading == .all && day <= reader.today
        return shape
            .fill(reader.fill(day) ?? .clear)
            .widgetAccentable()
            .overlay {
                Text(verbatim: "\(day.day)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(full ? AnyShapeStyle(.white) : day > reader.today ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            }
            .overlay {
                if day == reader.today { shape.strokeBorder(Color.primary, lineWidth: 1.5) }
            }
    }
}

struct YearWidgetView: View {
    let snapshot: WidgetSnapshot
    let date: Date
    let family: WidgetFamily

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if snapshot.hasNoHabits {
            WidgetEmpty()
        } else if let today = snapshot.day(at: date)?.day {
            let reader = ScoreReader(snapshot: snapshot, accent: WidgetAccent(snapshot, scheme), today: today)
            // The wide size on iPad has room for six months in a row.
            let columns = family == .systemExtraLarge ? 6 : 3
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: "\(today.year)").font(.headline)
                Grid(horizontalSpacing: 14, verticalSpacing: 8) {
                    ForEach(0..<(12 / columns), id: \.self) { line in
                        GridRow {
                            ForEach(1...columns, id: \.self) { column in
                                month(line * columns + column, reader)
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("This year"))
        }
    }

    private func month(_ month: Int, _ reader: ScoreReader) -> some View {
        let first = LocalDay(year: reader.today.year, month: month, day: 1)!
        let blanks = WeekStart.fixed(snapshot.weekStart).startOfWeek(containing: first).days(until: first)
        return VStack(alignment: .leading, spacing: 3) {
            Text(Calendar.current.shortStandaloneMonthSymbols[month - 1]).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            Canvas { context, size in
                let gap: CGFloat = 1.5
                let cell = min((size.width - 6 * gap) / 7, (size.height - 5 * gap) / 6)
                for index in 0..<LocalDay.daysIn(month: month, year: reader.today.year) {
                    let day = first.adding(days: index)
                    let place = index + blanks
                    let rect = CGRect(x: CGFloat(place % 7) * (cell + gap), y: CGFloat(place / 7) * (cell + gap), width: cell, height: cell)
                    let path = Path(roundedRect: rect, cornerRadius: cell * 0.22)
                    if let fill = reader.fill(day) {
                        context.fill(path, with: .color(fill))
                    } else {
                        context.fill(path, with: .color(.primary.opacity(0.05)))
                    }
                    if day == reader.today { context.stroke(path, with: .color(.primary), lineWidth: 1) }
                }
            }
            .widgetAccentable()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
