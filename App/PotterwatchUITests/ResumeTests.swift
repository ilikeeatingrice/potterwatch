import XCTest

/// Design 12.3: "start an episode, leave, come back, resume at the same second".
/// Runs in the UI test world (`-uiTestWorld`): one show, two silent episodes, no network.
final class ResumeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testResumesAtTheSameSecondAfterLeavingAndAfterARelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset"]
        app.launch()

        // Start an episode from its show.
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let play = app.buttons["Play Silent episode one"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()

        // Let it play a few seconds, then pause from the full player.
        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let elapsed = app.staticTexts["player.elapsed"]
        XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
        let started = NSPredicate(format: "label != '0:00' AND label != '0:01' AND label != '0:02'")
        expectation(for: started, evaluatedWith: elapsed)
        waitForExpectations(timeout: 15)
        app.buttons["player.playPause"].tap()
        let saved = elapsed.label
        XCTAssertNotEqual(saved, "0:00")

        // Leave: send the app to the background, then bring it back.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
        XCTAssertEqual(elapsed.label, saved)

        // Leave for good: quit and launch again (no reset). The player reopens paused at the
        // same second.
        app.terminate()
        app.launchArguments = ["-uiTestWorld"]
        app.launch()
        let reopen = app.buttons["miniPlayer.open"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 10))
        reopen.tap()
        let again = app.staticTexts["player.elapsed"]
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        XCTAssertEqual(again.label, saved)

        // And it plays on from there.
        app.buttons["player.playPause"].tap()
        let moved = NSPredicate(format: "label != %@", saved)
        expectation(for: moved, evaluatedWith: again)
        waitForExpectations(timeout: 10)
    }
}
