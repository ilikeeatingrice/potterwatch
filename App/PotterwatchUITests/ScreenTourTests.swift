import XCTest

/// Plan 06: a walk through the four screens that keeps screenshots, for the motion check and the
/// text-size pass. It runs only when asked (`TEST_RUNNER_PW_TOUR=1 xcodebuild test ...`), with
/// whatever shows the simulator's app has: add one with the `potterwatch` tool first.
/// The screenshots are attachments of the test result; `xcresulttool` exports them.
final class ScreenTourTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTourOfTheFourScreens() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["PW_TOUR"] != nil,
            "The tour runs only with TEST_RUNNER_PW_TOUR=1.")
        let app = XCUIApplication()
        // Added by plan 06's session: launch arguments for the tour, for example
        // TEST_RUNNER_PW_TOUR_ARGS="-simulateFreeSpaceGB 4".
        if let extra = ProcessInfo.processInfo.environment["PW_TOUR_ARGS"] {
            app.launchArguments += extra.split(separator: " ").map(String.init)
        }
        app.launch()
        XCTAssertTrue(app.buttons["tab.shows"].waitForExistence(timeout: 15))
        settle()
        snap("1-home")

        // Shows: three quick shots while the tiles rise, then the still screen.
        app.buttons["tab.shows"].tap()
        burst("2-shows")
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'show-'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        settle()
        snap("2-shows")

        // One show: the rows rise one after another.
        tile.tap()
        burst("3-show")
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play '")).firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        settle()
        snap("3-show")

        // Play: the row's bars move; two shots 0.3 s apart catch them at different heights.
        play.tap()
        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        sleep(3)
        snap("4-show-playing-a")
        Thread.sleep(forTimeInterval: 0.3)
        snap("4-show-playing-b")

        // Player: the cover drifts; shots 3.5 s apart catch it at its lowest and highest.
        open.tap()
        XCTAssertTrue(app.buttons["player.close"].waitForExistence(timeout: 10))
        burst("5-player")
        settle()
        snap("5-player-a")
        Thread.sleep(forTimeInterval: 3.5)
        snap("5-player-b")

        // Hold the speed button for two seconds (the screen recording shows it shrink), then
        // back to Home with the episode playing.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playback speed'")).firstMatch
            .press(forDuration: 2)
        app.buttons["player.close"].tap()
        app.buttons["tab.home"].tap()
        settle()
        snap("6-home-playing")
        app.buttons["miniPlayer.playPause"].tap()

        // Added by plan 06's session: plan 05's screens call the same hooks. Settings rises in
        // its three groups; the add sheet is the last screen.
        app.buttons["home.settings"].tap()
        XCTAssertTrue(app.buttons["settings.done"].waitForExistence(timeout: 10))
        burst("7-settings")
        settle()
        snap("7-settings")
        app.buttons["settings.done"].tap()
        let closed = expectation(
            for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["settings.done"])
        wait(for: [closed], timeout: 10)
        app.buttons["tab.shows"].tap()
        // The Shows tab still shows the show opened above.
        let back = app.buttons.matching(NSPredicate(format: "label ==[c] 'Back to Shows'")).firstMatch
        if back.waitForExistence(timeout: 3) { back.tap() }
        let add = app.buttons["shows.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        XCTAssertTrue(app.buttons["addShow.close"].waitForExistence(timeout: 10))
        burst("8-add")
        settle()
        snap("8-add")
        app.buttons["addShow.close"].tap()
    }

    /// Waits until every entrance motion has ended (the last row starts at 0.54 s and takes
    /// 0.6 s; lines take 1 s).
    private func settle() {
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Three screenshots as fast as the simulator allows, right after a screen opens.
    @MainActor
    private func burst(_ name: String) {
        for shot in ["0", "1", "2"] {
            snap("\(name)-burst-\(shot)")
        }
    }

    @MainActor
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
