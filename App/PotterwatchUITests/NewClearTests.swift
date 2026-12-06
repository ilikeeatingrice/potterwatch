import XCTest

/// Task 10b: clearing New (design 7.1, mockup `NewClear.dc.html`). "Clear all" in the New
/// heading, a swipe on one row, and the long-press entry "Clear from New".
///
/// The UI test world (`-uiTestWorld`) has one show; "Silent episode two" is its one New episode.
/// `-uiTestNew <n>` adds "New episode 1" ... "n" to New (number 1 newest).
///
/// Every test keeps named screenshots. Run with `TEST_RUNNER_PW_TEXT_SIZE=<size category>` to
/// launch at another text size (for example `UICTContentSizeCategoryXXXL`).
final class NewClearTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testClearAllEmptiesNew() throws {
        let app = launch(["-uiTestNew", "2"])
        let button = app.buttons["home.clearAllNew"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertTrue(newHeading(app).exists)
        XCTAssertTrue(app.staticTexts["3 episodes"].exists)
        XCTAssertTrue(app.staticTexts["New episode 1"].exists)
        XCTAssertEqual(button.label, "Clear all new episodes")
        XCTAssertTrue(button.isHittable)
        XCTAssertGreaterThanOrEqual(button.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(button.frame.height, 43.5)
        settle()
        snapshot("new-heading")

        button.tap()
        // No confirmation: the list is empty at once.
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(app.sheets.firstMatch.exists)
        XCTAssertTrue(waitForGone(button))
        XCTAssertFalse(newHeading(app).exists)
        for title in ["New episode 1", "New episode 2", "Silent episode two"] {
            XCTAssertFalse(app.staticTexts[title].exists, "\(title) is still in New")
        }
        settle()
        snapshot("new-cleared")

        // It does not come back.
        app.terminate()
        let again = launch(["-uiTestNew", "2"], reset: false)
        XCTAssertTrue(again.buttons["home.settings"].waitForExistence(timeout: 10))
        settle()
        XCTAssertFalse(newHeading(again).exists)
        XCTAssertFalse(again.buttons["home.clearAllNew"].exists)
        XCTAssertFalse(again.staticTexts["New episode 1"].exists)
        snapshot("new-cleared-relaunched")
    }

    @MainActor
    func testSwipeClearsOneRow() throws {
        let app = launch(["-uiTestNew", "2"])
        let first = app.staticTexts["New episode 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["3 episodes"].exists)
        settle()

        first.swipeLeft(velocity: .slow)
        let clear = app.buttons["Clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        settle()
        snapshot("new-row-swiped")

        clear.tap()
        XCTAssertTrue(waitForGone(first))
        XCTAssertTrue(app.staticTexts["New episode 2"].exists)
        XCTAssertTrue(app.staticTexts["Silent episode two"].exists)
        XCTAssertTrue(app.staticTexts["2 episodes"].waitForExistence(timeout: 5))
        settle()
        snapshot("new-row-cleared")
    }

    @MainActor
    func testAClearedEpisodeIsStillInItsShowUnplayed() throws {
        let app = launch()
        let row = app.staticTexts["Silent episode two"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        settle()
        row.swipeLeft(velocity: .slow)
        let clear = app.buttons["Clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        XCTAssertTrue(waitForGone(row))
        XCTAssertFalse(newHeading(app).exists)

        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let inShow = app.staticTexts["Silent episode two"]
        XCTAssertTrue(inShow.waitForExistence(timeout: 10))
        settle()
        snapshot("cleared-in-show")

        // Unplayed: the long-press menu offers "Mark as played", not "Mark as unplayed".
        inShow.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Mark as played"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Mark as unplayed"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.7)).tap()
        XCTAssertTrue(waitForGone(app.buttons["Mark as played"]))

        // "Unplayed only" still lists it.
        app.buttons["Unplayed only"].tap()
        XCTAssertTrue(app.staticTexts["show.hidden"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Silent episode two"].exists)
    }

    @MainActor
    func testTheLongPressMenuClearsFromNew() throws {
        let app = launch(["-uiTestNew", "1"])
        let row = app.staticTexts["New episode 1"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        settle()
        row.press(forDuration: 1.0)
        let clear = app.buttons["Clear from New"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        snapshot("new-row-menu")

        clear.tap()
        XCTAssertTrue(waitForGone(row))
        XCTAssertTrue(app.staticTexts["Silent episode two"].exists)
        XCTAssertTrue(app.staticTexts["1 episode"].waitForExistence(timeout: 5))
        settle()
        snapshot("new-row-menu-cleared")
    }

    // MARK: Helpers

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

    @MainActor
    private func newHeading(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label ==[c] 'New'")).firstMatch
    }

    @MainActor
    private func waitForGone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        element.waitForNonExistence(timeout: timeout)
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
