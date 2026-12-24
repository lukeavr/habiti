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
                .opacity(filled ? 1 : 0)
                .accessibilityIdentifier("greeting")
        }
        .padding(.horizontal, 24)
    }

    private func tile(row: Int, column: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.045, style: .continuous)
        // The tiles fill from the top left to the bottom right, all within the 0.25 seconds.
        let delay = reduceMotion ? 0 : Double(row + column) * 0.014
        return shape
            .fill(Color.habitiAccent.opacity(AppIconPreview.shades[row][column]))
            .opacity(filled ? 1 : 0)
            .scaleEffect(filled || reduceMotion ? 1 : 0.4)
            .animation(.easeOut(duration: WelcomeView.arrival - delay).delay(delay), value: filled)
    }
}

/// The full-screen welcome on a fresh open (LCH-01, LCH-02): the tiles fill in and the greeting fades in
/// (0.25 seconds), it holds (0.55 seconds), then it fades away to Day view (0.2 seconds): 1 second in all.
/// It covers the app from the first frame, and stays until Day view is ready.
struct WelcomeView: View {
    let greeting: String
    /// Whether Day view is in place behind the welcome.
    let ready: Bool
    let finish: () -> Void

    static let arrival = 0.25
    static let hold = 0.55
    static let departure = 0.2

    @Environment(\.scenePhase) private var scenePhase
    @State private var started = false
    @State private var filled = false
    @State private var held = false

    var body: some View {
        WelcomeArt(greeting: greeting, filled: filled)
            .wallpaperShade()
            .textOnWallpaper()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground).ignoresSafeArea())
            .habitiBackground(.habits)
            .contentShape(.rect)
            // A tap skips it once Day view is ready.
            .onTapGesture { if ready { finish() } }
            // iOS can start Habiti in the background, for a reminder or the daily wallpaper, so the
            // welcome waits until the app is on the screen for the first time (RV6).
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active, !started else { return }
                started = true
                withAnimation(.easeOut(duration: Self.arrival)) { filled = true }
                Task {
                    try? await Task.sleep(for: .seconds(Self.arrival + Self.hold))
                    held = true
                }
            }
            .onChange(of: ready && held) { _, done in
                if done { finish() }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("welcome")
    }
}
