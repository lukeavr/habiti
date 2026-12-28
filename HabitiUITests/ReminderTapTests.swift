import XCTest

/// A tap on a reminder opens the app, and the app stays open (LCH-02).
///
/// The crash these were written for only happened on a real iPhone, and only sometimes, so a pass here doesn't
/// rule it out. See the delegate in ReminderScheduler.
final class ReminderTapTests: XCTestCase {
    @MainActor
    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoData", "-testReminder"]
        app.launch()
        closeIconNotice()
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 20))
        // iOS asks for permission once on each simulator. "Allow" is the last button.
        let banner = element(app, "banner.reminders")
        if banner.waitForExistence(timeout: 20) {
            banner.buttons["Open"].firstMatch.tap()
            let alert = springboard.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 10), "iOS asks for permission")
            alert.buttons.element(boundBy: alert.buttons.count - 1).tap()
            XCTAssertTrue(banner.waitForNonExistence(timeout: 10))
        }
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func closeIconNotice() {
        let notice = springboard.buttons["OK"].firstMatch
        if notice.waitForExistence(timeout: 8) { notice.tap() }
    }

    /// The reminder's banner, which the app sends some seconds after it leaves the screen.
    @MainActor
    private func banner() -> XCUIElement {
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Test reminder'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 30), "The reminder arrives")
        return banner
    }

    /// The app is open, and still is a few seconds later.
    @MainActor
    private func staysOpen(_ app: XCUIApplication, _ when: String) {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), when)
        sleep(4)
        XCTAssertEqual(app.state, .runningForeground, "Stopped after the tap: \(when)")
    }

    /// A tap on a reminder while Habiti is paused in the background.
    @MainActor
    func testTapOpensThePausedApp() throws {
        let app = launch()
        for round in 1...4 {
            XCUIDevice.shared.press(.home)
            banner().tap()
            staysOpen(app, "round \(round)")
        }
    }

    /// A tap on a reminder when iOS has closed Habiti.
    @MainActor
    func testTapOpensTheClosedApp() throws {
        let app = launch()
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.terminate()
        banner().tap()
        staysOpen(app, "from closed")
    }
}
