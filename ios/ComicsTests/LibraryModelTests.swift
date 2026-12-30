import XCTest

/// Phase 4 (native Library) model tests: A–Z sectioning with the
/// "#" bucket last, publisher grouping under the format toggle,
/// Following status text, and Downloads grouping/totals.
final class LibraryModelTests: XCTestCase {

    private func lite(_ n: String, p: String = "Marvel", m: Bool = false, d: String? = nil) -> KHSeriesLite {
        KHSeriesLite(d: d ?? "/lib/" + n, n: n, p: p, c: 3, k: "", v: nil, lg: false,
                     f: nil, m: m, one: true, ni: nil, nb: nil, dup: false, deep: true,
                     hasCover: true)
    }

    func testAZKey() {
        XCTAssertEqual(khAZKey("Saga (2012)"), "S")
        XCTAssertEqual(khAZKey("batman"), "B")
        XCTAssertEqual(khAZKey("1602"), "#")
        XCTAssertEqual(khAZKey("  X-Men"), "X")
        XCTAssertEqual(khAZKey(""), "#")
    }

    func testAZSectionsSortAndHashLast() {
        let sections = khAZSections([lite("Saga"), lite("1602"), lite("Batman"), lite("Aquaman")])
        XCTAssertEqual(sections.map { $0.letter }, ["A", "B", "S", "#"])
        XCTAssertEqual(sections[0].rows.map { $0.n }, ["Aquaman"])
    }

    func testPublisherGroupsFormatFilter() {
        let pool = [lite("A"), lite("B"), lite("Mag A", p: "Zine", m: true), lite("C", p: "DC")]
        let comics = khPublisherGroups(pool, format: .comics)
        XCTAssertEqual(Set(comics.map { $0.name }), ["Marvel", "DC"])
        let mags = khPublisherGroups(pool, format: .magazines)
        XCTAssertEqual(mags.map { $0.name }, ["Zine"])
        let all = khPublisherGroups(pool, format: .all)
        XCTAssertEqual(all.first?.name, "Marvel") // biggest group first
        XCTAssertEqual(all.first?.series.count, 2)
    }

    func testFollowStatusOwnedWins() {
        XCTAssertEqual(khFollowStatus(owned: true, fri: "2026-01-02", today: Date()), "In your library")
    }

    func testFollowStatusDates() {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.timeZone = TimeZone(identifier: "America/New_York")
        let today = fmt.date(from: "2026-12-30")!
        let future = khFollowStatus(owned: false, fri: "2027-01-06", today: today)
        XCTAssertTrue(future.contains("In 7 days"), future)
        let tomorrow = khFollowStatus(owned: false, fri: "2026-12-31", today: today)
        XCTAssertTrue(tomorrow.contains("Tomorrow"), tomorrow)
        let due = khFollowStatus(owned: false, fri: "2026-12-25", today: today)
        XCTAssertTrue(due.hasPrefix("Due "), due)
        XCTAssertEqual(khFollowStatus(owned: false, fri: "junk", today: today), "")
    }

    func testDownloadGroupsAndByteText() {
        let items: [(path: String, seriesDir: String, series: String, size: Int64, savedAt: Double)] = [
            (path: "/s1/a.pdf", seriesDir: "/s1", series: "S1", size: 100, savedAt: 10),
            (path: "/s1/b.pdf", seriesDir: "/s1", series: "S1", size: 250, savedAt: 20),
            (path: "/s2/a.pdf", seriesDir: "/s2", series: "S2", size: 50, savedAt: 15),
        ]
        let groups = khDownloadGroups(items)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.first?.seriesDir, "/s1") // latest activity first
        XCTAssertEqual(groups.first?.totalSize, 350)
        XCTAssertEqual(groups.first?.paths.count, 2)
        XCTAssertEqual(khByteText(500), "500 B")
        XCTAssertEqual(khByteText(2 * 1_048_576), "2 MB")
        XCTAssertEqual(khByteText(1_073_741_824), "1.0 GB")
    }
}
