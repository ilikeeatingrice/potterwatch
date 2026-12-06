import XCTest

/// Plan 05 screens in the UI test world (one show, two silent episodes, no network; downloads
/// only when a test asks, by the task 09 test downloader): Settings, the filter chips and their line, the add sheet, the remove dialog,
/// and the iCloud notice.
final class SettingsAndShowsTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset"] + extra
        app.launch()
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
    func testSettingsOpensFromHome() throws {
        let app = launch()
        let open = app.buttons["home.settings"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let mobileData = app.switches["settings.mobileData"]
        XCTAssertTrue(mobileData.waitForExistence(timeout: 5))
        XCTAssertEqual(mobileData.value as? String, "0")
        XCTAssertTrue(app.staticTexts["Nothing saved on the phone"].exists)
        XCTAssertTrue(app.staticTexts["No background check yet"].exists)
        snapshot("settings")
        app.buttons["settings.done"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    @MainActor
    func testFiltersHideAPlayedEpisodeAndSayHowMany() throws {
        let app = launch()
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let title = app.staticTexts["Silent episode one"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.press(forDuration: 1.0)
        // Task 09: the world can download, so the long-press menu offers "Save to phone" (the
        // menu entry, not the row's download button of the same name).
        let menuSave = app.buttons.matching(
            NSPredicate(format: "label == 'Save to phone' AND NOT (identifier BEGINSWITH 'download-')"))
        XCTAssertTrue(menuSave.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Mark as played"].tap()

        app.buttons["Unplayed only"].tap()
        let hidden = app.staticTexts["show.hidden"]
        XCTAssertTrue(hidden.waitForExistence(timeout: 5))
        XCTAssertEqual(hidden.label, "Hidden by your filters: 1 played episode.")
        XCTAssertFalse(app.staticTexts["Silent episode one"].exists)
        snapshot("show with filters")
        app.buttons["Unplayed only"].tap()
        XCTAssertTrue(app.staticTexts["Silent episode one"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAddSheetExplainsABadLinkAndRemoveAsksFirst() throws {
        let app = launch()
        app.buttons["tab.shows"].tap()
        let add = app.buttons["shows.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let field = app.textFields["addShow.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("hello there")
        app.buttons["addShow.add"].tap()
        let message = app.staticTexts["addShow.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertEqual(message.label, "That is not a feed address or an Apple Podcasts link.")
        snapshot("add sheet")
        app.buttons["addShow.close"].tap()

        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.press(forDuration: 1.0)
        app.buttons["Remove show"].tap()
        let dialog = app.sheets["Remove Quiet Test Show?"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5))
        XCTAssertTrue(dialog.buttons["Remove show"].exists)
        snapshot("remove dialog")
        // iOS 26 shows this dialog as a popover without a Cancel button: tap outside it.
        app.otherElements["PopoverDismissRegion"].tap()
        XCTAssertFalse(dialog.waitForExistence(timeout: 2))
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
    }

    @MainActor
    func testRemoveShowTakesTheTileAway() throws {
        let app = launch()
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.press(forDuration: 1.0)
        app.buttons["Remove show"].tap()
        let dialog = app.sheets["Remove Quiet Test Show?"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 5))
        dialog.buttons["Remove show"].tap()

        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: tile)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.buttons["shows.add"].exists)
        snapshot("after remove")
    }

    @MainActor
    func testAFullICloudReplacesTheAgentNote() throws {
        let app = launch(["-simulateICloudFull"])
        app.buttons["tab.shows"].tap()
        let note = app.staticTexts["shows.note"]
        let expected = NSPredicate(format: "label CONTAINS 'Agent changes are not arriving'")
        expectation(for: expected, evaluatedWith: note)
        waitForExpectations(timeout: 15)
        XCTAssertTrue(note.label.contains("iCloud is full"))
        snapshot("icloud full")
    }
}
