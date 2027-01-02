import XCTest

final class ActionIconsScreenshotTests: XCTestCase {
    func testLongPressMenuAndRatingRow() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-ComicsScreenshotLibrary"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let cards = app.descendants(matching: .any).matching(identifier: "kh-menu-card")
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
        let dislike = app.buttons["Dislike"].firstMatch
        let like = app.buttons["Like"].firstMatch
        let love = app.buttons["Love"].firstMatch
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
