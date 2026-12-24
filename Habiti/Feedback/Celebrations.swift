import HabitiCore
import SwiftUI

// The three celebration animations (design section 2.5, Figure 3). Each lasts under a second,
// uses the accent colour, and is timed to the same keyframes as its haptic pattern in
// scripts/make_sounds.py. With Reduce Motion on, each becomes a fade (ACC-03).

/// A short animation over a habit row, started by a feedback moment.
struct RowCelebration: View {
    let moment: FeedbackMoment
    let startedAt: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func duration(_ moment: FeedbackMoment) -> Double {
        switch moment {
        case .perfectDay: return 1.0
        case .early: return 0.85
        default: return 0.8
        }
    }

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = context.date.timeIntervalSince(startedAt)
            if elapsed >= 0 && elapsed < Self.duration(moment) {
                content(elapsed: elapsed)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func content(elapsed: Double) -> some View {
        switch moment {
        case .early:
            GlassRipple(elapsed: elapsed, reduceMotion: reduceMotion)
        case .normal, .milestone:
            HStack {
                Spacer()
                RingBurst(elapsed: elapsed, large: false, reduceMotion: reduceMotion)
                    .frame(width: 28, height: 28)
                    .padding(.trailing, 14)
            }
        case .perfectDay:
            HStack {
                Spacer()
                RingBurst(elapsed: elapsed, large: true, reduceMotion: reduceMotion)
                    .frame(width: 28, height: 28)
                    .padding(.trailing, 14)
            }
        case .partial:
            EmptyView()
        }
    }
}

/// Ring burst: the ring closes, then bursts into accent-coloured dots that fade (normal
/// completion; larger and longer for a perfect day). The sharp tap lands at 0.2 seconds
/// (0.36 for a perfect day), when the dots leave the ring.
struct RingBurst: View {
    let elapsed: Double
    let large: Bool
    let reduceMotion: Bool

    var body: some View {
        let burstAt = large ? 0.36 : 0.2
        let length = large ? 0.64 : 0.6
        let t = max(0, min((elapsed - burstAt) / length, 1))
        let count = large ? 16 : 10
        let spread: CGFloat = large ? 34 : 22
        Canvas { context, size in
            guard elapsed >= burstAt else { return }
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let eased = 1 - pow(1 - t, 3)
            for index in 0..<count {
                let angle = Double(index) / Double(count) * 2 * .pi + (index.isMultiple(of: 2) ? 0.15 : 0)
                let distance = reduceMotion ? 18 : 16 + eased * spread * (index.isMultiple(of: 2) ? 1 : 0.75)
                let point = CGPoint(x: centre.x + cos(angle) * distance, y: centre.y + sin(angle) * distance)
                let radius = (large ? 3.2 : 2.6) * (1 - t * 0.5)
                let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
                context.opacity = 1 - t
                context.fill(Path(ellipseIn: rect), with: .color(index.isMultiple(of: 3) ? Color.habitiAccent.opacity(0.55) : Color.habitiAccent))
            }
            if large && !reduceMotion {
                // A soft halo for the perfect day.
                let halo = 14 + eased * 30
                context.opacity = (1 - t) * 0.35
                context.stroke(Path(ellipseIn: CGRect(x: centre.x - halo, y: centre.y - halo, width: halo * 2, height: halo * 2)), with: .color(Color.habitiAccent), lineWidth: 2)
            }
        }
        .frame(width: 120, height: 120)
    }
}

/// Glass ripple: a droplet lands on the row, ripples spread across it, and a small star appears
/// (early completion). One crisp tap as the droplet lands, then softer pulses with each ripple.
struct GlassRipple: View {
    let elapsed: Double
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                if reduceMotion {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.habitiAccent.opacity(0.18 * (1 - elapsed / 0.85)))
                } else {
                    ForEach(0..<3, id: \.self) { ring in
                        let start = 0.05 + Double(ring) * 0.16
                        let t = max(0, min((elapsed - start) / 0.55, 1))
                        if elapsed >= start {
                            Ellipse()
                                .stroke(Color.habitiAccent.opacity((1 - t) * 0.7), lineWidth: 2)
                                .frame(width: 30 + t * size.width * 0.9, height: 10 + t * size.height * 1.1)
                        }
                    }
                }
                let starT = max(0, min((elapsed - 0.45) / 0.25, 1))
                Image(systemName: "star.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.habitiAccent)
                    .scaleEffect(reduceMotion ? 1 : 0.4 + starT * 0.6)
                    .opacity(elapsed < 0.45 ? 0 : (elapsed > 0.7 ? max(0, 1 - (elapsed - 0.7) / 0.15) : 1))
                    .position(x: size.width - 10, y: 6)
            }
            .frame(width: size.width, height: size.height)
        }
    }
}

/// The milestone celebration (spec 4.16, Figure 6): the accent colour rises up the screen, the
/// digits roll to the new number, then the habit's name, a message, the next milestone and a glass Continue
/// button appear. It never dismisses itself, but a tap anywhere closes it (MIL-02).
struct MilestoneCelebrationView: View {
    let celebration: Celebration
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppSettings.self) private var settings
    @Environment(Appearance.self) private var appearance
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .largeTitle) private var unitSize: CGFloat = 40
    @State private var rise: CGFloat = 0.12
    @State private var number: Int
    @State private var showMessage = false
    /// Whether the rising frosted wallpaper has passed the count.
    @State private var isPastCount = false
    /// Whether the colour or the wallpaper has risen all the way.
    @State private var isFull = false
    /// One of the messages, picked when the celebration opens (MIL-08).
    @State private var cheer = Wording.milestoneCheers.randomElement() ?? ""

    init(celebration: Celebration, dismiss: @escaping () -> Void) {
        self.celebration = celebration
        self.dismiss = dismiss
        _number = State(initialValue: max(celebration.value - 1, 0))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Once the screen is full, only one thing is left to draw.
                if isFull { effect } else { CelebrationBackground(level: .habits) }
                effect.clipShape(Wave(level: rise))
                if isFrosted {
                    WaveEdge(level: rise).stroke(.white.opacity(0.45), lineWidth: 1)
                }
                // Everything has its place from the start, so the number doesn't move when the rest appears.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    if celebration.whileAway {
                        Text("While you were away")
                            .font(.headline)
                            .foregroundStyle(textColour)
                            .opacity(showMessage ? 1 : 0)
                    }
                    title
                    VStack(spacing: 6) {
                        Text(cheer)
                            .font(.title3.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("celebration.cheer")
                        Text(celebration.isBest ? "Perfect streak · best ever" : "Perfect streak")
                            .font(.subheadline)
                            .opacity(0.85)
                    }
                    .padding(.top, 24)
                    .modifier(MilestoneDetail(isShown: showMessage))
                    .foregroundStyle(textColour)
                    Spacer(minLength: 16)
                    VStack(spacing: 16) {
                        if let next = Milestones.next(after: celebration.value) {
                            NextMilestoneBox(text: Wording.streak(next, unit: celebration.unit), isFrosted: isFrosted)
                        }
                        Button(action: dismiss) {
                            Text("Continue").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .padding(.horizontal, 32)
                        .accessibilityIdentifier("celebration.continue")
                    }
                    .foregroundStyle(textColour)
                    .opacity(showMessage ? 1 : 0)
                    .padding(.bottom, max(geometry.safeAreaInsets.bottom, 24))
                }
                .padding(.top, geometry.safeAreaInsets.top)
                .padding(.horizontal, 24)
            }
            // Nothing may stick out: above the top edge it would stay on the screen while this slides away.
            .clipped()
            .ignoresSafeArea()
        }
        // At the largest text sizes not everything would fit on the screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("celebration")
        .task { await run() }
    }

    /// With a wallpaper, that is what rises, frosted (BG-12).
    private var isFrosted: Bool { appearance.showsWallpaper }

    /// What rises up the screen: the accent colour, or the frosted wallpaper.
    @ViewBuilder
    private var effect: some View {
        if isFrosted {
            CelebrationBackground(level: .celebration)
        } else {
            LinearGradient(
                colors: [Color.habitiAccent.opacity(0.65), Color.habitiAccent],
                startPoint: .top,
                endPoint: .bottom
            )
            .background(Color(.systemBackground))
        }
    }

    /// The colour of the text on the effect.
    private var textColour: Color { isFrosted ? .primary : .white }

    private var countColour: Color {
        if isFrosted {
            // Until then the count is on the wallpaper of Habits, with the colour of text there (BG-10).
            return isPastCount ? .primary : appearance.usesWhiteText(colorScheme) ? .white : .black
        }
        return showMessage ? .white : .primary
    }

    /// "200", "days" and "of Meditate!", each on its own line (MIL-01).
    private var title: some View {
        VStack(spacing: 0) {
            Text(verbatim: "\(number)")
                .font(.system(size: 108, weight: .heavy, design: .rounded).monospacedDigit())
                .contentTransition(.numericText(value: Double(number)))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(Wording.streakUnitWord(celebration.value, unit: celebration.unit))
                .font(.system(size: unitSize, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(Wording.milestoneHabit(celebration.habitName))
                .font(.title.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .padding(.top, 4)
                .modifier(MilestoneDetail(isShown: showMessage))
        }
        .foregroundStyle(countColour)
        // VoiceOver reads the three lines as one: "200 days of Meditate!"
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Wording.streak(celebration.value, unit: celebration.unit) + " " + Wording.milestoneHabit(celebration.habitName)))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("celebration.title")
    }

    private func run() async {
        if celebration.whileAway {
            // MIL-05: reached outside the app, so the haptics and sound play now.
            FeedbackPlayer.shared.play(.moment(.milestone), settings: settings)
        }
        if reduceMotion {
            // MIL-03: a fade with the final number; haptics and sound still play.
            number = celebration.value
            rise = 1.1
            isPastCount = true
            isFull = true
            withAnimation(.easeOut(duration: 0.3)) { showMessage = true }
            return
        }
        // 0.0 s: the colour rises, with a continuous rising buzz.
        withAnimation(.easeInOut(duration: 0.9)) { rise = 1.1 }
        // 0.5 s: the digits roll.
        try? await Task.sleep(for: .milliseconds(500))
        withAnimation(.snappy(duration: 0.25)) { number = celebration.value }
        withAnimation(.easeOut(duration: 0.2)) { isPastCount = true }
        // 0.9 s: the new number lands; the message and Continue appear.
        try? await Task.sleep(for: .milliseconds(400))
        isFull = true
        withAnimation(.easeOut(duration: 0.3)) { showMessage = true }
    }
}

/// Fades a line of the milestone celebration in, and moves it up a little.
private struct MilestoneDetail: ViewModifier {
    let isShown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 16)
    }
}

/// The box above Continue that names the milestone after this one (MIL-09).
private struct NextMilestoneBox: View {
    /// "300 days".
    let text: String
    let isFrosted: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "trophy.fill")
                .font(.title2)
                .foregroundStyle(isFrosted ? Color.habitiAccent : .white)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Next milestone")
                    .font(.subheadline.weight(.semibold))
                Text(text)
                    .font(.headline.weight(.bold))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(isFrosted ? Color.habitiCard : .white.opacity(0.2), in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("celebration.next")
    }
}

/// The perfect day celebration (spec 4.16, PRF-06): the ring burst of a completed row, on the whole screen.
/// A ring closes around a tick, then bursts into dots that fly to the edges, and a circle of dots stays. Like
/// the milestone, it waits for a tap.
struct PerfectDayCelebrationView: View {
    /// How many habits were due today, and are done.
    let habits: Int
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppSettings.self) private var settings
    /// When the ring starts to close. Nil until the screen has slid in.
    @State private var startedAt: Date?
    @State private var showMessage = false
    @State private var isStill = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            // Its middle is where the dots come from.
            Image(systemName: "checkmark")
                .font(.system(size: 56, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 2 * PerfectDayBurst.discRadius, height: 2 * PerfectDayBurst.discRadius)
                .background(Color.habitiAccent, in: .circle)
                .scaleEffect(showMessage || reduceMotion ? 1 : 0.6)
                .opacity(showMessage ? 1 : 0)
                .background {
                    TimelineView(.animation(paused: isStill)) { context in
                        PerfectDayBurst(elapsed: elapsed(at: context.date))
                    }
                    // Large enough for the dots to leave the screen from its middle.
                    .frame(width: 1_600, height: 1_600)
                }
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("Perfect day")
                    .font(.largeTitle.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                Text("Every habit done today. Well done!")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(Wording.habitsDone(habits))
                    .font(.subheadline)
                    .foregroundStyle(Color.habitiSecondary)
            }
            .padding(.top, 76)
            .opacity(showMessage ? 1 : 0)
            .offset(y: showMessage || reduceMotion ? 0 : 16)
            Spacer()
            Button(action: dismiss) {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
            .opacity(showMessage ? 1 : 0)
            .accessibilityIdentifier("celebration.continue")
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { CelebrationBackground(level: .celebration).ignoresSafeArea() }
        // The dots fly further than the edges, and would show while this slides away.
        .mask { Rectangle().ignoresSafeArea() }
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("celebration")
        .task { await run() }
    }

    private func elapsed(at date: Date) -> Double {
        // At the end, and with Reduce Motion on, only the circle of dots shows.
        if isStill { return PerfectDayBurst.duration }
        guard let startedAt else { return 0 }
        return date.timeIntervalSince(startedAt)
    }

    private func run() async {
        if reduceMotion {
            isStill = true
            FeedbackPlayer.shared.play(.moment(.perfectDay), settings: settings)
            withAnimation(.easeOut(duration: 0.3)) { showMessage = true }
            return
        }
        // The screen slides in first, so that the ring is seen from its start.
        try? await Task.sleep(for: .milliseconds(350))
        startedAt = .now
        FeedbackPlayer.shared.play(.moment(.perfectDay), settings: settings)
        // The sharp tap of the haptics lands as the ring bursts.
        try? await Task.sleep(for: .seconds(PerfectDayBurst.burstAt))
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) { showMessage = true }
        try? await Task.sleep(for: .seconds(PerfectDayBurst.duration - PerfectDayBurst.burstAt))
        isStill = true
    }
}

/// The ring and the dots of the perfect day celebration.
private struct PerfectDayBurst: View {
    let elapsed: Double

    static let discRadius: CGFloat = 56
    /// The same moment as on a row (`RingBurst`), which the haptics are made for.
    static let burstAt = 0.36
    static let duration = 1.36

    private static let ringRadius: CGFloat = 84
    private static let perCircle = 16

    var body: some View {
        let accent = Color.habitiAccent
        Canvas { context, size in
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            func dot(_ angle: Double, _ distance: CGFloat, _ radius: CGFloat, _ opacity: Double) {
                let point = CGPoint(x: centre.x + cos(angle) * distance, y: centre.y + sin(angle) * distance)
                let rect = CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
                context.fill(Path(ellipseIn: rect), with: .color(accent.opacity(opacity)))
            }

            guard elapsed >= Self.burstAt else {
                // The ring closes.
                var ring = Path()
                let share = min(max(elapsed / Self.burstAt, 0), 1)
                ring.addArc(center: centre, radius: Self.ringRadius, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * share), clockwise: false)
                context.stroke(ring, with: .color(accent), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                return
            }

            let time = min((elapsed - Self.burstAt) / (Self.duration - Self.burstAt), 1)
            let eased = 1 - pow(1 - time, 3)
            // Four circles of dots fly out, each further than the one before, and fade.
            if time < 1 {
                for circle in 0..<4 {
                    for index in 0..<Self.perCircle {
                        let angle = (Double(index) + (circle.isMultiple(of: 2) ? 0 : 0.5)) / Double(Self.perCircle) * 2 * .pi
                        let reach = CGFloat(170 + circle * 130) * (index.isMultiple(of: 2) ? 1 : 0.86)
                        dot(angle, Self.ringRadius + eased * reach, CGFloat(9 - circle) * (1 - time * 0.4), (1 - time) * (index.isMultiple(of: 3) ? 0.55 : 1))
                    }
                }
                let halo = Self.ringRadius + eased * 240
                let rect = CGRect(x: centre.x - halo, y: centre.y - halo, width: 2 * halo, height: 2 * halo)
                context.stroke(Path(ellipseIn: rect), with: .color(accent.opacity((1 - time) * 0.35)), lineWidth: 3)
            }
            // One circle stays around the tick.
            for index in 0..<Self.perCircle {
                dot(Double(index) / Double(Self.perCircle) * 2 * .pi, Self.ringRadius + eased * 8, index.isMultiple(of: 2) ? 6 : 4, index.isMultiple(of: 2) ? 1 : 0.55)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The background of a celebration: the wallpaper with the frosting of one level, or plain.
private struct CelebrationBackground: View {
    let level: FrostDepth
    @Environment(Appearance.self) private var appearance

    var body: some View {
        // As an overlay, so that the size of the picture changes nothing around it.
        Color(.systemBackground)
            .overlay {
                if appearance.showsWallpaper { WallpaperPicture(level: level) }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// The rising colour, with a gentle curve on top.
private struct Wave: Shape {
    var level: CGFloat

    var animatableData: CGFloat {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let top = rect.maxY - rect.height * level
        // It stops at the edges of the screen, however high it goes.
        guard top + 20 > rect.minY else { return Path(rect) }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: top + 20))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: top + 20), control: CGPoint(x: rect.midX, y: top - 20))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The curve on top of the wave, which shows where the frosted wallpaper ends.
private struct WaveEdge: Shape {
    var level: CGFloat

    var animatableData: CGFloat {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let top = rect.maxY - rect.height * level
        guard top + 20 > rect.minY else { return Path() }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: top + 20))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: top + 20), control: CGPoint(x: rect.midX, y: top - 20))
        return path
    }
}
