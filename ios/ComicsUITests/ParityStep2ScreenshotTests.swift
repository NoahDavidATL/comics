import XCTest

/// Long-press (context) menus on Home, Library, Search and a creator page.
/// One test per surface so each stays well inside the time allowance.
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
        let open = app.buttons["Open"].firstMatch
        guard open.waitForExistence(timeout: 5) else { return false }
        return app.buttons["Mark as Read"].firstMatch.exists
            || app.buttons["Mark All as Read"].firstMatch.exists
            || app.buttons["Mark as Unread"].firstMatch.exists
            || app.buttons["Mark All as Unread"].firstMatch.exists
    }

    private func longPressCards(skip: Int = 0) -> Bool {
        let cards = app.descendants(matching: .any).matching(identifier: "kh-menu-card")
        let n = min(cards.count, 10)
        var seen = 0
        for i in 0..<n {
            let el = cards.element(boundBy: i)
            guard el.exists, el.isHittable else { continue }
            let f = el.frame
            // Keep clear of the closed Duo's right rail and the screen edges.
            guard f.height > 60, f.width > 40, f.midX < app.frame.width - 70, f.midY > 80 else { continue }
            if seen < skip { seen += 1; continue }
            el.press(forDuration: 1.2)
            settle(1.5)
            if menuVisible() { return true }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.04)).tap()
            settle(1)
        }
        return false
    }

    func testA_HomeLongPress() throws {
        launch()
        let edition = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' Edition'")).firstMatch
        _ = edition.waitForExistence(timeout: 60)
        settle(8)
        app.swipeUp()
        settle(3)
        let ok = longPressCards()
        XCTAssertTrue(ok, "Home long-press menu did not appear")
        capture("01-home-long-press")
    }

    func testB_LibraryLongPress() throws {
        launch(["-ComicsScreenshotLibrary"])
        let pill = app.staticTexts.matching(NSPredicate(format: "label == 'Downloads'")).firstMatch
        _ = pill.waitForExistence(timeout: 60)
        for _ in 0..<30 {
            if app.descendants(matching: .any).matching(identifier: "kh-menu-card").count > 0 { break }
            settle(3)
        }
        settle(6)
        let ok = longPressCards()
        XCTAssertTrue(ok, "Library long-press menu did not appear")
        capture("02-library-long-press")
    }

    func testC_SearchLongPress() throws {
        launch(["-ComicsScreenshotSearch"])
        for _ in 0..<30 {
            if app.descendants(matching: .any).matching(identifier: "kh-menu-card").count > 0 { break }
            settle(3)
        }
        settle(4)
        let ok = longPressCards()
        XCTAssertTrue(ok, "Search long-press menu did not appear")
        capture("03-search-long-press")
    }

    func testD_CreatorLongPress() throws {
        launch(["-ComicsScreenshotCreator"])
        for _ in 0..<30 {
            if app.descendants(matching: .any).matching(identifier: "kh-menu-card").count > 0 { break }
            settle(3)
        }
        settle(4)
        let ok = longPressCards()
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
