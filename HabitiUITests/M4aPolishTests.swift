import XCTest

/// The changes after M4a (spec B.15): the still wallpaper, the short date, the welcome and snapping.
final class M4aPolishTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + arguments
        app.launch()
        XCTAssertTrue(element(app, "welcome").waitForNonExistence(timeout: 20))
        XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 20))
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

    /// Where the top bar ends. The "Reminders are off" banner is part of it, and on a slow simulator iOS only says
    /// after some seconds that the banner has to show.
    @MainActor
    private func topBarEnd(_ app: XCUIApplication) -> CGFloat {
        let banner = element(app, "banner.reminders")
        return (banner.exists ? banner : element(app, "habits.period")).frame.maxY
    }

    /// A slow drag that stops before the finger lifts, so the list or the screens don't carry on.
    @MainActor
    private func drag(_ app: XCUIApplication, from start: CGVector, to end: CGVector, hold: TimeInterval = 0.3, speed: CGFloat = 400) {
        app.coordinate(withNormalizedOffset: start)
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: hold)
    }

    /// DV-01, M4-19: "Wed, 23 Dec" on the screen, and the full date for VoiceOver.
    @MainActor
    func testShortDate() throws {
        let app = launch(["-demoData"])
        let spoken = element(app, "day.header.today").label
        XCTAssertTrue(spoken.contains(Date.now.formatted(.dateTime.weekday(.wide))), spoken)
        screenshot(app, "110 Short date")
    }

    /// DV-16, M4-46: a line close to the top bar settles under it, and a stop elsewhere stays. The scrolling
    /// has to stop there by itself, so the check afterwards is switched off.
    @MainActor
    func testSnapsToDateLines() throws {
        continueAfterFailure = true
        let app = launch(["-longHistory", "-onlySnapping"])
        let line = element(app, "day.line.today")
        _ = element(app, "banner.reminders").waitForExistence(timeout: 8)
        func gap() -> CGFloat { line.frame.minY - topBarEnd(app) }
        /// Drags the list slowly enough that it doesn't glide on afterwards.
        func pull(from start: CGFloat, to end: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: start))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: end)),
                       withVelocity: XCUIGestureVelocity(60), thenHoldForDuration: 1)
            sleep(2)
        }
        let resting = gap()
        pull(from: 0.5, to: 0.55)
        XCTAssertEqual(gap(), resting, accuracy: 1, "Pulled down a little, the list comes back to today")
        pull(from: 0.6, to: 0.55)
        XCTAssertEqual(gap(), resting, accuracy: 1, "Pushed up a little, too")
        pull(from: 0.4, to: 0.62)
        XCTAssertGreaterThan(gap(), resting + 100, "Far from every line it stays where the finger left it")
        screenshot(app, "111 Stopped between lines")
    }

    /// DV-17: earlier days are one row. A tap opens one in place and closes the one that was open.
    @MainActor
    func testPastDays() throws {
        checkPastDays([])
    }

    /// The same over a wallpaper. Apart, because both together take longer than one test may.
    @MainActor
    func testPastDaysOverWallpaper() throws {
        checkPastDays(["-darkWallpaper"], suffix: ", wallpaper")
    }

    @MainActor
    private func checkPastDays(_ background: [String], suffix: String = "") {
        continueAfterFailure = true
        let app = launch(["-longHistory"] + background)
        _ = element(app, "banner.reminders").waitForExistence(timeout: 8)
        drag(app, from: CGVector(dx: 0.95, dy: 0.45), to: CGVector(dx: 0.95, dy: 0.8), hold: 0.6)
        sleep(2)
        screenshot(app, "180 Earlier days" + suffix)
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'day.past.'"))
        // Measured once: every look at the screen takes seconds on GitHub's Macs.
        let top = topBarEnd(app), bottom = app.frame.height * 0.8
        let ids = rows.allElementsBoundByIndex.map { (id: $0.identifier, frame: $0.frame) }
            .filter { $0.frame.minY > top && $0.frame.maxY < bottom }
            .sorted { $0.frame.minY < $1.frame.minY }
            .map(\.id)
        guard ids.count >= 4 else { return XCTFail("Only \(ids.count) rows") }
        XCTAssertTrue(element(app, "day.header.today").exists, "Closed days don't change the heading")

        func tap(_ id: String, opens: Bool, _ name: String) {
            let row = element(app, id)
            let place = row.frame.minY
            row.tap()
            sleep(2)
            screenshot(app, "181 \(name)" + suffix)
            XCTAssertEqual(row.value as? String, opens ? "Expanded" : "Collapsed", name)
            XCTAssertEqual(row.frame.minY, place, accuracy: 2, "The row moved: \(name)")
            XCTAssertEqual(element(app, "day.header.today").exists, !opens, "The heading: \(name)")
        }
        tap(ids[1], opens: true, "Opened a day")
        // The day below it may be off the screen now, so the one above is next.
        tap(ids[0], opens: true, "Opened the day above")
        XCTAssertNotEqual(element(app, ids[1]).exists ? element(app, ids[1]).value as? String : nil, "Expanded")
        tap(ids[0], opens: false, "Closed it")
        // A day that is open above the one that is tapped.
        tap(ids[2], opens: true, "Opened a lower day")
        tap(ids[2], opens: false, "Closed the lower day")
    }

    /// HAP-06, HAP-07: ticks while a finger scrolls each view, one tap on a date line, and none for a jump.
    @MainActor
    func testScrollHaptics() throws {
        continueAfterFailure = true
        let app = launch(["-longHistory", "-countHaptics"])
        let label = element(app, "hapticCount")
        func count() -> [Int] { label.label.split(separator: " ").compactMap { Int($0) } }
        func pull(from start: CGFloat, to end: CGFloat, speed: CGFloat = 400) {
            drag(app, from: CGVector(dx: 0.95, dy: start), to: CGVector(dx: 0.95, dy: end), hold: 0.6, speed: speed)
            sleep(2)
        }
        _ = element(app, "banner.reminders").waitForExistence(timeout: 8)
        XCTAssertEqual(count(), [0, 0], "Opening is silent")
        // Slowly: a busy simulator can miss the hold at the end, and a quicker drag then glides past the line.
        pull(from: 0.5, to: 0.55, speed: 60)
        let tapped = count()
        screenshot(app, "150 Back on the Today line")
        XCTAssertEqual(tapped.last, 1, "Back on the Today line, then \(count())")
        pull(from: 0.4, to: 0.75)
        let day = count()
        XCTAssertGreaterThan(day[0], 2)
        XCTAssertLessThan(day[0], 12)
        XCTAssertEqual(day[1], 1, "Far from every line there is no tap")
        element(app, "tab.habits").tap()
        sleep(2)
        XCTAssertEqual(count(), day, "Going back to today is silent")
        for view in ["Week", "Month", "Year"] {
            app.segmentedControls["habits.period"].firstMatch.buttons[view].tap()
            sleep(1)
            let before = count()
            pull(from: 0.4, to: 0.75)
            XCTAssertGreaterThan(count()[0], before[0], view)
            XCTAssertEqual(count()[1], 1, view)
        }
    }

    /// MBG-06: the background and the accent change while the Settings list is off the screen, and its
    /// Appearance row still names the right accent.
    @MainActor
    func testSettingsNamesTheAccent() throws {
        let app = launch(["-longHistory", "-sampleWallpaper"])
        element(app, "tab.settings").tap()
        let row = element(app, "settings.appearance")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        sleep(1)
        let shown = [row.label, row.value as? String ?? ""] + row.descendants(matching: .staticText).allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(shown.contains { $0.contains("Match background") }, shown.joined(separator: " | "))
    }

    /// LCH-01, M4-91: the welcome is frosted like Statistics, over a dark and a light wallpaper and without one, and
    /// Day view is there once it has gone.
    @MainActor
    func testWelcome() throws {
        for (name, background) in [("dark wallpaper", ["-darkWallpaper"]), ("light wallpaper", ["-sampleWallpaper"]), ("plain", [])] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-longHistory", "-longWelcome"] + background
            app.launch()
            XCTAssertTrue(element(app, "greeting").waitForExistence(timeout: 20), name)
            sleep(2)
            screenshot(app, "160 Welcome, \(name)")
            XCTAssertTrue(element(app, "welcome").waitForNonExistence(timeout: 20), name)
            XCTAssertTrue(element(app, "day.header.today").waitForExistence(timeout: 20), name)
            screenshot(app, "161 After the welcome, \(name)")
        }
    }

    /// NAV-16: the bar as it is under a finger, next to the bar at rest.
    @MainActor
    func testHeldBar() throws {
        let bars: [(name: String, held: [String])] = [("at rest", []), ("held", ["-heldBar"])]
        for (name, held) in bars {
            let app = launch(["-demoData"] + held)
            screenshot(app, "170 Bar \(name), Habits")
            element(app, "tab.statistics").tap()
            sleep(2)
            screenshot(app, "171 Bar \(name), Statistics")
        }
    }

    /// PRF-06: the last habit of the day brings the perfect day celebration, after the streak milestone that
    /// the same tap reaches.
    @MainActor
    func testPerfectDay() throws {
        let app = launch(["-milestoneHabit"])
        element(app, "row.Milestone test").tap()
        let next = app.buttons["celebration.continue"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        // MIL-01, MIL-08, MIL-09: the count with the habit's name, a message and the next milestone.
        XCTAssertEqual(element(app, "celebration.title").label, "7 days of Milestone test!")
        XCTAssertFalse(element(app, "celebration.cheer").label.isEmpty)
        XCTAssertTrue(element(app, "celebration.next").label.contains("30 days"), element(app, "celebration.next").label)
        sleep(1)
        screenshot(app, "140 Streak milestone")
        next.tap()
        XCTAssertTrue(app.staticTexts["Perfect day"].firstMatch.waitForExistence(timeout: 10))
        sleep(1)
        screenshot(app, "141 Perfect day")
        app.buttons["celebration.continue"].firstMatch.tap()
        XCTAssertTrue(element(app, "celebration").waitForNonExistence(timeout: 5))
        // Undone and done again, both come back (MIL-06, PRF-06).
        element(app, "row.Milestone test").tap()
        sleep(1)
        XCTAssertFalse(element(app, "celebration").exists)
        element(app, "row.Milestone test").tap()
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        next.tap()
        XCTAssertTrue(app.staticTexts["Perfect day"].firstMatch.waitForExistence(timeout: 10))
    }

    /// BG-12: with a wallpaper, both celebrations have about the frosting of the Log sheet. The Test workflow
    /// can film this test, to see them open and slide away.
    @MainActor
    func testFrostedCelebrations() throws {
        for (name, background) in [("dark wallpaper", "-darkWallpaper"), ("light wallpaper", "-sampleWallpaper")] {
            var app = launch(["-demoData", background])
            element(app, "row.Read").tap()
            XCTAssertTrue(element(app, "log.save").waitForExistence(timeout: 5))
            sleep(1)
            screenshot(app, "150 Log sheet, " + name)

            app = launch(["-milestoneHabit", background])
            element(app, "row.Milestone test").tap()
            let next = app.buttons["celebration.continue"].firstMatch
            XCTAssertTrue(next.waitForExistence(timeout: 10))
            sleep(1)
            screenshot(app, "151 Streak milestone, " + name)
            next.tap()
            XCTAssertTrue(app.staticTexts["Perfect day"].firstMatch.waitForExistence(timeout: 10))
            sleep(1)
            screenshot(app, "152 Perfect day, " + name)
            app.buttons["celebration.continue"].firstMatch.tap()
            XCTAssertTrue(element(app, "celebration").waitForNonExistence(timeout: 5))
        }
    }

    /// BG-09, BG-10: the frosting of each level, and white text on Habits over a dark wallpaper.
    @MainActor
    func testDarkWallpaper() throws {
        let app = launch(["-longHistory", "-darkWallpaper"])
        sleep(2)
        screenshot(app, "116 Dark wallpaper, Day")
        for view in ["Week", "Month", "Year"] {
            app.segmentedControls["habits.period"].firstMatch.buttons[view].tap()
            sleep(1)
            screenshot(app, "117 Dark wallpaper, " + view)
        }
        app.segmentedControls["habits.period"].firstMatch.buttons["Day"].tap()
        sleep(1)
        app.buttons["addHabit"].firstMatch.tap()
        sleep(1)
        screenshot(app, "118 Dark wallpaper, New habit")
        element(app, "editor.cancel").tap()
        sleep(1)
        element(app, "tab.statistics").tap()
        sleep(2)
        screenshot(app, "119 Dark wallpaper, Statistics")
        element(app, "tab.settings").tap()
        sleep(1)
        screenshot(app, "119 Dark wallpaper, Settings")
        // NAV-13: the corners that iOS gives, and NAV-15: the frames of a swipe.
        element(app, "settings.about").tap()
        let build = element(app, "about.build")
        XCTAssertTrue(build.waitForExistence(timeout: 5))
        for _ in 0..<7 { build.tap() }
        let meter = app.switches["lab.swipeMeter"].firstMatch
        XCTAssertTrue(meter.waitForExistence(timeout: 5) || { app.swipeUp(); return meter.exists }())
        for _ in 0..<5 where !meter.isHittable { app.swipeUp() }
        meter.switches.firstMatch.tap()
        sleep(1)
        screenshot(app, "119 Dark wallpaper, Feedback lab")
        element(app, "tab.habits").tap()
        sleep(1)
        screenshot(app, "119 Frames of a swipe")
        sleep(3)
        screenshot(app, "119 The clock after a swipe")
        XCTAssertTrue(element(app, "swipeMeter").label.contains("frames"))
    }

    /// BG-08, M4-41: half swipes, swipes past the ends, and Settings pages, over the wallpaper. The Test
    /// workflow can film this test and look for white edges in each frame (scripts/find_white_edges.py).
    @MainActor
    func testWallpaperEdges() throws {
        let app = launch(["-longHistory", "-sampleWallpaper"])
        sleep(2)
        screenshot(app, "112 Wallpaper, Habits")
        func halfSwipes() {
            // A short drag, let go early, springs back. In Day view it starts in the space beside the rows.
            drag(app, from: CGVector(dx: 0.8, dy: 0.12), to: CGVector(dx: 0.62, dy: 0.12))
            drag(app, from: CGVector(dx: 0.3, dy: 0.12), to: CGVector(dx: 0.48, dy: 0.12))
        }
        halfSwipes()
        element(app, "tab.statistics").tap()
        sleep(2)
        screenshot(app, "113 Wallpaper, Statistics")
        halfSwipes()
        element(app, "tab.settings").tap()
        sleep(1)
        screenshot(app, "114 Wallpaper, Settings")
        halfSwipes()
        for page in ["appearance", "logging"] {
            element(app, "settings." + page).tap()
            sleep(1)
            screenshot(app, "115 Wallpaper, " + page)
            halfSwipes()
            // Half of a back swipe, then the whole way back.
            drag(app, from: CGVector(dx: 0.0, dy: 0.5), to: CGVector(dx: 0.3, dy: 0.5))
            XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(element(app, "settings.header").waitForExistence(timeout: 5))
            sleep(1)
        }
        XCTAssertTrue(element(app, "settings.header").isHittable)
    }
}
