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

    /// The identifier of an earlier day's row.
    private func pastDay(_ daysAgo: Int) -> String {
        let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now)!
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return String(format: "day.past.%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    /// How much lower the Today line is than the card of an earlier day when each has settled under the top bar:
    /// there are 14 points above its text, and 8 above a card.
    private let lineInset: CGFloat = 6

    /// Moves the list by about this many points, slowly enough that it doesn't glide on afterwards. A positive
    /// number shows earlier days.
    @MainActor
    private func scroll(_ app: XCUIApplication, by distance: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: distance > 0 ? 0.35 : 0.75))
        // The first 10 points only tell the app that this is a scroll.
        let end = start.withOffset(CGVector(dx: 0, dy: distance + (distance > 0 ? 10 : -10)))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: XCUIGestureVelocity(80), thenHoldForDuration: 1)
        sleep(2)
    }

    /// DV-16, M4-46: the list settles with the nearest day under the top bar, today or the row of an earlier day.
    /// The scrolling has to stop there by itself, so the check afterwards is switched off.
    @MainActor
    func testSnapsToDateLines() throws {
        continueAfterFailure = true
        let app = launch(["-longHistory", "-onlySnapping"])
        let line = element(app, "day.line.today")
        _ = element(app, "banner.reminders").waitForExistence(timeout: 8)
        let top = topBarEnd(app)
        let resting = line.frame.minY - top
        scroll(app, by: 15)
        XCTAssertEqual(line.frame.minY - top, resting, accuracy: 1, "Pulled down a little, the list comes back to today")
        scroll(app, by: -30)
        XCTAssertEqual(line.frame.minY - top, resting, accuracy: 1, "Pushed up a little, too")
        // Closed rows are close together, so it always stops on one of them.
        scroll(app, by: 190)
        let gaps = (2...5).map { element(app, pastDay($0)) }.filter(\.exists).map { abs($0.frame.minY - top - resting + lineInset) }
        XCTAssertLessThan(gaps.min() ?? .infinity, 1.5, "It stops on an earlier day: \(gaps)")
        screenshot(app, "111 Stopped on an earlier day")
    }

    /// DV-16, HAP-07: with an earlier day open, the list settles on that day and on the closed one below it, each
    /// with one tap, and stops anywhere in between.
    @MainActor
    func testSnapsWithAnOpenDay() throws {
        continueAfterFailure = true
        let app = launch(["-longHistory", "-countHaptics"])
        _ = element(app, "banner.reminders").waitForExistence(timeout: 8)
        let top = element(app, "day.line.today").frame.minY - lineInset
        let taps = element(app, "hapticCount")
        func tapCount() -> Int { taps.label.split(separator: " ").compactMap { Int($0) }.last ?? -1 }
        func tickCount() -> Int { taps.label.split(separator: " ").compactMap { Int($0) }.first ?? -1 }
        let open = element(app, pastDay(2)), below = element(app, pastDay(1))
        func gap(_ row: XCUIElement) -> CGFloat { row.frame.minY - top }

        scroll(app, by: 170)
        XCTAssertEqual(tapCount(), 1, "Settled on a closed day")
        XCTAssertGreaterThanOrEqual(tickCount(), 4, "Closed days tick fast")
        open.tap()
        sleep(2)
        XCTAssertEqual(open.value as? String, "Expanded")
        XCTAssertEqual(tapCount(), 1, "Opening a day doesn't count as settling")

        scroll(app, by: -(gap(open) + 20))
        XCTAssertEqual(gap(open), 0, accuracy: 1.5, "On the open day")
        XCTAssertEqual(tapCount(), 2)
        screenshot(app, "182 Settled on an open day")

        let before = tickCount()
        scroll(app, by: -230)
        XCTAssertTrue((2...4).contains(tickCount() - before), "An open day ticks at the slower pace: \(tickCount() - before)")
        XCTAssertLessThan(gap(open), -150, "In the middle of the open day it stays where the finger left it")
        XCTAssertEqual(tapCount(), 2, "Between two days there is no tap")

        scroll(app, by: -(gap(below) - 20))
        XCTAssertEqual(gap(below), 0, accuracy: 1.5, "On the closed day below the open one")
        XCTAssertEqual(tapCount(), 3)
        screenshot(app, "183 Settled on the day below")
    }

    /// DV-16: a flick to days that aren't laid out yet ends on one of them too, with one tap.
    @MainActor
    func testFlickEndsOnADay() throws {
        continueAfterFailure = true
        let app = launch(["-longHistory", "-countHaptics", "-darkWallpaper"])
        _ = element(app, "banner.reminders").waitForExistence(timeout: 8)
        let top = element(app, "day.line.today").frame.minY - lineInset
        app.swipeDown(velocity: .fast)
        sleep(4)
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'day.past.'"))
        let gaps = rows.allElementsBoundByIndex.map { abs($0.frame.minY - top) }
        XCTAssertLessThan(gaps.min() ?? .infinity, 1.5, "It ends on a day: \(gaps)")
        XCTAssertEqual(element(app, "hapticCount").label.split(separator: " ").last, "1")
        screenshot(app, "184 After a flick")

        // DV-07: the Today button is just above the + button, and goes back.
        let today = element(app, "day.todayButton"), add = element(app, "addHabit")
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        XCTAssertEqual(today.frame.midX, add.frame.midX, accuracy: 1)
        XCTAssertEqual(add.frame.minY - today.frame.maxY, 10, accuracy: 2)
        today.tap()
        XCTAssertTrue(today.waitForNonExistence(timeout: 5))
        XCTAssertTrue(element(app, "day.line.today").exists)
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
        pull(from: 0.5, to: 0.53, speed: 60)
        let tapped = count()
        screenshot(app, "150 Back on the Today line")
        XCTAssertEqual(tapped.last, 1, "Back on the Today line, then \(count())")
        pull(from: 0.4, to: 0.75)
        let day = count()
        // About 300 points over closed days, with a tick for every 28.
        XCTAssertGreaterThan(day[0], 7)
        XCTAssertLessThan(day[0], 15)
        XCTAssertEqual(day[1], 2, "It settles on an earlier day")
        element(app, "tab.habits").tap()
        sleep(2)
        XCTAssertEqual(count(), day, "Going back to today is silent")
        for view in ["Week", "Month", "Year"] {
            app.segmentedControls["habits.period"].firstMatch.buttons[view].tap()
            sleep(1)
            let before = count()
            pull(from: 0.4, to: 0.75)
            XCTAssertGreaterThan(count()[0], before[0], view)
            XCTAssertEqual(count()[1], day[1], view)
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

    /// The colour of the top bar at the left edge, beside the line under the heading.
    @MainActor
    private func topBarColour(_ app: XCUIApplication) throws -> (red: Int, green: Int, blue: Int) {
        let y = element(app, "habits.summary").frame.midY
        let image = app.screenshot().image
        let picture = try XCTUnwrap(image.cgImage?.cropping(to: CGRect(x: 6 * image.scale, y: y * image.scale, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]))
    }

    /// The app makes the sample wallpaper after it has started, which can take a while on a slow simulator.
    @MainActor
    private func waitForWallpaper(_ app: XCUIApplication) throws {
        for _ in 0..<30 {
            let colour = try topBarColour(app)
            if min(colour.red, colour.green, colour.blue) < 240 { break }
            sleep(1)
        }
        sleep(2)
    }

    /// NAV-08: the top bar has the frosting of a completed habit, with the accent matched to the wallpaper, also
    /// when the wallpaper changes while the bar is on the screen.
    @MainActor
    func testTopBarMatchesWallpaper() throws {
        for round in 1...5 {
            let app = launch(["-longHistory", "-darkWallpaper"])
            try waitForWallpaper(app)
            let colour = try topBarColour(app)
            if round == 1 { screenshot(app, "185 The top bar") }
            // The accent of this wallpaper is blue. Teal, the colour before it, has more green than that.
            XCTAssertGreaterThan(colour.blue, colour.green + 8, "Round \(round): \(colour)")
            app.terminate()
        }
    }

    /// BG-09, BG-10: the frosting of each level, and white text on Habits over a dark wallpaper.
    @MainActor
    func testDarkWallpaper() throws {
        let app = launch(["-longHistory", "-darkWallpaper"])
        try waitForWallpaper(app)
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
