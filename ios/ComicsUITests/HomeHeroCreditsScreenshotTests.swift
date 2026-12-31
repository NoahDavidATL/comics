import XCTest

/// Captures PNG screenshots of the native app's main screens in the
/// iOS Simulator. Run only from the ComicsScreenshots scheme /
/// .github/workflows/ios-screenshots.yml (-only-testing:ComicsUITests),
/// never from the TestFlight workflow, which runs ComicsTests only.
///
/// Each screenshot is kept twice:
///  1. as an XCTAttachment (.keepAlways) inside the .xcresult bundle, and
///  2. as a PNG written straight to SCREENSHOT_DIR (passed through as
///     TEST_RUNNER_SCREENSHOT_DIR), falling back to the runner's Documents
///     folder, so the workflow can collect the files even if xcresulttool
///     attachment export changes between Xcode versions.
///
/// Query discipline: the app keeps web views (with very large accessibility
/// trees) underneath the native screens, so every lookup here uses a typed,
/// label-based firstMatch query. Never enumerate allElementsBoundByIndex or
/// query descendants(matching: .any) — those time out on this app.
final class HomeHeroCreditsScreenshotTests: XCTestCase {

    private var app: XCUIApplication!
    private var captured: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launch()
    }

    override func tearDownWithError() throws {
        let dump = XCTAttachment(string: app.debugDescription)
        dump.name = "99-accessibility-tree"
        dump.lifetime = .keepAlways
        add(dump)
        print("SCREENSHOTS_CAPTURED: \(captured.joined(separator: ", "))")
    }

    private func launchToHome() {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60), "App did not reach the foreground")
        waitForAny([app.staticTexts["Morning Edition"], app.staticTexts["Evening Edition"],
                    app.staticTexts["Afternoon Edition"], app.staticTexts["Night Edition"],
                    app.buttons["Start Reading"]], timeout: 60)
    }

    /// Home only, so this capture stays short.
    func testA_MainScreens() throws {
        let launchStart = Date()
        launchToHome()
        let launchSeconds = Date().timeIntervalSince(launchStart)
        print("LAUNCH_TO_HOME_SECONDS: \(String(format: "%.2f", launchSeconds))")
        XCTAssertLessThan(launchSeconds, 30.0, "Home took too long to become responsive on launch")
        settle(8) // let hero art load

        // Verify hero art container fills within the screen width and never overflows.
        let heroArt = app.otherElements["hero-art-block"].firstMatch
        if heroArt.waitForExistence(timeout: 5) {
            let winW = app.frame.width
            let artFrame = heroArt.frame
            print("HERO_ART_FRAME: x=\(artFrame.minX) w=\(artFrame.width) maxX=\(artFrame.maxX) winW=\(winW)")
            XCTAssertLessThanOrEqual(artFrame.width, winW + 1.0, "Hero art overflows screen width")
            XCTAssertLessThanOrEqual(artFrame.maxX, app.frame.maxX + 1.0, "Hero art extends past right screen edge")
        }
        let creditPredicate = NSPredicate(format:
            "label CONTAINS[c] 'Written By:' OR label CONTAINS[c] 'Drawn By:' OR label CONTAINS[c] 'Created By:'")
        let creditText = app.staticTexts.matching(creditPredicate).firstMatch
        let creator = app.buttons["Giovan Battista Carpi"].firstMatch
        waitForAny([creditText, creator], timeout: 25)
        let creditsEl = app.staticTexts["hero-credits-text"].firstMatch
        if creditsEl.exists {
            let cf = creditsEl.frame
            print("HERO_CREDITS_FRAME: x=\(cf.minX) w=\(cf.width) maxX=\(cf.maxX) winW=\(app.frame.width)")
            XCTAssertLessThanOrEqual(cf.maxX, app.frame.maxX + 1.0, "Hero credits box extends past right screen edge")
        }
        capture("01-home")

        // Scroll slightly so a multi-line credit block is fully visible
        // on the same Home screen.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.80))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.35))
        start.press(forDuration: 0.05, thenDragTo: end)
        settle(2)
        capture("02-home-credits")
        print("SCREENSHOTS_CREDITS: text=\(creditText.exists) creator=\(creator.exists)")

        let toggle = app.buttons["hero-credits-toggle"].firstMatch
        let expandedExists = toggle.waitForExistence(timeout: 10)
        XCTAssertTrue(expandedExists, "The credits box has no expansion control")
        if expandedExists {
            toggle.tap()
            settle(1)
            XCTAssertEqual(toggle.label, "Collapse credits")

            // Keep the expanded credits in view if their height grew.
            let credits = app.staticTexts["hero-credits-text"].firstMatch
            if credits.exists && credits.frame.maxY > app.frame.maxY - 20 {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.70))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.48))
                from.press(forDuration: 0.05, thenDragTo: to)
                settle(1)
            }
            capture("03-home-credits-expanded")
            for name in ["Giovan Battista Carpi", "Alessandro Sisti", "Andrea Freccero",
                         "Giuseppe Zironi", "Guido Scala", "Manuela Razzi",
                         "Marco Forcelloni", "Nicola Tosolini", "Stefano Turconi",
                         "Graziano Barbaro"] {
                let linked = app.links.matching(NSPredicate(format: "label == %@", name)).count > 0
                print("SCREENSHOTS_CREATOR_LINK: \(name)=\(linked)")
            }

            if toggle.exists && toggle.isHittable {
                toggle.tap()
                settle(1)
                XCTAssertEqual(toggle.label, "Expand credits")
            }
        }

        let newSeries = app.staticTexts["New Series"].firstMatch
        for _ in 0..<6 {
            if newSeries.exists {
                let top = newSeries.frame.minY
                if top >= 60 && top <= app.frame.height * 0.22 { break }
                let height = app.frame.height
                let distance = max(-height * 0.45, min(height * 0.45, top - height * 0.12))
                let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
                let start = app.coordinate(withNormalizedOffset:
                    CGVector(dx: 0.35, dy: distance > 0 ? 0.72 : 0.28))
                let finish = start.withOffset(CGVector(dx: 0, dy: -distance))
                _ = origin
                start.press(forDuration: 0.05, thenDragTo: finish,
                            withVelocity: .slow, thenHoldForDuration: 0.2)
            } else {
                app.swipeUp()
            }
            settle(1)
        }
        XCTAssertTrue(newSeries.exists, "New Series section was not found")
        settle(2)
        capture("04-home-new-series")
    }

    // MARK: - Navigation helpers

    @discardableResult
    private func tapFirst(_ query: XCUIElementQuery, fallback: XCUIElement?, timeout: TimeInterval) -> Bool {
        let first = query.firstMatch
        if first.waitForExistence(timeout: timeout) {
            first.tap()
            return true
        }
        if let fallback, fallback.waitForExistence(timeout: 3) {
            fallback.tap()
            return true
        }
        print("SCREENSHOTS_NOTE: could not tap \(query)")
        return false
    }

    /// Scroll Home down to the Eisner Winner row and tap its "Open Series"
    /// button, which presents the native series page.
    private func openSeriesFromHome() -> Bool {
        let open = app.buttons["Open Series"].firstMatch
        for _ in 0..<8 {
            if open.exists && open.isHittable {
                open.tap()
                return waitForSeries()
            }
            app.swipeUp()
            settle(1.5)
        }
        return false
    }

    private func waitForSeries() -> Bool {
        let deadline = Date().addingTimeInterval(15)
        repeat {
            if app.buttons["More Actions"].exists || app.buttons["View Cover Full Screen"].exists { return true }
            usleep(500_000)
        } while Date() < deadline
        return false
    }

    private func waitForAny(_ elements: [XCUIElement], timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for e in elements where e.exists { return }
            usleep(500_000)
        } while Date() < deadline
        print("SCREENSHOTS_NOTE: expected content did not appear within \(timeout)s")
    }

    /// Lets network images and animations finish.
    private func settle(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    // MARK: - Capture

    private func capture(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        captured.append(name)

        let png = screenshot.pngRepresentation
        for dir in outputDirectories() {
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try png.write(to: dir.appendingPathComponent("\(name).png"))
                print("SCREENSHOTS_WROTE: \(dir.appendingPathComponent("\(name).png").path)")
            } catch {
                print("SCREENSHOTS_NOTE: could not write \(name) to \(dir.path): \(error)")
            }
        }
    }

    private func outputDirectories() -> [URL] {
        var dirs: [URL] = []
        if let env = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !env.isEmpty {
            dirs.append(URL(fileURLWithPath: env, isDirectory: true))
        }
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            dirs.append(docs.appendingPathComponent("cb-screenshots", isDirectory: true))
        }
        return dirs
    }
}
