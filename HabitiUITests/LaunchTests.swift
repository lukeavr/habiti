import XCTest

/// The launch smoke test (spec 12.5), plus a walk through M1 that saves screenshots, so each build
/// can be checked by eye without a Mac. The screenshots are uploaded with the Test workflow run.
final class LaunchTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Keeps a picture of the screen a test failed on.
    override func record(_ issue: XCTIssue) {
        let title = "99 Failed in " + name.filter { $0.isLetter || $0.isNumber }
        // UI tests run on the main thread, which is where screenshots have to be taken.
        nonisolated(unsafe) let test = self
        MainActor.assumeIsolated {
            test.screenshot(XCUIApplication(), title)
        }
        super.record(issue)
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + arguments
        app.launch()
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
        app.swipeUp()
        sleep(1)
        screenshot(app, "25a Settings, lower")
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

    /// NAV-03: the screen swipe works inside a Settings sub-page, and Settings comes back on the
    /// same sub-page.
    @MainActor
    func testSettingsSubPageSwipe() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        app.buttons["Settings"].firstMatch.tap()
        let about = element(app, "settings.about")
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        // About is the last row, and starts behind the tab bar.
        app.swipeUp()
        sleep(1)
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
        element(app, "tab.settings").tap()
        sleep(1)
        screenshot(app, "43 Back to Settings on the same sub-page")
        XCTAssertTrue(build.waitForExistence(timeout: 5))
    }

    // MARK: M3

    /// Week, Month and Year, opening a day from each (M3-02), and Habit detail from the menu (M3-06).
    @MainActor
    func testM3Views() throws {
        let app = launch(["-longHistory"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        let picker = app.segmentedControls["habits.period"].firstMatch

        picker.buttons["Week"].tap()
        sleep(1)
        screenshot(app, "50 Week")
        picker.buttons["Month"].tap()
        sleep(1)
        screenshot(app, "51 Month")
        // The last day of last month is in view, a little above this month.
        let calendar = Calendar(identifier: .gregorian)
        let monthStart = calendar.dateInterval(of: .month, for: .now)!.start
        let lastOfMonth = calendar.date(byAdding: .day, value: -1, to: monthStart)!
        let parts = calendar.dateComponents([.year, .month, .day], from: lastOfMonth)
        let day = element(app, String(format: "overview.%04d-%02d-%02d", parts.year!, parts.month!, parts.day!))
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        day.press(forDuration: 0.8)
        sleep(1)
        screenshot(app, "52 Month callout")
        XCTAssertTrue(element(app, "day.callout").exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        sleep(1)

        // The days don't get in the way of scrolling.
        let before = day.frame.minY
        app.swipeDown()
        sleep(1)
        XCTAssertNotEqual(day.exists ? day.frame.minY : .infinity, before)

        picker.buttons["Year"].tap()
        sleep(1)
        screenshot(app, "53 Year")
        // A tap on a day in the middle of last month opens it in Day view.
        let month = element(app, "year.\(parts.year!)-\(parts.month!)")
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        month.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let today = element(app, "day.todayButton")
        XCTAssertTrue(today.waitForExistence(timeout: 8))
        sleep(1)
        screenshot(app, "54 A day opened from Year")
        XCTAssertFalse(element(app, "day.header.today").exists)
        today.tap()
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 5))
        sleep(1)

        element(app, "row.Walk").press(forDuration: 1.0)
        app.buttons["Details"].firstMatch.tap()
        XCTAssertTrue(element(app, "detail.edit").waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "55 Habit detail from the menu")
        XCTAssertFalse(app.buttons["Add habit"].firstMatch.exists)
    }

    /// Statistics, its edit mode (M3-04) and Habit detail (M3-03, M3-06).
    @MainActor
    func testM3Statistics() throws {
        let app = launch(["-longHistory"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        app.buttons["Statistics"].firstMatch.tap()
        XCTAssertTrue(element(app, "tile.completion").waitForExistence(timeout: 10))
        sleep(1)
        screenshot(app, "56 Statistics")
        element(app, "statistics.edit").tap()
        let hide = element(app, "toggle.partialStreak")
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        hide.tap()
        sleep(1)
        screenshot(app, "57 Edit cards")
        element(app, "statistics.done").tap()
        XCTAssertTrue(element(app, "tile.completion").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "tile.partialStreak").exists)

        let card = element(app, "card.Meditate")
        for _ in 0..<5 where !card.isHittable { app.swipeUp(velocity: .slow) }
        screenshot(app, "58 Statistics, habit cards")
        card.tap()
        XCTAssertTrue(element(app, "detail.edit").waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "59 Habit detail")
        app.swipeUp()
        sleep(1)
        screenshot(app, "60 Habit detail, middle")
        app.swipeUp()
        sleep(1)
        screenshot(app, "61 Habit detail, lower")
    }

    /// The Settings pages and Holiday mode.
    @MainActor
    func testM3Settings() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(element(app, "settings.profile").waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "62 Settings")

        openSetting(app, "habits")
        screenshot(app, "63 Settings, Habits")
        back(app)
        openSetting(app, "appearance")
        element(app, "accent.indigo").tap()
        sleep(2)
        // iOS shows its notice about the new icon (M3-07).
        let notice = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["OK"].firstMatch
        if notice.waitForExistence(timeout: 3) { notice.tap() } else if app.alerts.buttons["OK"].exists { app.alerts.buttons["OK"].tap() }
        sleep(1)
        screenshot(app, "64 Appearance in Indigo")
        back(app)
        openSetting(app, "logging")
        screenshot(app, "65 Logging")
        back(app)
        openSetting(app, "calendar")
        screenshot(app, "66 Calendar")
        back(app)
        openSetting(app, "holiday")
        element(app, "holiday.keep.Drink water").switches.firstMatch.tap()
        element(app, "holiday.toggle").switches.firstMatch.tap()
        sleep(1)
        screenshot(app, "67 Holiday mode")
        back(app)
        app.buttons["Habits"].firstMatch.tap()
        XCTAssertTrue(element(app, "banner.holiday").waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "68 Habits during a holiday")
        XCTAssertTrue(element(app, "row.Drink water").exists)
        element(app, "holiday.end").tap()
        XCTAssertTrue(element(app, "banner.holiday").waitForNonExistence(timeout: 5))
    }

    /// Importing a made-up Habitify export, undoing it, and Delete all data (M3-11, M3-16, M3-23).
    @MainActor
    func testM3ImportAndDelete() throws {
        let app = launch(["-demoData", "-sampleImport"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(element(app, "settings.profile").waitForExistence(timeout: 5))
        openSetting(app, "data")
        screenshot(app, "70 Data")
        element(app, "data.import").tap()
        let floss = element(app, "import.item.Floss")
        XCTAssertTrue(floss.waitForExistence(timeout: 10))
        sleep(1)
        screenshot(app, "71 Import preview")
        // Drink Water is added to the demo habit with the same name, so nothing needs a target.
        let save = element(app, "import.save")
        XCTAssertTrue(save.isEnabled)
        element(app, "import.item.Drink Water").tap()
        sleep(1)
        screenshot(app, "72 Import, one habit")
        back(app)
        save.tap()
        let done = element(app, "import.done")
        XCTAssertTrue(done.waitForExistence(timeout: 20))
        screenshot(app, "73 Import finished")
        done.tap()
        XCTAssertTrue(element(app, "data.undoImport").waitForExistence(timeout: 5))

        element(app, "data.delete").tap()
        sleep(1)
        screenshot(app, "74 Delete all data, first question")
        app.alerts.buttons["Delete everything"].tap()
        let confirm = app.alerts.buttons["Delete all data"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(element(app, "onboarding.start").waitForExistence(timeout: 10))
        screenshot(app, "75 First launch again")
    }

    /// DV-14: a swipe right on a completed row undoes its newest entry, as Undo on the toast does.
    /// Drink water is a measured habit, so the first swipe logs the glasses still needed.
    @MainActor
    func testSwipeUndoesCompletedRow() throws {
        let app = launch(["-demoData"])
        let water = element(app, "row.Drink water")
        XCTAssertTrue(water.waitForExistence(timeout: 15))
        XCTAssertTrue(water.label.contains("3 of 8"), water.label)
        bringIntoView(app, water)

        swipeRowRight(app, water)
        sleep(1)
        screenshot(app, "40 Drink water completed by a swipe")
        XCTAssertTrue(water.label.contains("8 of 8"), water.label)
        sleep(4) // Let the undo toast go, so the swipe is the only way back.

        swipeRowRight(app, water)
        sleep(1)
        screenshot(app, "41 Drink water undone by a swipe")
        XCTAssertTrue(water.label.contains("3 of 8"), water.label)
    }

    /// NAV-04: a swipe on a row acts on the row, not the screen, after the row has scrolled out of
    /// view and back.
    @MainActor
    func testRowSwipeAfterScrollingAway() throws {
        let app = launch(["-demoData"])
        let water = element(app, "row.Drink water")
        XCTAssertTrue(water.waitForExistence(timeout: 15))
        // Two rounds: each one loads more days, which slows the test down on GitHub's small Macs.
        for round in 1...2 {
            app.swipeDown()
            app.swipeDown()
            app.swipeDown()
            sleep(1)
            // Tapping the current tab goes back to now (NAV-01).
            element(app, "tab.habits").tap()
            sleep(1)
            XCTAssertTrue(water.waitForExistence(timeout: 5))
            bringIntoView(app, water)
            swipeRowRight(app, water)
            sleep(1)
            screenshot(app, "44 Swipe after scrolling away, round \(round)")
            XCTAssertTrue(app.buttons["Habits"].firstMatch.isSelected, "Round \(round) changed screen")
            XCTAssertTrue(water.label.contains(round % 2 == 1 ? "8 of 8" : "3 of 8"), "Round \(round): \(water.label)")
            sleep(4) // Let the undo toast go.
        }
    }

    /// NAV-04: the same, after opening the quiet hours that hold the current time. That moves the later
    /// rows along the timeline, and iOS rebuilds them.
    @MainActor
    func testRowSwipeAfterOpeningQuietHours() throws {
        let app = launch(["-demoData"])
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
        // Tapping the current tab puts the current time in the middle, so the nearest stretch holds it.
        element(app, "tab.habits").tap()
        sleep(2)
        let middle = app.frame.midY
        let quiet = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'quiet hours'")).allElementsBoundByIndex
            .min { abs($0.frame.midY - middle) < abs($1.frame.midY - middle) }
        let stretch = try XCTUnwrap(quiet)
        let top = stretch.frame.minY
        stretch.tap()
        sleep(2)
        screenshot(app, "45 Quiet hours opened")

        // The first row below it. Late in the evening there may be none.
        let rows = ["Walk", "Read", "Sleep by 11"].map { element(app, "row.\($0)") }
        guard let row = rows.first(where: { $0.exists && $0.frame.minY > top }) else {
            throw XCTSkip("No habit is due later today")
        }
        bringIntoView(app, row)
        let before = row.label
        swipeRowRight(app, row)
        sleep(1)
        screenshot(app, "46 Swiped a row below the opened quiet hours")
        XCTAssertTrue(app.buttons["Habits"].firstMatch.isSelected, "The swipe changed screen")
        XCTAssertNotEqual(row.label, before)
    }

    /// Scrolls until a row is clear of the top bar, the reminders banner and the tab bar.
    @MainActor
    private func bringIntoView(_ app: XCUIApplication, _ row: XCUIElement) {
        let banner = element(app, "banner.reminders")
        let top = max(element(app, "habits.period").frame.maxY, banner.exists ? banner.frame.maxY : 0) + 8
        let bottom = app.frame.height * 0.8
        for _ in 0..<6 {
            let frame = row.frame
            if frame.minY >= top && frame.maxY <= bottom { return }
            let down = frame.minY < top
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.45 : 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: down ? 0.7 : 0.45)))
            sleep(1)
        }
        XCTFail("Couldn't scroll the row into view")
    }

    /// A steady drag, like a finger, rather than XCTest's quick swipe.
    @MainActor
    private func swipeRowRight(_ app: XCUIApplication, _ row: XCUIElement) {
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(600), thenHoldForDuration: 0.05)
    }

    /// The frosted wallpaper with the matched accent, in Light and Dark mode (M3-13, M3-18).
    @MainActor
    func testM3Wallpaper() throws {
        for dark in [false, true] {
            let suffix = dark ? ", dark" : ""
            let app = launch(["-longHistory", "-sampleWallpaper"])
            XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 15))
            if dark {
                app.buttons["Settings"].firstMatch.tap()
                openSetting(app, "appearance")
                app.buttons["Dark"].firstMatch.tap()
                back(app)
                app.buttons["Habits"].firstMatch.tap()
            }
            sleep(2)
            screenshot(app, "80 Wallpaper, Day" + suffix)
            app.segmentedControls["habits.period"].firstMatch.buttons["Month"].tap()
            sleep(1)
            screenshot(app, "81 Wallpaper, Month" + suffix)
            app.buttons["Statistics"].firstMatch.tap()
            sleep(2)
            screenshot(app, "82 Wallpaper, Statistics" + suffix)
            app.buttons["Settings"].firstMatch.tap()
            sleep(1)
            openSetting(app, "appearance")
            screenshot(app, "83 Wallpaper, Appearance" + suffix)
            element(app, "appearance.background").tap()
            sleep(1)
            screenshot(app, "84 Wallpaper, Background" + suffix)
        }
    }

    @MainActor
    private func openSetting(_ app: XCUIApplication, _ id: String) {
        let row = element(app, "settings.\(id)")
        XCTAssertTrue(row.waitForExistence(timeout: 5), id)
        row.tap()
        sleep(1)
    }

    @MainActor
    private func back(_ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
    }
}
