import XCTest

/// The launch smoke test (spec 12.5), plus a walk through M1 that saves screenshots, so each build
/// can be checked by eye without a Mac. The screenshots are uploaded with the Test workflow run.
final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func screenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The app launches to Day view, with the three tabs and Habits selected.
    @MainActor
    func testLaunchesToDayView() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        let habitsTab = app.buttons["Habits"].firstMatch
        XCTAssertTrue(habitsTab.exists)
        XCTAssertTrue(habitsTab.isSelected)
        XCTAssertTrue(app.buttons["Statistics"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Settings"].firstMatch.exists)
    }

    /// M1-01 and M1-05: onboarding, picking Read, and logging 5 pages.
    @MainActor
    func testOnboardingAndLogging() throws {
        let app = launch([])
        let start = element(app, "onboarding.start")
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        screenshot(app, "01 Onboarding welcome")
        start.tap()

        let name = element(app, "onboarding.name")
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Alex")
        screenshot(app, "02 Onboarding name")
        // Return submits the name. (The keyboard's first-use tip can cover the Continue button.)
        name.typeText("\n")

        let read = element(app, "onboarding.suggestion.read")
        let found = read.waitForExistence(timeout: 5)
        screenshot(app, "03 Onboarding first habit")
        XCTAssertTrue(found)
        read.tap()

        let save = element(app, "editor.save")
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        screenshot(app, "04 Add sheet prefilled with Read")
        save.tap()

        let row = element(app, "row.Read")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        sleep(1)
        screenshot(app, "05 Day view with Read")

        row.tap()
        let chip = element(app, "log.chip.5")
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        screenshot(app, "06 Log screen")
        chip.tap()
        screenshot(app, "07 Log screen after +5")
        element(app, "log.save").tap()

        XCTAssertTrue(app.staticTexts["5 of 20 pages"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "08 Day view after logging 5 pages")
    }

    /// A day with several habits: completing, the undo toast, the long-press menu and the add sheet.
    @MainActor
    func testDayViewScreens() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        sleep(1)
        screenshot(app, "10 Day view with demo habits")

        let walk = element(app, "row.Walk")
        XCTAssertTrue(walk.waitForExistence(timeout: 5))
        walk.tap()
        let undo = element(app, "toast.undo")
        let toastShown = undo.waitForExistence(timeout: 3)
        screenshot(app, "11 Completed with undo toast")
        XCTAssertTrue(toastShown)

        walk.press(forDuration: 1.0)
        sleep(1)
        screenshot(app, "12 Long-press menu")
        app.buttons["Delete…"].firstMatch.tap()
        sleep(1)
        screenshot(app, "13 Delete confirmation")
        // iOS 27 shows the confirmation as a popover; tapping outside closes it, like Cancel.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        sleep(1)

        app.buttons["Add habit"].firstMatch.tap()
        XCTAssertTrue(element(app, "editor.name").waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "14 Add habit sheet")
        element(app, "editor.repeats").tap()
        sleep(1)
        screenshot(app, "15 Schedule editor")
        app.navigationBars.buttons.firstMatch.tap()
        element(app, "editor.cancel").tap()

        app.buttons["Settings"].firstMatch.tap()
        sleep(1)
        screenshot(app, "16 Settings placeholder")
    }
}
