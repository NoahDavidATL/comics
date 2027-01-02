import XCTest

final class DropCloseScreenshotTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = true }

    private func save(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url.appendingPathComponent(name + ".png"))
        }
    }

    private func capture(_ orientation: UIDeviceOrientation, _ name: String, long: Bool = false) {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-ComicsDropCloseScreenshot"]
        if long { app.launchArguments.append("-ComicsDropCloseLongTitle") }
        app.launch()
        RunLoop.current.run(until: Date().addingTimeInterval(6))
        save(name)
        let status = app.staticTexts["Not readable yet — it is not in your library."]
        let shown = status.waitForExistence(timeout: 20)
        XCTAssertTrue(shown, "Comic info popup did not appear")
        if shown {
            save(name)
            let close = app.buttons["Close"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 10), "Close button missing")
            if close.exists {
                let f = close.frame
                let bar = app.navigationBars.firstMatch.frame
                let window = app.windows.firstMatch.frame
                print("DROP_CLOSE \(name): close=\(f) bar=\(bar) window=\(window)")
                XCTAssertGreaterThan(f.midX, bar.midX, "Close must be at the top right")
                XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(f))
                XCTAssertLessThan(f.midY, status.frame.minY)
                XCTAssertTrue(close.isHittable)
                close.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                XCTAssertFalse(status.exists, "Close did not dismiss the popup")
            }
        }
        app.terminate()
    }

    func testALandscape() { capture(.landscapeLeft, "01-drop-close-landscape") }
    func testBPortrait() { capture(.portrait, "02-drop-close-portrait") }
    func testCLandscapeRight() {
        capture(.landscapeRight, "03-drop-close-landscape-right", long: true)
        XCUIDevice.shared.orientation = .portrait
    }
}
