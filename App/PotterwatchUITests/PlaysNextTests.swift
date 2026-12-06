import XCTest

/// Plays next always goes from older to newer (design 7.5). The UI test world has one show,
/// drawn newest first: "Silent episode two" (3 Dec) on top, "Silent episode one" (26 Nov) below.
final class PlaysNextTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func openTheShow() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset"]
        app.launch()
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        return app
    }

    @MainActor
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testTheNewerEpisodeAboveIsLabelledPlaysNext() throws {
        let app = openTheShow()
        let play = app.buttons["Play Silent episode one"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()

        let label = app.staticTexts["PLAYS NEXT"].firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        let two = app.staticTexts["Silent episode two"].firstMatch
        let one = app.staticTexts["Silent episode one"].firstMatch
        XCTAssertTrue(two.exists)
        XCTAssertTrue(one.exists)
        // The label sits in the row above the playing one: over "two", which is over "one".
        XCTAssertLessThan(label.frame.minY, two.frame.minY)
        XCTAssertLessThan(two.frame.minY, one.frame.minY)
        XCTAssertLessThan(two.frame.minY - label.frame.maxY, 20)
        snapshot("plays next above")

        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        XCTAssertTrue(app.staticTexts["player.elapsed"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["PLAYS NEXT"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Silent episode two"].firstMatch.exists)
        snapshot("player with plays next")
    }

    @MainActor
    func testTheNewestEpisodeHasNothingNext() throws {
        let app = openTheShow()
        let play = app.buttons["Play Silent episode two"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["PLAYS NEXT"].firstMatch.exists)
        open.tap()
        XCTAssertTrue(app.staticTexts["player.elapsed"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["PLAYS NEXT"].firstMatch.exists)
        snapshot("player with nothing next")
    }
}
