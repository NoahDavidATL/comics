import XCTest

/// Long-press (context) menus on Home, Library, Search and a creator page.
final class ParityStep2ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func launch(_ args: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
    }

    private func settle(_ s: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(s))
    }

    private func menuVisible() -> Bool {
        app.buttons["Mark as Read"].firstMatch.waitForExistence(timeout: 6)
            || app.buttons["Mark All as Read"].firstMatch.exists
            || app.buttons["Open"].firstMatch.exists
    }

    /// Long-press candidate elements until a card menu appears.
    private func longPressUntilMenu(_ query: XCUIElementQuery, skip: Int = 0) -> Bool {
        let n = min(query.count, 14)
        var seen = 0
        for i in 0..<n {
            let el = query.element(boundBy: i)
            guard el.exists, el.isHittable, el.frame.height > 60, el.frame.width > 40 else { continue }
            if seen < skip { seen += 1; continue }
            el.press(forDuration: 1.2)
            settle(1.5)
            if menuVisible() { return true }
            // Dismiss anything else that opened.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
            settle(1)
        }
        return false
    }

    private func openTab(_ label: String, icon: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", label, icon)).firstMatch
        if button.waitForExistence(timeout: 20) { button.tap() }
    }

    func testLongPressMenus() throws {
        // Home
        launch()
        let edition = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' Edition'")).firstMatch
        _ = edition.waitForExistence(timeout: 60)
        settle(10)
        app.swipeUp()
        settle(2)
        var ok = longPressUntilMenu(app.buttons)
        if !ok { ok = longPressUntilMenu(app.cells) }
        XCTAssertTrue(ok, "Home long-press menu did not appear")
        capture("01-home-long-press")

        // Library A–Z covers
        launch()
        settle(6)
        openTab("Library", icon: "books.vertical.fill")
        let count = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' Comics'")).firstMatch
        _ = count.waitForExistence(timeout: 60)
        for _ in 0..<30 {
            if app.cells.count > 2 || app.buttons.count > 12 { break }
            settle(3)
        }
        settle(8)
        ok = longPressUntilMenu(app.buttons, skip: 0)
        if !ok { ok = longPressUntilMenu(app.cells) }
        XCTAssertTrue(ok, "Library long-press menu did not appear")
        capture("02-library-long-press")

        // Search
        launch()
        settle(6)
        let search = app.buttons.matching(NSPredicate(format: "identifier == 'magnifyingglass' OR label == 'Search'")).firstMatch
        if search.waitForExistence(timeout: 15) { search.tap() }
        settle(3)
        let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.searchFields.firstMatch
        if field.waitForExistence(timeout: 15) {
            field.tap()
            field.typeText("Amazing Spider-Man")
        }
        settle(8)
        // Result rows are buttons; the keyboard and the search field's
        // buttons are not, so start from rows that show a result title.
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Spider-Man'"))
        ok = longPressUntilMenu(rows)
        if !ok { ok = longPressUntilMenu(app.cells) }
        XCTAssertTrue(ok, "Search long-press menu did not appear")
        capture("03-search-long-press")

        // Creator page
        launch(["-ComicsScreenshotCreator"])
        let series = app.staticTexts["Series"].firstMatch
        _ = series.waitForExistence(timeout: 60)
        settle(8)
        ok = longPressUntilMenu(app.buttons)
        XCTAssertTrue(ok, "Creator long-press menu did not appear")
        capture("04-creator-long-press")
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
