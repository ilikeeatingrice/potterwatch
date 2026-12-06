import XCTest

/// Plan 06: `pressScale()` watches the finger on every button. It must not take the tap from the
/// button or the drag from the list. Runs in the UI test world (`-uiTestWorld`), no network.
final class PressTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testADragThatStartsOnAPlayButtonDoesNotPlayButATapDoes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset"]
        app.launch()
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let play = app.buttons["Play Silent episode one"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))

        // A drag that starts on the button is the list's, not the button's.
        play.swipeUp()
        play.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.buttons["miniPlayer.open"].exists)

        // A plain tap still plays.
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap()
        XCTAssertTrue(app.buttons["miniPlayer.open"].waitForExistence(timeout: 10))
    }

    /// Task 10: a scroll that starts on a button must not leave the button shrunk. When the
    /// list's scroll began, iOS failed the press watcher itself and the button stayed at 94 %.
    /// The "Show all" line on Home is as wide as the screen, so a scroll often starts on it.
    /// A shrunk button keeps its accessibility frame, so the test reads the picture: where the
    /// line's text begins.
    @MainActor
    func testAScrollThatStartsOnAButtonDoesNotLeaveItShrunk() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset", "-uiTestContinue", "20"]
        app.launch()
        let line = app.buttons["home.showAll"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        let textStart = try firstInkColumn(line)

        for velocity in [XCUIGestureVelocity.slow, .default, .slow] {
            line.swipeUp(velocity: velocity)
            // Home with the list closed is barely longer than the screen: it springs back.
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(line.exists)
            XCTAssertEqual(
                try firstInkColumn(line), textStart, accuracy: 2,
                "The line stayed shrunk after a scroll that started on it")
            app.swipeDown(velocity: .fast)
            Thread.sleep(forTimeInterval: 1)
        }
        // It is still a button: a tap opens the list.
        line.tap()
        XCTAssertTrue(app.buttons["Resume Continue episode 6"].waitForExistence(timeout: 5))
    }

    /// The first pixel column of the element's picture that holds text (something clearly
    /// darker than the ground colour), in pixels from its left edge.
    @MainActor
    private func firstInkColumn(_ element: XCUIElement) throws -> Double {
        let image = try XCTUnwrap(element.screenshot().image.cgImage)
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for x in 0..<width {
            for y in 0..<height where pixels[(y * width + x) * 4] < 150 {
                return Double(x)
            }
        }
        throw XCTSkip("No text found in the element's picture")
    }
}
