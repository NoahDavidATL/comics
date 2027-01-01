import XCTest

/// Fails when the Home showcase stays stacked in landscape.
/// The open Duo landscape content width beside the right rail is about 930pt;
/// the assertion uses the laid-out window, not a device idiom or size class.
final class HomeHeroLandscapeLayoutTests: XCTestCase {
    func testLandscapeShowcaseIsTwoColumns() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60))
        XCUIDevice.shared.orientation = .landscapeLeft
        let home = app.staticTexts["Morning Edition"].firstMatch
        let evening = app.staticTexts["Evening Edition"].firstMatch
        let ready = home.waitForExistence(timeout: 40) || evening.waitForExistence(timeout: 5)
        XCTAssertTrue(ready, "Home edition title did not appear")

        let art = app.otherElements["hero-art-block"].firstMatch
        XCTAssertTrue(art.waitForExistence(timeout: 20), "Showcase art block missing")
        let start = app.buttons["Start Reading"].firstMatch
        let startAlt = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start Reading'")).firstMatch
        let button = start.exists ? start : startAlt
        XCTAssertTrue(button.waitForExistence(timeout: 15), "Start Reading missing")

        let window = app.frame
        print("LANDSCAPE_WINDOW: \(window.width)x\(window.height)")
        guard window.width > window.height else {
            XCTFail("Expected a landscape window, got \(window.width)x\(window.height)")
            return
        }
        // Open Duo landscape content beside the right rail is about 930x720pt.
        // A narrower landscape window is not that size, and a stacked result there would not prove the Duo layout.
        guard window.width >= 600 else {
            XCTFail("Landscape window is only \(window.width)pt wide; expected the open Duo landscape size, about 930pt")
            return
        }

        let artFrame = art.frame
        let textFrame = button.frame
        print("LANDSCAPE_ART: \(artFrame) TEXT_BUTTON: \(textFrame)")
        // Stacked: the button sits below the art. Two columns: the button is to the right of the art,
        // and the two overlap vertically.
        XCTAssertGreaterThan(textFrame.minX, artFrame.midX, "Showcase is stacked: Start Reading is not in a right-hand column")
        XCTAssertLessThan(textFrame.minY, artFrame.maxY, "Showcase text is below the art instead of beside it")
        XCTAssertGreaterThan(textFrame.maxY, artFrame.minY, "Showcase text does not overlap the art vertically")

        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "home-landscape-two-column"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
