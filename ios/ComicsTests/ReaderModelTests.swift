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
