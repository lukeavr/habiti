import XCTest

/// The layouts for iPad (spec section 10). They run on an iPad simulator only: Actions > Test > Run
/// workflow, with iPad as the device and HabitiUITests/PadTests as the only test.
final class PadTests: XCTestCase {
    override func setUpWithError() throws {
        // One run shows every screen, even when the first has a problem.
        continueAfterFailure = true
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "These screens are for iPad.")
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

    /// A tab of iPadOS's bar at the top.
    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[name].firstMatch
        return inBar.exists ? inBar : app.buttons[name].firstMatch
    }

    @MainActor
    func testScreens() throws {
        for (orientation, name) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            XCUIDevice.shared.orientation = orientation
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoData"]
            app.launch()
            let picker = app.segmentedControls["habits.period"].firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 20))
            XCTAssertTrue(element(app, "welcome").waitForNonExistence(timeout: 20))
            sleep(1)
            screenshot(app, "120 iPad \(name), Day")
            // IPD-01: the heading sits under the tab bar, and the + button is at the bottom right.
            let heading = element(app, "day.header.today")
            XCTAssertGreaterThanOrEqual(heading.frame.minY, tab(app, "Statistics").frame.maxY)
            let window = app.windows.firstMatch.frame
            let add = app.buttons["addHabit"].firstMatch
            XCTAssertGreaterThan(add.frame.midX, window.width * 0.8)
            XCTAssertGreaterThan(add.frame.midY, window.height * 0.8)
            let place = heading.frame

            // IPD-04: the log screen is a popover, narrower than the screen.
            element(app, "row.Read").tap()
            let cancel = element(app, "log.cancel")
            XCTAssertTrue(cancel.waitForExistence(timeout: 5))
            sleep(1)
            XCTAssertTrue(app.popovers.firstMatch.exists)
            screenshot(app, "121 iPad \(name), log screen")
            cancel.tap()
            sleep(1)
            add.tap()
            sleep(2)
            screenshot(app, "122 iPad \(name), New habit")
            element(app, "editor.cancel").tap()
            sleep(1)

            for view in ["Week", "Month", "Year"] {
                picker.buttons[view].tap()
                sleep(1)
                screenshot(app, "123 iPad \(name), \(view)")
            }
            tab(app, "Statistics").tap()
            sleep(1)
            XCTAssertEqual(element(app, "statistics.header").frame.minY, place.minY, accuracy: 0.5)
            screenshot(app, "124 iPad \(name), Statistics")

            // IPD-03: the list stays beside the page.
            tab(app, "Settings").tap()
            sleep(1)
            XCTAssertEqual(element(app, "settings.header").frame.minY, place.minY, accuracy: 0.5)
            screenshot(app, "125 iPad \(name), Settings")
            element(app, "settings.data").tap()
            XCTAssertTrue(element(app, "data.backup").waitForExistence(timeout: 5))
            // About can be below the edge of the screen in landscape.
            XCTAssertTrue(element(app, "settings.data").isHittable)
            screenshot(app, "126 iPad \(name), Settings, Data")
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// BG-09, IPD-03: the levels of frosting on iPad, where the Settings list and its page are side by side.
    @MainActor
    func testWallpaper() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoData", "-sampleWallpaper"]
        app.launch()
        XCTAssertTrue(app.segmentedControls["habits.period"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(element(app, "welcome").waitForNonExistence(timeout: 20))
        sleep(2)
        screenshot(app, "127 iPad wallpaper, Day")
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.12))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.12))
        left.press(forDuration: 0.05, thenDragTo: right, withVelocity: .slow, thenHoldForDuration: 0.2)
        sleep(1)
        XCTAssertTrue(tab(app, "Statistics").isSelected)
        screenshot(app, "127 iPad wallpaper, Statistics")
        tab(app, "Settings").tap()
        sleep(1)
        element(app, "settings.appearance").tap()
        sleep(1)
        screenshot(app, "127 iPad wallpaper, Settings")
        element(app, "appearance.background").tap()
        sleep(1)
        screenshot(app, "127 iPad wallpaper, Background")
    }
}
