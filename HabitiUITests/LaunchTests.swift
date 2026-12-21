import XCTest

/// The launch smoke test (spec 12.5): the app launches to the Habits screen.
final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchesToHabits() throws {
        let app = XCUIApplication()
        app.launch()

        // The Habits placeholder shows today's date.
        XCTAssertTrue(app.staticTexts["habits.today"].waitForExistence(timeout: 15))

        // All three tabs are present, with Habits selected.
        let habitsTab = app.buttons["Habits"].firstMatch
        XCTAssertTrue(habitsTab.exists)
        XCTAssertTrue(habitsTab.isSelected)
        XCTAssertTrue(app.buttons["Statistics"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Settings"].firstMatch.exists)
    }
}
