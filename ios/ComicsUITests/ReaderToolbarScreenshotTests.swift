import XCTest

/// Reader side toolbar (Share, ⋮) and the page options pop-up at the open
/// Duo landscape size and the closed Duo size.
final class ReaderToolbarScreenshotTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private func load(_ report: URL) -> [String: CGRect] {
        guard let data = try? Data(contentsOf: report),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [Double]] else { return [:] }
        var result: [String: CGRect] = [:]
        for (key, v) in json where v.count == 4 {
            result[key] = CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
        }
        return result
    }

    private func launch(closed: Bool, curl: Bool = false, menu: Bool, midCurl: Bool = false, shot: String) -> [String: CGRect] {
        let report = URL(fileURLWithPath: "/tmp/comics-reader-toolbar-" + UUID().uuidString + ".json")
        let app = XCUIApplication()
        app.launchArguments = ["-ComicsReaderToolbarTest", report.path]
        if closed { app.launchArguments.append("-ComicsReaderTestClosed") }
        if curl { app.launchArguments.append("-ComicsReaderTestCurl") }
        if menu { app.launchArguments.append("-ComicsReaderTestMenu") }
        if midCurl { app.launchArguments.append("-ComicsReaderTestMidCurl") }
        app.launch()
        var frames: [String: CGRect] = [:]
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            frames = load(report)
            if frames["share"] != nil && frames["options"] != nil && (!menu || frames["menu"] != nil) { break }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        RunLoop.current.run(until: Date().addingTimeInterval(midCurl ? 3.0 : 1.5))
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = shot
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url.appendingPathComponent(shot + ".png"))
        }
        print("READER_TOOLBAR \(shot): \(frames)")
        app.terminate()
        return frames
    }

    private func checkToolbar(_ f: [String: CGRect], closed: Bool) throws {
        let reader = try XCTUnwrap(f["reader"], "reader frame missing")
        let share = try XCTUnwrap(f["share"], "Share is not in the side toolbar")
        let options = try XCTUnwrap(f["options"], "The options button is not in the side toolbar")
        let library = try XCTUnwrap(f["library"], "Library exit missing")
        let guided = try XCTUnwrap(f["guided"], "Guided View missing")
        if closed {
            XCTAssertEqual(reader.width, 466, accuracy: 1)
        } else {
            XCTAssertEqual(reader.width, 1024, accuracy: 1)
            XCTAssertEqual(reader.height, 720, accuracy: 1)
        }
        XCTAssertGreaterThan(share.minX, reader.midX, "Share should be on the right side")
        XCTAssertLessThanOrEqual(share.maxX, reader.maxX + 0.5, "Share runs off the right edge")
        XCTAssertGreaterThanOrEqual(options.minY, share.maxY - 0.5, "Options button should sit below Share")
        XCTAssertEqual(options.midX, share.midX, accuracy: 1.5, "Share and options should line up vertically")
        XCTAssertLessThan(library.midX, reader.midX, "Library stays top left")
        XCTAssertLessThan(guided.midX, reader.midX, "Guided View stays bottom left")
        XCTAssertGreaterThan(guided.midY, reader.midY)
        XCTAssertNil(f["fill"], "Fill Screen should no longer be in the bottom bar")
    }

    func testOpenDuoLandscapeSideToolbarAndMenu() throws {
        let plain = launch(closed: false, menu: false, shot: "20-reader-side-toolbar-landscape")
        try checkToolbar(plain, closed: false)
        let open = launch(closed: false, menu: true, shot: "21-reader-options-menu-landscape")
        try checkToolbar(open, closed: false)
        let menu = try XCTUnwrap(open["menu"], "Options menu did not open")
        let options = try XCTUnwrap(open["options"])
        XCTAssertLessThanOrEqual(menu.maxX, options.minX + 1, "Menu should open to the left of the options button")
        XCTAssertGreaterThanOrEqual(menu.minX, 0)
    }

    func testClosedDuoSideToolbarAndMenu() throws {
        let plain = launch(closed: true, menu: false, shot: "22-reader-side-toolbar-closed")
        try checkToolbar(plain, closed: true)
        let open = launch(closed: true, menu: true, shot: "23-reader-options-menu-closed")
        try checkToolbar(open, closed: true)
        XCTAssertNotNil(open["menu"], "Options menu did not open on the closed Duo")
    }

    func testClosedSinglePageCurl() throws {
        _ = launch(closed: true, curl: true, menu: false, midCurl: true, shot: "26-reader-single-curl-closed")
        _ = launch(closed: true, curl: true, menu: false, shot: "27-reader-single-page-closed")
    }

    func testCurlMidFrame() throws {
        _ = launch(closed: false, curl: true, menu: false, midCurl: true, shot: "24-reader-mid-curl")
        _ = launch(closed: false, curl: true, menu: false, shot: "25-reader-curl-landscape")
    }
}
