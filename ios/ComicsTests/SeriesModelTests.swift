import XCTest

/// Phase 2 (native series + issue pages) model tests: the
/// read-state transforms must match home.js setReads exactly, and
/// the progress / saved-list / label helpers pin the behavior the
/// native pages rely on. SeriesModel.swift and HomeModel.swift are
/// compiled into the test bundle directly (project.yml).
final class SeriesModelTests: XCTestCase {

    private func book(_ path: String) -> KHBookRow {
        KHBookRow(path: path, t: path, k: "", v: nil)
    }

    // MARK: khApplyReads (home.js setReads)

    func testMarkReadFromScratchUsesPageOne() {
        let out = khApplyReads([:], paths: ["/a.pdf"], read: true)
        XCTAssertEqual(out["/a.pdf"], KHReadState(page: 1, pages: 0, done: true))
    }

    func testMarkReadKeepsKnownPageCount() {
        // Web: [ (o[1] || o[0]) || 1, o[1] || 0, 1 ] — with pages
        // known, the saved page becomes the page count.
        let before = ["/a.pdf": KHReadState(page: 5, pages: 24, done: false)]
        let out = khApplyReads(before, paths: ["/a.pdf"], read: true)
        XCTAssertEqual(out["/a.pdf"], KHReadState(page: 24, pages: 24, done: true))
    }

    func testMarkReadWithoutPagesKeepsPage() {
        let before = ["/a.pdf": KHReadState(page: 7, pages: 0, done: false)]
        let out = khApplyReads(before, paths: ["/a.pdf"], read: true)
        XCTAssertEqual(out["/a.pdf"], KHReadState(page: 7, pages: 0, done: true))
    }

    func testMarkUnreadDeletesEntry() {
        let before = ["/a.pdf": KHReadState(page: 24, pages: 24, done: true),
                      "/b.pdf": KHReadState(page: 3, pages: 10, done: false)]
        let out = khApplyReads(before, paths: ["/a.pdf"], read: false)
        XCTAssertNil(out["/a.pdf"])
        XCTAssertEqual(out["/b.pdf"], KHReadState(page: 3, pages: 10, done: false))
    }

    func testMarkReadMultiplePaths() {
        let out = khApplyReads([:], paths: ["/a.pdf", "/b.pdf"], read: true)
        XCTAssertEqual(out.count, 2)
        XCTAssertTrue(out.values.allSatisfy { $0.done })
    }

    // MARK: khSeriesProgress

    func testProgressCountsAndNextUnread() {
        let books = [book("/1.pdf"), book("/2.pdf"), book("/3.pdf")]
        let reads = ["/1.pdf": KHReadState(page: 20, pages: 20, done: true),
                     "/2.pdf": KHReadState(page: 4, pages: 20, done: false)]
        let p = khSeriesProgress(books: books, reads: reads)
        XCTAssertEqual(p.total, 3)
        XCTAssertEqual(p.finished, 1)
        XCTAssertEqual(p.nextUnreadPath, "/2.pdf")
        XCTAssertFalse(p.allDone)
    }

    func testProgressAllDoneHasNoNext() {
        let books = [book("/1.pdf")]
        let reads = ["/1.pdf": KHReadState(page: 1, pages: 1, done: true)]
        let p = khSeriesProgress(books: books, reads: reads)
        XCTAssertTrue(p.allDone)
        XCTAssertNil(p.nextUnreadPath)
    }

    func testProgressEmptyList() {
        let p = khSeriesProgress(books: [], reads: [:])
        XCTAssertEqual(p.total, 0)
        XCTAssertFalse(p.allDone)
        XCTAssertNil(p.nextUnreadPath)
    }

    // MARK: khToggleSaved (home.js toggleSave)

    func testToggleSavedAddsToFront() {
        let r = khToggleSaved(["/b"], dir: "/a")
        XCTAssertEqual(r.list, ["/a", "/b"])
        XCTAssertTrue(r.isSaved)
    }

    func testToggleSavedRemoves() {
        let r = khToggleSaved(["/a", "/b"], dir: "/a")
        XCTAssertEqual(r.list, ["/b"])
        XCTAssertFalse(r.isSaved)
    }

    func testToggleSavedCapsAt200() {
        let many = (0..<250).map { "/s\($0)" }
        let r = khToggleSaved(many, dir: "/new")
        XCTAssertEqual(r.list.count, 200)
        XCTAssertEqual(r.list.first, "/new")
    }

    // MARK: Labels and state text

    func testIssueLabelStripsSeriesPrefix() {
        XCTAssertEqual(khIssueLabel(title: "Saga (2012) #4", seriesName: "Saga (2012)"), "#4")
        XCTAssertEqual(khIssueLabel(title: "Saga (2012)", seriesName: "Saga (2012)"), "Saga (2012)")
        XCTAssertEqual(khIssueLabel(title: "Other Book", seriesName: "Saga (2012)"), "Other Book")
    }

    func testBookStateText() {
        XCTAssertEqual(khBookStateText(nil), "")
        XCTAssertEqual(khBookStateText(KHReadState(page: 0, pages: 0, done: false)), "")
        XCTAssertEqual(khBookStateText(KHReadState(page: 24, pages: 24, done: true)), "Finished")
        XCTAssertEqual(khBookStateText(KHReadState(page: 12, pages: 48, done: false)), "Page 12 of 48")
        XCTAssertEqual(khBookStateText(KHReadState(page: 3, pages: 0, done: false)), "Page 3")
    }
}
