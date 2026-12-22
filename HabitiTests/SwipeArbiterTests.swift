import Testing
import UIKit
@testable import Habiti

/// Which swipes a habit row gets, and which are left to the screen (NAV-04).
@MainActor
struct SwipeArbiterTests {
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
    private let arbiter = SwipeArbiter()

    /// Counts the swipes a row was given.
    private final class Swipes {
        var ended = 0
    }

    private func addRow(y: CGFloat, to parent: UIView? = nil) -> (area: RowSwipeArea.AreaView, swipes: Swipes) {
        let swipes = Swipes()
        let area = RowSwipeArea.AreaView(frame: CGRect(x: 16, y: y, width: 368, height: 56))
        area.handler = .init(changed: { _ in }, ended: { _, _ in swipes.ended += 1 }, cancelled: {})
        (parent ?? window).addSubview(area)
        arbiter.add(area)
        return (area, swipes)
    }

    @Test func aSwipeRightOnARowBelongsToTheRow() {
        let row = addRow(y: 300)
        #expect(arbiter.begin(at: CGPoint(x: 100, y: 320), velocity: 500))
        arbiter.ended(200, velocity: 500)
        #expect(row.swipes.ended == 1)
        #expect(!arbiter.isRowSwipe)
    }

    @Test func otherSwipesBelongToTheScreen() {
        _ = addRow(y: 300)
        arbiter.rowsTop = 150
        _ = addRow(y: 110)
        #expect(!arbiter.begin(at: CGPoint(x: 100, y: 320), velocity: -500), "to the left")
        #expect(!arbiter.begin(at: CGPoint(x: 100, y: 500), velocity: 500), "beside the rows")
        #expect(!arbiter.begin(at: CGPoint(x: 100, y: 130), velocity: 500), "under the top bar")
    }

    @Test func aRowKeepsItsSwipesAfterLeavingAndComingBack() {
        let row = addRow(y: 300)
        row.area.removeFromSuperview()
        #expect(!arbiter.begin(at: CGPoint(x: 100, y: 320), velocity: 500))
        window.addSubview(row.area)
        #expect(arbiter.begin(at: CGPoint(x: 100, y: 320), velocity: 500))
    }

    /// The list can add a row's replacement before it takes the old one away.
    @Test func aRebuiltRowGetsTheSwipe() {
        let old = addRow(y: 300)
        let new = addRow(y: 300)
        old.area.removeFromSuperview()
        #expect(arbiter.begin(at: CGPoint(x: 100, y: 320), velocity: 500))
        arbiter.ended(200, velocity: 500)
        #expect(old.swipes.ended == 0)
        #expect(new.swipes.ended == 1)
    }

    @Test func rowsAreFoundWhereTheyHaveScrolledTo() {
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 400, height: 3_000)
        window.addSubview(list)
        _ = addRow(y: 300, to: list)
        list.contentOffset.y = 100
        #expect(!arbiter.begin(at: CGPoint(x: 100, y: 340), velocity: 500))
        #expect(arbiter.begin(at: CGPoint(x: 100, y: 220), velocity: 500))
    }

    @Test func theScreenDoesNotTakeOverHalfway() {
        let row = addRow(y: 300)
        #expect(arbiter.begin(at: CGPoint(x: 100, y: 320), velocity: 500))
        row.area.removeFromSuperview()
        #expect(arbiter.isRowSwipe)
        arbiter.ended(200, velocity: 500)
        #expect(row.swipes.ended == 1)
        #expect(!arbiter.isRowSwipe)
    }
}
