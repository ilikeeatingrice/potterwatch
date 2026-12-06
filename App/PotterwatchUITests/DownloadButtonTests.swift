import XCTest

/// Task 09, downloads on demand: the download button on every episode row (design 7.6). Runs in
/// the UI test world (`-uiTestWorld`): one show, "Silent episode two" (guid `silent-2`, newest,
/// on Home under New) and "Silent episode one" (`silent-1`). Its test downloader copies a local
/// silent file into place after `-uiTestDownloadSeconds` (default 1.5 s).
///
/// Each screen goes not saved → tap → saving → saved → tap → "Remove download" → not saved,
/// with a screenshot of each state named `<screen>-<state>`.
final class DownloadButtonTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: The three states on each screen

    @MainActor
    func testHomeNewRowSavesAndRemovesWithoutPlaying() throws {
        let app = launch(["-uiTestDownloadSeconds", "4"])
        let button = app.buttons["download-silent-2"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        cycle(app, button, screen: "home-new")
        // The button's taps never started the episode the row plays.
        XCTAssertFalse(app.buttons["miniPlayer.open"].exists)
    }

    @MainActor
    func testOneShowRowSavesAndRemoves() throws {
        let app = launch(["-uiTestDownloadSeconds", "4"])
        openTheShow(app)
        let button = app.buttons["download-silent-1"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        cycle(app, button, screen: "show")
        XCTAssertFalse(app.buttons["miniPlayer.open"].exists)
    }

    @MainActor
    func testPlayerSavesAndRemoves() throws {
        let app = launch(["-uiTestDownloadSeconds", "4"])
        openTheShow(app)
        let play = app.buttons["Play Silent episode one"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        XCTAssertTrue(app.staticTexts["player.elapsed"].waitForExistence(timeout: 10))
        app.buttons["player.playPause"].tap()
        let button = app.buttons["player.download"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        cycle(app, button, screen: "player")
    }

    /// The large panel holds the playing episode (two); the Continue row below it holds one,
    /// played to the middle first.
    @MainActor
    func testHomeHeroAndContinueRowSaveAndRemove() throws {
        let app = launch(["-uiTestDownloadSeconds", "4"])
        openTheShow(app)
        // Episode one to the middle, so it is in Continue listening.
        app.buttons["Play Silent episode one"].tap()
        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        XCTAssertTrue(app.staticTexts["player.elapsed"].waitForExistence(timeout: 10))
        app.buttons["player.playPause"].tap()
        let scrubber = app.otherElements["Position"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 5))
        scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["player.close"].tap()
        // Episode two plays and paused: the panel.
        let playTwo = app.buttons["Play Silent episode two"]
        XCTAssertTrue(playTwo.waitForExistence(timeout: 10))
        playTwo.tap()
        let pause = app.buttons["miniPlayer.playPause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        pause.tap()
        app.buttons["tab.home"].tap()

        let hero = app.buttons["download-silent-2"]
        XCTAssertTrue(hero.waitForExistence(timeout: 10))
        let resume = app.buttons["Resume Silent episode one"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        let row = app.buttons["download-silent-1"]
        XCTAssertTrue(row.exists)
        // The panel's button sits above the Continue row's.
        XCTAssertLessThan(hero.frame.maxY, row.frame.minY)
        cycle(app, hero, screen: "home-hero")
        cycle(app, row, screen: "home-continue")
    }

    // MARK: Stopping, Wi-Fi, room

    @MainActor
    func testAHeldDownloadShowsSavingAndStopsOnTap() throws {
        let app = launch(["-uiTestDownloadSeconds", "600"])
        openTheShow(app)
        let button = app.buttons["download-silent-1"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        wait(button, value: "saving")
        XCTAssertEqual(button.label, "Stop saving")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(button.value as? String, "saving")
        snapshot("show-saving-held")
        button.tap()
        wait(button, value: "not saved")
        XCTAssertEqual(button.label, "Save to phone")
        snapshot("show-stopped")
    }

    @MainActor
    func testWithoutWiFiTheRowSaysItWaits() throws {
        let app = launch(["-simulateNoWiFi", "-uiTestDownloadSeconds", "600"])
        let homeButton = app.buttons["download-silent-2"]
        XCTAssertTrue(homeButton.waitForExistence(timeout: 10))
        homeButton.tap()
        wait(homeButton, value: "waiting for Wi-Fi")
        XCTAssertTrue(text(app, containing: "Waiting for Wi-Fi").waitForExistence(timeout: 5))
        snapshot("home-new-waitingForWiFi")

        openTheShow(app)
        let row = app.buttons["download-silent-2"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertEqual(row.value as? String, "waiting for Wi-Fi")
        XCTAssertTrue(text(app, containing: "Waiting for Wi-Fi").waitForExistence(timeout: 5))
        snapshot("show-waitingForWiFi")
        // Tap stops it.
        row.tap()
        wait(row, value: "not saved")
        XCTAssertFalse(text(app, containing: "Waiting for Wi-Fi").exists)
    }

    @MainActor
    func testWithoutRoomTheRowSaysSo() throws {
        let app = launch(["-simulateFreeSpaceGB", "4"])
        let homeButton = app.buttons["download-silent-2"]
        XCTAssertTrue(homeButton.waitForExistence(timeout: 10))
        homeButton.tap()
        wait(homeButton, value: "no room")
        XCTAssertTrue(text(app, containing: "Not saved: not enough free space").waitForExistence(timeout: 5))
        XCTAssertEqual(homeButton.label, "Save to phone")
        snapshot("home-new-noRoom")

        openTheShow(app)
        let row = app.buttons["download-silent-2"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertEqual(row.value as? String, "no room")
        XCTAssertTrue(text(app, containing: "Not saved: not enough free space").waitForExistence(timeout: 5))
        snapshot("show-noRoom")
        // A tap tries again, and there is still no room.
        row.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(row.value as? String, "no room")
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset"] + extra
        app.launch()
        return app
    }

    @MainActor
    private func openTheShow(_ app: XCUIApplication) {
        app.buttons["tab.shows"].tap()
        let back = app.buttons.matching(NSPredicate(format: "label ==[c] 'Back to Shows'")).firstMatch
        if back.exists { return }
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
    }

    /// Not saved → tap → saving → saved → tap → "Remove download" → not saved.
    @MainActor
    private func cycle(_ app: XCUIApplication, _ button: XCUIElement, screen: String) {
        XCTAssertEqual(button.value as? String, "not saved")
        XCTAssertEqual(button.label, "Save to phone")
        // 44 pt targets (design 10.3); frames can come back as 43.99999… after layout.
        XCTAssertGreaterThanOrEqual(button.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(button.frame.height, 43.5)
        settle()
        snapshot("\(screen)-notSaved")

        button.tap()
        wait(button, value: "saving")
        XCTAssertEqual(button.label, "Stop saving")
        snapshot("\(screen)-saving")

        wait(button, value: "saved", timeout: 15)
        XCTAssertEqual(button.label, "Saved on phone")
        snapshot("\(screen)-saved")

        button.tap()
        let remove = app.buttons["Remove download"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        snapshot("\(screen)-menu")
        remove.tap()
        wait(button, value: "not saved")
        XCTAssertEqual(button.label, "Save to phone")
    }

    @MainActor
    private func wait(_ element: XCUIElement, value: String, timeout: TimeInterval = 10) {
        let reached = expectation(
            for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        wait(for: [reached], timeout: timeout)
    }

    /// Any element whose label contains `fragment` (Home rows read as one element).
    @MainActor
    private func text(_ app: XCUIApplication, containing fragment: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
    }

    /// Lets the rows' entrance motion end before a screenshot.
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
