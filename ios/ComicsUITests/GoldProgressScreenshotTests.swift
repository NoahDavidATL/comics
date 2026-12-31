import XCTest
import UIKit

/// Captures the native app's main screens in one launch.
/// Run from the ComicsScreenshots scheme; the Comics scheme and the
/// TestFlight workflow continue to run only ComicsTests.
/// Use typed firstMatch queries: the hidden web views have large
/// accessibility trees.
final class GoldProgressScreenshotTests: XCTestCase {
    private var app: XCUIApplication!
    private var captured: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += ["-ComicsCoverFlowStartFirst", "-ComicsScreenshotProgress"]
        app.launch()
    }

    override func tearDownWithError() throws {
        print("SCREENSHOTS_CAPTURED: \(captured.joined(separator: ", "))")
    }

    func testA_ProgressTimeline() throws {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        let edition = text("label ENDSWITH ' Edition'")
        XCTAssertTrue(edition.waitForExistence(timeout: 60), "Home did not load")
        openTab("Explore", icon: "safari.fill")
        let characters = app.buttons["Characters"].firstMatch
        XCTAssertTrue(characters.waitForExistence(timeout: 45), "Characters tab not found")
        characters.tap()
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS ' series'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 60), "Characters did not load")
        settle(4)
        tile.tap()

        let events = app.buttons["Events"].firstMatch
        XCTAssertTrue(events.waitForExistence(timeout: 30), "Character modes did not load")
        scrollTo(events, target: 130)
        events.tap()
        settle(2)
        let event = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'event-title-'")).firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 15), "Events timeline did not load")
        // Put the first event below the header.
        let firstEvent = visibleFirstEvent()
        scrollTo(firstEvent, target: 180)
        settle(2)
        capture("01-native-events-progress")

        let order = app.buttons["Reading Order"].firstMatch
        scrollTo(order, target: 130)
        XCTAssertTrue(order.exists, "Reading Order tab missing")
        order.tap()
        settle(2)
        let toggle = app.switches["Include Side Stories"].firstMatch
        let heading = toggle.exists ? toggle : app.staticTexts["Include Side Stories"].firstMatch
        if heading.waitForExistence(timeout: 8) {
            scrollTo(heading, target: 150)
        }
        settle(2)
        capture("02-native-reading-order-progress")
    }

    private func visibleFirstEvent() -> XCUIElement {
        let all = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'event-title-'")).allElementsBoundByIndex
        return all.min(by: { $0.frame.minY < $1.frame.minY })
            ?? app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'event-title-'")).firstMatch
    }

    private func scrollTo(_ element: XCUIElement, target: CGFloat) {
        for _ in 0..<15 {
            if element.exists && abs(element.frame.minY - target) < 65 { break }
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let delta: CGFloat = element.exists ? target - element.frame.minY : -300
            let distance = max(-320, min(320, delta))
            let startY: CGFloat = distance > 0 ? 200 : 530
            let start = origin.withOffset(CGVector(dx: 180, dy: startY))
            let end = origin.withOffset(CGVector(dx: 180, dy: startY + distance))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
            settle(0.7)
        }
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
