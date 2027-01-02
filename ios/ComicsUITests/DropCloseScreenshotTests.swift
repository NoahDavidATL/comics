import XCTest

final class DropCloseScreenshotTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func capture(_ orientation: UIDeviceOrientation, _ name: String, long: Bool = false, app: XCUIApplication) {
        XCUIDevice.shared.orientation = orientation
        app.launchArguments = ["-ComicsDropCloseScreenshot"]
        if long { app.launchArguments.append("-ComicsDropCloseLongTitle") }
        app.launch()
        let status = app.staticTexts["Not readable yet — it is not in your library."]
        XCTAssertTrue(status.waitForExistence(timeout: 45), "Comic info popup did not appear")
        let close = app.navigationBars.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "Close button missing")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: url.appendingPathComponent(name + ".png"))
        }
        let bar = app.navigationBars.firstMatch.frame
        let f = close.frame
        print("DROP_CLOSE \(name): close=\(f) bar=\(bar) window=\(app.windows.firstMatch.frame)")
        XCTAssertGreaterThan(f.midX, bar.midX, "Close must be at the top right")
        XCTAssertTrue(app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1).contains(f))
        XCTAssertLessThan(f.midY, status.frame.minY)
        XCTAssertTrue(close.isHittable)
        close.tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: status)
        waitForExpectations(timeout: 10)
        app.terminate()
    }

    func testDropInfoCloseInEveryOrientation() {
        let app = XCUIApplication()
        capture(.landscapeLeft, "01-drop-close-landscape", app: app)
        capture(.portrait, "02-drop-close-portrait", app: app)
        capture(.landscapeRight, "03-drop-close-landscape-right", long: true, app: app)
        XCUIDevice.shared.orientation = .portrait
    }
}
