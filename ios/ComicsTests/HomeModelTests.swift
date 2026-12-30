import XCTest
@testable import Comics

/// Phase 1 (native Home) model tests. The golden values were
/// produced by running home.js's own functions in node against the
/// same inputs, so these tests pin the Swift port to the web's
/// behavior rather than to a re-derivation.
final class HomeModelTests: XCTestCase {

    // MARK: RNG parity (home.js rng)

    func testRNGMatchesWebGoldens() {
        var r = KHRNG(seed: "kh-rows-2026-12-30pm")
        let expected: [Double] = [0.9973449946846813, 0.5755263350438327, 0.1516336288768798,
                                  0.015543568413704634, 0.4543223804794252]
        for e in expected {
            XCTAssertEqual(r.next(), e, accuracy: 1e-12)
        }
        var r2 = KHRNG(seed: "kh-am-20094")
        XCTAssertEqual(r2.next(), 0.2638282331172377, accuracy: 1e-12)
        XCTAssertEqual(r2.next(), 0.9029162819497287, accuracy: 1e-12)
        XCTAssertEqual(r2.next(), 0.12615759414620697, accuracy: 1e-12)
    }

    func testShuffleMatchesWebGolden() {
        var r = KHRNG(seed: "kh-test-shuffle")
        XCTAssertEqual(khShuffle([1, 2, 3, 4, 5, 6, 7, 8], using: &r), [4, 7, 8, 3, 6, 5, 1, 2])
    }

    func testRNGRangesAndDeterminism() {
        var a = KHRNG(seed: "kh-anything")
        var b = KHRNG(seed: "kh-anything")
        for _ in 0..<500 {
            let x = a.next()
            XCTAssertEqual(x, b.next())
            XCTAssertTrue(x >= 0 && x < 1)
        }
    }

    // MARK: Edition clock

    private func utc(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var c = DateComponents()
        c.year = y; c.month = mo; c.day = d; c.hour = h; c.minute = mi
        return cal.date(from: c)!
    }

    func testDayNumbers() {
        XCTAssertEqual(khDayNumber("2026-09-01"), 20697)
        XCTAssertEqual(khDayNumber("2026-12-29"), 20816)
        XCTAssertEqual(khDayNumber("2026-12-30"), 20817)
        XCTAssertEqual(KHHero.epochDay, 20697)
    }

    func testEditionBefore4amIsYesterdaysEvening() {
        // 2026-12-30 08:00 UTC = 03:00 EST.
        let ed = khEdition(at: utc(2026, 12, 30, 8))
        XCTAssertEqual(ed.day, "2026-12-29")
        XCTAssertEqual(ed.slot, "pm")
        XCTAssertEqual(ed.label, "Evening Edition")
    }

    func testEditionBoundaries() {
        // 04:00 EST = 09:00 UTC: Morning Edition of the same day.
        var ed = khEdition(at: utc(2026, 12, 30, 9))
        XCTAssertEqual(ed.day, "2026-12-30")
        XCTAssertEqual(ed.slot, "am")
        // 16:59 EST still AM; 17:00 EST flips to PM.
        ed = khEdition(at: utc(2026, 12, 30, 21, 59))
        XCTAssertEqual(ed.slot, "am")
        ed = khEdition(at: utc(2026, 12, 30, 22))
        XCTAssertEqual(ed.day, "2026-12-30")
        XCTAssertEqual(ed.slot, "pm")
        // Summer (EDT, UTC-4): 08:00 UTC = 04:00 EDT -> AM same day.
        ed = khEdition(at: utc(2026, 7, 4, 8))
        XCTAssertEqual(ed.day, "2026-07-04")
        XCTAssertEqual(ed.slot, "am")
        // 07:59 UTC = 03:59 EDT -> yesterday PM.
        ed = khEdition(at: utc(2026, 7, 4, 7, 59))
        XCTAssertEqual(ed.day, "2026-07-03")
        XCTAssertEqual(ed.slot, "pm")
    }

    // MARK: Reads math

    private func series(_ d: String, _ n: String = "S", p: String = "Marvel", c: Int = 4,
                        m: Bool = false, one: Bool = true, deep: Bool = true) -> KHSeriesLite {
        KHSeriesLite(d: d, n: n, p: p, c: c, k: "k", v: nil, lg: false, f: nil,
                     m: m, one: one, ni: c, nb: 0, dup: false, deep: deep, hasCover: true)
    }

    func testSeriesDoneCountsDirectChildrenOnly() {
        let dir = "/Documents/Fun & Games/Comics/Marvel/X-Men (2019)"
        let reads: [String: KHReadState] = [
            dir + "/X-Men (2019) #1.pdf": KHReadState(page: 20, pages: 20, done: true),
            dir + "/X-Men (2019) #2.pdf": KHReadState(page: 20, pages: 20, done: true),
            dir + "/X-Men (2019) #3.pdf": KHReadState(page: 5, pages: 20, done: false),
            dir + "/Sub/X-Men (2019) #4.pdf": KHReadState(page: 20, pages: 20, done: true),
            "/Documents/Fun & Games/Comics/Marvel/Other (2020)/Other #1.pdf": KHReadState(page: 9, pages: 9, done: true),
        ]
        XCTAssertEqual(khSeriesDone(dir: dir, reads: reads), 2)
        XCTAssertFalse(khDirDone(series(dir, c: 4), reads: reads))
        XCTAssertTrue(khDirDone(series(dir, c: 2), reads: reads))
    }

    func testCountText() {
        var s = series("/x", c: 5)
        s.ni = 5; s.nb = 0
        XCTAssertEqual(khCountText(s), "5 issues")
        s.ni = 1; s.nb = 0
        XCTAssertEqual(khCountText(s), "1 issue")
        s.ni = 3; s.nb = 2
        XCTAssertEqual(khCountText(s), "2 books · 3 issues")
        s.ni = 0; s.nb = 1
        XCTAssertEqual(khCountText(s), "1 book")
        s.m = true; s.c = 7
        XCTAssertEqual(khCountText(s), "7 issues")
    }

    // MARK: Ratings keys + mu curve

    func testRatingKeys() {
        XCTAssertEqual(khRkSeries("/Documents/Fun & Games/Comics/Marvel/X-Men (2019)"),
                       "s|marvel/x-men (2019)")
        XCTAssertEqual(khRkIssue("/Documents/Fun & Games/Comics/Marvel/X-Men (2019)/X-Men (2019) #1.pdf"),
                       "i|marvel/x-men (2019)/x-men (2019) #1")
        XCTAssertEqual(khSplitNames("Jim Krueger and Alex Ross"), ["Jim Krueger", "Alex Ross"])
        XCTAssertEqual(khSplitNames("A, B & C"), [])
        XCTAssertEqual(khSplitNames("Jonathan Hickman, Esad Ribic"), ["Jonathan Hickman", "Esad Ribic"])
    }

    func testMuCurve() {
        XCTAssertEqual(khMu(0), 1)
        XCTAssertEqual(khMu(2), 1.5, accuracy: 1e-9)
        XCTAssertEqual(khMu(10), 2.0, accuracy: 1e-9)   // capped at min(x,4)
        XCTAssertEqual(khMu(-0.6), 0.91, accuracy: 1e-9)
        XCTAssertEqual(khMu(-1.2), 0.82, accuracy: 1e-9)
        XCTAssertEqual(khMu(-5), 0.08, accuracy: 1e-9)  // floor
    }

    func testAffinityDecayAndWeights() {
        // One series rating of +1 (value 1 -> weight 1), fresh.
        let dir = "/Documents/Fun & Games/Comics/Marvel/X-Men (2019)"
        let engine = KHRatingsEngine(
            ratings: ["s|marvel/x-men (2019)": (value: 1, atMs: 1_000_000)],
            series: [series(dir)], chars: [], events: [], issues: [:])
        engine.nowMs = { 1_000_000 }
        let aff = engine.affinity()
        XCTAssertEqual(aff.n, 1)
        XCTAssertEqual(aff.e["s|marvel/x-men (2019)"] ?? 0, 1.0, accuracy: 1e-9)
        // seriesFactor = mu(own sum) with empty char/creator/event
        // groups: mu(1) = 1.25.
        XCTAssertEqual(engine.seriesFactor(series(dir)), 1.25, accuracy: 1e-9)
    }

    func testAffinityHalfLifeFloor() {
        // 180 days old: decay = max(0.25, 0.5^2) = 0.25.
        let dir = "/Documents/Fun & Games/Comics/Marvel/X-Men (2019)"
        let dayMs = 86400000.0
        let engine = KHRatingsEngine(
            ratings: ["s|marvel/x-men (2019)": (value: 2, atMs: 0)],
            series: [series(dir)], chars: [], events: [], issues: [:])
        engine.nowMs = { 180 * dayMs }
        let aff = engine.affinity()
        XCTAssertEqual(aff.e["s|marvel/x-men (2019)"] ?? 0, 0.5, accuracy: 1e-9) // 2 * 0.25
    }

    func testDislikeBeatsLikeInsideGroup() {
        // grp(): any dislike in a group wins over likes in it.
        let d1 = "/Documents/Fun & Games/Comics/Marvel/A (2020)"
        let d2 = "/Documents/Fun & Games/Comics/Marvel/B (2020)"
        let rx = "alpha|beta"
        let engine = KHRatingsEngine(
            ratings: ["s|marvel/a (2020)": (value: 2, atMs: 5000),
                      "s|marvel/b (2020)": (value: -1, atMs: 5000)],
            series: [series(d1, "Alpha (2020)"), series(d2, "Beta (2020)")],
            chars: [("Hero", rx)], events: [], issues: [:])
        engine.nowMs = { 5000 }
        // Both series share the Hero character group: A rates +2 (w 2 ->
        // c|Hero += 1.2), B rates -1 (w -1.2 -> c|Hero += -0.72). Net
        // c|Hero = 0.48 -> mu = 1.12 for both via the group... but each
        // series' own key differs: A own mu(2)=1.5, B own mu(-1.2)=0.82.
        let fA = engine.seriesFactor(series(d1, "Alpha (2020)"))
        let fB = engine.seriesFactor(series(d2, "Beta (2020)"))
        XCTAssertGreaterThan(fA, fB)
        XCTAssertEqual(engine.charFactor("Hero"), khMu(0.48), accuracy: 1e-9)
    }

    // MARK: Hero walk (golden from home.js heroes())

    private func pitch(_ id: String, _ pub: String) -> KHPitch {
        KHPitch(id: id, pub: pub, ev: false, name: id, kicker: "", head: "", hook: "",
                cr: "", cta: "", path: "/p/\(id).pdf", dir: "/d/\(id)", n: 3, years: "",
                k: "k", tag: nil, evid: nil, evparts: [], oneShot: false, sheetOnly: false, new: nil)
    }

    func testHeroWalkMatchesWebGolden() {
        // Same synthetic pool + library shares as the node golden:
        // Marvel 5, DC 3, Image 2 of 10 series.
        var allSeries: [KHSeriesLite] = []
        for i in 0..<5 { allSeries.append(series("/lib/m\(i)", p: "Marvel")) }
        for i in 0..<3 { allSeries.append(series("/lib/d\(i)", p: "DC")) }
        for i in 0..<2 { allSeries.append(series("/lib/i\(i)", p: "Image")) }
        let pool = [pitch("alpha", "Marvel"), pitch("bravo", "Marvel"), pitch("charlie", "Marvel"),
                    pitch("delta", "DC"), pitch("echo", "DC"), pitch("foxtrot", "Image")]
        let engine = KHRatingsEngine(ratings: [:], series: allSeries, chars: [], events: [], issues: [:])
        let byDir: [String: KHSeriesLite] = [:]
        let out = KHHero.heroes(pool: pool, series: allSeries, dayNumber: 20817,
                                ratings: engine, byDir: byDir)
        XCTAssertEqual(out.am?.id, "echo")
        XCTAssertEqual(out.pm?.id, "foxtrot")
    }

    func testHeroPoolFilters() {
        let dirA = "/Documents/Fun & Games/Comics/Marvel/A (2020)"
        let dirB = "/Documents/Fun & Games/Comics/Marvel/B (2020)"
        let dirM = "/Documents/Fun & Games/Magazines/M (2020)"
        var byDir: [String: KHSeriesLite] = [
            dirA: series(dirA, c: 4),
            dirB: series(dirB, c: 2),
            dirM: series(dirM, p: "Magazines", m: true),
        ]
        byDir[dirM]?.m = true
        var pA = pitch("pa", "Marvel"); pA.dir = dirA; pA.path = dirA + "/A #1.pdf"
        var pB = pitch("pb", "Marvel"); pB.dir = dirB; pB.path = dirB + "/B #1.pdf"
        var pM = pitch("pm", "Magazines"); pM.dir = dirM; pM.path = dirM + "/M #1.pdf"
        var pSheet = pitch("ps", "Marvel"); pSheet.dir = dirA; pSheet.path = dirA + "/A #2.pdf"; pSheet.sheetOnly = true
        let engine = KHRatingsEngine(ratings: [:], series: Array(byDir.values), chars: [], events: [], issues: [:])
        var pool = KHHero.pool(pitches: [pA, pB, pM, pSheet], byDir: byDir, reads: [:], ratings: engine)
        XCTAssertEqual(pool.map { $0.id }, ["pa", "pb"])
        // Finish A's start book AND half the series: A leaves the pool.
        let reads: [String: KHReadState] = [
            dirA + "/A #1.pdf": KHReadState(page: 10, pages: 10, done: true),
            dirA + "/A #2.pdf": KHReadState(page: 10, pages: 10, done: true),
        ]
        pool = KHHero.pool(pitches: [pA, pB, pM, pSheet], byDir: byDir, reads: reads, ratings: engine)
        XCTAssertEqual(pool.map { $0.id }, ["pb"])
    }

    // MARK: Three Picks

    func testThreePicksDistinctPublishersAndDeterminism() {
        var byDir: [String: KHSeriesLite] = [:]
        var pitches: [KHPitch] = []
        for (i, pub) in ["Marvel", "Marvel", "DC", "DC", "Image", "Image"].enumerated() {
            let dir = "/d/p\(i)"
            byDir[dir] = series(dir, c: 3)
            var p = pitch("p\(i)", pub)
            p.dir = dir
            pitches.append(p)
        }
        let engine = KHRatingsEngine(ratings: [:], series: Array(byDir.values), chars: [], events: [], issues: [:])
        let ed = KHEdition(day: "2026-12-30", slot: "pm", dayNumber: 20817)
        let a = KHThreePicks.compute(n: 0, heroId: nil, avoid: nil, pool: pitches,
                                     byDir: byDir, ratings: engine, edition: ed)
        let b = KHThreePicks.compute(n: 0, heroId: nil, avoid: nil, pool: pitches,
                                     byDir: byDir, ratings: engine, edition: ed)
        XCTAssertEqual(a.map { $0.id }, b.map { $0.id })
        XCTAssertEqual(a.count, 3)
        XCTAssertEqual(Set(a.map { $0.pub }).count, 3)
    }

    // MARK: Continue Reading

    func testContinueItems() {
        let item = KHContinueItem(path: "/x.pdf", title: "X", page: 61, pages: 103)
        XCTAssertEqual(item.pct, 59)
        XCTAssertEqual(item.pageText, "Page 61 of 103")
        let unknown = KHContinueItem(path: "/y.pdf", title: "Y", page: 3, pages: 0)
        XCTAssertEqual(unknown.pct, 0)
        XCTAssertEqual(unknown.pageText, "Page 3")
        let many = (0..<20).map { KHContinueItem(path: "/\($0).pdf", title: "\($0)", page: 1, pages: 10) }
        XCTAssertEqual(KHContinue.items(recent: many, last: nil).count, 12)
        XCTAssertEqual(KHContinue.items(recent: [], last: item).count, 1)
        XCTAssertEqual(KHContinue.items(recent: [], last: nil).count, 0)
    }

    // MARK: matchAll publisher binding

    func testMatchAllPublisherBinding() {
        let list = [
            series("/m/sw", "Star Wars (2020)", p: "Marvel"),
            series("/m/x", "X-Men (2021)", p: "Marvel"),
            series("/d/b", "Batman (2016)", p: "DC"),
            series("/x/b", "Batman Beyond (2020)", p: "Marvel"),  // crossover-named Marvel book
        ]
        var nbr: [String: String] = [:]
        nbr["x-men"] = "X-Men"
        nbr["batman"] = "Batman"
        // X-Men is Marvel-bound: matches the Marvel X-Men only.
        XCTAssertEqual(KHNameMatch.matchAll(rx: "x-men", nameByRegex: nbr, series: list).map { $0.d }, ["/m/x"])
        // Batman is DC-bound: the DC Batman matches; the Marvel one
        // only matches via the crossover rule (name must match CROSS).
        XCTAssertEqual(KHNameMatch.matchAll(rx: "batman", nameByRegex: nbr, series: list).map { $0.d }, ["/d/b"])
        // Unbound regex: anything non-magazine.
        XCTAssertEqual(KHNameMatch.matchAll(rx: "wars", nameByRegex: nbr, series: list).map { $0.d }, ["/m/sw"])
        // Marvel-bound regex never matches a Star Wars title.
        nbr["star"] = "Star"
        XCTAssertEqual(KHNameMatch.matchAll(rx: "star", nameByRegex: nbr, series: list).map { $0.d }, [])
    }

    func testMatchAllStormExclusion() {
        let list = [
            series("/m/s1", "Storm (2023)", p: "Marvel"),
            series("/m/s2", "X-Men: Eye of the Storm (2020)", p: "Marvel"),
        ]
        let nbr = ["storm": "Storm"]
        let got = KHNameMatch.matchAll(rx: "storm", nameByRegex: nbr, series: list)
        XCTAssertEqual(got.map { $0.d }, ["/m/s1"])
    }

    // MARK: Row composer

    func testEnforceHomeDedupesAndCaps() {
        func rowWith(_ dirs: [String]) -> KHHomeRow {
            KHHomeRow(title: "R", subtitle: "", cards: dirs.map {
                KHHomeCard(seriesDir: $0, title: $0, subtitle: "", badge: nil,
                           coverKey: "k", coverVersion: nil, hasLargeCover: false, done: false)
            })
        }
        let composer = KHHomeComposer(series: [], byDir: [:], reads: [:], pitches: [],
                                      chars: [], creators: [], eventsNamed: [],
                                      ratings: KHRatingsEngine(ratings: [:], series: [], chars: [], events: [], issues: [:]),
                                      edition: KHEdition(day: "2026-12-30", slot: "pm", dayNumber: 20817),
                                      heroDir: "/hero", nameByRegex: [:])
        let out = composer.enforceHome([rowWith(["/hero", "/a", "/b"]), rowWith(["/b", "/c"]), rowWith(["/a"])])
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[0].cards.map { $0.seriesDir }, ["/a", "/b"])
        XCTAssertEqual(out[1].cards.map { $0.seriesDir }, ["/c"])
    }
}
