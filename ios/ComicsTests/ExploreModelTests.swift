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

// MARK: - Batch G (§7 EVF, §8 roles, §17 year cards)

extension ExploreModelTests {
    private func ev(_ n: String, _ y: [Int], _ b: [String] = []) -> KHEvent {
        KHEvent(id: n, n: n, sn: nil, y: y, b: b, o: [], app: nil, pub: "Marvel")
    }

    func testEvDecadeAndFilter() {
        XCTAssertEqual(khEvDecade(2024), "2020s")
        XCTAssertEqual(khEvDecade(1995), "1990s")
        XCTAssertEqual(khEvDecade(1980), "Before 1990")
        let events = [ev("A", [2020, 2021], ["Spider-Man"]),
                      ev("B", [1995, 1996], ["X-Men"]),
                      ev("C", [2022, 2022], ["X-Men", "Spider-Man"])]
        XCTAssertEqual(khEvfFilter(events, chars: [], dec: "2020s").map { $0.n }, ["A", "C"])
        XCTAssertEqual(khEvfFilter(events, chars: ["X-Men"], dec: "").map { $0.n }, ["B", "C"])
        XCTAssertEqual(khEvfFilter(events, chars: ["X-Men"], dec: "2020s").map { $0.n }, ["C"])
        XCTAssertEqual(khEvfCount(events, chars: [], dec: "", otherCount: 4), 7)
        XCTAssertEqual(khEvfCount(events, chars: ["X-Men"], dec: "", otherCount: 4), 2)
    }

    func testEvfSorted() {
        let events = [ev("The Beta", [2000, 2001]), ev("Alpha", [2000, 2003]),
                      ev("Gamma", [1990, 1990])]
        XCTAssertEqual(khEvfSorted(events, sort: .newest).map { $0.n },
                       ["Alpha", "The Beta", "Gamma"])
        XCTAssertEqual(khEvfSorted(events, sort: .oldest).map { $0.n },
                       ["Gamma", "The Beta", "Alpha"])
        XCTAssertEqual(khEvfSorted(events, sort: .az).map { $0.n },
                       ["Alpha", "The Beta", "Gamma"])
        XCTAssertEqual(khEvfSortKey("The Avengers"), "avengers")
        let groups = khEvfGroups(khEvfSorted(events, sort: .newest))
        XCTAssertEqual(groups.map { $0.decade }, ["2000s", "1990s"])
    }

    func testEvfCharCounts() {
        let events = [ev("A", [2020, 2021], ["Spider-Man", "Marvel"]),
                      ev("B", [1995, 1996], ["X-Men"]),
                      ev("C", [2022, 2022], ["X-Men", "Spider-Man"])]
        let counts = khEvfCharCounts(events, dec: "", selected: ["Thor"])
        XCTAssertEqual(counts.map { $0.name }, ["Spider-Man", "X-Men", "Thor"])
        XCTAssertEqual(counts.map { $0.count }, [2, 2, 0])
        let dec = khEvfCharCounts(events, dec: "2020s", selected: [])
        XCTAssertEqual(dec.map { $0.name }, ["Spider-Man", "X-Men"])
    }

    func testCreatorRoles() {
        let dir = khComicsRoot + "Marvel/Foo (2020)"
        let issues: [String: KHIssueCredits] = [
            "Marvel/Foo (2020)/Foo (2020) #1.pdf":
                KHIssueCredits(w: "Ann Writer", a: "Bob Artist", c: nil),
            "Marvel/Foo (2020)/Foo (2020) #2.pdf":
                KHIssueCredits(w: "Ann Writer", a: nil, c: "Bob Artist"),
            "Marvel/Bar (2021)/Bar (2021) #1.pdf":
                KHIssueCredits(w: "Cal Both", a: "Cal Both", c: nil),
        ]
        let roles = khCreatorRoles(issues: issues, validDirs: [dir])
        let ann = roles[khCrNameKey("Ann Writer")]
        XCTAssertEqual(ann?.wr, 2)
        XCTAssertEqual(ann?.dirs.count, 1)
        XCTAssertEqual(ann?.roles, ["writers"])
        let bob = roles[khCrNameKey("Bob Artist")]
        XCTAssertEqual(bob?.ar, 1)
        XCTAssertEqual(bob?.cv, 1)
        XCTAssertEqual(bob?.roles, ["artists"])
        // Bar's dir is not valid: Cal never lands.
        XCTAssertNil(roles[khCrNameKey("Cal Both")])
        XCTAssertEqual(khCrNameKey("José García"), "josegarcia")
        XCTAssertEqual(khCrSortKey("The Hood"), "hood")
    }

    func testCrSorted() {
        let people = [(name: "Zed", count: 3), (name: "Amy", count: 5),
                      (name: "The Bob", count: 5)]
        XCTAssertEqual(khCrSorted(people, sort: .pop).map { $0.name },
                       ["Amy", "The Bob", "Zed"])
        XCTAssertEqual(khCrSorted(people, sort: .az).map { $0.name },
                       ["Amy", "The Bob", "Zed"])
        XCTAssertEqual(khCrSorted(people, sort: .za).map { $0.name },
                       ["Zed", "The Bob", "Amy"])
        XCTAssertEqual(KHCrSort.pop.next, .az)
        XCTAssertEqual(KHCrSort.za.next, .pop)
    }

    func testYearBestIssue() {
        let dir = khComicsRoot + "Marvel/Foo (2020)"
        let iss: [String: KHIssueMeta] = [
            "Marvel/Foo (2020)/Foo (2020) #1.pdf": KHIssueMeta(date: "2020-03-04"),
            "Marvel/Foo (2020)/Foo (2020) #2.pdf": KHIssueMeta(date: "2020-11-02"),
            "Marvel/Foo (2020)/Foo (2020) #3.pdf": KHIssueMeta(date: "2021-01-05"),
        ]
        let best = khYearBestIssue(iss: iss, dir: dir, year: 2020)
        XCTAssertEqual(best?.date, "2020-11-02")
        XCTAssertEqual(best?.path, dir + "/Foo (2020) #2.pdf")
        XCTAssertNil(khYearBestIssue(iss: iss, dir: dir, year: 2019))
        XCTAssertEqual(khFmtDate("2020-11-02"), "Nov 2, 2020")
    }
}

// MARK: - Explore global search helpers (§13)

final class GsHelperTests: XCTestCase {
    func testGsRank() {
        // qn arrives pre-normalized (the parsed query terms
        // joined with spaces), as in the web's gsRank calls.
        XCTAssertEqual(khGsRank("Spider-Man", "spider man"), 0)
        XCTAssertEqual(khGsRank("Spider-Gwen", "spider"), 1)
        XCTAssertEqual(khGsRank("The Amazing Spider-Man", "spider"), 2)
        XCTAssertEqual(khGsRank("Hulk", "spider"), 3)
    }

    func testGsTitle() {
        XCTAssertEqual(khGsTitle("12 issues"), "12 Issues")
        XCTAssertEqual(khGsTitle("1 book"), "1 Book")
        XCTAssertEqual(khGsTitle("3 Series"), "3 Series")
        XCTAssertEqual(khGsTitle("Marvel \u{00B7} 5 issues \u{00B7} 2 books"),
                       "Marvel \u{00B7} 5 Issues \u{00B7} 2 Books")
    }

    func testGsGroupOrder() {
        XCTAssertEqual(Array(khGsGroupOrder(activeTab: "Characters").prefix(2)),
                       ["chars", "teams"])
        XCTAssertEqual(khGsGroupOrder(activeTab: "Events").first, "events")
        XCTAssertEqual(khGsGroupOrder(activeTab: "Years").first, "years")
        XCTAssertEqual(khGsGroupOrder(activeTab: "Events").count, 9)
    }

    func testGsFanPaths() {
        let paths = ["/c/A (2000)/A (2000) #1.pdf",
                     "/c/A (2000)/A (2000) #2.pdf",
                     "/c/B (2001)/B (2001) #1.pdf",
                     "/c/C (2002)/C (2002) #1.pdf",
                     "/c/D (2003)/D (2003) #1.pdf"]
        let fan = khGsFanPaths(paths) { $0.contains("C (2002)") ? nil : $0 }
        XCTAssertEqual(fan, [paths[0], paths[2], paths[4]])
    }
}
