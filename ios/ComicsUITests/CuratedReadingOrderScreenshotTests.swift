import XCTest
import UIKit

/// Captures the native app's main screens in one launch.
/// Run from the ComicsScreenshots scheme; the Comics scheme and the
/// TestFlight workflow continue to run only ComicsTests.
/// Use typed firstMatch queries: the hidden web views have large
/// accessibility trees.
final class CuratedReadingOrderScreenshotTests: XCTestCase {
    private var app: XCUIApplication!
    private var captured: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += ["-ComicsCoverFlowStartFirst", "-ComicsScreenshotCuratedOrder", "Spider-Man"]
        app.launch()
    }

    override func tearDownWithError() throws {
        print("SCREENSHOTS_CAPTURED: \(captured.joined(separator: ", "))")
    }

    func testA_SpiderManCuratedOrder() throws {
        try checkCuratedOrder("Spider-Man", start: "Start Here: Amazing Spider-Man (1999) #30",
                              chapter: "Classic Essentials", shot: "01-spider-man-curated-order")
    }

    func testB_OtherCuratedOrders() throws {
        let cases: [(String, String, String)] = [
            ("X-Men", "Start Here: Astonishing X-Men (2004) #1", "Classic Essentials"),
            ("Batman", "Start Here: The Long Halloween", "Classic Essentials & Standalones"),
            ("Superman", "Start Here: Superman: Birthright", "Classic & Modern Origins"),
            ("Fantastic Four", "Start Here: Fantastic Four (2022) #1", "Classic Essentials"),
            ("Thanos", "Start Here: Thanos (2003) #1", "Classic Beginnings"),
        ]
        for (i, c) in cases.enumerated() {
            app.terminate()
            app.launchArguments = ["-ComicsCoverFlowStartFirst", "-ComicsScreenshotCuratedOrder", c.0]
            app.launch()
            try checkCuratedOrder(c.0, start: c.1, chapter: c.2,
                                  shot: String(format: "%02d-%@-curated-order", i + 2, c.0.lowercased().replacingOccurrences(of: " ", with: "-")))
        }
    }

    func testC_AvengersCoverFlow() throws {
        app.terminate()
        app.launchArguments = ["-ComicsCoverFlowStartFirst", "-ComicsScreenshotCuratedOrder", "The Avengers"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        XCTAssertTrue(text("label CONTAINS 'in reading order'").waitForExistence(timeout: 120),
                      "Avengers reading order did not load")
        let next = app.buttons["cf-next"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 20), "Avengers Cover Flow missing")
        let center = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "cf-center")).firstMatch
        XCTAssertTrue(center.exists, "Avengers centered cover missing")
        settle(3)
        capture("07-avengers-coverflow")
        let before = center.label
        center.swipeLeft()
        settle(1.5)
        XCTAssertNotEqual(center.label, before, "Swiping did not move the Avengers Cover Flow")
    }

    /// The reading-order group page must be the web's curated
    /// order, never the old automatic "Events & Eras" page.
    private func checkCuratedOrder(_ hero: String, start: String, chapter: String, shot: String) throws {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let count = text("label CONTAINS 'Curated Reading Order'")
        XCTAssertTrue(count.waitForExistence(timeout: 120), "\(hero): curated reading order header missing")
        XCTAssertTrue(app.staticTexts[hero].firstMatch.waitForExistence(timeout: 20), hero + ": wrong reading order opened")
        XCTAssertFalse(text("label CONTAINS 'in reading order'").exists, "\(hero): old automatic order header shown")
        XCTAssertFalse(app.staticTexts["Events & Eras"].firstMatch.exists, "\(hero): old Events & Eras row shown")
        let side = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Include Side Stories")).firstMatch
        XCTAssertTrue(side.waitForExistence(timeout: 20), "\(hero): Include Side Stories missing")
        let cta = app.buttons["curated-order-cta"].firstMatch
        if cta.waitForExistence(timeout: 10) {
            XCTAssertEqual(cta.label, start, "\(hero): start button differs from the web")
        } else {
            XCTAssertTrue(app.buttons[start].firstMatch.exists || text("label == '\(start)'").exists,
                          "\(hero): start button '\(start)' missing")
        }
        XCTAssertTrue(app.buttons["cf-next"].firstMatch.waitForExistence(timeout: 20), "\(hero): runs Cover Flow missing")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "cf-center")).firstMatch.exists,
                      "\(hero): centered Cover Flow cover missing")
        settle(3)
        capture(shot)
        if hero == "Spider-Man" {
            let center = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "cf-center")).firstMatch
            let before = center.label
            center.swipeLeft()
            settle(1.5)
            let afterLeft = center.label
            XCTAssertNotEqual(afterLeft, before, "Swiping left did not move the Cover Flow")
            capture("01-spider-man-coverflow-swiped")
            if app.buttons["cf-prev"].firstMatch.isEnabled {
                center.swipeRight()
                settle(1.5)
                XCTAssertEqual(center.label, before, "Swiping right did not return to the previous run")
            }
        }
        // Chapters are expanded by default, as on the web: Step 1 is visible.
        let step = text("label BEGINSWITH 'Step 1'")
        func stepVisible() -> Bool {
            guard step.exists else { return false }
            let f = step.frame
            return f.minY > 40 && f.maxY < app.frame.height - 30 && step.isHittable
        }
        for _ in 0..<8 where !stepVisible() {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            from.press(forDuration: 0.05, thenDragTo: to)
            settle(1)
        }
        XCTAssertTrue(stepVisible(), "\(hero): chapter steps not visible (chapters collapsed?)")
        XCTAssertTrue(text("label == '\(chapter)'").exists || app.staticTexts[chapter].firstMatch.exists,
                      "\(hero): first chapter '\(chapter)' missing")
        capture(shot + "-chapters")
        print("CURATED_ORDER \(hero): \(count.label)")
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
