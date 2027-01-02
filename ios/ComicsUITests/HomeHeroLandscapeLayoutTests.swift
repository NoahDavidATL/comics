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
    func testEventPageOpenLandscape() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-ComicsScreenshotEventLandscape"]
        app.launch()
        defer { app.terminate() }

        func save(_ name: String) {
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
        }

        let link = app.buttons["event-character-Venom"].firstMatch
        let found = link.waitForExistence(timeout: 90)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        save("15-event-open-landscape")
        XCTAssertTrue(found, "Event page did not show the Venom link")
        XCTAssertFalse(app.navigationBars.staticTexts["Queen in Black"].exists)

        let tieIns = app.buttons["Include Tie-Ins"].firstMatch
        XCTAssertTrue(tieIns.exists)
        XCTAssertEqual(tieIns.value as? String, "On")
        tieIns.tap()
        XCTAssertEqual(tieIns.value as? String, "Off")
        save("16-event-open-landscape-tie-ins-off")
    }

    func testCoverViewerFitsEveryOrientationAndSafeArea() throws {
        let cases: [(String, CGSize, [Double])] = [
            ("11-cover-viewer-open-landscape", CGSize(width: 1024, height: 720), [24, 0, 20, 88]),
            ("12-cover-viewer-open-portrait", CGSize(width: 720, height: 1024), [24, 0, 20, 88]),
            ("13-cover-viewer-closed", CGSize(width: 430, height: 932), [24, 0, 34, 88]),
            ("14-cover-viewer-compact-landscape", CGSize(width: 852, height: 393), [0, 47, 21, 88])
        ]
        let app = XCUIApplication()
        let imageFile = URL(fileURLWithPath: "/tmp/comics-cover-viewer-" + UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: imageFile) }
        var expectedRatio: CGFloat = 400.0 / 612.0
        var hasActualCover = false
        if let url = URL(string: "https://comics--noah.kody.run/api/cover?k=25p1oqsr4ie&s=lg&v=mxx2en44"),
           let data = try? Data(contentsOf: url),
           let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 {
            let size = CGSize(width: 600, height: 600 * image.size.height / image.size.width)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let reduced = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            if let jpeg = reduced.jpegData(compressionQuality: 0.85),
               (try? jpeg.write(to: imageFile)) != nil {
                hasActualCover = true
                expectedRatio = reduced.size.width / reduced.size.height
            }
        }
        for (index, item) in cases.enumerated() {
            let (name, size, insets) = item
            let report = URL(fileURLWithPath: "/tmp/comics-cover-layout-" + UUID().uuidString + ".json")
            defer { try? FileManager.default.removeItem(at: report) }
            app.launchArguments = [
                "-ComicsCoverViewerLayoutTest", report.path,
                "-ComicsCoverViewerSize", "\(Int(size.width)),\(Int(size.height))",
                "-ComicsCoverViewerInsets", insets.map { String(Int($0)) }.joined(separator: ",")
            ]
            if hasActualCover {
                app.launchArguments += ["-ComicsCoverViewerImage", imageFile.path]
            }
            if index == 3 {
                app.launchArguments += ["-ComicsCoverViewerTitle",
                    "Marvel 1602 (2003) #1 — A very long comic issue title that must stay on screen"]
            }
            app.launch()

            var frames: [String: CGRect] = [:]
            let deadline = Date().addingTimeInterval(45)
            while Date() < deadline {
                if let data = try? Data(contentsOf: report),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: [Double]] {
                    for (key, v) in json where v.count == 4 {
                        frames[key] = CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
                    }
                }
                if ["title", "close", "cover", "save"].allSatisfy({ frames[$0] != nil }) { break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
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
            app.terminate()

            print("COVER_VIEWER_LAYOUT \(name): \(frames)")
            let safe = CGRect(x: insets[1], y: insets[0],
                              width: size.width - insets[1] - insets[3],
                              height: size.height - insets[0] - insets[2])
            let allowed = safe.insetBy(dx: -1, dy: -1)
            let keys = ["title", "close", "cover", "save"]
            for key in keys {
                let frame = try XCTUnwrap(frames[key], "\(name): missing \(key)")
                XCTAssertGreaterThan(frame.width, 0, "\(name): \(key)")
                XCTAssertGreaterThan(frame.height, 0, "\(name): \(key)")
                XCTAssertTrue(allowed.contains(frame), "\(name): \(key) \(frame) leaves safe area \(safe)")
            }
            for i in 0..<keys.count {
                for j in (i + 1)..<keys.count {
                    let overlap = frames[keys[i]]!.intersection(frames[keys[j]]!)
                    XCTAssertTrue(overlap.isNull || overlap.width <= 1 || overlap.height <= 1,
                                  "\(name): \(keys[i]) overlaps \(keys[j])")
                }
            }
            let title = try XCTUnwrap(frames["title"])
            let close = try XCTUnwrap(frames["close"])
            let cover = try XCTUnwrap(frames["cover"])
            let save = try XCTUnwrap(frames["save"])
            XCTAssertGreaterThanOrEqual(cover.minY - max(title.maxY, close.maxY), 8, "\(name): header gap")
            XCTAssertGreaterThanOrEqual(save.minY - cover.maxY, 8, "\(name): gap above Save Image")
            XCTAssertEqual(cover.width / cover.height, expectedRatio, accuracy: 0.02,
                           "\(name): cover aspect ratio changed")
        }
    }

}
