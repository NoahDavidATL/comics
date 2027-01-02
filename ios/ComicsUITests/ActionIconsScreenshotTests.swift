import XCTest

final class ActionIconsScreenshotTests: XCTestCase {
    func testA_LongPressMenuAndRatingRow() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-ComicsScreenshotLibrary"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let cards = app.buttons.matching(identifier: "kh-menu-card")
        _ = cards.firstMatch.waitForExistence(timeout: 60)
        settle(4)

        func openMenu() -> Bool {
            for i in 0..<min(cards.count, 10) {
                let el = cards.element(boundBy: i)
                guard el.exists, el.isHittable else { continue }
                let f = el.frame
                guard f.height > 60, f.width > 40,
                      f.midX < app.frame.width - 70, f.midY > 80 else { continue }
                el.press(forDuration: 1.2)
                settle(1.5)
                if app.buttons["Rate"].firstMatch.waitForExistence(timeout: 3) { return true }
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.04)).tap()
            }
            return false
        }

        if !openMenu() {
            app.terminate()
            app.launchArguments = []
            app.launch()
            let edition = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' Edition'")).firstMatch
            _ = edition.waitForExistence(timeout: 60)
            settle(5)
            app.swipeUp()
            settle(2)
            XCTAssertTrue(openMenu(), "Long-press menu did not appear")
        }
        capture("01-icons-long-press")

        let rate = app.buttons["Rate"].firstMatch
        XCTAssertTrue(rate.exists, "Rate menu item is missing")
        rate.tap()
        let dislike = ratingButton(app, -1, "Dislike")
        let like = ratingButton(app, 1, "Like")
        let love = ratingButton(app, 2, "Love")
        XCTAssertTrue(like.waitForExistence(timeout: 10), "Rating row did not appear")
        XCTAssertTrue(dislike.exists && love.exists)
        if dislike.exists && like.exists && love.exists {
            XCTAssertEqual(dislike.frame.midY, like.frame.midY, accuracy: 8)
            XCTAssertEqual(like.frame.midY, love.frame.midY, accuracy: 8)
            XCTAssertLessThan(dislike.frame.midX, like.frame.midX)
            XCTAssertLessThan(like.frame.midX, love.frame.midX)
        }
        settle(1)
        capture("02-icons-rate-row")
    }

    func testSeriesOverflowMenuAndRatingRow() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-ComicsScreenshotLibrary"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let cards = app.buttons.matching(identifier: "kh-menu-card")
        var card = cards.firstMatch
        if !card.waitForExistence(timeout: 60) {
            app.terminate()
            app.launchArguments = []
            app.launch()
            settle(8)
            app.swipeUp()
            card = cards.firstMatch
            _ = card.waitForExistence(timeout: 30)
        }
        settle(4)
        XCTAssertTrue(card.exists && card.isHittable, "Series card did not appear")
        if card.exists && card.isHittable { card.tap() }

        let more = app.buttons["More Actions"].firstMatch
        if !more.waitForExistence(timeout: 15) {
            for _ in 0..<3 {
                app.swipeUp()
                if more.waitForExistence(timeout: 3) { break }
            }
        }
        // Use the series card's Open action if tapping the card did not navigate.
        if !more.exists {
            app.terminate()
            app.launchArguments = ["-ComicsScreenshotLibrary"]
            app.launch()
            let again = app.buttons.matching(identifier: "kh-menu-card").firstMatch
            if again.waitForExistence(timeout: 60) {
                settle(4)
                again.press(forDuration: 1.2)
                let open = app.buttons["Open"].firstMatch
                if open.waitForExistence(timeout: 5) { open.tap() }
            }
        }
        XCTAssertTrue(more.waitForExistence(timeout: 30), "Series page overflow button did not appear")
        guard more.exists else { capture("00-series-navigation"); return }
        for _ in 0..<4 {
            if more.isHittable { break }
            app.swipeUp()
            settle(1)
        }
        settle(2)
        more.tap()
        let rate = app.buttons["Rate"].firstMatch
        XCTAssertTrue(rate.waitForExistence(timeout: 10), "Series Rate menu item is missing")
        XCTAssertTrue(app.buttons["Details"].exists || app.buttons["Hide Details"].exists)
        settle(1)
        capture("03-icons-series-overflow")

        rate.tap()
        let dislike = app.buttons["Dislike"].firstMatch
        let like = app.buttons["Like"].firstMatch
        let love = app.buttons["Love"].firstMatch
        XCTAssertTrue(like.waitForExistence(timeout: 10), "Series rating row did not appear")
        XCTAssertTrue(dislike.exists && love.exists)
        if dislike.exists && like.exists && love.exists {
            XCTAssertEqual(dislike.frame.midY, like.frame.midY, accuracy: 8)
            XCTAssertEqual(like.frame.midY, love.frame.midY, accuracy: 8)
            XCTAssertLessThan(dislike.frame.midX, like.frame.midX)
            XCTAssertLessThan(like.frame.midX, love.frame.midX)
        }
        settle(1)
        capture("04-icons-series-rate-row")
        if like.exists {
            like.tap()
            settle(2)
            capture("05-icons-series-rate-selected")
        }
    }

    private func ratingButton(_ app: XCUIApplication, _ value: Int, _ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "rating-\(value)", name)).firstMatch
    }

    private func settle(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func capture(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        var dirs: [URL] = []
        if let env = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !env.isEmpty {
            dirs.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            dirs.append(docs.appendingPathComponent("cb-screenshots", isDirectory: true))
        }
        for dir in dirs {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: dir.appendingPathComponent("\(name).png"))
        }
    }
}
