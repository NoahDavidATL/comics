import XCTest

/// Batch E (§12): the Reading Order page model — cf years,
/// counts, kid collection, and buildOrderSegments, pinned
/// against home.js (cfExtractYear / cfYearRange / ordCount /
/// khOrdKids' exploreSheet loop / buildOrderSegments).
final class OrdersModelTests: XCTestCase {

    private func p(_ rel: String) -> String { khComicsRoot + rel }

    func testCfExtractYear() {
        let path = p("Marvel/Foo (2019)/Foo (2019) #1.pdf")
        XCTAssertEqual(khCfExtractYear(path, iss: [:], yrs: nil), 2019)
        // The issues-index date wins over the path year.
        let rel = "Marvel/Foo (2019)/Foo (2019) #1.pdf"
        XCTAssertEqual(khCfExtractYear(path, iss: [rel: KHIssueMeta(date: "2007-05-01")],
                                       yrs: nil), 2007)
        XCTAssertEqual(khCfExtractYear(p("Marvel/Bar/Bar #1.pdf"), iss: [:], yrs: nil), 0)
    }

    func testYearRangeAndFirst() {
        let paths = [p("Marvel/Foo (2019)/Foo (2019) #1.pdf"),
                     p("Marvel/Foo (2019)/Foo (2019) #2.pdf"),
                     p("Marvel/Baz (2021)/Baz (2021) #1.pdf")]
        XCTAssertEqual(khCfYearRange(paths, iss: [:], yrs: nil), "2019\u{2013}2021")
        XCTAssertEqual(khCfYearRange([paths[0]], iss: [:], yrs: nil), "2019")
        XCTAssertEqual(khCfFirstYear(paths, iss: [:], yrs: nil), 2019)
        XCTAssertEqual(khCfYearRange([], iss: [:], yrs: nil), "")
    }

    func testCounts() {
        let issues = [p("Marvel/Foo (2019)/Foo (2019) #1.pdf"),
                      p("Marvel/Foo (2019)/Foo (2019) #2.pdf")]
        let book = p("Marvel/Foo (2019)/Foo (2019) Vol. 1.pdf")
        XCTAssertEqual(khNBooksOrIssues(issues), "2 Issues")
        XCTAssertEqual(khNBooksOrIssues([book]), "1 Book")
        XCTAssertEqual(khNBooksOrIssues(issues + [book]), "1 Book \u{00B7} 2 Issues")
        XCTAssertEqual(khReadPctLabel(3, 12), "3/12 Read - 25%")
        XCTAssertEqual(khXoProg(0, 5).text, "5 Issues")
        XCTAssertEqual(khXoProg(1, 4).text, "4 Issues \u{00B7} 1/4 Read")
        XCTAssertEqual(khXoProg(1, 4).pct, 25)
        XCTAssertEqual(khXoProg(0, 0).text, "No Issues Yet")
    }

    func testOrdCount() {
        let g = KHOrderGroup(n: "Saga", p: [], of: 9, d: nil)
        let own = (1...5).map { "Marvel/Foo (2019)/Foo (2019) #\($0).pdf" }
        XCTAssertEqual(khOrdCount(g, own: own, reads: [:]), "5 of 9 Issues")
        let full = (1...5).map { p("Marvel/Foo (2019)/Foo (2019) #\($0).pdf") }
        var reads: [String: KHReadState] = [:]
        reads[full[0]] = KHReadState(page: 10, pages: 10, done: true)
        reads[full[1]] = KHReadState(page: 10, pages: 10, done: true)
        XCTAssertEqual(khOrdCount(g, own: own, reads: reads), "2 of 5 read")
    }

    func testOrdKids() {
        func g(_ n: String, _ d: Int?) -> KHOrderGroup {
            KHOrderGroup(n: n, p: [], of: nil, d: d)
        }
        let groups = [g("Parent", 0), g("Kid A", 1), g("Kid B", 1),
                      g("Grandkid", 2), g("Next Top", 0), g("Other Kid", 1)]
        // Only direct children with owned books, stopping at
        // the next d <= parent group.
        XCTAssertEqual(khOrdKids(groups, gi: 0, ownedCounts: [5, 3, 0, 2, 4, 1]), [1])
        XCTAssertEqual(khOrdKids(groups, gi: 4, ownedCounts: [5, 3, 0, 2, 4, 1]), [5])
        XCTAssertEqual(khOrdKids(groups, gi: 0, ownedCounts: [0, 0, 0, 0, 0, 0]), [])
    }

    func testSegmentsEventAccumulatesAndRunsMerge() {
        let a1 = p("Marvel/Alpha (2020)/Alpha (2020) #1.pdf")
        let a2 = p("Marvel/Alpha (2020)/Alpha (2020) #2.pdf")
        let e1 = p("Marvel/Event (2020)/Event (2020) #1.pdf")
        let e2 = p("Marvel/Event (2020)/Event (2020) #2.pdf")
        let kid = KHOrderKid(index: 7, title: "The Event", blurb: "Boom.",
                             ownedPaths: [e1, e2])
        let paths = [a1, e1, a2, e2]
        let segs = khBuildOrderSegments(paths: paths, kids: [kid], reads: [:],
                                        iss: [:], yrs: nil,
                                        seriesNames: [khDirOf(a1): "Alpha"])
        // With kids present, the run paths merge into ONE run
        // segment even across the event's interruption? No —
        // the event segment breaks the run: [run(a1), event,
        // run(a2)] with the event accumulating both its paths.
        XCTAssertEqual(segs.map { $0.type }, ["run", "event", "run"])
        XCTAssertEqual(segs[1].paths, [e1, e2])
        XCTAssertEqual(segs[1].title, "The Event")
        XCTAssertEqual(segs[1].blurb, "Boom.")
        XCTAssertEqual(segs[1].primary, true)
        XCTAssertEqual(segs[0].title, "Alpha")
        XCTAssertEqual(segs[0].years, "2020")
    }

    func testSegmentsNoKidsYearSplit() {
        let a1 = p("Marvel/Alpha (2020)/Alpha (2020) #1.pdf")
        let b1 = p("Marvel/Beta (2021)/Beta (2021) #1.pdf")
        let a2 = p("Marvel/Alpha (2020)/Alpha (2020) #2.pdf")
        let segs = khBuildOrderSegments(paths: [a1, b1, a2], kids: [], reads: [:],
                                        iss: [:], yrs: nil, seriesNames: [:])
        // No kids: a run continues only within its year, so
        // each year starts a new segment.
        XCTAssertEqual(segs.count, 3)
        XCTAssertEqual(segs.map { $0.year }, [2020, 2021, 2020])
    }

    func testSegmentReadState() {
        let a1 = p("Marvel/Alpha (2020)/Alpha (2020) #1.pdf")
        let a2 = p("Marvel/Alpha (2020)/Alpha (2020) #2.pdf")
        var reads: [String: KHReadState] = [:]
        reads[a1] = KHReadState(page: 9, pages: 9, done: true)
        reads[a2] = KHReadState(page: 9, pages: 9, done: true)
        let segs = khBuildOrderSegments(paths: [a1, a2], kids: [], reads: reads,
                                        iss: [:], yrs: nil, seriesNames: [:])
        XCTAssertEqual(segs.count, 1)
        XCTAssertEqual(segs[0].read, 2)
        XCTAssertEqual(segs[0].done, true)
    }
}

    /// Reading-order groups named for a curated hero open the
    /// curated order (web curatedHeroForGroup / ordKey).
    func testCuratedHeroForGroup() {
        let heroes = ["X-Men", "Spider-Man", "Batman", "Superman", "Fantastic Four", "Thanos"]
        for h in heroes {
            XCTAssertEqual(khCuratedHeroForGroup(h, heroes: heroes), h)
        }
        XCTAssertEqual(khCuratedHeroForGroup("spider man", heroes: heroes), "Spider-Man")
        XCTAssertNil(khCuratedHeroForGroup("The Avengers", heroes: heroes))
        XCTAssertNil(khCuratedHeroForGroup("Civil War", heroes: heroes))
    }
