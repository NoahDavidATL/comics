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
final class ScreenshotTests: XCTestCase {

    private var app: XCUIApplication!
    private var captured: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launch()
    }

    override func tearDownWithError() throws {
        // Record what the accessibility tree looked like, which helps
        // diagnose a screen that did not navigate as expected.
        let dump = XCTAttachment(string: app.debugDescription)
        dump.name = "99-accessibility-tree"
        dump.lifetime = .keepAlways
        add(dump)
        print("SCREENSHOTS_CAPTURED: \(captured.joined(separator: ", "))")
    }

    func testCaptureMainScreens() throws {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60), "App did not reach the foreground")

        // 01 Home
        waitForContent(anyOf: ["Continue Reading", "Latest Comics", "Coming Soon", "Comics"], timeout: 60)
        settle(4)
        capture("01-home")

        // 02 Explore
        if tap("Explore", timeout: 15) {
            waitForContent(anyOf: ["Events", "Characters", "Creators"], timeout: 40)
            settle(4)
        }
        capture("02-explore")

        // 03 Library A–Z
        if tap("Library", timeout: 15) {
            waitForContent(anyOf: ["A–Z", "Downloads", "Publishers"], timeout: 40)
            _ = tap("A–Z", timeout: 5)
            settle(6)
        }
        capture("03-library-az")

        // 04 Library Downloads
        if tap("Downloads", timeout: 15) {
            settle(5)
        }
        capture("04-library-downloads")

        // 05 Search (toolbar magnifier presents the native search scene)
        if tap("Search", timeout: 15) {
            _ = app.textFields.firstMatch.waitForExistence(timeout: 20)
            settle(3)
        }
        capture("05-search")
        dismissSearch()

        // 06 A series / detail page, if one is reachable from Home.
        if tap("Home", timeout: 10) {
            settle(4)
            if openFirstSeries() {
                settle(6)
                capture("06-series")
            } else {
                print("SCREENSHOTS_NOTE: no series entry point found on Home")
                capture("06-home-no-series-opened")
            }
        }

        XCTAssertGreaterThanOrEqual(captured.count, 5, "Expected at least the five main screens")
    }

    // MARK: - Navigation helpers

    /// Taps the first hittable element with this label, trying buttons,
    /// tab bar buttons, then any other element (Library pills are plain
    /// Text views with tap gestures).
    @discardableResult
    private func tap(_ label: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let candidates: [XCUIElementQuery] = [
                app.tabBars.buttons.matching(identifier: label),
                app.buttons.matching(identifier: label),
                app.staticTexts.matching(identifier: label),
                app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)),
            ]
            for query in candidates {
                for element in query.allElementsBoundByIndex where element.exists && element.isHittable {
                    element.tap()
                    return true
                }
            }
            usleep(500_000)
        } while Date() < deadline
        print("SCREENSHOTS_NOTE: could not tap \(label)")
        return false
    }

    private func dismissSearch() {
        if tap("Back", timeout: 3) { settle(1); return }
        if tap("Cancel", timeout: 2) { settle(1); return }
        if tap("Close", timeout: 2) { settle(1); return }
        // Fall back to a pull-down dismissal of the cover.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        start.press(forDuration: 0.1, thenDragTo: end)
        settle(1)
    }

    /// Tries likely series entry points on Home without failing the run.
    private func openFirstSeries() -> Bool {
        if app.buttons["Open Series"].firstMatch.exists && app.buttons["Open Series"].firstMatch.isHittable {
            app.buttons["Open Series"].firstMatch.tap()
            return waitForSeries()
        }
        let covers = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ' Cover'"))
        for cover in covers.allElementsBoundByIndex.prefix(6) where cover.isHittable {
            cover.tap()
            if waitForSeries() { return true }
        }
        // Last resort: tap the first image in the content area.
        let images = app.images
        for image in images.allElementsBoundByIndex.prefix(8) where image.isHittable && image.frame.minY > 120 {
            image.tap()
            if waitForSeries() { return true }
            if app.buttons["Back"].firstMatch.exists { app.buttons["Back"].firstMatch.tap(); settle(1) }
        }
        return false
    }

    private func waitForSeries() -> Bool {
        let markers = ["More Actions", "View Cover Full Screen", "Details", "Start Reading", "Continue Reading"]
        let deadline = Date().addingTimeInterval(12)
        repeat {
            if app.buttons["More Actions"].exists || app.buttons["View Cover Full Screen"].exists { return true }
            for m in markers where app.staticTexts[m].exists && m != "Continue Reading" { return true }
            usleep(500_000)
        } while Date() < deadline
        return false
    }

    private func waitForContent(anyOf labels: [String], timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for label in labels {
                if app.staticTexts[label].exists || app.buttons[label].exists { return }
            }
            usleep(500_000)
        } while Date() < deadline
        print("SCREENSHOTS_NOTE: none of \(labels) appeared within \(timeout)s")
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
