import XCTest

/// Item §1 (audit): heroCta / seriesCur / ratingsHome ports
/// from home.js, pinned against the web functions' semantics.
final class HeroCtaTests: XCTestCase {

    private func st(_ page: Int, _ pages: Int = 20, done: Bool = false) -> KHReadState {
        KHReadState(page: page, pages: pages, done: done)
    }
    private let dir = "/Documents/Fun & Games/Comics/Marvel/Test (2020)"
    private func p(_ n: Int) -> String { "\(dir)/Test (2020) #\(n).pdf" }

    // MARK: labels

    func testIssLabel() {
        XCTAssertEqual(khIssLabel("/x/Series (2020) #0012.pdf"), "#12")
        XCTAssertEqual(khIssLabel("/x/Series #3.1.pdf"), "#3.1")
        // The web's lookahead (?![\w]) rejects a letter suffix
        // followed by another word char: '#1AU' yields no label.
        XCTAssertEqual(khIssLabel("/x/Series #1AU.pdf"), "")
        XCTAssertEqual(khIssLabel("/x/Series #1A.pdf"), "#1A")
        XCTAssertEqual(khIssLabel("/x/Series Vol. 2.pdf"), "Vol. 2")
        XCTAssertEqual(khIssLabel("/x/Series Volume 03.pdf"), "Vol. 3")
        XCTAssertEqual(khIssLabel("/x/Series - Book One.pdf"), "")
        XCTAssertEqual(khReadLabel(started: true, path: p(4)), "Continue Reading #4")
        XCTAssertEqual(khReadLabel(started: false, path: "/x/Book.pdf"), "Start Reading")
    }

    func testPartRead() {
        XCTAssertFalse(khPartRead(nil))
        XCTAssertFalse(khPartRead(st(1)))
        XCTAssertFalse(khPartRead(st(5, done: true)))
        XCTAssertTrue(khPartRead(st(2)))
    }

    // MARK: seriesCur

    func testSeriesCurRecentWins() {
        let books = [p(1), p(2), p(3)]
        let reads = [p(2): st(7), p(3): st(4)]
        let cur = khSeriesCur(dir: dir, books: books, recent: [p(3)],
                              reads: reads, pagesOf: { _ in 0 })
        XCTAssertEqual(cur?.p, p(3))
        XCTAssertEqual(cur?.started, true)
        XCTAssertEqual(cur?.page, 4)
    }

    func testSeriesCurReadsScanUsesBooksOrder() {
        // Both part-read, no recent: the LATER book in books
        // order wins (not the natural-name max when they differ
        // is untestable here — same thing for #2 < #3).
        let books = [p(1), p(2), p(3)]
        let reads = [p(2): st(7), p(3): st(4)]
        let cur = khSeriesCur(dir: dir, books: books, recent: [],
                              reads: reads, pagesOf: { _ in 0 })
        XCTAssertEqual(cur?.p, p(3))
    }

    func testSeriesCurFirstNotDoneAndAgain() {
        let books = [p(1), p(2), p(3)]
        var cur = khSeriesCur(dir: dir, books: books, recent: [],
                              reads: [p(1): st(20, done: true)], pagesOf: { _ in 0 })
        XCTAssertEqual(cur?.p, p(2))
        XCTAssertEqual(cur?.started, false)
        cur = khSeriesCur(dir: dir, books: books, recent: [],
                          reads: [p(1): st(20, done: true), p(2): st(20, done: true),
                                  p(3): st(20, done: true)],
                          pagesOf: { _ in 0 })
        XCTAssertEqual(cur?.p, p(1))
        XCTAssertEqual(cur?.again, true)
        XCTAssertEqual(khCurLabel(cur!), "Read Again")
        XCTAssertNil(khSeriesCur(dir: dir, books: nil, recent: [], reads: [:],
                                 pagesOf: { _ in 0 }))
        XCTAssertNil(khSeriesCur(dir: dir, books: [], recent: [], reads: [:],
                                 pagesOf: { _ in 0 }))
    }

    func testSeriesCurIgnoresOtherDirs() {
        let other = "/Documents/Fun & Games/Comics/Marvel/Other (2020)/Other (2020) #1.pdf"
        let cur = khSeriesCur(dir: dir, books: [p(1)], recent: [other],
                              reads: [other: st(9)], pagesOf: { _ in 0 })
        XCTAssertEqual(cur?.p, p(1))
        XCTAssertEqual(cur?.started, false)
    }

    // MARK: heroCta

    private func pitch(ev: Bool, path: String) -> KHPitch {
        KHPitch(id: "x", pub: "Marvel", ev: ev, name: "X", kicker: "", head: "",
                hook: "", cr: "", cta: "", path: path, dir: dir, n: 0, years: "",
                k: "", tag: nil, evid: nil, evparts: [], oneShot: false,
                sheetOnly: false, new: nil)
    }

    func testHeroCtaEventBranches() {
        let parts = [p(1), p(2), p(3)]
        var cta = khHeroCta(pitch: pitch(ev: true, path: p(1)), evParts: parts,
                            books: nil, recent: [],
                            reads: [p(2): st(6)], pagesOf: { _ in 0 })
        XCTAssertEqual(cta.path, p(2))
        XCTAssertEqual(cta.label, "Continue Reading #2")
        cta = khHeroCta(pitch: pitch(ev: true, path: p(1)), evParts: parts,
                        books: nil, recent: [],
                        reads: [p(1): st(20, done: true)], pagesOf: { _ in 0 })
        XCTAssertEqual(cta.path, p(2))
        // Build 101, Item 20: the hero's not-started
        // label is exactly "Start Reading" — no number.
        XCTAssertEqual(cta.label, "Start Reading")
        cta = khHeroCta(pitch: pitch(ev: true, path: p(1)), evParts: parts,
                        books: nil, recent: [],
                        reads: [p(1): st(20, done: true), p(2): st(20, done: true),
                                p(3): st(20, done: true)],
                        pagesOf: { _ in 0 })
        XCTAssertEqual(cta.path, p(1))
        XCTAssertEqual(cta.label, "Read Again")
    }

    func testHeroCtaSeriesBranches() {
        let books = [p(1), p(2)]
        var cta = khHeroCta(pitch: pitch(ev: false, path: p(1)), evParts: [],
                            books: books, recent: [],
                            reads: [p(2): st(3)], pagesOf: { _ in 0 })
        XCTAssertEqual(cta.path, p(2))
        XCTAssertEqual(cta.label, "Continue Reading #2")
        cta = khHeroCta(pitch: pitch(ev: false, path: p(1)), evParts: [],
                        books: nil, recent: [], reads: [:], pagesOf: { _ in 0 })
        XCTAssertEqual(cta.path, p(1))
        // Build 101, Item 20: exactly "Start Reading".
        XCTAssertEqual(cta.label, "Start Reading")
    }

    // Build 101, Item 20: khHeroLabel rewrites ONLY the
    // not-started label; Continue and Read Again pass
    // through, and khReadLabel itself is untouched (the
    // character/series pages keep their numbered labels).
    func testHeroLabelRewritesOnlyStart() {
        XCTAssertEqual(khHeroLabel("Start Reading #1"), "Start Reading")
        XCTAssertEqual(khHeroLabel("Start Reading"), "Start Reading")
        XCTAssertEqual(khHeroLabel("Continue Reading #2"), "Continue Reading #2")
        XCTAssertEqual(khHeroLabel("Read Again"), "Read Again")
        XCTAssertEqual(khReadLabel(started: false, path: "/x/S #1.pdf"),
                       "Start Reading #1")
    }

    // Build 105, Item 23: the EDITION hero's label is the
    // pitch dataset's stored cta, serialized verbatim into
    // the home edition — a filename-derived artifact in
    // the short form. Build 104's khHeroLabel only matched
    // the long form, so "Start #1" reached Noah's screen.
    // Every not-started Start form now maps to exactly
    // "Start Reading"; Continue/Read Again still pass.
    func testHeroLabelRewritesEditionStoredCtaForms() {
        XCTAssertEqual(khHeroLabel("Start #1"), "Start Reading")
        XCTAssertEqual(khHeroLabel("Start #1.pdf"), "Start Reading")
        XCTAssertEqual(khHeroLabel("Start #23"), "Start Reading")
        XCTAssertEqual(khHeroLabel("Continue Reading #1"), "Continue Reading #1")
        XCTAssertEqual(khHeroLabel(""), "")
    }

    // Build 105, Items 23+24 acceptance, against the LIVE
    // payload: the hero pitch of the 2026-12-30 Morning
    // Edition exactly as /api/home-edition served it
    // (fetched 2026-12-30 19:25Z) — its stored cta is
    // "Start #1" and its format lives in the kicker +
    // oneShot. Parsed through the real edition pitch
    // mapping, the edition hero must label its button
    // "Start Reading" and its tag line must carry the
    // "One-Shot" format.
    func testLiveEditionHeroPitchLabelAndFormat() {
        let raw: [String: Any] = [
            "id": "fantastic-four-incursions-2026",
            "pub": "Marvel",
            "kicker": "Marvel · One-Shot · New Series",
            "name": "Fantastic Four: Incursions",
            "head": "The FF That Gamma Built",
            "hook": "A one-shot looking back at the incursions that led to Secret Wars.",
            "cr": "Written by Ethan S. Parker and Griffin Sheridan, drawn by Paco Medina.",
            "cta": "Start #1",
            "path": "/Documents/Fun & Games/Comics/Marvel/Fantastic Four: Incursions (2026)/Fantastic Four: Incursions (2026) #1.pdf",
            "dir": "/Documents/Fun & Games/Comics/Marvel/Fantastic Four: Incursions (2026)",
            "n": 1,
            "oneShot": true,
            "new": "2026-12-29",
        ]
        let pitch = khPitchFromJSON(raw)
        XCTAssertEqual(pitch.cta, "Start #1")
        XCTAssertEqual(khHeroLabel(pitch.cta), "Start Reading")
        XCTAssertTrue(pitch.oneShot)
        XCTAssertEqual(khHeroMetaText(pitch, series: nil), "One-Shot")
    }

    // Build 105, Item 24: khHeroMetaText — the One-Shot
    // badge is added when the kicker-derived meta lacks
    // it, never duplicated, and non-one-shots get their
    // meta unchanged.
    func testHeroMetaTextOneShotBadge() {
        func pitch(kicker: String, oneShot: Bool) -> KHPitch {
            KHPitch(id: "x", pub: "Marvel", ev: false, name: "X",
                    kicker: kicker, head: "", hook: "", cr: "",
                    cta: "", path: "", dir: "", n: 1, years: "",
                    k: "", tag: nil, evid: nil, evparts: [],
                    oneShot: oneShot, sheetOnly: false, new: nil)
        }
        XCTAssertEqual(khHeroMetaText(pitch(kicker: "Marvel · One-Shot · New Series",
                                            oneShot: true), series: nil),
                       "One-Shot")
        XCTAssertEqual(khHeroMetaText(pitch(kicker: "Marvel · New Series",
                                            oneShot: true), series: nil),
                       "One-Shot")
        XCTAssertEqual(khHeroMetaText(pitch(kicker: "Marvel · 12 Issues",
                                            oneShot: false), series: nil),
                       "12 Issues")
        XCTAssertEqual(khHeroMetaText(pitch(kicker: "Marvel · One-Shot",
                                            oneShot: false), series: nil),
                       "One-Shot")
    }

    func testHeroMetaDropsRedundantOneShotCounts() {
        let series = KHSeriesLite(d: "/x/S", n: "S", p: "Marvel", c: 1, k: "k",
                                  v: nil, lg: false, f: "/x/S #1.pdf", m: false, one: true,
                                  ni: 1, nb: 0, dup: false, deep: false, hasCover: true)
        func pitch(_ kicker: String, oneShot: Bool, ev: Bool = false) -> KHPitch {
            KHPitch(id: "x", pub: "Marvel", ev: ev, name: "X",
                    kicker: kicker, head: "", hook: "", cr: "",
                    cta: "", path: "", dir: "/x/S", n: 1, years: "",
                    k: "", tag: nil, evid: nil, evparts: [],
                    oneShot: oneShot, sheetOnly: false, new: nil)
        }
        let one = pitch("Marvel · One-Shot · New Series", oneShot: true)
        XCTAssertEqual(khHeroMeta(one, series: series), "One-Shot")
        XCTAssertEqual(khHeroMetaText(one, series: series), "One-Shot")
        XCTAssertEqual(khHeroMetaText(pitch("Marvel · 1 Issue", oneShot: true), series: series), "One-Shot")
        XCTAssertEqual(khHeroMeta(pitch("Marvel · One-Shot · 1 Book", oneShot: true), series: nil), "One-Shot")
        XCTAssertEqual(khHeroMeta(pitch("", oneShot: true), series: series), "")
        XCTAssertEqual(khHeroMetaText(pitch("", oneShot: true), series: series), "One-Shot")
        XCTAssertEqual(khHeroMetaText(pitch("Marvel · Halloween Special", oneShot: true), series: series),
                       "One-Shot · Halloween Special")
        XCTAssertEqual(khHeroMeta(pitch("Marvel · 12 Issues", oneShot: false), series: series), "1 Issue")
        XCTAssertEqual(khHeroMeta(pitch("Marvel · New Series", oneShot: false), series: series), "1 Issue")
        XCTAssertEqual(khHeroMeta(pitch("Marvel · Event · 19 Parts", oneShot: false, ev: true), series: series),
                       "Event · 19 Parts")
    }

    // MARK: sortSeriesBooks / quickBooks

    func testIssueNumOf() {
        XCTAssertEqual(khIssueNumOf("/x/S #12.pdf"), 12)
        XCTAssertEqual(khIssueNumOf("/x/S #-1.pdf"), -1)
        XCTAssertEqual(khIssueNumOf("/x/S #1.5.pdf"), 1.5)
        XCTAssertNil(khIssueNumOf("/x/S Book.pdf"))
    }

    func testSortSeriesBooksInterleavedRuns() {
        // Two numbering runs interleaved in input order: the
        // numbered slots are refilled run by run (low run
        // first), exactly the web's out/order construction.
        let input = ["/x/S #442.pdf", "/x/S #1.pdf", "/x/S #443.pdf", "/x/S #2.pdf"]
        XCTAssertEqual(khSortSeriesBooks(input),
                       ["/x/S #1.pdf", "/x/S #2.pdf", "/x/S #442.pdf", "/x/S #443.pdf"])
        let plain = ["/x/S #2.pdf", "/x/S #1.pdf", "/x/S #3.pdf"]
        XCTAssertEqual(khSortSeriesBooks(plain), plain)  // one run: untouched
        let mags = ["/Documents/Fun & Games/Magazines/M #442.pdf",
                    "/Documents/Fun & Games/Magazines/M #1.pdf",
                    "/Documents/Fun & Games/Magazines/M #443.pdf",
                    "/Documents/Fun & Games/Magazines/M #2.pdf"]
        XCTAssertEqual(khSortSeriesBooks(mags), mags)
    }

    func testQuickBooks() {
        let rel = "Marvel/Test (2020)"
        let keys = ["\(rel)/Test (2020) #2.pdf", "\(rel)/Test (2020) #1.pdf",
                    "\(rel)/Sub/Inner #1.pdf", "Marvel/Other (2020)/Other #1.pdf"]
        let books = khQuickBooks(dir: dir, issKeys: keys, lite: nil)
        XCTAssertEqual(books, [p(1), p(2)])
        let lite = KHSeriesLite(d: dir, n: "Test (2020)", p: "Marvel", c: 1, k: "k",
                                v: nil, lg: false, f: p(1), m: false, one: true,
                                ni: nil, nb: nil, dup: false, deep: false, hasCover: true)
        XCTAssertEqual(khQuickBooks(dir: dir, issKeys: [], lite: lite), [p(1)])
        XCTAssertNil(khQuickBooks(dir: dir, issKeys: [], lite: nil))
    }

    // MARK: firstRelease

    func testFirstRelease() {
        let yrs: [String: [String: (a: String, z: String)]] = [
            dir: ["2021": (a: "2021-03-01", z: "2021-12-01"),
                  "2020": (a: "2020-06-01", z: "2020-09-01")]
        ]
        XCTAssertEqual(khFirstRelease(dir: dir, yrs: yrs, iss: [:], lite: nil), "2020-06-01")
        let iss: [String: KHIssueMeta] = [
            "Marvel/Test (2020)/Test (2020) #2.pdf": KHIssueMeta(date: "2020-08-01"),
            "Marvel/Test (2020)/Test (2020) #1.pdf": KHIssueMeta(date: "2020-05-01"),
        ]
        XCTAssertEqual(khFirstRelease(dir: dir, yrs: nil, iss: iss, lite: nil), "2020-05-01")
        XCTAssertEqual(khFirstRelease(dir: dir, yrs: nil, iss: [:], lite: nil), "")
    }

    // MARK: ratingsHome

    private func card(_ dir: String, _ title: String = "T") -> KHHomeCard {
        KHHomeCard(seriesDir: dir, title: title, subtitle: "", badge: nil,
                   coverKey: "", coverVersion: nil, hasLargeCover: false, done: false)
    }
    private func row(_ kind: String, _ cards: [KHHomeCard]) -> KHHomeRow {
        var r = KHHomeRow(title: "R", subtitle: "", cards: cards)
        r.rowKind = kind
        return r
    }

    func testRatingsHomeGates() {
        let rows = [row("", [card("a"), card("b"), card("c")])]
        XCTAssertEqual(khRatingsHome(rows, hasRatings: false, factor: { _ in 0.1 }), rows)
        let skipped = [row("saved", [card("a"), card("b"), card("c")])]
        XCTAssertEqual(khRatingsHome(skipped, hasRatings: true, factor: { _ in 0.1 }), skipped)
        let short = [row("", [card("a"), card("b")])]
        XCTAssertEqual(khRatingsHome(short, hasRatings: true, factor: { _ in 0.1 }), short)
    }

    func testRatingsHomeDropsWeakRow() {
        let rows = [row("", [card("a"), card("b"), card("c")])]
        XCTAssertTrue(khRatingsHome(rows, hasRatings: true, factor: { _ in 0.3 }).isEmpty)
    }

    func testRatingsHomeCardFilterAndTierSort() {
        // Factors: a=1.3 (tier 2), b=0.7 (tier 1), c=0.1 (weak),
        // d=0.8 (tier 1). Mean 0.725 — row kept; c removed
        // (3 remain); order: tier 2 first, then tier 1 stable.
        let rows = [row("", [card("a"), card("b"), card("c"), card("d")])]
        let f: (KHHomeCard) -> Double = { ["a": 1.3, "b": 0.7, "c": 0.1, "d": 0.8][$0.seriesDir] ?? 1 }
        let out = khRatingsHome(rows, hasRatings: true, factor: f)
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out[0].cards.map { $0.seriesDir }, ["a", "b", "d"])
        // Weak cards stay when fewer than 3 would remain.
        let rows2 = [row("", [card("a"), card("b"), card("c")])]
        let f2: (KHHomeCard) -> Double = { ["a": 1.3, "b": 0.1, "c": 0.1][$0.seriesDir] ?? 1 }
        let out2 = khRatingsHome(rows2, hasRatings: true, factor: f2)
        XCTAssertEqual(out2[0].cards.count, 3)
    }

    func testTierOf() {
        XCTAssertEqual(khTierOf(1.25), 2)
        XCTAssertEqual(khTierOf(1.24), 1)
        XCTAssertEqual(khTierOf(0.6), 1)
        XCTAssertEqual(khTierOf(0.59), 0)
    }
}

extension HeroCtaTests {
    func testRatingKeys() {
        XCTAssertEqual(khRkIssue("/Documents/Fun & Games/Comics/Marvel/Test (2020)/Test (2020) #1.PDF"),
                       "i|marvel/test (2020)/test (2020) #1")
        XCTAssertEqual(khRkSeries("/Documents/Fun & Games/Comics/Marvel/Test (2020)"),
                       "s|marvel/test (2020)")
        XCTAssertEqual(khCkey("NoMarker/Path"), "NoMarker/Path")
        XCTAssertEqual(khNrm("  A  B\tC "), "a b c")
    }
}
