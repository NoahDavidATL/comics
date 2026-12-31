import XCTest

/// Screenshots of Library > Downloads parity and Search read checks.
final class DownloadsParityScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func launch(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
    }

    private func settle(_ s: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(s))
    }

    private func openDownloads() {
        let heading = app.staticTexts["On This Device"].firstMatch
        for _ in 0..<4 {
            if heading.waitForExistence(timeout: 8) { return }
            app.terminate()
            app.launch()
            settle(4)
        }
    }

    func testDownloadsParity() throws {
        launch(["-ComicsSeedDownloads", "-ComicsScreenshotDownloads"])
        openDownloads()
        settle(8)
        capture("01-downloads-series-list")

        let series = app.staticTexts["Amazing Spider-Man (2022)"].firstMatch
        XCTAssertTrue(series.waitForExistence(timeout: 20), "Seeded series row missing")
        series.tap()
        let order = app.staticTexts["Issue order"].firstMatch
        XCTAssertTrue(order.waitForExistence(timeout: 15), "Series detail did not slide in")
        settle(6)
        capture("02-downloads-series-issues")

        let edit = app.buttons["Edit downloads"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "Pencil edit button missing")
        edit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let trash = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete '")).firstMatch
        if !trash.waitForExistence(timeout: 5) {
            edit.tap()
            _ = trash.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(trash.exists, "Edit mode did not reveal trash buttons")
        settle(2)
        capture("03-downloads-edit-mode")
        let done = app.buttons["Done editing"].firstMatch
        if done.exists { done.tap(); settle(1) }

        let check = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Downloaded. Options for'")).firstMatch
        XCTAssertTrue(check.waitForExistence(timeout: 10), "Green downloaded check missing")
        check.tap()
        let read = app.buttons["Read"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 10), "Options sheet did not open")
        settle(2)
        capture("04-downloads-check-sheet")

        app.buttons["Delete Download"].firstMatch.tap()
        let confirm = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Delete ' AND label ENDSWITH 'from this device?'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), "Delete confirmation did not open")
        settle(2)
        capture("05-downloads-delete-confirm")
    }

    func testSearchReadChecks() throws {
        launch(["-ComicsSeedReads"])
        settle(6)
        let search = app.buttons.matching(NSPredicate(format: "identifier == 'magnifyingglass' OR label == 'Search'")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30), "Search button not found")
        search.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "Search field not found")
        field.tap()
        field.typeText("Amazing Spider-Man Full Circle")
        settle(8)
        if app.keyboards.firstMatch.exists {
            app.swipeUp()
            settle(1)
        }
        let issues = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Issues'")).firstMatch
        if issues.waitForExistence(timeout: 10) {
            issues.swipeUp()
        }
        settle(3)
        capture("06-search-read-checks")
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
