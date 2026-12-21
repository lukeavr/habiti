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
    var onBegan: (Value) -> Void = { _ in }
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
            onBegan(value)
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

        init(direction: Direction, leadingEdgeExclusion: CGFloat) {
            self.direction = direction
            self.leadingEdgeExclusion = leadingEdgeExclusion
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
/// screen stays put. Any other swipe changes screen. Rows register where they are on screen as
/// they lay out. A single pan, rather than one per row, keeps the two from competing.
@MainActor
final class SwipeArbiter {
    struct RowHandler {
        var changed: (CGFloat) -> Void
        var ended: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
        var cancelled: () -> Void
    }

    private var rows: [String: RowHandler] = [:]
    /// Kept apart from the handlers, because a row can lay out before it registers.
    private var frames: [String: CGRect] = [:]
    private var activeRow: String?
    /// The top of Day view's visible area, below the top bar, in window coordinates. Rows that have
    /// scrolled under the top bar can't be swiped.
    var rowsTop: CGFloat = 0

    func register(_ id: String, changed: @escaping (CGFloat) -> Void, ended: @escaping (CGFloat, CGFloat) -> Void, cancelled: @escaping () -> Void) {
        rows[id] = RowHandler(changed: changed, ended: ended, cancelled: cancelled)
    }

    func unregister(_ id: String) {
        rows[id] = nil
        frames[id] = nil
        if activeRow == id { activeRow = nil }
    }

    func setFrame(_ frame: CGRect, for id: String) {
        frames[id] = frame
    }

    /// Called as a swipe begins. Returns true when a row takes it.
    func begin(at point: CGPoint, translation: CGFloat) -> Bool {
        activeRow = nil
        guard translation > 0, point.y >= rowsTop else { return false }
        activeRow = rows.keys.first { frames[$0]?.contains(point) == true }
        return activeRow != nil
    }

    var isRowSwipe: Bool { activeRow != nil }

    /// TEMPORARY: what the last swipe saw, for the UI test log.
    private(set) var lastBegin = ""

    func describeBegin(at point: CGPoint, translation: CGFloat) -> String {
        let list = rows.keys.map { key -> String in
            let f = frames[key] ?? .zero
            return "\(key.prefix(8)):\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width))x\(Int(f.height))"
        }
        return "p=\(Int(point.x)),\(Int(point.y)) t=\(Int(translation)) top=\(Int(rowsTop)) rows=\(rows.count) " + list.joined(separator: " ")
    }

    func changed(_ translation: CGFloat) {
        guard let activeRow else { return }
        rows[activeRow]?.changed(translation)
    }

    func ended(_ translation: CGFloat, velocity: CGFloat) {
        guard let activeRow else { return }
        rows[activeRow]?.ended(translation, velocity)
        self.activeRow = nil
    }

    func cancelled() {
        guard let activeRow else { return }
        rows[activeRow]?.cancelled()
        self.activeRow = nil
    }
}
