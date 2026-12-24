import XCTest

/// The screens of M4a (spec section 13), with screenshots to check by eye.
final class M4aScreenTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + arguments
        app.launch()
        XCTAssertTrue(element(app, "habits.period").waitForExistence(timeout: 20))
        // The welcome covers the app until Day view is in place (LCH-01).
        XCTAssertTrue(element(app, "welcome").waitForNonExistence(timeout: 20))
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

    /// LCH-04, M4-28: the line that starts today is directly under the picker from the start, and stays.
    @MainActor
    func testOpensOnToday() throws {
        for history in ["-demoData", "-longHistory"] {
            let app = launch([history])
            let line = element(app, "day.line.today")
            XCTAssertTrue(line.waitForExistence(timeout: 10))
            func gap() -> CGFloat {
                let banner = element(app, "banner.reminders")
                return line.frame.minY - (banner.exists ? banner.frame.maxY : element(app, "habits.period").frame.maxY)
            }
            let first = gap()
            screenshot(app, "90 Opened on today " + history)
            sleep(3)
            XCTAssertEqual(gap(), first, accuracy: 1)
            XCTAssertGreaterThanOrEqual(first, 0)
            XCTAssertLessThan(first, 44)
            XCTAssertFalse(element(app, "day.todayButton").exists)
        }
    }

    /// NAV-07 to NAV-10, M4-17 and M4-19: one size and place, and the period in view.
    @MainActor
    func testHeadings() throws {
        let app = launch(["-longHistory"])
        let day = element(app, "day.header.today").frame
        let picker = app.segmentedControls["habits.period"].firstMatch
        let pickerPlace = picker.frame
        for (view, number) in [("Week", 1), ("Month", 2), ("Year", 3)] {
            picker.buttons[view].tap()
            sleep(1)
            let heading = element(app, "overview.header")
            XCTAssertTrue(heading.exists)
            XCTAssertEqual(heading.frame.minX, day.minX, accuracy: 0.5, view)
            XCTAssertEqual(heading.frame.minY, day.minY, accuracy: 0.5, view)
            XCTAssertEqual(heading.frame.height, day.height, accuracy: 0.5, view)
            XCTAssertEqual(picker.frame.minY, pickerPlace.minY, accuracy: 0.5, view)
            XCTAssertTrue(element(app, "habits.summary").label.contains("perfect day"))
            screenshot(app, "91.\(number) Heading, \(view)")
        }
        // M4-20: scrolling back changes the heading.
        picker.buttons["Month"].tap()
        sleep(1)
        let now = element(app, "overview.header").label
        app.swipeDown()
        app.swipeDown()
        sleep(2)
        XCTAssertNotEqual(element(app, "overview.header").label, now)
        screenshot(app, "91.4 Heading, an earlier month")

        for (tab, header) in [("tab.statistics", "statistics.header"), ("tab.settings", "settings.header")] {
            element(app, tab).tap()
            sleep(1)
            let heading = element(app, header)
            XCTAssertEqual(heading.frame.minX, day.minX, accuracy: 0.5, tab)
            XCTAssertEqual(heading.frame.minY, day.minY, accuracy: 0.5, tab)
            XCTAssertEqual(heading.frame.height, day.height, accuracy: 0.5, tab)
            app.swipeUp()
            sleep(1)
            XCTAssertEqual(heading.frame.minY, day.minY, accuracy: 0.5, tab)
            screenshot(app, "92 " + header)
        }
    }

    /// NAV-11, M4-38: the bar and the + button together are as wide as the bar on the other screens.
    @MainActor
    func testNavigationBar() throws {
        let app = launch(["-demoData"])
        let bar = element(app, "navigationBar")
        let add = app.buttons["addHabit"].firstMatch
        sleep(1)
        let left = bar.frame.minX, right = add.frame.maxX
        XCTAssertGreaterThan(add.frame.minX, bar.frame.maxX)
        screenshot(app, "93 Bar on Habits")
        for tab in ["tab.statistics", "tab.settings"] {
            element(app, tab).tap()
            sleep(2)
            XCTAssertFalse(add.exists)
            XCTAssertEqual(bar.frame.minX, left, accuracy: 0.5)
            XCTAssertEqual(bar.frame.maxX, right, accuracy: 0.5)
            let centres = ["tab.statistics", "tab.habits", "tab.settings"].map { element(app, $0).frame.midX }
            XCTAssertEqual(centres[1] - centres[0], centres[2] - centres[1], accuracy: 1)
            XCTAssertTrue(element(app, tab).isSelected)
            screenshot(app, "94 Bar on " + tab)
        }
        // Dragging the disc from Settings to Habits.
        element(app, "tab.settings").press(forDuration: 0.1, thenDragTo: element(app, "tab.habits"))
        sleep(2)
        XCTAssertTrue(element(app, "tab.habits").isSelected)
        XCTAssertEqual(add.frame.maxX, right, accuracy: 0.5)
        // Quickly back and forth never leaves the bar the wrong width (M4-39).
        for tab in ["tab.settings", "tab.habits", "tab.statistics", "tab.habits"] { element(app, tab).tap() }
        sleep(2)
        XCTAssertEqual(bar.frame.minX, left, accuracy: 0.5)
        XCTAssertEqual(add.frame.maxX, right, accuracy: 0.5)
        XCTAssertGreaterThan(add.frame.minX, bar.frame.maxX)
    }

    /// Restoring over existing habits (M4-31), then a tap that adds an amount (M4-22 to M4-24).
    @MainActor
    func testRestoreAndCustomTap() throws {
        let app = launch(["-demoData", "-sampleBackup"])
        element(app, "tab.settings").tap()
        element(app, "settings.data").tap()
        let restore = element(app, "data.restore")
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "95 Data")
        restore.tap()
        let start = element(app, "restore.start")
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        sleep(1)
        screenshot(app, "96 Restore, what is in the backup")
        // Cancel changes nothing.
        start.tap()
        XCTAssertTrue(app.alerts.buttons["Replace"].waitForExistence(timeout: 5))
        screenshot(app, "96a Restore, first question")
        app.alerts.buttons["Cancel"].tap()
        sleep(1)
        start.tap()
        app.alerts.buttons["Replace"].tap()
        let confirm = app.alerts.buttons["Replace everything"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        let done = element(app, "restore.done")
        XCTAssertTrue(done.waitForExistence(timeout: 20))
        screenshot(app, "97 Restore finished")
        done.tap()
        sleep(1)

        element(app, "tab.habits").tap()
        let teeth = element(app, "row.Teeth")
        XCTAssertTrue(teeth.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "row.Walk").exists)
        sleep(1)
        // Day view opens on today again, as on a fresh open (LCH-04).
        screenshot(app, "97a Opened on today after the restore")
        XCTAssertTrue(element(app, "day.header.today").exists)
        // The "Reminders are off" banner is part of the top bar when it shows.
        let banner = element(app, "banner.reminders")
        let bar = banner.exists ? banner : element(app, "habits.period")
        let gap = element(app, "day.line.today").frame.minY - bar.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 0)
        XCTAssertLessThan(gap, 44)
        teeth.tap()
        sleep(1)
        screenshot(app, "98 A tap added 1 minute")
        XCTAssertTrue(teeth.label.contains("1 of 2 minutes"), teeth.label)
        teeth.tap()
        sleep(1)
        XCTAssertTrue(teeth.label.contains("2 of 2 minutes"), teeth.label)
        // It is the only habit due today, so the day is perfect (PRF-06).
        let next = app.buttons["celebration.continue"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        sleep(2)
        next.tap()
        XCTAssertTrue(element(app, "celebration").waitForNonExistence(timeout: 5))
        teeth.tap()
        sleep(1)
        XCTAssertTrue(teeth.label.contains("1 of 2 minutes"), teeth.label)

        element(app, "tab.settings").tap()
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        element(app, "settings.logging").tap()
        element(app, "logging.taps").tap()
        let row = element(app, "taps.Teeth")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "99a Taps by habit")
        row.tap()
        sleep(1)
        screenshot(app, "99b The tap of one habit")
    }

    /// Every widget at every size, drawn in the app (M4-34).
    @MainActor
    func testWidgetGallery() throws {
        for (look, name) in [([], "Light"), (["-sampleWallpaper"], "Match background")] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoData", "-widgetGallery"] + look
            app.launch()
            let pages = element(app, "gallery.page")
            XCTAssertTrue(pages.waitForExistence(timeout: 20))
            sleep(3)
            for page in ["Small", "Large", "Extra large", "Empty"] {
                pages.buttons[page].tap()
                sleep(1)
                screenshot(app, "100 Widgets, \(name), \(page)")
            }
        }
    }

    /// The daily wallpaper: the option, the note after 3 days without an update, and the guide (M4-14 to
    /// M4-16).
    @MainActor
    func testDailyWallpaper() throws {
        let app = launch(["-demoData", "-sampleWallpaper", "-missedWallpaper"])
        sleep(2)
        element(app, "tab.settings").tap()
        element(app, "settings.appearance").tap()
        element(app, "appearance.background").tap()
        let guide = element(app, "background.guide")
        for _ in 0..<4 where !guide.isHittable { app.swipeUp() }
        XCTAssertTrue(guide.isHittable)
        XCTAssertTrue(element(app, "background.missed").exists)
        screenshot(app, "101 Daily wallpaper, no update for 3 days")
        guide.tap()
        XCTAssertTrue(element(app, "guide.open").waitForExistence(timeout: 5))
        screenshot(app, "102 Daily wallpaper guide")
    }

    /// The main screens at the largest text size, to check by eye (M4-10).
    @MainActor
    func testLargestText() throws {
        let app = launch(["-demoData", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        sleep(2)
        screenshot(app, "110 Largest text, Day")
        app.swipeUp()
        screenshot(app, "110a Largest text, Day, further down")
        let picker = app.segmentedControls["habits.period"].firstMatch
        for view in ["Week", "Month", "Year"] {
            picker.buttons[view].tap()
            sleep(1)
            screenshot(app, "111 Largest text, " + view)
        }
        for tab in ["tab.statistics", "tab.settings"] {
            element(app, tab).tap()
            sleep(1)
            screenshot(app, "112 Largest text, " + tab)
        }
        element(app, "tab.habits").tap()
        sleep(2)
        app.buttons["addHabit"].firstMatch.tap()
        sleep(1)
        screenshot(app, "113 Largest text, New habit")
    }
}
