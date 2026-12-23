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
        /// Where the finger first touched, in window coordinates.
        var start: CGPoint
    }

    var direction: Direction = .both
    /// A strip along the left edge, in points, where the pan never begins, so the standard back
    /// swipe from the edge keeps working (NAV-03). Zero for none.
    var leadingEdgeExclusion: CGFloat = 0
    /// Returns whether the pan takes the touch for itself. Whatever is under the finger is then let go, so
    /// that lifting the finger never counts as a tap on it (NAV-12).
    var onBegan: (Value) -> Bool = { _ in false }
    var onChanged: (Value) -> Void = { _ in }
    var onEnded: (Value) -> Void
    var onCancelled: () -> Void = {}

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(direction: direction, leadingEdgeExclusion: leadingEdgeExclusion)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.direction = direction
        context.coordinator.leadingEdgeExclusion = leadingEdgeExclusion
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let view = recognizer.view
        if recognizer.state == .began {
            let location = recognizer.location(in: nil)
            let moved = recognizer.translation(in: nil)
            context.coordinator.start = CGPoint(x: location.x - moved.x, y: location.y - moved.y)
        }
        let value = Value(
            translation: recognizer.translation(in: view).x,
            velocity: recognizer.velocity(in: view).x,
            width: view?.bounds.width ?? 400,
            start: context.coordinator.start
        )
        switch recognizer.state {
        case .began:
            if onBegan(value) { context.coordinator.cancelOtherGestures(than: recognizer) }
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
        var leadingEdgeExclusion: CGFloat
        var start: CGPoint = .zero
        /// The finger that the pan follows.
        private weak var touch: UITouch?

        init(direction: Direction, leadingEdgeExclusion: CGFloat) {
            self.direction = direction
            self.leadingEdgeExclusion = leadingEdgeExclusion
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            self.touch = touch
            return true
        }

        /// Lets go of the buttons, menus and links under the finger. They recognise alongside the pan, so
        /// without this they would still act when the finger lifts.
        ///
        /// Other pans stay, because they are scrolling and a list's swipe actions, and so does a long press
        /// that has already begun, such as dragging a row to another place.
        func cancelOtherGestures(than pan: UIGestureRecognizer) {
            for gesture in touch?.gestureRecognizers ?? [] where gesture !== pan && !(gesture is UIPanGestureRecognizer) {
                if gesture is UILongPressGestureRecognizer, gesture.state == .began || gesture.state == .changed { continue }
                guard gesture.isEnabled else { continue }
                // Switching a recogniser off cancels what it is doing.
                gesture.isEnabled = false
                gesture.isEnabled = true
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            guard abs(velocity.x) > abs(velocity.y) * 1.2 else { return false }
            if direction == .rightOnly && velocity.x <= 0 { return false }
            if leadingEdgeExclusion > 0 {
                // Where the finger started: where it is now, less how far it has moved.
                let start = pan.location(in: pan.view).x - pan.translation(in: pan.view).x
                if start < leadingEdgeExclusion { return false }
            }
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

/// Routes a swipe that starts on a habit row to that row (NAV-04).
///
/// There is one horizontal pan, on the screens. When a swipe to the right starts on a habit row
/// that is in view, the row gets the swipe (it follows the finger and completes or undoes) and the
/// screen stays put. Any other swipe changes screen. A single pan, rather than one per row, keeps the
/// two from competing.
///
/// Each row puts a `RowSwipeArea` behind itself. The arbiter asks those areas where they are at the
/// moment a swipe begins. It keeps no positions of its own, so there is nothing to go out of date when
/// a list hides, shows or rebuilds its rows.
@MainActor
final class SwipeArbiter {
    /// The rows' areas. Weak, so a row that is gone drops out by itself.
    private let areas = NSHashTable<RowSwipeArea.AreaView>.weakObjects()
    /// The row that has the current swipe. It is kept until the swipe ends, even if the list rebuilds
    /// the row meanwhile, so the screen never takes over halfway.
    private var activeArea: RowSwipeArea.AreaView?
    /// The top of Day view's visible area, below the top bar, in window coordinates. Rows that have
    /// scrolled under the top bar can't be swiped.
    var rowsTop: CGFloat = 0

    func add(_ area: RowSwipeArea.AreaView) {
        areas.add(area)
    }

    /// Called as a swipe begins, with where the finger first touched in window coordinates. Returns
    /// true when a row takes the swipe.
    ///
    /// The direction is the way the finger is moving, which is also what lets the pan begin. How far it
    /// has moved can still point the other way, when a finger rolls a little to the left first.
    func begin(at point: CGPoint, velocity: CGFloat) -> Bool {
        activeArea = nil
        guard velocity > 0, point.y >= rowsTop else { return false }
        activeArea = areas.allObjects.first { area in
            area.window != nil && area.convert(area.bounds, to: nil).contains(point)
        }
        return activeArea != nil
    }

    var isRowSwipe: Bool { activeArea != nil }

    func changed(_ translation: CGFloat) {
        activeArea?.handler?.changed(translation)
    }

    func ended(_ translation: CGFloat, velocity: CGFloat) {
        activeArea?.handler?.ended(translation, velocity)
        activeArea = nil
    }

    func cancelled() {
        activeArea?.handler?.cancelled()
        activeArea = nil
    }
}

/// An invisible view behind a habit row that tells the arbiter where the row is and what a swipe on it
/// does. SwiftUI updates it each time it draws the row, so the handler always matches what is shown.
struct RowSwipeArea: UIViewRepresentable {
    struct Handler {
        var changed: (CGFloat) -> Void
        var ended: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
        var cancelled: () -> Void
    }

    final class AreaView: UIView {
        var handler: Handler?
    }

    let arbiter: SwipeArbiter
    let handler: Handler

    func makeUIView(context: Context) -> AreaView {
        let view = AreaView()
        // Taps and long presses go to the row itself.
        view.isUserInteractionEnabled = false
        view.handler = handler
        arbiter.add(view)
        return view
    }

    func updateUIView(_ view: AreaView, context: Context) {
        view.handler = handler
    }
}
