import XCTest

/// Phase 3 (unified native reader) model tests: byte-range math
/// must match the /api/pdf route's inclusive-end convention, the
/// progress save must carry the web reader's shape and finished
/// rule, and resume must prefer the server's page without ever
/// landing out of bounds.
final class ReaderModelTests: XCTestCase {

    func testChunkRangesCoverExactlyWithInclusiveEnds() {
        let ranges = khChunkRanges(size: 20, chunkSize: 8)
        XCTAssertEqual(ranges.map { [$0.start, $0.end] }, [[0, 7], [8, 15], [16, 19]])
    }

    func testChunkRangesExactMultipleAndSingleChunk() {
        XCTAssertEqual(khChunkRanges(size: 16, chunkSize: 8).map { [$0.start, $0.end] },
                       [[0, 7], [8, 15]])
        XCTAssertEqual(khChunkRanges(size: 5, chunkSize: 8).map { [$0.start, $0.end] },
                       [[0, 4]])
    }

    func testComicRangesMatchServerFourMegabyteCap() {
        let m: Int64 = 1024 * 1024
        XCTAssertEqual(khComicChunkSize, 4 * m)
        XCTAssertEqual(khChunkRanges(size: 9 * m, chunkSize: khComicChunkSize).map { [$0.start, $0.end] },
                       [[0, 4 * m - 1], [4 * m, 8 * m - 1], [8 * m, 9 * m - 1]])
        XCTAssertEqual(khChunkRanges(size: 8 * m, chunkSize: khComicChunkSize).map { [$0.start, $0.end] },
                       [[0, 4 * m - 1], [4 * m, 8 * m - 1]])
    }

    func testChunkRangesEmptyForNoSize() {
        XCTAssertTrue(khChunkRanges(size: 0, chunkSize: 8).isEmpty)
        XCTAssertTrue(khChunkRanges(size: -3, chunkSize: 8).isEmpty)
    }

    func testProgressSaveShapeAndFinishedRule() {
        let save = khProgressSave(id: "id:1", path: "/a.pdf", title: "A",
                                  pageIndex: 23, pageCount: 24, sid: "sid1", seq: 7)
        XCTAssertEqual(save.page, 24)
        XCTAssertTrue(save.finished)
        XCTAssertEqual(save.body["page"] as? Int, 24)
        XCTAssertEqual(save.body["pages"] as? Int, 24)
        XCTAssertEqual(save.body["finished"] as? Bool, true)
        XCTAssertEqual(save.body["sid"] as? String, "sid1")
        XCTAssertEqual(save.body["seq"] as? Int, 7)
        XCTAssertEqual(save.body["mode"] as? String, "page")
        XCTAssertEqual(save.body["panel"] as? Int, 0)
    }

    func testProgressSaveMidBookNotFinished() {
        let save = khProgressSave(id: "id:1", path: "/a.pdf", title: "A",
                                  pageIndex: 0, pageCount: 24, sid: "s", seq: 1)
        XCTAssertEqual(save.page, 1)
        XCTAssertFalse(save.finished)
    }

    func testResumePrefersServerPage() {
        // Server is on page 10 (1-based) -> index 9, ahead of the
        // local page 3 (index 2).
        XCTAssertEqual(khResumeIndex(serverPage: 10, serverFinished: false,
                                     localIndex: 2, pageCount: 24), 9)
        // Local ahead of server: keep the local page.
        XCTAssertEqual(khResumeIndex(serverPage: 4, serverFinished: false,
                                     localIndex: 12, pageCount: 24), 12)
        // No server record: local page stands.
        XCTAssertEqual(khResumeIndex(serverPage: nil, serverFinished: false,
                                     localIndex: 5, pageCount: 24), 5)
    }

    func testResumeFinishedStartsOver() {
        XCTAssertEqual(khResumeIndex(serverPage: 24, serverFinished: true,
                                     localIndex: 23, pageCount: 24), 0)
    }

    func testResumeClampsToBook() {
        XCTAssertEqual(khResumeIndex(serverPage: 99, serverFinished: false,
                                     localIndex: 0, pageCount: 24), 23)
        XCTAssertEqual(khResumeIndex(serverPage: nil, serverFinished: false,
                                     localIndex: -2, pageCount: 24), 0)
    }
}

// MARK: - Batch F (§6): Up Next, end guard, duo

extension ReaderModelTests {
    func testParseNextBook() {
        let nb = khParseNextBook([
            "next": ["path": "/p/B #2.pdf", "title": "B #2", "cover": "/api/cover?k=x"],
            "folder": "/p", "folderName": "B (2020)",
        ])
        XCTAssertEqual(nb.nextPath, "/p/B #2.pdf")
        XCTAssertEqual(nb.nextTitle, "B #2")
        XCTAssertEqual(nb.nextCover, "/api/cover?k=x")
        XCTAssertEqual(nb.folderName, "B (2020)")
        XCTAssertFalse(nb.order)
        let end = khParseNextBook(["next": NSNull(), "folderName": "B (2020)"])
        XCTAssertNil(end.nextPath)
    }

    func testOrderNext() {
        let paths = ["/a/1.pdf", "/a/2.pdf", "/a/3.pdf"]
        XCTAssertEqual(khOrderNext(paths: paths, path: "/a/1.pdf", isDone: nil),
                       KHOrderNext(to: "/a/2.pdf", end: false))
        XCTAssertEqual(khOrderNext(paths: paths, path: "/a/3.pdf", isDone: nil),
                       KHOrderNext(to: nil, end: true))
        XCTAssertNil(khOrderNext(paths: paths, path: "/x.pdf", isDone: nil))
        // A finished next is skipped to the first unfinished.
        let done: (String) -> Bool = { $0 == "/a/2.pdf" }
        XCTAssertEqual(khOrderNext(paths: paths, path: "/a/1.pdf", isDone: done),
                       KHOrderNext(to: "/a/3.pdf", end: false))
        let allDone: (String) -> Bool = { _ in true }
        XCTAssertEqual(khOrderNext(paths: paths, path: "/a/1.pdf", isDone: allDone),
                       KHOrderNext(to: "/a/2.pdf", end: false))
    }

    func testEndNextAction() {
        XCTAssertEqual(khEndNextAction(cardVisible: false, nowMs: 1000, armedMs: 0), .showCard)
        XCTAssertEqual(khEndNextAction(cardVisible: true, nowMs: 1100, armedMs: 1000), .wait)
        XCTAssertEqual(khEndNextAction(cardVisible: true, nowMs: 2000, armedMs: 1000), .leave)
    }

    func testDuoActive() {
        XCTAssertTrue(khDuoActive(facingSpread: true, landscape: true,
                                  isFacingBook: false, mode: "page"))
        XCTAssertTrue(khDuoActive(facingSpread: true, landscape: true,
                                  isFacingBook: false, mode: "guided"))
        XCTAssertFalse(khDuoActive(facingSpread: true, landscape: false,
                                   isFacingBook: false, mode: "page"))
        XCTAssertTrue(khDuoActive(facingSpread: true, landscape: false,
                                  isFacingBook: true, mode: "page"))
        XCTAssertFalse(khDuoActive(facingSpread: true, landscape: false,
                                   isFacingBook: true, mode: "guided"))
        XCTAssertFalse(khDuoActive(facingSpread: false, landscape: true,
                                   isFacingBook: false, mode: "page"))
        XCTAssertTrue(khIsFacingBook(khFacingBookPath))
        XCTAssertFalse(khIsFacingBook("/Documents/Fun & Games/Magazines/TIME/TIME.pdf"))
        XCTAssertTrue(khIsWidePage(width: 200, height: 100))
        XCTAssertFalse(khIsWidePage(width: 100, height: 150))
    }

    func testReadingOrderRecordRoundTrip() {
        khSaveReadingOrder(name: "Saga", paths: ["/a/1.pdf", "/a/2.pdf"])
        XCTAssertEqual(khReadingOrder(),
                       KHReadingOrderRecord(name: "Saga", paths: ["/a/1.pdf", "/a/2.pdf"]))
        khClearReadingOrder()
        XCTAssertNil(khReadingOrder())
    }
}

// MARK: - Item H #7: panel shape preservation

final class PanelShapeTests: XCTestCase {
    func testShapeSurvivesParse() {
        let obj: [String: Any] = ["panels": [[
            "x": 0.1, "y": 0.2, "w": 0.5, "h": 0.4,
            "shape": ["v": [[0.1, 0.2, 0.6, 0.2, 0.55, 0.6, 0.1, 0.6]],
                      "c": [[0.2, 0.3, 0.3, 0.3, 0.3, 0.4, 0.2, 0.4]]]
        ]]]
        let steps = khParsePageSteps(obj)
        XCTAssertEqual(steps?.panels.count, 1)
        XCTAssertEqual(steps?.panels.first?.shape?.v.count, 1)
        XCTAssertEqual(steps?.panels.first?.shape?.v.first?.count, 8)
        XCTAssertEqual(steps?.panels.first?.shape?.c?.count, 1)
    }

    func testInvalidShapeDroppedRectKept() {
        // A 4-number "polygon" fails cleanShape's rules; the
        // rect itself still parses, shapeless.
        let obj: [String: Any] = ["panels": [[
            "x": 0.1, "y": 0.2, "w": 0.5, "h": 0.4,
            "shape": ["v": [[0.1, 0.2, 0.6, 0.6]]]
        ]]]
        let steps = khParsePageSteps(obj)
        XCTAssertEqual(steps?.panels.count, 1)
        XCTAssertNil(steps?.panels.first?.shape)
    }

    func testShapelessRectUnchanged() {
        let obj: [String: Any] = ["panels": [["x": 0, "y": 0, "w": 1, "h": 1]]]
        let steps = khParsePageSteps(obj)
        XCTAssertEqual(steps?.panels.first, KHPanelRect.wholePage)
    }
}
