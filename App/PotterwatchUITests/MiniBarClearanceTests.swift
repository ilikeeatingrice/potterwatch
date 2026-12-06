import XCTest

/// The mini player bar never covers the end of a screen (owner, build 7): with something
/// playing, the last content of Shows (the note about the agent), One show (the last episode
/// row) and Home (the last row) scrolls fully clear of the bar, with the same gap under it as
/// there is above the tab bar when nothing is playing.
///
/// The UI test world has one show with two episodes, which fits on the screen at the default
/// text size, so these tests launch at the largest accessibility text size: then the screens
/// scroll, and "scrolled to the end" puts the last content right at the bottom edge. Each test
/// checks that the screen does scroll, so a pass means something.
final class MiniBarClearanceTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testShowsNoteScrollsClearOfTheMiniBar() throws {
        let app = launch()
        app.buttons["tab.shows"].tap()
        let note = element(app, "shows.note")
        XCTAssertTrue(note.waitForExistence(timeout: 10))

        // Nothing playing: the gap between the note and the tab bar at the end of the scroll.
        scrollToEnd(app)
        let tabBar = element(app, "tabBar")
        let gapWithoutBar = tabBar.frame.minY - note.frame.maxY
        snapshot("shows-noBar")
        XCTAssertLessThan(gapWithoutBar, 60, "Shows must scroll for this test to mean anything")

        // Play an episode of the show, then come back to Shows.
        startPlaying(app)
        let back = backButton(app)
        scrollToTop(app)
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 10))

        scrollToEnd(app)
        let bar = element(app, "miniPlayer")
        XCTAssertTrue(bar.exists)
        snapshot("shows-withBar")
        XCTAssertLessThanOrEqual(
            note.frame.maxY, bar.frame.minY,
            "The note ends at \(note.frame.maxY), under the mini bar's top at \(bar.frame.minY)")
        XCTAssertEqual(
            bar.frame.minY - note.frame.maxY, gapWithoutBar, accuracy: 1,
            "The gap above the mini bar should match the gap above the tab bar without it")
    }

    @MainActor
    func testOneShowLastRowScrollsClearOfTheMiniBar() throws {
        let app = launch()
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        // Newest first: "Silent episode one" is the last row. The rows are lazy, so scroll first.
        XCTAssertTrue(backButton(app).waitForExistence(timeout: 10))
        scrollToEnd(app)
        let lastRow = element(app, "episode-silent-1")
        XCTAssertTrue(lastRow.waitForExistence(timeout: 10))
        let tabBar = element(app, "tabBar")
        let gapWithoutBar = tabBar.frame.minY - lastRow.frame.maxY
        snapshot("show-noBar")
        XCTAssertLessThan(gapWithoutBar, 60, "One show must scroll for this test to mean anything")

        let play = app.buttons["Play Silent episode one"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap()
        let bar = element(app, "miniPlayer")
        XCTAssertTrue(bar.waitForExistence(timeout: 10))

        scrollToEnd(app)
        snapshot("show-withBar")
        XCTAssertLessThanOrEqual(
            lastRow.frame.maxY, bar.frame.minY,
            "The last row ends at \(lastRow.frame.maxY), under the mini bar's top at \(bar.frame.minY)")
        XCTAssertEqual(
            bar.frame.minY - lastRow.frame.maxY, gapWithoutBar, accuracy: 1,
            "The gap above the mini bar should match the gap above the tab bar without it")
    }

    /// Home sits outside the navigation stack. Without the bar its one New row does not fill
    /// the screen; with something playing the large panel joins it and Home scrolls, and its
    /// last row (the last cell of its list) still ends above the bar.
    @MainActor
    func testHomeLastRowScrollsClearOfTheMiniBar() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["download-silent-2"].waitForExistence(timeout: 10))
        app.buttons["tab.shows"].tap()
        startPlaying(app)
        app.buttons["tab.home"].tap()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10))

        scrollToEnd(app)
        let bar = element(app, "miniPlayer")
        XCTAssertTrue(bar.exists)
        let last = lastCell(list)
        snapshot("home-withBar")
        let gap = bar.frame.minY - last.frame.maxY
        XCTAssertLessThan(gap, 60, "Home must scroll for this test to mean anything")
        XCTAssertLessThanOrEqual(
            last.frame.maxY, bar.frame.minY,
            "The last row ends at \(last.frame.maxY), under the mini bar's top at \(bar.frame.minY)")
    }

    // MARK: Helpers

    /// The lowest cell of a list on the screen.
    @MainActor
    private func lastCell(_ list: XCUIElement) -> XCUIElement {
        let cells = list.cells.allElementsBoundByIndex
        return cells.max { $0.frame.maxY < $1.frame.maxY } ?? list
    }

    /// The UI test world at a larger text size, so that Shows and One show scroll.
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTestWorld", "-uiTestReset",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        return app
    }

    /// From Shows: open the show and play "Silent episode one". Ends on One show.
    @MainActor
    private func startPlaying(_ app: XCUIApplication) {
        scrollToTop(app)
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        XCTAssertTrue(backButton(app).waitForExistence(timeout: 10))
        scrollToEnd(app)
        let play = app.buttons["Play Silent episode one"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        XCTAssertTrue(element(app, "miniPlayer").waitForExistence(timeout: 10))
    }

    /// The back button's label reads in capitals, so match it in any case.
    @MainActor
    private func backButton(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label ==[c] 'Back to Shows'")).firstMatch
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func scrollToEnd(_ app: XCUIApplication) {
        for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        settle()
    }

    @MainActor
    private func scrollToTop(_ app: XCUIApplication) {
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        settle()
    }

    /// Lets the scroll come to rest and the rows' entrance motion end.
    private func settle() {
        Thread.sleep(forTimeInterval: 1.5)
    }

    @MainActor
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
