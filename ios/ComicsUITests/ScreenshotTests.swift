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
final class ScreenshotTests: XCTestCase {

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

    /// Home, Explore Events, Library A-Z, Library Downloads, Search.
    /// Runs first; the character screens are a separate test so a slow
    /// character load can never cost these screenshots.
    func testA_MainScreens() throws {
        launchToHome()
        settle(10) // let hero art load
        capture("01-home")

        // 02 Explore Events grid
        if tapFirst(app.buttons.matching(identifier: "safari.fill"), fallback: app.buttons["Explore"], timeout: 20) {
            waitForAny([app.staticTexts["Events"], app.buttons["Events"]], timeout: 40)
            // Wait for the decade heading ("2020s (80 Events)") so the grid is populated.
            let decade = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' Events)'")).firstMatch
            _ = decade.waitForExistence(timeout: 30)
            settle(6)
        }
        capture("02-explore")

        // 03 Library A-Z
        if tapFirst(app.buttons.matching(identifier: "books.vertical.fill"), fallback: app.buttons["Library"], timeout: 20) {
            waitForAny([app.staticTexts["A–Z"]], timeout: 40)
            settle(8)
        }
        capture("03-library-az")

        // 04 Library Downloads. The native pill is a StaticText; a "Downloads"
        // Button also exists inside the web layer underneath and does nothing.
        let pill = app.staticTexts["Downloads"].firstMatch
        if pill.waitForExistence(timeout: 15) {
            pill.tap()
            settle(6)
        } else {
            print("SCREENSHOTS_NOTE: Downloads pill not found")
        }
        capture("04-library-downloads")

        // 05 Search (toolbar magnifier presents the native search scene)
        if tapFirst(app.buttons.matching(NSPredicate(format: "label == %@", "Search")), fallback: nil, timeout: 15) {
            _ = app.textFields.firstMatch.waitForExistence(timeout: 20)
            settle(3)
        }
        capture("05-search")
    }

    /// Library A-Z letter rail: drag down the rail to a later letter and
    /// capture where the grid landed, to check tap-and-drag scrubbing.
    func testC_LibraryLetterScrub() throws {
        launchToHome()
        if tapFirst(app.buttons.matching(identifier: "books.vertical.fill"), fallback: app.buttons["Library"], timeout: 20) {
            waitForAny([app.staticTexts["A–Z"]], timeout: 40)
            settle(8)
        }
        let rail = app.otherElements["library-letter-rail"].firstMatch
        if rail.waitForExistence(timeout: 10) {
            // Drag from near the top (#/A) down to about "M".
            let start = rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04))
            let end = rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50))
            start.press(forDuration: 0.1, thenDragTo: end)
            settle(3)
        } else {
            print("SCREENSHOTS_NOTE: letter rail not found")
        }
        capture("06-library-scrub-drag")

        // Then tap near the bottom of the rail ("W").
        if rail.exists {
            rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86)).tap()
            settle(3)
        }
        capture("06-library-scrub-tap")
    }

    /// Explore > Characters grid and the first character's page header.
    func testB_CharacterScreens() throws {
        launchToHome()
        guard tapFirst(app.buttons.matching(identifier: "safari.fill"), fallback: app.buttons["Explore"], timeout: 20) else { return }
        let characters = app.buttons["Characters"].firstMatch
        guard characters.waitForExistence(timeout: 15) else {
            print("SCREENSHOTS_NOTE: Characters chip not found")
            return
        }
        characters.tap()
        let loading = app.staticTexts["Loading characters…"].firstMatch
        let deadline = Date().addingTimeInterval(60)
        settle(3)
        while loading.exists && Date() < deadline { usleep(500_000) }
        settle(6)
        capture("07-explore-characters")

        // Tiles are NavigationLinks; open the first one below the filter field.
        let links = app.buttons.matching(NSPredicate(format: "label CONTAINS ' series'"))
        let tile = links.firstMatch
        if tile.waitForExistence(timeout: 10) {
            tile.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.42)).tap()
        }
        _ = app.buttons["Start Reading #1"].firstMatch.waitForExistence(timeout: 20)
        settle(6)
        capture("08-character")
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
