import XCTest

/// Task 10: the fold on Home (design 7.1) and the History screen (design 7.8).
///
/// The UI test world (`-uiTestWorld`) has one show with two silent episodes. `-uiTestContinue <n>`
/// adds n episodes in Continue listening ("Continue episode 1" is the most recently played, so it
/// is the large panel; the rest are rows). `-uiTestHistory` adds listened episodes today, yesterday,
/// five days ago, and one last played 61 days ago (in History, not in Continue listening).
///
/// Every test keeps named screenshots. Run with `TEST_RUNNER_PW_TEXT_SIZE=<size category>` to
/// launch at another text size (for example `UICTContentSizeCategoryXXXL`); the
/// assertions that only hold at the default size are skipped then.
final class ContinueAndHistoryTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Home: the fold

    @MainActor
    func testTwoStartedShowOnePanelAndOneRow() throws {
        let app = launch(["-uiTestContinue", "2"])
        XCTAssertTrue(app.buttons["Play Continue episode 1"].waitForExistence(timeout: 10))
        settle()
        snapshot("home-2started")
        if isDefaultSize {
            XCTAssertEqual(resumeRows(app).count, 1)
            XCTAssertTrue(app.buttons["Resume Continue episode 2"].exists)
        }
        XCTAssertFalse(app.buttons["home.showAll"].exists)
    }

    @MainActor
    func testFourStartedShowPanelAndThreeRowsWithoutTheLine() throws {
        let app = launch(["-uiTestContinue", "4"])
        XCTAssertTrue(app.buttons["Play Continue episode 1"].waitForExistence(timeout: 10))
        settle()
        snapshot("home-4started")
        if isDefaultSize {
            XCTAssertEqual(resumeRows(app).count, 3)
        }
        XCTAssertFalse(app.buttons["home.showAll"].exists)
    }

    @MainActor
    func testTwentyStartedFoldOpensAndClosesAndStartsClosed() throws {
        let app = launch(["-uiTestContinue", "20"])
        XCTAssertTrue(app.buttons["Play Continue episode 1"].waitForExistence(timeout: 10))
        settle()

        // Closed: the panel, 3 rows, the line, then New.
        let line = app.buttons["home.showAll"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertEqual(line.label, "Show all 20")
        XCTAssertGreaterThanOrEqual(line.frame.height, 43.5)
        snapshot("home-20-closed")
        if isDefaultSize {
            XCTAssertEqual(resumeRows(app).count, 3)
            // The owner's complaint: "New" was pushed far down. Now it is on the first screen,
            // above the mini bar.
            let heading = newHeading(app)
            XCTAssertTrue(heading.exists, "The New heading is not on the first screen")
            XCTAssertTrue(heading.isHittable)
            let bar = app.descendants(matching: .any).matching(identifier: "miniPlayer").firstMatch
            XCTAssertTrue(bar.exists)
            XCTAssertLessThanOrEqual(heading.frame.maxY, bar.frame.minY)
        }

        // Open: more rows appear in place, the 19th can be reached, and the line, now after
        // the last row, says "Show fewer".
        line.tap()
        XCTAssertTrue(app.buttons["Resume Continue episode 6"].waitForExistence(timeout: 5))
        settle()
        snapshot("home-20-open")
        let last = app.buttons["Resume Continue episode 20"]
        scroll(app, until: last)
        XCTAssertTrue(last.exists, "The 19th row can not be reached")
        scroll(app, until: line)
        XCTAssertTrue(line.isHittable)
        XCTAssertEqual(line.label, "Show fewer")
        XCTAssertGreaterThanOrEqual(line.frame.height, 43.5)
        snapshot("home-20-open-end")
        Thread.sleep(forTimeInterval: 2)
        snapshot("home-20-open-end-later")

        // Close again: 3 rows.
        line.tap()
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        settle()
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        XCTAssertEqual(line.label, "Show all 20")
        if isDefaultSize {
            XCTAssertEqual(resumeRows(app).count, 3)
        }

        // Open it once more and quit: the next launch starts closed.
        line.tap()
        XCTAssertTrue(app.buttons["Resume Continue episode 6"].waitForExistence(timeout: 5))
        app.terminate()
        let again = launch(["-uiTestContinue", "20"], reset: false)
        let lineAgain = again.buttons["home.showAll"]
        XCTAssertTrue(lineAgain.waitForExistence(timeout: 10))
        XCTAssertEqual(lineAgain.label, "Show all 20")
        settle()
        snapshot("home-20-relaunched")
        if isDefaultSize {
            XCTAssertEqual(resumeRows(again).count, 3)
        }
    }

    /// The fold survives a trip to Shows and back (HomeView is swapped out there).
    @MainActor
    func testFoldStaysOpenWhenSwitchingTabs() throws {
        let app = launch(["-uiTestContinue", "6"])
        let line = app.buttons["home.showAll"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertEqual(line.label, "Show all 6")
        line.tap()
        let fifth = app.buttons["Resume Continue episode 5"]
        scroll(app, until: fifth)
        XCTAssertTrue(fifth.exists)
        app.buttons["tab.shows"].tap()
        XCTAssertTrue(app.buttons["show-0123456789ab"].waitForExistence(timeout: 10))
        app.buttons["tab.home"].tap()
        // Still open: the rows are there, and the line, after them, says "Show fewer".
        XCTAssertTrue(app.buttons["Play Continue episode 1"].waitForExistence(timeout: 10))
        scroll(app, until: line)
        XCTAssertEqual(line.label, "Show fewer")
    }

    // MARK: History

    @MainActor
    func testHistoryListsDaysNewestFirstAndDoneCloses() throws {
        let app = launch(["-uiTestHistory"])
        let history = app.buttons["home.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        XCTAssertEqual(history.label, "History")
        XCTAssertGreaterThanOrEqual(history.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(history.frame.height, 43.5)
        settle()
        snapshot("home-history-button")

        history.tap()
        let calendar = Calendar.current
        let now = Date()
        let fiveDays = heading(calendar.date(byAdding: .day, value: -5, to: now)!, now: now)
        let sixtyOne = heading(calendar.date(byAdding: .day, value: -61, to: now)!, now: now)

        let today = headingText(app, "Today")
        XCTAssertTrue(today.waitForExistence(timeout: 10))
        let yesterday = headingText(app, "Yesterday")
        XCTAssertTrue(yesterday.waitForExistence(timeout: 5))
        let third = headingText(app, fiveDays)
        scroll(app, until: third)
        XCTAssertTrue(third.exists, "No heading \(fiveDays)")
        settle()
        snapshot("history")

        // Top to bottom: Today, Yesterday, the third day.
        XCTAssertLessThan(today.frame.minY, yesterday.frame.minY)
        XCTAssertLessThan(yesterday.frame.minY, third.frame.minY)
        // The count beside Today, and a finished row.
        let count = app.staticTexts.matching(NSPredicate(format: "label == '2 episodes'")).firstMatch
        XCTAssertTrue(count.exists)
        XCTAssertGreaterThan(count.frame.minX, today.frame.maxX)
        XCTAssertLessThan(abs(count.frame.midY - today.frame.midY), 12)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS 'Played'")).firstMatch.exists)

        // The 61-day-old episode, under its own date.
        let sixtyOneHeading = headingText(app, sixtyOne)
        let oldRow = element(app, "history-hist-61d")
        scroll(app, until: oldRow)
        XCTAssertTrue(sixtyOneHeading.exists, "No heading \(sixtyOne)")
        XCTAssertTrue(oldRow.exists)
        XCTAssertLessThan(sixtyOneHeading.frame.minY, oldRow.frame.minY)
        snapshot("history-end")

        // Done closes it. The 61-day-old episode is not in Continue listening.
        app.buttons["history.done"].tap()
        XCTAssertTrue(app.buttons["home.history"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Resume Five days ago"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Resume Sixty-one days ago"].exists)
        XCTAssertFalse(app.buttons["Play Sixty-one days ago"].exists)
        settle()
        snapshot("home-after-history")
    }

    @MainActor
    func testPlayingAFinishedEpisodeFromHistoryStartsFromTheStart() throws {
        let app = launch(["-uiTestHistory"])
        let history = app.buttons["home.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let play = app.buttons["Play Today finished"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        settle()
        play.tap()

        // The row stayed on the list, now with a pause button.
        let pause = app.buttons["Pause Today finished"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "history-hist-today-2").exists)
        settle()
        snapshot("history-playing")

        app.buttons["history.done"].tap()
        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let elapsed = app.staticTexts["player.elapsed"]
        XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
        XCTAssertTrue(elapsed.label.hasPrefix("0:0"), "The player starts at \(elapsed.label)")
        snapshot("history-player")
    }

    @MainActor
    func testHistoryWithNothingListenedSaysSo() throws {
        let app = launch()
        let history = app.buttons["home.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let empty = app.staticTexts["history.empty"]
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        XCTAssertEqual(empty.label, "Nothing listened to yet.")
        settle()
        snapshot("history-empty")
        app.buttons["history.done"].tap()
        XCTAssertTrue(app.buttons["home.history"].waitForExistence(timeout: 10))
    }

    // MARK: Helpers

    /// True when no other text size was asked for with `PW_TEXT_SIZE`.
    private var isDefaultSize: Bool { textSize == nil }

    private var textSize: String? {
        let value = ProcessInfo.processInfo.environment["PW_TEXT_SIZE"]
        return value?.isEmpty == false ? value : nil
    }

    @MainActor
    private func launch(_ extra: [String] = [], reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-uiTestWorld"] + (reset ? ["-uiTestReset"] : []) + extra
        if let textSize {
            arguments += ["-UIPreferredContentSizeCategoryName", textSize]
        }
        app.launchArguments = arguments
        app.launch()
        return app
    }

    /// The Continue rows: their play buttons read "Resume <title>".
    @MainActor
    private func resumeRows(_ app: XCUIApplication) -> [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Resume '")).allElementsBoundByIndex
    }

    @MainActor
    private func newHeading(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label ==[c] 'New'")).firstMatch
    }

    @MainActor
    private func headingText(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", text)).firstMatch
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// `Tue, Dec 1`, or `Tue, Dec 1, 2025` for another year: the heading History gives a day.
    private func heading(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = sameYear ? "EEE, MMM d" : "EEE, MMM d, yyyy"
        return formatter.string(from: date)
    }

    /// Swipes up until `target` exists and is on the screen (the rows are lazy).
    @MainActor
    private func scroll(_ app: XCUIApplication, until target: XCUIElement, limit: Int = 14) {
        var tries = 0
        while !(target.exists && target.isHittable) && tries < limit {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        settle()
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 5) -> Bool {
        let reached = expectation(
            for: NSPredicate(format: "label == %@", label), evaluatedWith: element)
        return XCTWaiter().wait(for: [reached], timeout: timeout) == .completed
    }

    /// Lets the rows' entrance motion and a scroll end before a screenshot.
    private func settle() {
        Thread.sleep(forTimeInterval: 1.2)
    }

    @MainActor
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
