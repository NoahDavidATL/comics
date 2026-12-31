import XCTest
import UIKit

/// Captures the native app's main screens in one launch.
/// Run from the ComicsScreenshots scheme; the Comics scheme and the
/// TestFlight workflow continue to run only ComicsTests.
/// Use typed firstMatch queries: the hidden web views have large
/// accessibility trees.
final class CharacterPageScreenshotTests: XCTestCase {
    private var app: XCUIApplication!
    private var captured: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += ["-ComicsCoverFlowStartFirst"]
        app.launch()
    }

    override func tearDownWithError() throws {
        print("SCREENSHOTS_CAPTURED: \(captured.joined(separator: ", "))")
    }

    func testA_MainScreens() throws {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let edition = text("label ENDSWITH ' Edition'")
        XCTAssertTrue(edition.waitForExistence(timeout: 60), "Home did not load")

        // Character page only: Explore → Characters → first tile (X-Men).
        openTab("Explore", icon: "safari.fill")
        let characters = app.buttons["Characters"].firstMatch
        XCTAssertTrue(characters.waitForExistence(timeout: 45), "Characters tab not found")
        characters.tap()
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS ' series'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 60), "Characters did not load")
        settle(4)
        tile.tap()
        XCTAssertTrue(app.staticTexts["Created By"].firstMatch.waitForExistence(timeout: 30)
                      || app.staticTexts["CREATED BY"].firstMatch.exists
                      || app.staticTexts["Latest Appearance"].firstMatch.exists
                      || app.staticTexts["LATEST APPEARANCE"].firstMatch.exists,
                      "Character page did not load")
        settle(8)
        capture("08-character")

        let next = app.buttons["cf-next"].firstMatch
        let prev = app.buttons["cf-prev"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 15), "Cover Flow next button missing")

        // Walk back to the first event so this shot is the
        // First Appearance end even if the start was not pinned.
        var back = 0
        while prev.exists && prev.isEnabled && back < 80 {
            prev.tap()
            settle(0.3)
            back += 1
        }
        settle(1)
        capture("09-coverflow-first")

        if next.exists && next.isEnabled {
            next.tap()
            settle(1)
            capture("10-coverflow-mid-1")
            let stage = app.descendants(matching: .any).matching(identifier: "cf-center").firstMatch
            if stage.exists {
                let f = stage.frame
                let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                let start = origin.withOffset(CGVector(dx: f.midX + 25, dy: f.midY))
                let end = origin.withOffset(CGVector(dx: f.midX - 50, dy: f.midY))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            } else {
                next.tap()
            }
            settle(1)
            capture("11-coverflow-mid-2")
        }

        // Walk to the last event.
        var guardCount = 0
        while next.exists && next.isEnabled && guardCount < 80 {
            next.tap()
            settle(0.35)
            guardCount += 1
        }
        settle(1)
        capture("12-coverflow-last")

        // Return toward a middle event, show Events before the tap,
        // then tap the centered cover and capture the scrolled list.
        if prev.exists {
            for _ in 0..<3 where prev.isEnabled {
                prev.tap()
                settle(0.4)
            }
        }
        let eventsTab = app.buttons["Events"].firstMatch
        if eventsTab.waitForExistence(timeout: 8) {
            eventsTab.tap()
            settle(2)
        }
        // Scroll back up so the before shot is the top of Events.
        app.swipeDown()
        settle(1)
        capture("13-events-before-tap")

        let center = app.descendants(matching: .any).matching(identifier: "cf-center").firstMatch
        XCTAssertTrue(center.waitForExistence(timeout: 8), "Centered Cover Flow cover missing")
        let selectedTitle = center.label
        center.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        settle(3)
        var event = app.descendants(matching: .any).matching(identifier: "event-title-" + selectedTitle).firstMatch
        if !event.waitForExistence(timeout: 3) {
            event = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", selectedTitle)).firstMatch
        }
        XCTAssertTrue(event.waitForExistence(timeout: 8), "Selected event did not appear")
        capture("14-events-after-scroll")
        capture("15-events-after-change")
        if event.exists {
            print("SCREENSHOTS_EVENT: \(selectedTitle) frame=\(event.frame)")
            XCTAssertLessThan(event.frame.minY, app.frame.height * 0.30,
                              "Selected event did not scroll to the top")
            XCTAssertGreaterThan(event.frame.maxY, 0)
        }

        // Capture the beginning of the timeline, where numbering starts.
        let first = app.descendants(matching: .any).matching(identifier: "event-title-DNX").firstMatch
        for _ in 0..<6 {
            if first.exists && first.frame.minY > 100 && first.frame.minY < 260 { break }
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let delta: CGFloat = first.exists ? 160 - first.frame.minY : 300
            let distance = max(-320, min(320, delta))
            let startY: CGFloat = distance > 0 ? 200 : 520
            let start = origin.withOffset(CGVector(dx: 180, dy: startY))
            let end = origin.withOffset(CGVector(dx: 180, dy: startY + distance))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
            settle(1)
        }
        settle(1)
        capture("15-events-timeline-start")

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
