import XCTest

/// CB-194: series list issue rows with +, download and info buttons.
final class IssueRowsScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launch()
    }

    private func settle(_ s: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(s))
    }

    func testIssueRows() throws {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let edition = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' Edition'")).firstMatch
        _ = edition.waitForExistence(timeout: 60)
        settle(6)

        var opened = false
        let open = app.buttons["Open Series"].firstMatch
        for _ in 0..<10 {
            if open.exists && open.isHittable { open.tap(); opened = true; break }
            app.swipeUp()
            settle(1.5)
        }
        if !opened {
            let search = app.buttons.matching(NSPredicate(format: "identifier == 'magnifyingglass' OR label == 'Search'")).firstMatch
            if search.exists { search.tap() }
            settle(2)
            let field = app.textFields.firstMatch
            if field.waitForExistence(timeout: 10) {
                field.tap()
                field.typeText("Marvel 1602")
                settle(4)
                let hit = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Marvel 1602'")).firstMatch
                if hit.exists { hit.tap(); opened = true }
            }
        }
        let info = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Info for '")).firstMatch
        XCTAssertTrue(info.waitForExistence(timeout: 40), "Issue row info buttons did not appear")
        settle(6)
        capture("01-issue-rows")

        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add to My List: '")).firstMatch
        if add.exists { add.tap(); settle(1.5) }
        capture("02-issue-rows-added")

        info.tap()
        let read = app.buttons["Read Issue"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 15) || app.buttons["Continue Reading"].exists || app.buttons["Read Again"].exists,
                      "Inline issue info did not expand")
        settle(4)
        capture("03-issue-info-expanded")

        let cover = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'View the full-size cover'")).firstMatch
        if cover.exists {
            cover.tap()
            let save = app.buttons["Save Image"].firstMatch
            XCTAssertTrue(save.waitForExistence(timeout: 20), "Cover viewer did not open")
            settle(6)
            capture("04-issue-cover-viewer")
            let close = app.buttons["Close"].firstMatch
            if close.exists { close.tap(); settle(2) }
            capture("05-issue-info-after-close")
        }
    }

    private func capture(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let png = screenshot.pngRepresentation
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? png.write(to: url.appendingPathComponent("\(name).png"))
        }
    }
}
