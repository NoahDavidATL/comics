import XCTest
import UIKit

/// Captures the native app's main screens in one launch.
/// Run from the ComicsScreenshots scheme; the Comics scheme and the
/// TestFlight workflow continue to run only ComicsTests.
/// Use typed firstMatch queries: the hidden web views have large
/// accessibility trees.
final class ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!
    private var captured: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launch()
    }

    override func tearDownWithError() throws {
        print("SCREENSHOTS_CAPTURED: \(captured.joined(separator: ", "))")
    }

    func testA_MainScreens() throws {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let edition = text("label ENDSWITH ' Edition'")
        XCTAssertTrue(edition.waitForExistence(timeout: 60), "Home did not load")
        waitForHeroArt(timeout: 45)
        settle(3)
        capture("01-home")

        // Explore Events and Characters share one visit.
        openTab("Explore", icon: "safari.fill")
        XCTAssertTrue(text("label CONTAINS ' Events)' OR label CONTAINS ' Event)'").waitForExistence(timeout: 45),
                      "Explore Events did not load")
        settle(6)
        capture("02-explore")

        let characters = app.buttons["Characters"].firstMatch
        if characters.waitForExistence(timeout: 10) {
            characters.tap()
            let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS ' series'")).firstMatch
            XCTAssertTrue(tile.waitForExistence(timeout: 60), "Characters did not load")
            settle(6)
            capture("07-explore-characters")

            if tile.exists {
                tile.tap()
                XCTAssertTrue(app.staticTexts["Created By"].firstMatch.waitForExistence(timeout: 30)
                              || app.staticTexts["Latest Appearance"].firstMatch.exists,
                              "Character page did not load")
                settle(6)
                capture("08-character")
            }
        } else {
            XCTFail("Characters tab not found")
        }

        openTab("Library", icon: "books.vertical.fill")
        let pill = app.staticTexts.matching(NSPredicate(format: "label == 'Downloads'")).firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 30), "Library did not load")
        settle(8)
        capture("03-library-az")

        // A–Z index: drag to the middle, then tap near the bottom.
        let rail = app.otherElements["library-letter-rail"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: 10), "Library letter rail not found")
        if rail.exists {
            let start = rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04))
            let end = rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.50))
            start.press(forDuration: 0.1, thenDragTo: end)
            settle(3)
            capture("06-library-scrub-drag")

            // "W" shows covers with different image proportions.
            rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86)).tap()
            settle(3)
            capture("06-library-scrub-tap")
        }

        // 04 Downloads. For guests, a long press on a Library pill opens
        // the info sheet, so use a short coordinate tap and verify it.
        let empty = app.staticTexts["No Downloads"].firstMatch
        let info = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Press and hold a tab pill'")).firstMatch
        for attempt in 0..<3 {
            if pill.exists {
                let f = pill.frame
                let point = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                    .withOffset(CGVector(dx: f.midX, dy: f.midY))
                point.tap()
            }
            settle(3)
            if info.exists {
                app.buttons["Done"].firstMatch.tap()
                settle(2)
            }
            if empty.exists || (pill.exists && pill.isSelected) { break }
            print("SCREENSHOTS_NOTE: Downloads did not open on attempt \(attempt + 1)")
        }

        if !(empty.exists || (pill.exists && pill.isSelected)) {
            // Use the app's existing Downloads Quick Action equivalent.
            app.terminate()
            app.launchArguments += ["-ComicsScreenshotDownloads"]
            app.launch()
            XCTAssertTrue(empty.waitForExistence(timeout: 45), "Downloads did not open after relaunch")
        }
        settle(3)
        capture("04-library-downloads")

        // 05 Search
        if info.exists { app.buttons["Done"].firstMatch.tap(); settle(1) }
        let search = app.buttons.matching(NSPredicate(format: "identifier == 'magnifyingglass' OR label == 'Search'")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 15), "Search button not found")
        search.tap()
        let hint = text("label BEGINSWITH 'Search the library for Series'")
        XCTAssertTrue(hint.waitForExistence(timeout: 20), "Search did not open")
        settle(2)
        capture("05-search")
    }

    private func text(_ format: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: format)).firstMatch
    }

    private func openTab(_ label: String, icon: String) {
        let predicate = NSPredicate(format: "label == %@ OR identifier == %@", label, icon)
        let button = app.buttons.matching(predicate).firstMatch
        if button.waitForExistence(timeout: 20) {
            // Tab buttons sit on the right rail of the closed Duo.
            button.tap()
        } else {
            XCTFail("Could not find tab \(label)")
        }
    }

    /// The hero starts as a flat gray placeholder. Wait until the hero
    /// region contains varied image pixels.
    private func waitForHeroArt(timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let cg = XCUIScreen.main.screenshot().image.cgImage {
                let w = 40, h = 40
                var pixels = [UInt8](repeating: 0, count: w * h * 4)
                let rendered: Bool = pixels.withUnsafeMutableBytes { buf in
                    guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h,
                                              bitsPerComponent: 8, bytesPerRow: w * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                    let crop = CGRect(x: Double(cg.width) * 0.18, y: Double(cg.height) * 0.18,
                                      width: Double(cg.width) * 0.55, height: Double(cg.height) * 0.35)
                    guard let part = cg.cropping(to: crop) else { return false }
                    ctx.draw(part, in: CGRect(x: 0, y: 0, width: w, height: h))
                    return true
                }
                if rendered {
                    var colorful = 0
                    for i in stride(from: 0, to: pixels.count, by: 4) {
                        let r = Int(pixels[i]), g = Int(pixels[i+1]), b = Int(pixels[i+2])
                        if max(r, max(g, b)) - min(r, min(g, b)) > 24 || max(r, max(g, b)) > 110 {
                            colorful += 1
                        }
                    }
                    if colorful > w * h / 5 { return }
                }
            }
            settle(3)
        } while Date() < deadline
        print("SCREENSHOTS_NOTE: hero art did not become visible within \(timeout)s")
    }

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

final class LibraryIndexScrubUITests: XCTestCase {
    func testDragAndTapInGridAndList() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let library = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", "Library", "books.vertical.fill")).firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 60))
        library.tap()

        let coverToggle = app.buttons["Switch to Cover View"].firstMatch
        let listToggle = app.buttons["Switch to List View"].firstMatch
        _ = listToggle.waitForExistence(timeout: 15)
        if coverToggle.exists { coverToggle.tap() }
        let rail = app.otherElements["library-letter-rail"].firstMatch
        XCTAssertTrue(rail.waitForExistence(timeout: 60), "Library letter rail not found")
        guard rail.exists else { return }
        settle(3)
        save("01-grid-start")
        let f = rail.frame
        print("LIBRARY_INDEX grid rail=\(f) app=\(app.frame)")
        XCTAssertTrue(app.frame.contains(f))

        // 27 entries: A...Z and #. Press A and drag to J without lifting.
        point(rail, 0).press(forDuration: 0.1, thenDragTo: point(rail, 9),
                             withVelocity: .slow, thenHoldForDuration: 0.3)
        settle(2)
        save("02-grid-drag-j")
        XCTAssertEqual(rail.value as? String, "J")
        assertVisible(app, "J")

        point(rail, 22).tap()
        settle(2)
        save("03-grid-tap-w")
        XCTAssertEqual(rail.value as? String, "W")
        assertVisible(app, "W")

        point(rail, 22).press(forDuration: 0.1, thenDragTo: point(rail, 2),
                              withVelocity: .slow, thenHoldForDuration: 0.3)
        settle(2)
        save("04-grid-drag-back-c")
        XCTAssertEqual(rail.value as? String, "C")
        assertVisible(app, "C")

        let toggle = app.buttons["Switch to List View"].firstMatch
        XCTAssertTrue(toggle.exists)
        toggle.tap()
        let table = app.tables["library-indexed-list"].firstMatch
        XCTAssertTrue(table.waitForExistence(timeout: 20))
        settle(2)
        save("05-list-start")
        print("LIBRARY_INDEX list table=\(table.frame)")
        print(app.debugDescription)

        // UITableView exposes its built-in index through several possible
        // accessibility elements. Prefer the index itself when available.
        var index: XCUIElement?
        let candidates = [
            app.otherElements.matching(NSPredicate(format: "label CONTAINS[c] 'index'")).allElementsBoundByIndex,
            table.otherElements.allElementsBoundByIndex
        ].flatMap { $0 }
        for c in candidates where c.exists {
            let cf = c.frame
            if cf.width > 0 && cf.width < 70 && cf.height > 150 && cf.minX > table.frame.midX {
                index = c
                break
            }
        }

        if let index {
            print("LIBRARY_INDEX list native=\(index.frame) label=\(index.label)")
            let s = index.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
            let e = index.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38))
            s.press(forDuration: 0.1, thenDragTo: e, withVelocity: .slow, thenHoldForDuration: 0.3)
        } else {
            // Fallback based on the same trailing edge as the grid index.
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let x = f.midX - app.frame.minX
            let tf = table.frame
            let s = origin.withOffset(CGVector(dx: x, dy: tf.midY - 250 - app.frame.minY))
            let e = origin.withOffset(CGVector(dx: x, dy: tf.midY - 60 - app.frame.minY))
            s.press(forDuration: 0.1, thenDragTo: e, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        settle(2)
        save("06-list-drag")
        let headers = table.staticTexts.allElementsBoundByIndex.filter {
            $0.exists && $0.label.count == 1 && $0.frame.intersects(table.frame) && $0.frame.minY < table.frame.minY + 120
        }.map { $0.label }
        print("LIBRARY_INDEX list headers after drag: \(headers)")
        XCTAssertFalse(headers.contains("A") && !headers.contains(where: { $0 != "A" }),
                       "Dragging the list index left the list at A")
    }

    private func point(_ rail: XCUIElement, _ index: Int) -> XCUICoordinate {
        rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (Double(index) + 0.5) / 27.0))
    }

    private func assertVisible(_ app: XCUIApplication, _ letter: String) {
        let collection = app.collectionViews["library-cover-grid"].firstMatch
        let headers = collection.staticTexts.matching(NSPredicate(format: "label == %@", letter)).allElementsBoundByIndex
        let found = headers.contains { $0.exists && $0.frame.intersects(collection.frame) }
        if !found { print(app.debugDescription) }
        XCTAssertTrue(found, "Section \(letter) is not visible after using the index")
    }

    private func settle(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func save(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let env = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            let dir = URL(fileURLWithPath: env)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: dir.appendingPathComponent(name + ".png"))
        }
    }
}
