import XCTest

/// Checks the actual Home showcase laid out at open Duo landscape size.
/// The iPhone Duo simulator starts folded, so a simulator-only launch argument
/// gives the real Home view a 1024 x 720 viewport. Frames come from that layout.
final class HomeHeroLandscapeLayoutTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func load(_ report: URL) -> [String: CGRect] {
        guard let data = try? Data(contentsOf: report),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [Double]] else { return [:] }
        var result: [String: CGRect] = [:]
        for (key, v) in json where v.count == 4 {
            result[key] = CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
        }
        return result
    }

    private func measure(portrait: Bool) throws -> [String: CGRect] {
        let report = URL(fileURLWithPath: "/tmp/comics-hero-layout-" + UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: report) }
        let app = XCUIApplication()
        app.launchArguments = ["-ComicsLandscapeLayoutTest", report.path]
        if portrait { app.launchArguments.append("-ComicsLayoutTestPortrait") }
        app.launch()
        defer { app.terminate() }

        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            let current = load(report)
            if current["home"] != nil && current["art"] != nil && current["text"] != nil { break }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        let result = load(report)

        let name = portrait ? "10-home-portrait-layout" : "09-home-landscape-two-column"
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url.appendingPathComponent(name + ".png"))
        }
        print("LANDSCAPE_LAYOUT portrait=\(portrait): \(result)")
        for key in ["home", "art", "text"] {
            let frame = try XCTUnwrap(result[key], "Home did not lay out \(key)")
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThan(frame.height, 0)
        }
        return result
    }

    func testLandscapeShowcaseIsTwoColumns() throws {
        let wide = try measure(portrait: false)
        let home = try XCTUnwrap(wide["home"])
        let art = try XCTUnwrap(wide["art"])
        let text = try XCTUnwrap(wide["text"])
        XCTAssertGreaterThan(home.width, home.height, "Expected a landscape Home viewport")
        XCTAssertGreaterThanOrEqual(home.width, 900, "Expected the open Duo landscape size")
        XCTAssertGreaterThanOrEqual(text.minX, art.maxX - 2, "Showcase is stacked: text is not to the right of the art")
        XCTAssertLessThan(text.minY, art.maxY, "Showcase text is below the art instead of beside it")
        XCTAssertGreaterThan(text.maxY, art.minY, "Showcase text does not overlap the art vertically")

        let tall = try measure(portrait: true)
        let tallArt = try XCTUnwrap(tall["art"])
        let tallText = try XCTUnwrap(tall["text"])
        XCTAssertGreaterThanOrEqual(tallText.minY, tallArt.maxY - 2, "Portrait showcase should remain stacked")
    }
}
