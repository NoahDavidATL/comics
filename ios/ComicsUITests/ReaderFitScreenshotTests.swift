import XCTest

final class ReaderFitScreenshotTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = true }

    private func check(closed: Bool, cover: Bool, shot: String) throws {
        let report = URL(fileURLWithPath: "/tmp/comics-reader-fit-" + UUID().uuidString + ".json")
        let app = XCUIApplication()
        app.launchArguments = ["-ComicsReaderFitTest", report.path]
        if closed { app.launchArguments.append("-ComicsReaderTestClosed") }
        if cover { app.launchArguments.append("-ComicsReaderTestCover") }
        app.launch()
        defer { app.terminate() }
        let deadline = Date().addingTimeInterval(60)
        while !FileManager.default.fileExists(atPath: report.path) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let screenshot = XCUIScreen.main.screenshot()
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url.appendingPathComponent(shot + ".png"))
        }
        let data = try Data(contentsOf: report)
        print("READER_FIT \(shot): \(String(data: data, encoding: .utf8) ?? "")")
        let f = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [Double]])
        func rect(_ k: String) throws -> CGRect {
            let v = try XCTUnwrap(f[k], k)
            return CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
        }
        let pdf = try rect("pdf"), bottom = try rect("bottomBar"), nav = try rect("nav")
        let count = f.keys.filter { $0.hasPrefix("page") }.count
        XCTAssertEqual(count, (!closed && !cover) ? 2 : 1)
        for n in 0..<count {
            let p = try rect("page\(n)")
            XCTAssertGreaterThanOrEqual(p.minY, pdf.minY - 2)
            XCTAssertLessThanOrEqual(p.maxY, bottom.minY + 2)
            XCTAssertGreaterThanOrEqual(p.minY, nav.maxY - 2)
            XCTAssertGreaterThanOrEqual(p.minX, pdf.minX - 2)
            XCTAssertLessThanOrEqual(p.maxX, pdf.maxX + 2)
            XCTAssertEqual(p.width / p.height, 1248.75 / 1920, accuracy: 0.01)
        }
        let scale = try XCTUnwrap(f["scale"])
        XCTAssertLessThanOrEqual(scale[2], scale[1] + 0.001)
        if let plain = f["libraryPlain"] { XCTAssertEqual(plain[0], 1) }
        _ = try rect("library")
    }

    func testReaderFitsWholePages() throws {
        try check(closed: false, cover: false, shot: "30-reader-landscape-spread")
        try check(closed: false, cover: true, shot: "31-reader-landscape-cover")
        try check(closed: true, cover: false, shot: "32-reader-closed-single")
    }
}
