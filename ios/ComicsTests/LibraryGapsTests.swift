import XCTest

/// §2 Library gap ports: fmtOf classification + the A–Z
/// visibility rule, the Publishers rows (web order + counts),
/// the watched-entity toggle, and followBook resolution.
final class LibraryGapsTests: XCTestCase {

    private func lite(_ n: String, p: String = "Marvel", m: Bool = false,
                      c: Int = 3, ni: Int? = nil, nb: Int? = nil,
                      d: String? = nil) -> KHSeriesLite {
        KHSeriesLite(d: d ?? "/lib/" + n, n: n, p: p, c: c, k: "", v: nil, lg: false,
                     f: nil, m: m, one: false, ni: ni, nb: nb, dup: false, deep: true,
                     hasCover: true)
    }

    // MARK: fmtOf / visibility

    func testFmtOf() {
        XCTAssertEqual(khFmtOf(nil), "b")
        XCTAssertEqual(khFmtOf(lite("M", m: true)), "i")
        XCTAssertEqual(khFmtOf(lite("S", c: 5, ni: 5, nb: 0)), "i")
        XCTAssertEqual(khFmtOf(lite("S", c: 5, ni: 0, nb: 5)), "b")
        XCTAssertEqual(khFmtOf(lite("S", c: 5, ni: 3, nb: 2)), "bi")
        // nb nil: books = c - ni.
        XCTAssertEqual(khFmtOf(lite("S", c: 5, ni: 5, nb: nil)), "i")
        XCTAssertEqual(khFmtOf(lite("S", c: 5, ni: 2, nb: nil)), "bi")
    }

    func testFmtVisible() {
        let issuesOnly = lite("S", c: 5, ni: 5, nb: 0)
        let booksOnly = lite("S", c: 5, ni: 0, nb: 5)
        let both = lite("S", c: 5, ni: 3, nb: 2)
        XCTAssertTrue(khFmtVisible(issuesOnly, fmt: "all"))
        XCTAssertFalse(khFmtVisible(issuesOnly, fmt: "books"))
        XCTAssertTrue(khFmtVisible(issuesOnly, fmt: "issues"))
        XCTAssertFalse(khFmtVisible(booksOnly, fmt: "issues"))
        XCTAssertTrue(khFmtVisible(both, fmt: "books"))
        XCTAssertTrue(khFmtVisible(both, fmt: "issues"))
    }

    // MARK: Publisher rows

    func testPublisherRowsComicsKind() {
        let pool = [
            lite("Beta", p: "DC", c: 4, ni: 4, nb: 0),
            lite("Alpha", p: "Marvel", c: 10, ni: 6, nb: 4),
            lite("Gamma", p: "Marvel", c: 2, ni: 0, nb: nil), // books = 2
            lite("Mag One", p: "Magazines", m: true, c: 12),
        ]
        let rows = khPublisherRows(pool, format: .comics)
        XCTAssertEqual(rows.map { $0.name }, ["DC", "Marvel"])  // A–Z
        XCTAssertEqual(rows[1].seriesCount, 2)
        XCTAssertEqual(rows[1].books, 6)
        XCTAssertEqual(rows[1].issues, 6)
        XCTAssertEqual(rows[1].fanDirs.count, 2)
        XCTAssertEqual(khPublisherCountsText(rows[1]), "2 series · 6 books · 6 issues")
        XCTAssertEqual(khPublisherCountsText(rows[0]), "1 series · 4 issues")
    }

    func testPublisherRowsMagazinesAndAll() {
        let pool = [
            lite("Alpha", p: "Marvel", c: 10, ni: 6, nb: 4),
            lite("Zebra Mag", p: "Magazines", m: true, c: 12),
            lite("Apple Mag", p: "Magazines", m: true, c: 1),
        ]
        let mags = khPublisherRows(pool, format: .magazines)
        XCTAssertEqual(mags.map { $0.name }, ["Apple Mag", "Zebra Mag"])
        XCTAssertEqual(mags[0].magDir, "/lib/Apple Mag")
        XCTAssertEqual(khPublisherCountsText(mags[0]), "1 issue")
        XCTAssertEqual(khPublisherCountsText(mags[1]), "12 issues")
        let all = khPublisherRows(pool, format: .all)
        XCTAssertEqual(all.map { $0.name }, ["Apple Mag", "Marvel", "Zebra Mag"])
    }

    // MARK: Watched toggles

    func testWfToggle() {
        XCTAssertTrue(khWfHas(["Todd Nauck"], "todd nauck"))
        XCTAssertFalse(khWfHas(["Todd Nauck"], "Other"))
        XCTAssertEqual(khWfToggled(["A", "B"], "b"), ["A"])
        XCTAssertEqual(khWfToggled(["A"], "C"), ["A", "C"])
        let big = (0..<250).map { "n\($0)" }
        let capped = khWfToggled(big, "new")
        XCTAssertEqual(capped.count, 200)
        XCTAssertEqual(capped.last, "new")
    }

    // MARK: followBook

    func testFollowBook() {
        let series = [lite("Test (2020)", c: 3, ni: 3, nb: 0, d: "/lib/Test (2020)")]
        let books = [
            KHBookRow(path: "/lib/Test (2020)/Test (2020) #1.pdf", t: "Test (2020) #1", k: "", v: nil),
            KHBookRow(path: "/lib/Test (2020)/Test (2020) #2.pdf", t: "Test (2020) #2", k: "", v: nil),
        ]
        let f = KHPrefFollow(id: "9", t: "Test", y: "2020", no: "#2", fri: "2027-01-01", img: "")
        XCTAssertEqual(khFollowBook(follow: f, series: series, books: books)?.path,
                       "/lib/Test (2020)/Test (2020) #2.pdf")
        let missing = KHPrefFollow(id: "9", t: "Test", y: "2020", no: "#7", fri: "2027-01-01", img: "")
        XCTAssertNil(khFollowBook(follow: missing, series: series, books: books))
        let other = KHPrefFollow(id: "9", t: "Nope", y: "2020", no: "#1", fri: "2027-01-01", img: "")
        XCTAssertNil(khFollowBook(follow: other, series: series, books: books))
        XCTAssertEqual(khFollowIssueNumber("#12"), 12)
        XCTAssertNil(khFollowIssueNumber("Annual"))
        XCTAssertEqual(khBookIssueNumber("Test # 003"), 3)
        XCTAssertNil(khBookIssueNumber("Test Book"))
    }
}
