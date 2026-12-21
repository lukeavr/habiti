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

        // M2: the reminders step. "Not now" keeps the test from waiting on the permission prompt.
        let later = element(app, "onboarding.remindersLater")
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        screenshot(app, "02b Onboarding reminders")
        later.tap()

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
        // The popover sits near the top, so the tap goes low on the screen, beside the times.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.7)).tap()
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
        screenshot(app, "16 Settings")
    }

    /// M2: the custom schedule editor, the quota row, the settings pages and the feedback lab.
    @MainActor
    func testM2Screens() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        sleep(1)
        screenshot(app, "20 Day view with a quota habit")

        app.buttons["Add habit"].firstMatch.tap()
        XCTAssertTrue(element(app, "editor.name").waitForExistence(timeout: 5))
        element(app, "editor.repeats").tap()
        XCTAssertTrue(element(app, "schedule.summary").waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "21a Schedule editor")
        // Custom is at the bottom of the list, below the presets.
        app.swipeUp()
        let custom = element(app, "schedule.custom")
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        custom.tap()
        sleep(1)
        screenshot(app, "21 Custom schedule editor")
        app.swipeUp()
        sleep(1)
        screenshot(app, "22 Custom schedule editor, lower")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        element(app, "editor.cancel").tap()
        sleep(1)

        app.buttons["Settings"].firstMatch.tap()
        let notifications = element(app, "settings.notifications")
        XCTAssertTrue(notifications.waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "23 Settings")
        notifications.tap()
        sleep(1)
        screenshot(app, "24 Notifications settings")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        element(app, "settings.haptics").tap()
        sleep(1)
        screenshot(app, "25 Haptics and sounds settings")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        element(app, "settings.about").tap()
        let build = element(app, "about.build")
        XCTAssertTrue(build.waitForExistence(timeout: 5))
        for _ in 0..<7 { build.tap() }
        sleep(1)
        screenshot(app, "26 Feedback lab")
    }

    /// M2-13 to M2-15: sliding between Statistics, Habits and Settings (Habits sits in the middle).
    @MainActor
    func testSlideOver() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        sleep(1)
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))

        // M2-14: tapping Statistics slides it over.
        app.buttons["Statistics"].firstMatch.tap()
        sleep(1)
        screenshot(app, "30 Statistics from the tab bar")
        XCTAssertTrue(app.buttons["Statistics"].firstMatch.isSelected)

        // Swiping towards the right-hand screens brings Habits back.
        right.press(forDuration: 0.05, thenDragTo: left)
        sleep(1)
        screenshot(app, "31 Swiped back to Habits")
        XCTAssertTrue(app.buttons["Habits"].firstMatch.isSelected)

        // M2-13: from Habits towards Settings. The swipe starts above the rows, since a swipe
        // that starts on a row belongs to the row (NAV-04).
        let headerRight = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.14))
        let headerLeft = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.14))
        headerRight.press(forDuration: 0.05, thenDragTo: headerLeft)
        sleep(1)
        screenshot(app, "32 Swiped to Settings")
        XCTAssertTrue(app.buttons["Settings"].firstMatch.isSelected)

        left.press(forDuration: 0.05, thenDragTo: right)
        sleep(1)
        XCTAssertTrue(app.buttons["Habits"].firstMatch.isSelected)
    }

    /// DV-14: a swipe right on a completed row undoes its newest entry, as Undo on the toast does.
    /// Drink water is a measured habit, which before this change ignored the swipe once complete.
    @MainActor
    func testSwipeUndoesCompletedRow() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        let water = element(app, "row.Drink water")
        XCTAssertTrue(water.waitForExistence(timeout: 5))
        XCTAssertTrue(water.label.contains("3 of 8"), water.label)
        // Day view opens on now, which can leave Any time under the top bar: scroll it into view,
        // below the picker and the reminders banner.
        func barBottom() -> CGFloat {
            let banner = element(app, "banner.reminders")
            return max(element(app, "habits.period").frame.maxY, banner.exists ? banner.frame.maxY : 0)
        }
        for _ in 0..<4 where water.frame.minY < barBottom() + 8 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
            sleep(1)
        }
        XCTAssertGreaterThan(water.frame.minY, barBottom())

        // The first swipe logs the glasses still needed. A steady drag, like a finger, rather than
        // XCTest's quick swipe.
        swipeRowRight(app, water)
        sleep(1)
        screenshot(app, "40 Drink water completed by a swipe")
        print("SWIPE-DEBUG row frame \(water.frame) :: \(element(app, "debug.swipe").label)")
        XCTAssertTrue(water.label.contains("8 of 8"), water.label)
        sleep(4) // Let the undo toast go, so the swipe is the only way back.

        // The second swipe undoes that entry.
        swipeRowRight(app, water)
        sleep(1)
        screenshot(app, "41 Drink water undone by a swipe")
        XCTAssertTrue(water.label.contains("3 of 8"), water.label)
    }

    @MainActor
    private func swipeRowRight(_ app: XCUIApplication, _ row: XCUIElement) {
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(600), thenHoldForDuration: 0.05)
    }

    /// NAV-03: the screen swipe works inside a Settings sub-page, and Settings comes back on the
    /// same sub-page.
    @MainActor
    func testSettingsSubPageSwipe() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        app.buttons["Settings"].firstMatch.tap()
        let about = element(app, "settings.about")
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        about.tap()
        let build = element(app, "about.build")
        XCTAssertTrue(build.waitForExistence(timeout: 5))
        sleep(1)

        // A swipe right that starts away from the left edge changes screen instead of going back.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        sleep(1)
        screenshot(app, "42 Swiped from a Settings sub-page to Habits")
        XCTAssertTrue(app.buttons["Habits"].firstMatch.isSelected)

        // The tab, not the sub-page's back button, which is also labelled Settings.
        app.tabBars.buttons["Settings"].firstMatch.tap()
        sleep(1)
        screenshot(app, "43 Back to Settings on the same sub-page")
        XCTAssertTrue(build.waitForExistence(timeout: 5))
    }
}
