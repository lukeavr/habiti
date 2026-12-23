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

/// The celebration of a streak milestone or a perfect day (spec 4.16, Figure 6): the accent colour rises up the screen, the
/// digits roll to the new number, then the message and a glass Continue button appear. It never
/// dismisses itself, but a tap anywhere closes it (MIL-02).
struct MilestoneCelebrationView: View {
    let celebration: Celebration
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppSettings.self) private var settings
    @State private var rise: CGFloat = 0.12
    @State private var number: Int
    @State private var showMessage = false

    init(celebration: Celebration, dismiss: @escaping () -> Void) {
        self.celebration = celebration
        self.dismiss = dismiss
        _number = State(initialValue: max(celebration.value - 1, 0))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(.systemBackground)
                Wave(level: rise)
                    .fill(LinearGradient(
                        colors: [Color.habitiAccent.opacity(0.65), Color.habitiAccent],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                VStack(spacing: 6) {
                    Spacer()
                    Text("\(number)")
                        .font(.system(size: 108, weight: .heavy, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: Double(number)))
                        .foregroundStyle(showMessage ? Color.white : Color.primary)
                    Text(celebration.isPerfectDay
                        ? Wording.habitsWord(celebration.value)
                        : Wording.streakUnitWord(celebration.value, unit: celebration.unit))
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(showMessage ? Color.white : Color.primary)
                    if showMessage {
                        VStack(spacing: 6) {
                            Text(message)
                                .font(.title2.weight(.bold))
                                .multilineTextAlignment(.center)
                            Text(celebration.isPerfectDay ? "Perfect day" : celebration.isBest ? "Perfect streak · best ever" : "Perfect streak")
                                .font(.subheadline)
                                .opacity(0.85)
                        }
                        .foregroundStyle(.white)
                        .padding(.top, 8)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    Spacer()
                    if showMessage {
                        Button {
                            dismiss()
                        } label: {
                            Text("Continue").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 32)
                        .padding(.bottom, max(geometry.safeAreaInsets.bottom, 24))
                        .transition(.opacity)
                        .accessibilityIdentifier("celebration.continue")
                    }
                }
                .padding(.horizontal, 24)
            }
            .ignoresSafeArea()
        }
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("celebration")
        .task { await run() }
    }

    private var message: String {
        if celebration.isPerfectDay { return String(localized: "Every habit done today. Well done!") }
        let text = Wording.milestone(celebration.value, unit: celebration.unit, habit: celebration.habitName)
        return celebration.whileAway ? String(localized: "While you were away: \(text)") : text
    }

    private func run() async {
        if celebration.whileAway {
            // MIL-05: reached outside the app, so the haptics and sound play now.
            FeedbackPlayer.shared.play(.moment(.milestone), settings: settings)
        } else if celebration.playsFeedback {
            FeedbackPlayer.shared.play(.moment(.perfectDay), settings: settings)
        }
        if reduceMotion {
            // MIL-03: a fade with the final number; haptics and sound still play.
            number = celebration.value
            rise = 1.1
            withAnimation(.easeOut(duration: 0.3)) { showMessage = true }
            return
        }
        // 0.0 s: the colour rises, with a continuous rising buzz.
        withAnimation(.easeInOut(duration: 0.9)) { rise = 1.1 }
        // 0.5 s: the digits roll.
        try? await Task.sleep(for: .milliseconds(500))
        withAnimation(.snappy(duration: 0.25)) { number = celebration.value }
        // 0.9 s: the new number lands; the message and Continue appear.
        try? await Task.sleep(for: .milliseconds(400))
        withAnimation(.easeOut(duration: 0.3)) { showMessage = true }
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
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: top + 20))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: top + 20), control: CGPoint(x: rect.midX, y: top - 20))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
