import SwiftUI
import UIKit

/// A horizontal pan that lives alongside scroll views (spec 2.2, FP2).
///
/// It is a UIKit pan recogniser rather than a SwiftUI DragGesture, because it only begins when the
/// finger moves more sideways than up or down, and it recognises together with the scroll view, so
/// vertical scrolling is never blocked.
struct HorizontalPan: UIGestureRecognizerRepresentable {
    enum Direction {
        case both
        /// Only swipes to the right (finger moving right), such as on a habit row.
        case rightOnly
    }

    struct Value {
        var translation: CGFloat
        var velocity: CGFloat
        var width: CGFloat
    }

    var direction: Direction = .both
    var onBegan: () -> Void = {}
    var onChanged: (Value) -> Void = { _ in }
    var onEnded: (Value) -> Void
    var onCancelled: () -> Void = {}

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(direction: direction)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.direction = direction
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let view = recognizer.view
        let value = Value(
            translation: recognizer.translation(in: view).x,
            velocity: recognizer.velocity(in: view).x,
            width: view?.bounds.width ?? 400
        )
        switch recognizer.state {
        case .began:
            onBegan()
            onChanged(value)
        case .changed:
            onChanged(value)
        case .ended:
            onEnded(value)
        case .cancelled, .failed:
            onCancelled()
        default:
            break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var direction: Direction

        init(direction: Direction) {
            self.direction = direction
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            guard abs(velocity.x) > abs(velocity.y) * 1.2 else { return false }
            if direction == .rightOnly && velocity.x <= 0 { return false }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

/// Decides between a row's swipe and the screen swipe when one finger starts both (NAV-04): a
/// swipe that starts on a habit row belongs to the row.
@MainActor
final class SwipeArbiter {
    private var lastRowSwipe = Date.distantPast

    func rowSwipeHappened() {
        lastRowSwipe = .now
    }

    var rowRecentlySwiped: Bool {
        Date.now.timeIntervalSince(lastRowSwipe) < 0.4
    }
}
