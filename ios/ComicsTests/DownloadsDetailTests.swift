import XCTest

/// §14 Downloads detail logic: issue ordering (annuals last),
/// live-state text, read-state text, group pending priority.
final class DownloadsDetailTests: XCTestCase {

    private func item(_ issueNum: String, _ title: String) -> (issueNum: String, title: String, path: String) {
        (issueNum: issueNum, title: title, path: "/c/S (2000)/" + title + ".pdf")
    }

    func testIssueNumExtraction() {
        XCTAssertEqual(khDownloadIssueNum(issueNum: "12", title: "X", path: "/c/X.pdf"), 12)
        XCTAssertEqual(khDownloadIssueNum(issueNum: "", title: "Saga #7", path: "/c/x.pdf"), 7)
        XCTAssertEqual(khDownloadIssueNum(issueNum: "", title: "Saga Annual 2", path: "/c/x.pdf"), 2)
        XCTAssertNil(khDownloadIssueNum(issueNum: "", title: "Saga", path: "/c/x.pdf"))
    }

    func testCompareOrdering() {
        var items = [
            item("", "S Annual #1"),
            item("10", "S #10"),
            item("2", "S #2"),
            item("", "S Special #1"),
            item("1", "S #1"),
            item("", "S Unnumbered"),
        ]
        items.sort(by: khCompareDownloadIssues)
        XCTAssertEqual(items.map { $0.title },
                       ["S #1", "S #2", "S #10",
                        "S Annual #1", "S Special #1", "S Unnumbered"])
    }

    func testStateText() {
        XCTAssertEqual(khNdStateText(state: "downloading", pct: 42), "Downloading \u{00B7} 42%")
        XCTAssertEqual(khNdStateText(state: "waiting", pct: 0), "Waiting")
        XCTAssertEqual(khNdStateText(state: "failed", pct: 0), "Failed")
        XCTAssertEqual(khNdStateText(state: "done", pct: 100), "")
    }

    func testReadingText() {
        XCTAssertEqual(khNdReadingText(done: true, page: 9, pages: 9, smart: true), "Read")
        XCTAssertEqual(khNdReadingText(done: false, page: 5, pages: 22, smart: false),
                       "Page 5 of 22")
        XCTAssertEqual(khNdReadingText(done: false, page: 5, pages: nil, smart: true),
                       "Page 5 \u{00B7} Smart")
        XCTAssertEqual(khNdReadingText(done: false, page: 0, pages: 22, smart: true),
                       "Unread \u{00B7} Smart")
        XCTAssertEqual(khNdReadingText(done: false, page: 1, pages: 22, smart: false),
                       "Unread")
    }

    func testGroupPendingPriority() {
        XCTAssertEqual(khGroupPendingState(["done", "failed", "waiting"]), "waiting")
        XCTAssertEqual(khGroupPendingState(["failed", "downloading"]), "downloading")
        XCTAssertEqual(khGroupPendingState(["failed"]), "failed")
        XCTAssertNil(khGroupPendingState(["done"]))
    }
}
