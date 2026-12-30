import XCTest

/// §10/§16 character / location / topic page logic: the FA
/// debut table + resolver, seriesIssuesText, the merged
/// reading-order merge (charOrderFrom), the curated-order
/// engine (coResolve), the character events timeline data,
/// cfEventsForApps, and locEvKey.
final class CharPageModelTests: XCTestCase {

    // MARK: Debuts

    func testDebutTableShape() {
        XCTAssertEqual(khDebuts.count, 50)
        XCTAssertEqual(khDebuts.first?.name, "Spider-Man")
        XCTAssertEqual(khDebutFor("Spider-Man")?.title, "Amazing Fantasy #15")
        XCTAssertEqual(khDebutFor("Spider-Man")?.art, "spider-man")
        XCTAssertNil(khDebutFor("Squirrel Girl"))
        // Every FAART name in the web table has an art slug here.
        XCTAssertEqual(khDebuts.filter { $0.art != nil }.count, 20)
    }

    func testTitleKey() {
        XCTAssertEqual(khTitleKey("The Amazing Spider-Man (1999)"), "amazingspiderman")
        XCTAssertEqual(khTitleKey("X-Men"), "xmen")
        XCTAssertEqual(khTitleKey("The X-Men"), "xmen")
    }

    func testResolveDebut() {
        let d = khDebutFor("Spider-Man")!
        let series: [(dir: String, name: String, year: Int, books: [String])] = [
            (dir: "Marvel/Amazing Fantasy (1962)",
             name: "Amazing Fantasy (1962)", year: 1962,
             books: ["/Documents/Fun & Games/Comics/Marvel/Amazing Fantasy (1962)/Amazing Fantasy (1962) #15.pdf",
                     "/Documents/Fun & Games/Comics/Marvel/Amazing Fantasy (1962)/Amazing Fantasy (1962) #16.pdf"]),
            (dir: "Marvel/Amazing Fantasy (2099)",
             name: "Amazing Fantasy (2099)", year: 2099,
             books: ["/Documents/Fun & Games/Comics/Marvel/Amazing Fantasy (2099)/Amazing Fantasy (2099) #15.pdf"]),
        ]
        let hit = khResolveDebut(d, series: series)
        XCTAssertEqual(hit, series[0].books[0])
        // #150 must not match #15.
        let miss: [(dir: String, name: String, year: Int, books: [String])] = [
            (dir: "Marvel/Amazing Fantasy (1962)", name: "Amazing Fantasy (1962)",
             year: 1962,
             books: ["/x/Amazing Fantasy (1962) #150.pdf"]),
        ]
        XCTAssertNil(khResolveDebut(d, series: miss))
    }

    // MARK: seriesIssuesText / latestPath

    private func lite(_ d: String, c: Int, ni: Int?, nb: Int?, f: String? = nil) -> KHSeriesLite {
        KHSeriesLite(d: d, n: d, p: "Marvel", c: c, k: "", v: nil, lg: false,
                     f: f, m: false, one: false, ni: ni, nb: nb, dup: false,
                     deep: false, hasCover: false)
    }

    func testSeriesIssuesText() {
        XCTAssertEqual(khSeriesIssuesText([lite("A", c: 10, ni: 8, nb: 2)]),
                       "1 Series \u{00B7} 8 Issues \u{00B7} 2 Books")
        XCTAssertEqual(khSeriesIssuesText([lite("A", c: 1, ni: 1, nb: 0)]),
                       "1 Series \u{00B7} 1 Issue")
        // nb falls back to c - ni.
        XCTAssertEqual(khSeriesIssuesText([lite("A", c: 5, ni: nil, nb: nil)]),
                       "1 Series \u{00B7} 5 Issues")
    }

    func testLatestPath() {
        let a = lite("A", c: 1, ni: 1, nb: 0, f: "/x/a1.pdf")
        let b = lite("B", c: 1, ni: 1, nb: 0, f: "/x/b1.pdf")
        let yrs: [String: (date: String, path: String)] = [
            "A": (date: "2020-05-01", path: "/x/a9.pdf"),
            "B": (date: "2023-01-15", path: "/x/b7.pdf"),
        ]
        XCTAssertEqual(khLatestPath([a, b], yrsLatest: yrs) { _ in 2000 }, "/x/b7.pdf")
        // Fallback: newest-year series' first book.
        XCTAssertEqual(khLatestPath([a, b], yrsLatest: [:]) { $0.d == "A" ? 1990 : 2001 },
                       "/x/b1.pdf")
    }

    // MARK: charOrderFrom

    func testCharOrderFromMergesAndDedupes() {
        let base = ["/c/S (2000)/S (2000) #1.pdf", "/c/S (2000)/S (2000) #2.pdf"]
        let adds: [(rel: String, year: Int, name: String, books: [String])] = [
            (rel: "1999-06-01", year: 1999, name: "Early",
             books: ["/c/E (1999)/E (1999) #1.pdf",
                     "/c/S (2000)/S (2000) #1.pdf"]), // dup of base, dropped
        ]
        let out = khCharOrderFrom(base: base, adds: adds, evOf: [:]) { p in
            p.contains("E (1999)") ? "1999-06-01" : "2000-03-01"
        }
        XCTAssertEqual(out, ["/c/E (1999)/E (1999) #1.pdf"] + base)
    }

    func testCharOrderFromKeepsEventBlockTogether() {
        // The add block's date falls INSIDE an event's run: the
        // insertion backs off to before the whole event block.
        let ev1 = "/c/Ev (2010)/Ev (2010) #1.pdf"
        let ev2 = "/c/Ev (2010)/Ev (2010) #2.pdf"
        let base = ["/c/A (2009)/A (2009) #1.pdf", ev1, ev2, "/c/Z (2011)/Z (2011) #1.pdf"]
        let adds: [(rel: String, year: Int, name: String, books: [String])] = [
            (rel: "2010-06-01", year: 2010, name: "Mid",
             books: ["/c/M (2010)/M (2010) #1.pdf"]),
        ]
        let rels: [String: String] = [
            "/c/A (2009)/A (2009) #1.pdf": "2009-01-01",
            ev1: "2010-01-01", ev2: "2010-12-01",
            "/c/Z (2011)/Z (2011) #1.pdf": "2011-01-01",
            "/c/M (2010)/M (2010) #1.pdf": "2010-06-01",
        ]
        let out = khCharOrderFrom(base: base, adds: adds,
                                  evOf: [ev1: 7, ev2: 7]) { rels[$0] ?? "" }
        XCTAssertEqual(out, ["/c/A (2009)/A (2009) #1.pdf",
                             "/c/M (2010)/M (2010) #1.pdf",
                             ev1, ev2,
                             "/c/Z (2011)/Z (2011) #1.pdf"])
    }

    // MARK: coResolve

    private func coFixture() -> (def: KHCuratedDef, xo: [String: KHCuratedChapter]) {
        var arc1 = KHCuratedArc(n: "Start")
        arc1.items = [
            KHCuratedItem(rel: "Marvel/A (2000)/A (2000) #1.pdf", tie: 0, lab: ""),
            KHCuratedItem(rel: "Marvel/A (2000)/A (2000) #2.pdf", tie: 1, lab: "Side"),
            KHCuratedItem(rel: "Marvel/Gone (2000)/Gone (2000) #1.pdf", tie: 0, lab: ""),
        ]
        var arc2 = KHCuratedArc(n: "DirArc")
        arc2.rules = [KHCuratedRule(dir: "Marvel/B (2001)", nums: (2, 3))]
        let ch = KHCuratedChapter(id: "c1", k: "Era", t: "Chapter One",
                                  y: "", b: "", track: "main", arcs: [arc1, arc2])
        let empty = KHCuratedChapter(id: "c2", k: "", t: "Empty", arcs: [
            KHCuratedArc(n: "", items: [KHCuratedItem(rel: "Marvel/Gone (2000)/Gone (2000) #9.pdf")]),
        ])
        return (KHCuratedDef(ch: [ch, empty], src: "src note"), [:])
    }

    func testCoResolveItemsTiesAndDirRules() {
        let (def, xo) = coFixture()
        let ownedSet: Set<String> = [
            "Marvel/A (2000)/A (2000) #1.pdf",
            "Marvel/A (2000)/A (2000) #2.pdf",
            "Marvel/B (2001)/B (2001) #1.pdf",
            "Marvel/B (2001)/B (2001) #2.pdf",
            "Marvel/B (2001)/B (2001) #3.pdf",
            "Marvel/B (2001)/B (2001) #4.pdf",
        ]
        let files: [String: [String]] = [
            "Marvel/B (2001)": ["Marvel/B (2001)/B (2001) #1.pdf",
                                "Marvel/B (2001)/B (2001) #2.pdf",
                                "Marvel/B (2001)/B (2001) #3.pdf",
                                "Marvel/B (2001)/B (2001) #4.pdf"],
        ]
        // Without side stories: the tie #2 is dropped (but still
        // consumes its step keys), the unowned item is skipped,
        // the dir rule keeps only #2-#3, the empty chapter drops.
        let noSide = khCoResolve(def, xo: xo, incSide: false,
                                 owned: { ownedSet.contains($0) },
                                 dirFiles: { files[$0] ?? [] },
                                 ordPaths: { _ in [] },
                                 rxDirs: { _ in [] },
                                 isDone: { $0.hasSuffix("#1.pdf") })
        XCTAssertEqual(noSide.chs.count, 1)
        XCTAssertEqual(noSide.items.map { khBookName($0.path) },
                       ["A (2000) #1", "B (2001) #2", "B (2001) #3"])
        XCTAssertEqual(noSide.items.map { $0.n }, [1, 2, 3])
        XCTAssertEqual(noSide.chs[0].read, 1)
        // With side stories the tie joins in arc order.
        let withSide = khCoResolve(def, xo: xo, incSide: true,
                                   owned: { ownedSet.contains($0) },
                                   dirFiles: { files[$0] ?? [] },
                                   ordPaths: { _ in [] },
                                   rxDirs: { _ in [] },
                                   isDone: { _ in false })
        XCTAssertEqual(withSide.items.map { khBookName($0.path) },
                       ["A (2000) #1", "A (2000) #2", "B (2001) #2", "B (2001) #3"])
    }

    func testCoResolveOrdRuleWithExcl() {
        var arc = KHCuratedArc(n: "Ord")
        arc.rules = [KHCuratedRule(ord: "Big Event", excl: "Annual")]
        let def = KHCuratedDef(ch: [KHCuratedChapter(id: "o1", arcs: [arc])])
        let ordFull = [khFullPath("Marvel/E (2010)/E (2010) #1.pdf"),
                       khFullPath("Marvel/E (2010)/E (2010) Annual #1.pdf"),
                       khFullPath("Marvel/E (2010)/E (2010) #2.pdf")]
        let res = khCoResolve(def, xo: [:], incSide: true,
                              owned: { _ in true },
                              dirFiles: { _ in [] },
                              ordPaths: { _ in ordFull },
                              rxDirs: { _ in [] },
                              isDone: { _ in false })
        XCTAssertEqual(res.items.count, 2)
    }

    func testCoCtaStartOverride() {
        let def = KHCuratedDef(ch: [], start: "Marvel/A (2000)/A (2000) #1.pdf",
                               startLabel: "Start Here: A #1")
        let items = [KHCoRow(chId: "c", arc: "", path: khFullPath("Marvel/A (2000)/A (2000) #1.pdf"),
                             tie: 0, lab: "", n: 1)]
        let cta = khCoCta(def, items: items) { _ in false }
        XCTAssertEqual(cta?.label, "Start Here: A #1")
    }

    // MARK: Timeline data + appearances filter

    private func event(_ id: String, y: [Int], parts: [(String, String, Int)]) -> KHEvent {
        KHEvent(id: id, n: id, sn: nil, y: y, b: [],
                o: parts.map { KHEventPart(key: $0.0, label: $0.0, volYear: 0,
                                           issue: "", kind: $0.1, year: $0.2,
                                           explicit: nil) },
                app: nil, pub: "Marvel")
    }

    func testBuildCharTimelineData() {
        let p1 = "/c/X (2010)/X (2010) #1.pdf"
        let p2 = "/c/X (2010)/X (2010) #2.pdf"
        let ev = event("e1", y: [2010], parts: [("X #1", "c", 2010), ("X #2", "t", 2010)])
        let data = khBuildCharTimelineData([ev],
            state: { _ in (paths: [p1, p2], own: [p1, p2]) },
            isDone: { $0 == p1 },
            leadCover: { _ in p1 })
        XCTAssertEqual(data.count, 1)
        XCTAssertEqual(data[0].read, 1)
        XCTAssertEqual(data[0].nextPath, p2)
        XCTAssertEqual(data[0].parts.map { $0.role }, ["Core", "Tie-In"])
        XCTAssertEqual(data[0].parts[1].next, true)
        XCTAssertEqual(data[0].era, "2010s")
    }

    func testCfEventsForApps() {
        let p1 = "/c/X (2010)/X (2010) #1.pdf"
        let single = KHCharTlItem(id: "s", title: "Single", years: "2010", year: 2010,
                                  era: "2010s", hook: "", cover: p1, total: 1, read: 0,
                                  done: false, nextPath: p1, nextName: "X #1",
                                  parts: [KHCharTlPart(n: 1, name: "X #1", role: "Core",
                                                       year: 2010, path: p1, read: false, next: true)])
        let big = KHCharTlItem(id: "b", title: "Big", years: "2011", year: 2011,
                               era: "2010s", hook: "", cover: nil, total: 2, read: 0,
                               done: false, nextPath: nil, nextName: "Big", parts: [])
        // The single-issue event duplicates the Latest tile: dropped.
        XCTAssertEqual(khCfEventsForApps([single, big], debut: nil,
                                         debutResolved: nil, latest: p1).map { $0.id },
                       ["b"])
        // Kept when it is neither the debut nor the latest.
        XCTAssertEqual(khCfEventsForApps([single], debut: nil,
                                         debutResolved: nil, latest: nil).count, 1)
    }

    func testLocEvKey() {
        XCTAssertEqual(khLocEvKey("Avengers: Disassembled!"), "avengers disassembled")
        XCTAssertEqual(khLocEvKey("  X-Men  "), "x men")
    }

    func testEvMatchesRx() {
        let ev = event("Secret War", y: [2004], parts: [("A #1", "c", 2004), ("B #1", "c", 2004), ("C #1", "c", 2004), ("D #1", "c", 2004)])
        XCTAssertTrue(khEvMatchesRx(ev, rx: "secret war"))
        XCTAssertFalse(khEvMatchesRx(ev, rx: "hulk"))
        // Part-label rule: >= 3 hits covering >= 1/4 of parts.
        let ev2 = event("Other", y: [2004], parts: [("Hulk #1", "c", 2004), ("Hulk #2", "c", 2004), ("Hulk #3", "c", 2004), ("Z #1", "c", 2004)])
        XCTAssertTrue(khEvMatchesRx(ev2, rx: "hulk"))
        let ev3 = event("Other", y: [2004], parts: [("Hulk #1", "c", 2004), ("Hulk #2", "c", 2004), ("Z #1", "c", 2004), ("Z #2", "c", 2004)])
        XCTAssertFalse(khEvMatchesRx(ev3, rx: "hulk"))
    }

    // MARK: Item M — one-pass books map + largest-character budget
    //
    // Regression for the Spider-Man crash: the page model
    // used to run khQuickBooks (a full scan of every iss
    // key) once per series per render. The pipeline below
    // is the model's shape for the largest character:
    // 20,000 iss keys, ~3,700 series, 411 matched — it must
    // complete in a small fraction of the old cost, ONCE.

    func testBooksByDirMatchesScanningQuickBooks() {
        let keys = [
            "Marvel/Foo (2020)/Foo (2020) #2.pdf",
            "Marvel/Foo (2020)/Foo (2020) #10.pdf",
            "Marvel/Foo (2020)/Foo (2020) #1.pdf",
            "Marvel/Foo (2020)/Sub/Foo (2020) #99.pdf",
            "Marvel/Bar (2021)/Bar (2021) #1.pdf",
            "DC/Baz (2019)/Baz (2019) #1.pdf",
        ]
        let map = khBooksByDir(keys)
        let foo = lite("/Documents/Fun & Games/Comics/Marvel/Foo (2020)", c: 3, ni: 3, nb: 0)
        XCTAssertEqual(khQuickBooks(dir: foo.d, booksByDir: map, lite: foo),
                       khQuickBooks(dir: foo.d, issKeys: keys, lite: foo))
        // The nested Sub/ key is NOT a Foo book in either version.
        XCTAssertEqual(khQuickBooks(dir: foo.d, booksByDir: map, lite: foo)?.count, 3)
        // One-shot fallback identical.
        let one = lite("/Documents/Fun & Games/Comics/Marvel/One (2022)", c: 1, ni: 1, nb: 0,
                       f: "/Documents/Fun & Games/Comics/Marvel/One (2022)/One (2022) #1.pdf")
        XCTAssertEqual(khQuickBooks(dir: one.d, booksByDir: map, lite: one),
                       khQuickBooks(dir: one.d, issKeys: keys, lite: one))
        // Unknown dir, multi-issue lite: nil in both.
        let none = lite("/Documents/Fun & Games/Comics/Marvel/None (2022)", c: 5, ni: 5, nb: 0)
        XCTAssertNil(khQuickBooks(dir: none.d, booksByDir: map, lite: none))
        XCTAssertNil(khQuickBooks(dir: none.d, issKeys: keys, lite: none))
    }

    func testLargestCharacterPipelineBudget() {
        // Fixture at production scale: 3,700 series, 20,000
        // iss keys; the hero character matches 411 series
        // (Spider-Man's real count).
        var keys: [String] = []
        var lites: [KHSeriesLite] = []
        for s in 0..<3700 {
            let isHeroSeries = s < 411
            let dirName = isHeroSeries ? "Spider-Man Vol \(s) (2000)" : "Series \(s) (2000)"
            let rel = "Marvel/\(dirName)"
            let n = 1 + (s % 9)
            for i in 1...n {
                keys.append("\(rel)/\(dirName) #\(i).pdf")
            }
            lites.append(lite("/Documents/Fun & Games/Comics/\(rel)", c: n, ni: n, nb: 0))
        }
        XCTAssertGreaterThan(keys.count, 15000)
        let t0 = Date()
        let map = khBooksByDir(keys)
        let matched = KHNameMatch.matchAll(rx: "spider-man",
                                           nameByRegex: ["spider-man": "Spider-Man"],
                                           series: lites)
        XCTAssertEqual(matched.count, 411)
        // Debut resolution over EVERY Marvel series (the old
        // code's per-series full scans lived here).
        let d = khDebutFor("Spider-Man")!
        let cands: [(dir: String, name: String, year: Int, books: [String])] =
            lites.map { lt in
                (dir: lt.d, name: lt.n, year: 2000,
                 books: khQuickBooks(dir: lt.d, booksByDir: map, lite: lt) ?? [])
            }
        _ = khResolveDebut(d, series: cands)
        // Per-matched-series books for the order merge.
        var totalBooks = 0
        for lt in matched {
            totalBooks += khQuickBooks(dir: lt.d, booksByDir: map, lite: lt)?.count ?? 0
        }
        XCTAssertGreaterThan(totalBooks, 400)
        let elapsed = Date().timeIntervalSince(t0)
        XCTAssertLessThan(elapsed, 3.0,
                          "largest-character pipeline took \(elapsed)s — the quadratic scan is back")
    }
}
