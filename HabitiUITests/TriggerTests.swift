import XCTest

/// Shortcuts triggers (SET-06), and the changes made with them: swipes that open nothing (NAV-12), quiet
/// hours that keep their text (DV-11) and the Edit button (NAV-07).
final class TriggerTests: XCTestCase {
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

    /// iOS asks for permission when the first trigger is added, if it hasn't asked on this simulator before.
    @MainActor
    private func answerPermission() {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alert.waitForExistence(timeout: 4) { alert.buttons.element(boundBy: 0).tap() }
    }

    /// M4-57.
    @MainActor
    func testTriggers() throws {
        let app = launch(["-demoData"])
        element(app, "tab.settings").tap()
        let row = element(app, "settings.triggers")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(row.frame.minY, element(app, "settings.notifications").frame.minY)
        XCTAssertLessThan(row.frame.minY, element(app, "settings.calendar").frame.minY)
        row.tap()

        element(app, "triggers.add").tap()
        let read = element(app, "triggers.choose.Read")
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        screenshot(app, "130 Add trigger")
        read.tap()
        answerPermission()
        XCTAssertTrue(app.staticTexts["Habiti: Read completed"].waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "131 Habit trigger")
        element(app, "trigger.copy").tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 2))

        // Back goes to the list, not to Add trigger.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element(app, "trigger.Read").waitForExistence(timeout: 5))
        element(app, "triggers.add").tap()
        XCTAssertTrue(app.buttons["Percentage reached"].waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "triggers.choose.Read").exists, "No second trigger for the same habit")
        app.buttons["Percentage reached"].tap()
        element(app, "triggers.choose.25").tap()
        XCTAssertTrue(app.staticTexts["Habiti: Today reached 25%"].waitForExistence(timeout: 5))
        screenshot(app, "132 Percentage trigger")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element(app, "trigger.25").waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "133 Shortcuts triggers")

        element(app, "triggers.guide").tap()
        XCTAssertTrue(element(app, "guide.open").waitForExistence(timeout: 5))
        screenshot(app, "134 Trigger guide")
        app.navigationBars.buttons.firstMatch.tap()

        // Off, and then deleted.
        element(app, "trigger.Read").tap()
        let isOn = app.switches["trigger.on"].firstMatch
        XCTAssertTrue(isOn.waitForExistence(timeout: 5))
        isOn.switches.firstMatch.exists ? isOn.switches.firstMatch.tap() : isOn.tap()
        XCTAssertEqual(isOn.value as? String, "0")
        let delete = element(app, "trigger.delete")
        if !delete.isHittable { app.swipeUp() }
        delete.tap()
        XCTAssertTrue(element(app, "trigger.25").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "trigger.Read").exists)
    }

    /// A drag that starts in the middle of an element and moves sideways by a share of the screen's width.
    @MainActor
    private func swipe(_ app: XCUIApplication, from start: XCUIElement, by share: CGFloat, flick: Bool = false) {
        let from = start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: app.frame.width * share, dy: 0)),
                   withVelocity: XCUIGestureVelocity(flick ? 1500 : 500), thenHoldForDuration: flick ? 0 : 0.1)
        sleep(1)
    }

    /// The lowest quiet hours on the screen.
    @MainActor
    private func quietHours(_ app: XCUIApplication) throws -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'quiet hours'"))
        return try XCTUnwrap(all.allElementsBoundByIndex.last { $0.isHittable && $0.frame.maxY < app.frame.height - 110 })
    }

    /// TEMPORARY.
    @MainActor
    func testPaneTrials() throws {
        for number in 0...9 {
            let app = launch(["-demoData", "-paneTrial", "\(number)"])
            sleep(1)
            let quiet = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'quiet hours'")).allElementsBoundByIndex.map(\.isHittable)
            let row = element(app, "row.Walk").isHittable
            element(app, "tab.statistics").tap()
            sleep(1)
            let edit = element(app, "statistics.edit")
            print("TRIAL \(number) row \(row) quiet \(quiet.filter { $0 }.count)/\(quiet.count) edit \(edit.exists ? "\(edit.isHittable)" : "-")")
            if number == 0 { print(app.debugDescription) }
        }
    }

    /// M4-62: swipes that start on something that can be tapped, let go early and all the way.
    @MainActor
    func testSwipesOpenNothing() throws {
        let app = launch(["-demoData"])
        let habits = element(app, "tab.habits"), statistics = element(app, "tab.statistics"), settings = element(app, "tab.settings")

        // Quiet hours on Habits.
        let stretches = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'quiet hours'")).count
        let quiet = try quietHours(app)
        let below = quiet.frame
        swipe(app, from: quiet, by: -0.15)
        XCTAssertTrue(habits.isSelected)
        XCTAssertEqual(quiet.frame.height, below.height, accuracy: 1, "Opened by a swipe that was let go early")
        swipe(app, from: quiet, by: -0.4)
        XCTAssertTrue(settings.isSelected)
        habits.tap()
        sleep(1)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label ENDSWITH 'quiet hours'")).count, stretches)
        XCTAssertEqual(quiet.frame.height, below.height, accuracy: 1, "Opened by a swipe")

        // A habit card and the timeframe menu on Statistics.
        statistics.tap()
        let card = element(app, "card.Read")
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        for _ in 0..<4 where !card.isHittable || card.frame.maxY > app.frame.height - 110 { app.swipeUp(velocity: .slow) }
        for share in [-0.15, -0.4] {
            swipe(app, from: card, by: share)
            XCTAssertFalse(app.navigationBars["Read"].exists, "The card was opened by a swipe")
        }
        XCTAssertTrue(habits.isSelected)
        statistics.tap()
        sleep(1)
        XCTAssertTrue(card.exists, "The card was opened by a swipe")
        for _ in 0..<4 where !element(app, "statistics.timeframe").isHittable { app.swipeDown() }
        swipe(app, from: element(app, "statistics.timeframe"), by: -0.12)
        XCTAssertFalse(app.buttons["Last 7 days"].exists, "The menu was opened by a swipe")
        XCTAssertTrue(statistics.isSelected)
        // The menu is close to the left edge, too close for a quarter of the screen, so this one is a flick.
        swipe(app, from: element(app, "statistics.timeframe"), by: -0.18, flick: true)
        XCTAssertFalse(app.buttons["Last 7 days"].exists, "The menu was opened by a flick")
        XCTAssertTrue(habits.isSelected)

        // A row of Settings.
        settings.tap()
        sleep(1)
        for share in [0.15, 0.4] {
            swipe(app, from: element(app, "settings.logging"), by: share)
            XCTAssertFalse(app.navigationBars["Logging"].exists, "The page was opened by a swipe")
        }
        XCTAssertTrue(habits.isSelected)

        // Taps still work.
        settings.tap()
        sleep(1)
        element(app, "settings.logging").tap()
        XCTAssertTrue(app.navigationBars["Logging"].waitForExistence(timeout: 5))
        statistics.tap()
        sleep(1)
        element(app, "statistics.timeframe").tap()
        XCTAssertTrue(app.buttons["Last 7 days"].waitForExistence(timeout: 5))
    }

    /// M4-62: the case that Luke reported.
    @MainActor
    func testSwipeOnNotDueToday() throws {
        continueAfterFailure = true
        let app = launch(["-demoData", "-notDueHabit"])
        let label = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Not due today'")).firstMatch
        // The list ends there, so it is just above the bar.
        for _ in 0..<10 where !(label.exists && label.isHittable) { app.swipeUp() }
        // Opening it at the end of the list moves its title up by the height of a row. The row itself can't be
        // used: iOS still reports it while the group is closed.
        let closed = label.frame.minY
        func isOpen() -> Bool { label.frame.minY < closed - 30 }
        func tap(opens: Bool, _ when: String) {
            label.tap()
            sleep(1)
            screenshot(app, "137 Not due today, \(when)")
            XCTAssertEqual(isOpen(), opens, when)
        }
        tap(opens: true, "a tap opens it")
        tap(opens: false, "another closes it")
        swipe(app, from: label, by: -0.15)
        XCTAssertFalse(isOpen(), "Opened by a swipe that was let go early")
        tap(opens: true, "a tap after a swipe")
        tap(opens: false, "and another")
        swipe(app, from: label, by: -0.4)
        XCTAssertTrue(element(app, "tab.settings").isSelected)
        element(app, "tab.habits").tap()
        sleep(1)
        XCTAssertFalse(isOpen(), "Opened by a swipe")
        tap(opens: true, "a tap after changing screen")
    }

    /// M4-65.
    @MainActor
    func testOpenedQuietHoursKeepTheirText() throws {
        let app = launch(["-demoData"])
        let quiet = try quietHours(app)
        let label = quiet.label
        let count = app.buttons.matching(NSPredicate(format: "label == %@", label)).count
        let height = quiet.frame.height
        quiet.tap()
        sleep(1)
        screenshot(app, "135 Quiet hours opened")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", label)).count, count, "The text is still there")
        XCTAssertLessThan(quiet.frame.height, height, "It has opened")
        quiet.tap()
        sleep(1)
        XCTAssertEqual(quiet.frame.height, height, accuracy: 1, "It has closed")
    }

    /// M4-64.
    @MainActor
    func testEditIsLevelWithTheHeading() throws {
        let app = launch(["-demoData"])
        element(app, "tab.statistics").tap()
        let edit = element(app, "statistics.edit")
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        sleep(1)
        screenshot(app, "136 Edit button")
        // The middle of the capitals is within 2 points of the middle of the line of text.
        XCTAssertEqual(edit.frame.midY, element(app, "statistics.header").frame.midY, accuracy: 2)
    }
}
