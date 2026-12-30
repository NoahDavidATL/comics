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

    // MARK: Web parity structure (Dec 30)

    func testExploreTabsMatchWebOrder() {
        XCTAssertEqual(khExploreTabs,
                       ["Events", "Characters", "Locations", "Creators", "Reading Orders", "Years"])
    }

    func testCharImageSlugs() {
        XCTAssertEqual(khCharImageSlug("Spider-Man"), "spider-man")
        XCTAssertEqual(khCharImageSlug("Guardians of the Galaxy"), "guardians")
        XCTAssertNil(khCharImageSlug("No Such Character"))
    }

    private func event(_ id: String, _ name: String, _ years: [Int]) -> KHEvent {
        KHEvent(id: id, n: name, sn: nil, y: years, b: [], o: [], app: nil, pub: "Marvel")
    }

    func testEventsByDecadeGroupingAndLabels() {
        let evs = [event("a", "Alpha", [2021]),
                   event("b", "Beta", [2024, 2025]),
                   event("c", "Gamma", [1998]),
                   event("d", "Delta", [1985])]
        let groups = khEventsByDecade(evs, sort: .newest)
        XCTAssertEqual(groups.map { $0.decade }, [2020, 1990, 1980])
        XCTAssertEqual(groups.first?.events.map { $0.id }, ["b", "a"]) // newest first inside
        XCTAssertEqual(khDecadeLabel(2020), "2020s")
        XCTAssertEqual(khDecadeLabel(1980), "Before 1990")
        XCTAssertEqual(khEventYearsText(evs[1]), "2024–2025")
        XCTAssertEqual(khEventYearsText(evs[0]), "2021")
        let az = khEventsByDecade(evs, sort: .az)
        XCTAssertEqual(az.first?.events.map { $0.id }, ["a", "b"])
    }

    func testVariantLibraryPath() {
        XCTAssertEqual(khLibraryPath(forVariantRel: "Marvel/X (2020)/X (2020) #1.pdf"),
                       "/Documents/Fun & Games/Comics/Marvel/X (2020)/X (2020) #1.pdf")
    }
}
