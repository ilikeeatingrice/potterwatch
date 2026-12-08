import XCTest

/// The README screenshots: a walk through Home, Shows, one show, the player and History with the
/// demo library (`-uiTestDemo`, six invented shows). It runs only when asked
/// (`TEST_RUNNER_PW_DEMO=1 xcodebuild test ... -only-testing:PotterwatchUITests/DemoScreenshotsTests`).
/// The screenshots are attachments of the test result; `xcresulttool` exports them.
final class DemoScreenshotsTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testDemoScreens() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["PW_DEMO"] != nil,
            "The demo screenshots run only with TEST_RUNNER_PW_DEMO=1.")
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset", "-uiTestDemo"]
        // The status bar is set to 9:41 (`simctl status_bar`); a time zone where it is about
        // nine o'clock now makes the app's own times agree with it.
        app.launchEnvironment["TZ"] = Self.zoneWhereItIsAboutNine(now: Date())
        app.launch()

        let resume = app.buttons["Play Ice that burns"]
        XCTAssertTrue(resume.waitForExistence(timeout: 15))
        settle()
        snap("home")

        app.buttons["tab.shows"].tap()
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS 'The Lantern Archive'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        settle()
        snap("shows")

        tile.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play '")).firstMatch
            .waitForExistence(timeout: 15))
        settle()
        snap("show")

        app.buttons["tab.home"].tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        resume.tap()
        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        sleep(2)
        open.tap()
        XCTAssertTrue(app.buttons["player.close"].waitForExistence(timeout: 10))
        settle()
        snap("player")

        app.buttons["player.close"].tap()
        let history = app.buttons["home.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        settle()
        snap("history")
    }

    /// A whole-hour zone where the clock now reads 9:xx (8:xx after 9:41 would be passed).
    static func zoneWhereItIsAboutNine(now: Date) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "GMT")!
        let hour = utc.component(.hour, from: now)
        let target = utc.component(.minute, from: now) > 41 ? 8 : 9
        var offset = target - hour
        if offset < -12 { offset += 24 }
        if offset > 14 { offset -= 24 }
        // The Etc zones count the other way: Etc/GMT-3 is three hours ahead of GMT.
        return offset == 0 ? "Etc/GMT" : "Etc/GMT\(offset > 0 ? "-" : "+")\(abs(offset))"
    }

    /// Waits until every entrance motion has ended.
    private func settle() {
        Thread.sleep(forTimeInterval: 2)
    }

    @MainActor
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
