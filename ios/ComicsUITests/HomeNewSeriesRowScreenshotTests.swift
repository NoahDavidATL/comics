import XCTest

final class HomeNewSeriesRowScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func settle(_ s: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(s))
    }

    func testNewSeriesRow() throws {
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let startReading = app.buttons["Start Reading"].firstMatch
        _ = startReading.waitForExistence(timeout: 60)
        settle(8)

        let heading = app.staticTexts["New Series"].firstMatch
        for _ in 0..<6 {
            if heading.exists {
                let top = heading.frame.minY
                let h = app.frame.height
                if top >= 60 && top <= h * 0.30 { break }
                let distance = max(-h * 0.45, min(h * 0.45, top - h * 0.15))
                let start = app.coordinate(withNormalizedOffset:
                    CGVector(dx: 0.35, dy: distance > 0 ? 0.72 : 0.28))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)),
                            withVelocity: .slow, thenHoldForDuration: 0.2)
            } else {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.80))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.35))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
            settle(1)
        }
        XCTAssertTrue(heading.exists, "New Series section was not found")
        settle(2)

        let cards = app.buttons.matching(identifier: "home-new-series-card")
        XCTAssertGreaterThanOrEqual(cards.count, 2)
        if cards.count >= 2 {
            let first = cards.element(boundBy: 0).frame
            let second = cards.element(boundBy: 1).frame
            XCTAssertEqual(first.minY, second.minY, accuracy: 2, "New Series cards are not in one row")
            XCTAssertGreaterThan(second.minX, first.maxX, "Next card should peek to the right")
            XCTAssertEqual(first.width, 280, accuracy: 2)
            capture("01-home-new-series-row")

            let y = first.midY
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let from = origin.withOffset(CGVector(dx: first.maxX - 20, dy: y))
            let to = origin.withOffset(CGVector(dx: 20, dy: y))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
            settle(2)
            XCTAssertLessThan(cards.element(boundBy: 0).frame.minX, first.minX, "New Series row did not slide")
            capture("02-home-new-series-scrolled")
        } else {
            capture("01-home-new-series-row")
        }
    }

    private func capture(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let png = screenshot.pngRepresentation
        var dirs: [URL] = []
        if let env = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !env.isEmpty {
            dirs.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            dirs.append(docs.appendingPathComponent("cb-screenshots", isDirectory: true))
        }
        for dir in dirs {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? png.write(to: dir.appendingPathComponent("\(name).png"))
        }
    }
}
