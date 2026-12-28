import HabitiCore
import QuartzCore
import SwiftUI

/// Ticks while the user scrolls Day, Week, Month or Year view, also while the list glides on afterwards
/// (HAP-06). Jumps, such as the Today button, are silent.
struct ScrollTicks: ViewModifier {
    /// How close together the ticks are where the list is now. Asked while scrolling.
    var pace: () -> ScrollTicker.Pace = { .open }
    @Environment(HabitStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var state = Progress()

    /// A plain class, so that scrolling doesn't draw the view again.
    private final class Progress {
        var ticker = ScrollTicker()
        var isScrolling = false
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Double.self) { Self.position($0) } action: { _, position in
                guard state.isScrolling, state.ticker.move(to: position, at: CACurrentMediaTime(), pace: pace()) else { return }
                store.feedback.play(.scrollTick, settings: settings)
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { state.ticker.begin() }
                state.isScrolling = phase == .interacting || phase == .decelerating
            }
    }

    /// How far the list is from its end, in steps of 4 points. Older days are added at the start, which
    /// doesn't change this. Pulling past the ends doesn't either.
    private nonisolated static func position(_ geometry: ScrollGeometry) -> Double {
        let first = -geometry.contentInsets.top
        let last = max(geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height, first)
        let offset = min(max(geometry.contentOffset.y, first), last)
        return Double(((geometry.contentSize.height - offset) / 4).rounded() * 4)
    }
}

#if DEBUG
/// Counts the haptics of scrolling, so that a screen test can check what can't be felt on a simulator.
@MainActor
@Observable
final class ScrollHapticCount {
    static let shared = ScrollHapticCount()
    let isOn = ProcessInfo.processInfo.arguments.contains("-countHaptics")
    var ticks = 0
    var snaps = 0
}

struct ScrollHapticLabel: View {
    var body: some View {
        if ScrollHapticCount.shared.isOn {
            Text(verbatim: "\(ScrollHapticCount.shared.ticks) \(ScrollHapticCount.shared.snaps)")
                .font(.caption2)
                .allowsHitTesting(false)
                .accessibilityIdentifier("hapticCount")
        }
    }
}
#endif
