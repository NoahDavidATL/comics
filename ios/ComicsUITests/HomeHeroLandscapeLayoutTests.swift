import XCTest

/// Fails when the Home showcase stays stacked in landscape.
/// The open Duo landscape content width beside the right rail is about 930pt;
/// the assertion uses the laid-out window, not a device idiom or size class.
final class HomeHeroLandscapeLayoutTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        saveScreenshot("09-home-landscape-two-column")
        XCUIApplication().terminate()
        XCUIDevice.shared.orientation = .portrait
    }

    private func saveScreenshot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url.appendingPathComponent(name + ".png"))
        }
    }

    func testLandscapeShowcaseIsTwoColumns() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))

        // Load Home before rotating, as the main screenshot test does.
        let edition = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' Edition'")).firstMatch
        XCTAssertTrue(edition.waitForExistence(timeout: 60), "Home edition title did not appear")

        let read = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start Reading' OR label BEGINSWITH 'Continue Reading' OR label == 'Read Again'")).firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 30), "Showcase read button missing")

        XCUIDevice.shared.orientation = .landscapeLeft
        let deadline = Date().addingTimeInterval(15)
        while app.windows.firstMatch.frame.width <= app.windows.firstMatch.frame.height && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        RunLoop.current.run(until: Date().addingTimeInterval(2))

        let art = app.otherElements["hero-art-block"].firstMatch
        var artElement = art
        if !art.waitForExistence(timeout: 5) {
            artElement = app.buttons["hero-art-block"].firstMatch
        }
        XCTAssertTrue(artElement.waitForExistence(timeout: 15), "Showcase art block missing")

        let window = app.windows.firstMatch.frame
        print("LANDSCAPE_WINDOW: \(window.width)x\(window.height)")
        XCTAssertTrue(window.width > window.height, "Expected a landscape window, got \(window.width)x\(window.height)")
        // Open Duo landscape content beside the right rail is about 930pt.
        XCTAssertTrue(window.width >= 600, "Landscape window is only \(window.width)pt wide")

        let artFrame = artElement.frame
        let textFrame = read.frame
        print("LANDSCAPE_ART: \(artFrame) TEXT_BUTTON: \(textFrame)")
        // Stacked: the button sits below the art. Two columns: the button is to the right of the art,
        // and the two overlap vertically.
        XCTAssertGreaterThanOrEqual(textFrame.minX, artFrame.maxX - 2, "Showcase is stacked: the read button is not to the right of the art")
        XCTAssertLessThan(textFrame.minY, artFrame.maxY, "Showcase text is below the art instead of beside it")
        XCTAssertGreaterThan(textFrame.maxY, artFrame.minY, "Showcase text does not overlap the art vertically")
    }
}
