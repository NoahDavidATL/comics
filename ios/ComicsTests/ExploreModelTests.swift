import XCTest

/// Phase 5 (Explore / events / creators) model tests: event
/// progress counting from resolved parts, creator credit
/// matching, and creator directory extraction.
final class ExploreModelTests: XCTestCase {

    func testEventProgressCounts() {
        let reads = ["/a.pdf": KHReadState(page: 20, pages: 20, done: true),
                     "/b.pdf": KHReadState(page: 3, pages: 20, done: false)]
        let p = khEventProgress(resolved: ["/a.pdf", "/b.pdf", nil, "/c.pdf"], reads: reads)
        XCTAssertEqual(p.total, 4)
        XCTAssertEqual(p.owned, 3)
        XCTAssertEqual(p.finished, 1)
    }

    func testEventProgressEmpty() {
        let p = khEventProgress(resolved: [], reads: [:])
        XCTAssertEqual(p, KHEventProgress(total: 0, owned: 0, finished: 0))
    }

    func testCreditMatchTokens() {
        XCTAssertTrue(khCreditMatch("Written by Brian Michael Bendis, drawn by David Marquez", name: "David Marquez"))
        XCTAssertTrue(khCreditMatch("Al Ewing", name: "Al Ewing"))
        XCTAssertFalse(khCreditMatch("Sal Ewing", name: "Al Ewing"))
        XCTAssertFalse(khCreditMatch(nil, name: "Al Ewing"))
        XCTAssertFalse(khCreditMatch("Al Ewing", name: ""))
    }

    func testCreatorDirs() {
        let issues: [(path: String, w: String?, a: String?, c: String?)] = [
            (path: "/lib/Series A (2020)/Series A (2020) #1.pdf", w: "Jane Doe", a: nil, c: nil),
            (path: "/lib/Series A (2020)/Series A (2020) #2.pdf", w: "Someone Else", a: nil, c: nil),
            (path: "/lib/Series B (2021)/Series B (2021) #1.pdf", w: nil, a: "Jane Doe", c: nil),
            (path: "/lib/Series C (2022)/Series C (2022) #1.pdf", w: "Other", a: nil, c: nil),
        ]
        XCTAssertEqual(khCreatorDirs(issues: issues, name: "Jane Doe"),
                       ["/lib/Series A (2020)", "/lib/Series B (2021)"])
    }

    func testVariantLibraryPath() {
        XCTAssertEqual(khLibraryPath(forVariantRel: "Marvel/X (2020)/X (2020) #1.pdf"),
                       "/Documents/Fun & Games/Comics/Marvel/X (2020)/X (2020) #1.pdf")
    }
}
