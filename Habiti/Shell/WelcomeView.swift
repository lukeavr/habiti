import HabitiCore
import SwiftUI

/// The heat-map "H" of the app icon with the greeting under it (LCH-01).
struct WelcomeArt: View {
    let greeting: String
    /// Whether the tiles have filled in.
    var filled = true
    var size: CGFloat = 132

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: size * 0.24) {
            Grid(horizontalSpacing: size * 0.045, verticalSpacing: size * 0.045) {
                ForEach(0..<5, id: \.self) { row in
                    GridRow {
                        ForEach(0..<5, id: \.self) { column in
                            tile(row: row, column: column)
                        }
                    }
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            Text(greeting)
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("greeting")
        }
        .padding(.horizontal, 24)
    }

    private func tile(row: Int, column: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.045, style: .continuous)
        // The tiles fill from the top left to the bottom right, all while the welcome rises.
        let delay = reduceMotion ? 0 : Double(row + column) * 0.02
        return shape
            .fill(Color.habitiAccent.opacity(AppIconPreview.shades[row][column]))
            .opacity(filled ? 1 : 0)
            .scaleEffect(filled || reduceMotion ? 1 : 0.4)
            .animation(.easeOut(duration: WelcomeView.arrival - delay).delay(delay), value: filled)
    }
}

/// The full-screen welcome on a fresh open (LCH-01, LCH-02): a frosted screen, like Statistics and the
/// Settings list, that rises from the bottom while the tiles fill in (0.35 seconds), holds (0.55 seconds),
/// and is pulled down again to show Day view (0.3 seconds).
///
/// Until it covers the screen, only the background of Habits shows behind it. It stays up until Day view is
/// ready, so the user never sees Day view move into place (LCH-04).
struct WelcomeView: View {
    let greeting: String
    /// Whether Day view is in place behind the welcome.
    let ready: Bool
    /// The radius of the window's corners.
    let cornerRadius: CGFloat
    /// Whether the welcome covers the top of the screen, where the clock is.
    @Binding var isUp: Bool
    let finish: () -> Void

    static let arrival = 0.35
    /// The screen tests hold it longer, for a screenshot.
    static let hold = ProcessInfo.processInfo.arguments.contains("-longWelcome") ? 5 : 0.55
    static let departure = 0.3

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started = false
    /// How much of the screen the welcome covers, from 0 to 1.
    @State private var cover = 0.0
    /// Hides Day view until the welcome covers it.
    @State private var showsCurtain = true
    @State private var held = false
    @State private var leaving = false

    var body: some View {
        GeometryReader { geometry in
            let frame = PagerFrame(
                window: WindowSize(geometry).size, insets: geometry.safeAreaInsets, contentTop: 0, cornerRadius: cornerRadius
            )
            ZStack {
                if showsCurtain {
                    WelcomeBacking(level: .habits, frame: frame)
                }
                AnimatedValue(value: cover) { cover in
                    WelcomePane(greeting: greeting, filled: started, frame: frame, cover: reduceMotion ? 1 : cover)
                        .opacity(reduceMotion ? cover : 1)
                }
            }
        }
        .contentShape(.rect)
        // A tap skips it once Day view is ready.
        .onTapGesture { if ready { leave() } }
        // iOS can start Habiti in the background, for a reminder or the daily wallpaper, so the
        // welcome waits until the app is on the screen for the first time (RV6).
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, !started else { return }
            started = true
            rise()
        }
        .onChange(of: ready && held) { _, done in
            if done { leave() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("welcome")
    }

    /// The animation itself says when it is done: while the app is still starting, it can begin late.
    private func rise() {
        withAnimation(.easeOut(duration: Self.arrival)) {
            cover = 1
        } completion: {
            // A tap may have sent it away already.
            guard !leaving else { return }
            isUp = true
            showsCurtain = false
            Task {
                try? await Task.sleep(for: .seconds(Self.hold))
                held = true
            }
        }
    }

    private func leave() {
        guard !leaving else { return }
        leaving = true
        showsCurtain = false
        isUp = false
        withAnimation(.easeIn(duration: Self.departure)) {
            cover = 0
        } completion: {
            finish()
        }
    }
}

/// The welcome part of the way up the screen.
private struct WelcomePane: View {
    let greeting: String
    let filled: Bool
    let frame: PagerFrame
    let cover: Double

    var body: some View {
        let y = frame.window.height * (1 - cover)
        let shape = WindowShape(frame: frame)
        // As with Statistics and Settings, nothing is left at the edges once it has arrived or gone.
        let edge = min((1 - cover) * 8, cover * 16, 1)
        WelcomeArt(greeting: greeting, filled: filled)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                // The wallpaper stays still while the screen slides over it (BG-08).
                WelcomeBacking(level: .main, frame: frame)
                    .offset(y: -y)
            }
            .clipShape(shape)
            .background {
                EdgeShadow(frame: frame)
                    .opacity(edge)
                    .accessibilityHidden(true)
            }
            .overlay {
                EdgeLine(shape: shape)
                    .opacity(edge)
            }
            .offset(y: y)
    }
}

/// The background of Habits or of the welcome, as large as the window: the wallpaper with its frosting
/// (BG-09), or the colours of iOS.
private struct WelcomeBacking: View {
    let level: FrostDepth
    let frame: PagerFrame

    @Environment(Appearance.self) private var appearance

    var body: some View {
        // As an overlay, so that its size doesn't push it out of its place in the safe area.
        Color.clear
            .overlay(alignment: .topLeading) {
                Color(level == .habits ? .systemBackground : .systemGroupedBackground)
                    .overlay {
                        if appearance.showsWallpaper { WallpaperPicture(level: level, window: frame.window) }
                    }
                    .frame(width: frame.window.width, height: frame.window.height)
                    .offset(x: -frame.insets.leading, y: -frame.insets.top)
            }
            .accessibilityHidden(true)
    }
}
