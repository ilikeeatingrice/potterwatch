import XCTest

final class CoverDiskTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testCoversComeFromThePhoneWhenTheNetworkIsOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset", "-uiTestCovers"]
        app.launch()
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        let cover = tile.descendants(matching: .any)["cover"].firstMatch
        // NavigationLink may merge its cover's accessibility value into the button.
        let probe = cover.exists ? cover : tile
        let drawn = NSPredicate(format: "value == 'drawn'")
        expectation(for: drawn, evaluatedWith: probe)
        waitForExpectations(timeout: 10)
        app.terminate()

        app.launchArguments = ["-uiTestWorld", "-uiTestCovers", "-uiTestCoverNetworkOff"]
        app.launch()
        app.buttons["tab.shows"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        let offlineProbe = cover.exists ? cover : tile
        XCTAssertEqual(offlineProbe.value as? String, "drawn")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "shows-covers-from-disk"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
