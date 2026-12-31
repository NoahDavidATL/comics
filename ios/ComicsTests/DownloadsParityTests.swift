import XCTest

/// Downloads parity helpers: single-book groups, issue labels,
/// the issue menu download entry, offline launch routing, and
/// Search read checks.
final class DownloadsParityTests: XCTestCase {

    func testIssueLabel() {
        XCTAssertEqual(khNdIssueLabel(issueNum: "3", title: "X", path: "/c/X.pdf"), "#3")
        XCTAssertEqual(khNdIssueLabel(issueNum: "#4", title: "X", path: "/c/X.pdf"), "#4")
        XCTAssertEqual(khNdIssueLabel(issueNum: "", title: "Saga #7", path: "/c/Saga #7.pdf"), "#7")
        XCTAssertEqual(khNdIssueLabel(issueNum: "", title: "Some Book", path: "/c/Some Book.pdf"), "Some Book")
    }

    func testSingleBookGroups() {
        // A series with several issues and one download is a series row.
        XCTAssertFalse(khNdIsSingle(itemCount: 1, title: "Amazing Spider-Man (2022) #1",
                                   series: "Amazing Spider-Man (2022)",
                                   seriesCount: 60, seriesNi: 60, seriesNb: 0))
        // Two downloads are never a single book.
        XCTAssertFalse(khNdIsSingle(itemCount: 2, title: "Book One-Shot", series: "Book",
                                    seriesCount: 1, seriesNi: 1, seriesNb: 0))
        // A one-issue series.
        XCTAssertTrue(khNdIsSingle(itemCount: 1, title: "X-Men '97 #1", series: "X-Men '97",
                                   seriesCount: 1, seriesNi: 1, seriesNb: 0))
        // Named one-shots / complete editions.
        XCTAssertTrue(khNdIsSingle(itemCount: 1, title: "Marvel One-Shot", series: "",
                                   seriesCount: nil, seriesNi: nil, seriesNb: nil))
        XCTAssertTrue(khNdIsSingle(itemCount: 1, title: "Watchmen Complete Edition", series: "",
                                   seriesCount: nil, seriesNi: nil, seriesNb: nil))
        // A lone volume of a series that also has books.
        // The web's volume rule applies regardless of series size.
        XCTAssertTrue(khNdIsSingle(itemCount: 1, title: "Saga Vol. 2", series: "Saga",
                                   seriesCount: 5, seriesNi: 0, seriesNb: 5))
        XCTAssertFalse(khNdIsSingle(itemCount: 1, title: "Saga Vol. 2 #3", series: "Saga",
                                    seriesCount: 5, seriesNi: 5, seriesNb: 0))
        XCTAssertTrue(khNdIsSingle(itemCount: 1, title: "Saga Vol. 2", series: "Saga",
                                   seriesCount: nil, seriesNi: nil, seriesNb: nil))
    }

    func testIssueMenuDownloadAction() {
        XCTAssertEqual(khIssueMenuDownload(downloaded: false, liveState: nil, pct: 0), .download)
        XCTAssertEqual(khIssueMenuDownload(downloaded: false, liveState: "failed", pct: 0), .download)
        XCTAssertEqual(khIssueMenuDownload(downloaded: false, liveState: "downloading", pct: 42), .cancel(pct: 42))
        XCTAssertEqual(khIssueMenuDownload(downloaded: false, liveState: "waiting", pct: 0), .cancel(pct: 0))
        XCTAssertEqual(khIssueMenuDownload(downloaded: true, liveState: nil, pct: 0), .remove)
        XCTAssertEqual(KHIssueMenuDownload.cancel(pct: 42).label, "Cancel Download (42%)")
    }

    func testOfflineLaunchRouting() {
        XCTAssertTrue(khOfflineLaunchRoutesToDownloads(offline: true, launchExempt: false))
        XCTAssertFalse(khOfflineLaunchRoutesToDownloads(offline: false, launchExempt: false))
        XCTAssertFalse(khOfflineLaunchRoutesToDownloads(offline: true, launchExempt: true))
    }

    func testSearchReadChecks() {
        let dir = "/Documents/Fun & Games/Comics/Marvel/Saga (2012)"
        let p1 = dir + "/Saga (2012) #1.pdf"
        let p2 = dir + "/Saga (2012) #2.pdf"
        var reads: [String: KHReadState] = [p1: KHReadState(page: 20, pages: 20, done: true)]
        XCTAssertTrue(khSearchRowIsRead(id: "issue:" + p1, seriesDir: nil, issuePath: p1, seriesCount: nil, reads: reads))
        XCTAssertFalse(khSearchRowIsRead(id: "issue:" + p2, seriesDir: nil, issuePath: p2, seriesCount: nil, reads: reads))
        XCTAssertFalse(khSearchRowIsRead(id: "series:" + dir, seriesDir: dir, issuePath: nil, seriesCount: 2, reads: reads))
        reads[p2] = KHReadState(page: 20, pages: 20, done: true)
        XCTAssertTrue(khSearchRowIsRead(id: "series:" + dir, seriesDir: dir, issuePath: nil, seriesCount: 2, reads: reads))
        XCTAssertFalse(khSearchRowIsRead(id: "series:" + dir, seriesDir: dir, issuePath: nil, seriesCount: 0, reads: reads))
        XCTAssertFalse(khSearchRowIsRead(id: "creator:Brian K. Vaughan", seriesDir: nil, issuePath: nil, seriesCount: nil, reads: reads))
    }
}
