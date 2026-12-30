import XCTest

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
        // The web's enforceHome also removes a unit left with
        // fewer than 2 cards after dedupe: row 2 keeps only
        // "/c" and row 3 keeps nothing, so both go.
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out[0].cards.map { $0.seriesDir }, ["/a", "/b"])
        // A row that keeps 2+ cards survives with them.
        let out2 = composer.enforceHome([rowWith(["/a", "/b"]), rowWith(["/b", "/c", "/d"])])
        XCTAssertEqual(out2.count, 2)
        XCTAssertEqual(out2[1].cards.map { $0.seriesDir }, ["/c", "/d"])
        // Event cards are keyless in the web's cardKey: never
        // deduped, even with an empty series dir.
        var evRow = rowWith(["", ""])
        evRow.cards[0].eventId = "e1"
        evRow.cards[1].eventId = "e2"
        let out3 = composer.enforceHome([evRow])
        XCTAssertEqual(out3.count, 1)
        XCTAssertEqual(out3[0].cards.count, 2)
    }

    // MARK: Full-parity sections (Dec 30)

    private func composer(series: [KHSeriesLite] = [], pitches: [KHPitch] = [],
                          day: String = "2026-12-30",
                          extra: (inout KHHomeComposer) -> Void = { _ in }) -> KHHomeComposer {
        var byDir: [String: KHSeriesLite] = [:]
        for s in series { byDir[s.d] = s }
        var c = KHHomeComposer(series: series, byDir: byDir, reads: [:], pitches: pitches,
                               chars: [], creators: [], eventsNamed: [],
                               ratings: KHRatingsEngine(ratings: [:], series: series, chars: [], events: [], issues: [:]),
                               edition: KHEdition(day: day, slot: "pm", dayNumber: khDayNumber(day)),
                               heroDir: nil, nameByRegex: [:])
        extra(&c)
        return c
    }

    func testSeasonalRowDealsFirstInDecember() {
        let pool = (0..<4).map { series("/lib/christmas\($0)", "Christmas Special (202\($0))", c: 3) }
        let c = composer(series: pool)
        let rows = c.rotatingRows()
        XCTAssertEqual(rows.first?.title, "Christmas Comics")
        XCTAssertEqual(c.seasonalRowCount, 1)
    }

    func testSeasonalRowAbsentOutOfMonth() {
        let pool = (0..<4).map { series("/lib/christmas\($0)", "Christmas Special (202\($0))", c: 3) }
        let c = composer(series: pool, day: "2026-07-04")
        XCTAssertFalse(c.rotatingRows().contains { $0.title == "Christmas Comics" })
        XCTAssertEqual(c.seasonalRowCount, 0)
    }

    func testMilestoneOfRules() {
        XCTAssertEqual(khMilestoneOf(rel: "Marvel/X-Men (2019)/X-Men (2019) #100.pdf")?.n, 100)
        XCTAssertEqual(khMilestoneOf(rel: "Marvel/X-Men (2019)/X-Men (2019) #750.pdf")?.n, 750)
        XCTAssertNil(khMilestoneOf(rel: "Marvel/X-Men (2019)/X-Men (2019) #99.pdf"))
        // Annuals and specials never count.
        XCTAssertNil(khMilestoneOf(rel: "Marvel/X-Men Annual (2020)/X-Men Annual (2020) #100.pdf"))
        // LGY table matches the web's exactly (verified
        // against home.js): ASM (1999) carries max 58 / off
        // 441, so #50 maps to legacy 491 — not a century or
        // 750, hence no milestone.
        XCTAssertEqual(khLGY["Marvel/Amazing Spider-Man (1999)"]?.max, 58)
        XCTAssertEqual(khLGY["Marvel/Amazing Spider-Man (1999)"]?.off, 441)
        XCTAssertNil(khMilestoneOf(rel: "Marvel/Amazing Spider-Man (1999)/Amazing Spider-Man (1999) #50.pdf"))
    }

    func testMilestonesRowCardsDedupeByPath() {
        let dir = "/Documents/Fun & Games/Comics/Marvel/X-Men (2019)"
        let s1 = series(dir, "X-Men (2019)", c: 300)
        let paths = ["#100", "#200", "#300"].map { dir + "/X-Men (2019) \($0).pdf" }
        let c = composer(series: [s1]) { comp in
            comp.issuePaths = Set(paths)
            comp.coverPaths = Set(paths)
        }
        let row = c.milestonesRow()
        XCTAssertEqual(row?.title, "Comic Milestones")
        XCTAssertEqual(row?.cards.count, 3)
        XCTAssertTrue(row?.cards.allSatisfy { $0.dedupeByPath } ?? false)
    }

    func testSplitDropsBucketsDedupesAndDropsUnreadable() {
        func issue(_ id: Int, _ avail: String, readable: Bool? = nil) -> KHDropIssue {
            KHDropIssue(id: id, t: "Title \(id)", y: 2026, no: "#1", print: avail, avail: avail,
                        img: "", readable: readable, available: nil, inLibrary: nil,
                        hasPathKey: false, pathEmpty: true)
        }
        let latest = [KHDropWeek(fri: "2026-12-25", issues: [issue(1, "2026-12-25"), issue(2, "2026-12-25")])]
        let soon = [KHDropWeek(fri: "2027-01-01", issues: [issue(2, "2027-01-01"), issue(3, "2027-01-01"),
                                                           issue(4, "2026-12-20", readable: false)])]
        let out = khSplitDrops(latest: latest, soon: soon, today: "2026-12-30")
        // id 2 deduped across weeks; id 4 is released but
        // unreadable, so Latest holds only ids 1 and 2.
        XCTAssertEqual(out.latest.flatMap { $0.issues }.map { $0.id }, [1, 2])
        XCTAssertEqual(out.soon.flatMap { $0.issues }.map { $0.id }, [3])
        XCTAssertEqual(out.soon.first?.fri, "2027-01-01")
    }

    func testNewSeriesRowWindow() {
        var p = pitch("new1", "Marvel")
        p.new = "2026-12-29"
        let dir = "/d/new1"
        var c = composer(series: [series(dir)], pitches: [p]) { _ in }
        c.byDir[dir] = c.series.first
        XCTAssertEqual(c.newSeriesRow()?.title, "New Series")
        XCTAssertEqual(c.newSeriesRow()?.cards.first?.title, "new1")
        // 28+ days old: no longer active.
        var old = pitch("old1", "Marvel")
        old.new = "2026-11-01"
        var c2 = composer(series: [series(dir)], pitches: [old]) { _ in }
        c2.byDir[dir] = c2.series.first
        XCTAssertNil(c2.newSeriesRow())
        XCTAssertEqual(khDayDiff(from: "2026-12-01", to: "2026-12-30"), 29)
        XCTAssertEqual(khDayDiff(from: "2026-12-30", to: "2026-12-30"), 0)
    }

    func testSavedRowUsesSavedOrder() {
        let a = series("/d/a", "A (2020)")
        let b = series("/d/b", "B (2021)")
        let c = composer(series: [a, b])
        let row = c.savedRow(savedList: ["/d/b", "/d/a", "/d/missing"], ups: [:])
        XCTAssertEqual(row?.title, "My List")
        XCTAssertEqual(row?.subtitle, "2 on My List")
        XCTAssertEqual(row?.cards.map { $0.seriesDir }, ["/d/b", "/d/a"])
        XCTAssertNil(c.savedRow(savedList: [], ups: [:]))
    }

    func testSavedRowLeadsWithBooksThenSeriesThenUpcoming() {
        // Item H #9 (the web's savedRow order): bk: books
        // first, then series dirs, then up: upcoming.
        let a = series("/d/a", "A (2020)")
        let c = composer(series: [a])
        let up = KHDropIssue(id: 7, t: "Future", y: 2027, no: "#1", print: "",
                             avail: "", img: "https://x/y.jpg", readable: nil,
                             available: nil, inLibrary: nil, hasPathKey: false,
                             pathEmpty: true)
        let row = c.savedRow(
            savedList: ["/d/a", "up:7", "bk:/d/a/A (2020) #1.pdf"],
            ups: [7: (issue: up, fri: "2027-01-02")])
        XCTAssertEqual(row?.cards.count, 3)
        XCTAssertEqual(row?.cards[0].issuePath, "/d/a/A (2020) #1.pdf")
        XCTAssertEqual(row?.cards[1].seriesDir, "/d/a")
        XCTAssertEqual(row?.cards[2].dropId, 7)
        XCTAssertEqual(row?.subtitle, "3 on My List")
    }

    func testThemeRowSeriesKind() {
        let pool = (0..<3).map { series("/lib/whatif\($0)", "What If...? (202\($0))", c: 5) }
        let c = composer(series: pool)
        let theme = khThemes.first { $0.id == "whatif" }!
        let row = c.themeRow(theme)
        XCTAssertEqual(row?.title, "What If…?")
        XCTAssertEqual(row?.cards.count, 3)
        XCTAssertEqual(row?.countLabel, "15 issues")
        // Below the minimum: nothing.
        let c2 = composer(series: [series("/lib/whatif0", "What If...? (2020)", c: 1)])
        XCTAssertNil(c2.themeRow(theme))
    }

    func testVillainSpotlightNeedsFourCards() {
        // Tested at the generator seam: inside rotatingRows
        // the same series are legitimately claimed by earlier
        // rows under enforceHome dedupe (the web behaves the
        // same), so the >= 4 rule is pinned on the generator.
        let pool = (0..<4).map { series("/lib/thanos\($0)", "Thanos (201\($0))", c: 6) }
        let c = composer(series: pool)
        let row = c.villainSpotlight()
        XCTAssertEqual(row?.title, "Villain Spotlight: Thanos")
        XCTAssertEqual(row?.cards.count, 4)
        let few = composer(series: Array(pool.prefix(2)))
        XCTAssertNil(few.villainSpotlight())
    }

    func testCXOwnedPathAndVariantList() {
        let sets = khCXSets()
        let first = sets.lazy.flatMap { e in e.sets.map { (artist: e.artist, set: $0) } }
            .first { !$0.set.theme && $0.set.items.count >= 3 }!
        var byDir: [String: KHSeriesLite] = [:]
        var paths = Set<String>()
        for item in first.set.items {
            let full = khComicsRoot + item.relPath
            paths.insert(full)
            byDir[(full as NSString).deletingLastPathComponent] =
                series((full as NSString).deletingLastPathComponent)
        }
        XCTAssertEqual(khCXOwnedPath(rel: first.set.items[0].relPath, byDir: byDir, issuePaths: paths),
                       khComicsRoot + first.set.items[0].relPath)
        XCTAssertNil(khCXOwnedPath(rel: first.set.items[0].relPath, byDir: [:], issuePaths: paths))
        XCTAssertNil(khCXOwnedPath(rel: first.set.items[0].relPath, byDir: byDir, issuePaths: []))
        let list = khCXVariantList(artist: first.artist, byDir: byDir, issuePaths: paths)
        XCTAssertFalse(list.isEmpty)
        XCTAssertEqual(Set(list.map { $0.path }).count, list.count) // deduped
    }

    func testDropsRowsAttachFollowRecords() {
        func issue(_ id: Int, _ t: String, _ avail: String, print: String? = nil) -> KHDropIssue {
            KHDropIssue(id: id, t: t, y: 2027, no: "#1", print: print ?? avail, avail: avail,
                        img: "https://img/\(id).jpg", readable: nil, available: nil,
                        inLibrary: nil, hasPathKey: false, pathEmpty: true)
        }
        let c = composer(series: [series("/lib/xmen", "X-Men (2027)", c: 1)])
        let rows = c.dropsRows(
            latest: [KHDropWeek(fri: "2026-12-25", issues: [issue(1, "X-Men", "2026-12-25")])],
            soon: [KHDropWeek(fri: "2027-01-08", issues: [issue(9, "New Mutants", "2027-01-08")])])
        XCTAssertEqual(rows.map { $0.title }, ["Latest Comics", "Coming Soon"])
        XCTAssertEqual(rows[0].cards.first?.subtitle, "In your library")
        // Item 13: no subtext line under the Latest Comics heading.
        XCTAssertEqual(rows[0].subtitle, "")
        // The unowned Coming Soon card carries the follow record
        // and the web's upcoming (dimmed) treatment.
        XCTAssertEqual(rows[1].cards.first?.follow?.id, "9")
        XCTAssertEqual(rows[1].cards.first?.follow?.fri, "2027-01-08")
        XCTAssertEqual(rows[1].cards.first?.dropUpcoming, true)
        XCTAssertEqual(rows[1].cards.first?.seriesDir, "")
    }

    func testDropsLatestCaptionIsReadDateNotPrintDate() {
        // Item 14: an unowned Latest card's date caption is the
        // day the issue became available to read (its avail
        // day), never the print date.
        let iss = KHDropIssue(id: 2, t: "Doom Quest", y: 2026, no: "#6",
                              print: "2026-11-27", avail: "2026-12-27",
                              img: "", readable: nil, available: nil,
                              inLibrary: nil, hasPathKey: false, pathEmpty: true)
        let c = composer(series: [])
        let rows = c.dropsRows(latest: [KHDropWeek(fri: "2026-12-25", issues: [iss])],
                               soon: [])
        XCTAssertEqual(rows.first?.cards.first?.subtitle, "Dec 27")
    }

    func testDropsSoonOwnedShowsNormalCard() {
        // Item 15: a Coming Soon issue already in the library
        // renders as a normal card (no dim/upcoming treatment)
        // that taps through to its series.
        let iss = KHDropIssue(id: 3, t: "X-Men", y: 2027, no: "#2",
                              print: "2027-01-06", avail: "2027-01-08",
                              img: "", readable: nil, available: nil,
                              inLibrary: nil, hasPathKey: false, pathEmpty: true)
        let c = composer(series: [series("/lib/xmen", "X-Men (2027)", c: 1)])
        let rows = c.dropsRows(latest: [],
                               soon: [KHDropWeek(fri: "2027-01-08", issues: [iss])])
        let card = rows.first?.cards.first
        XCTAssertEqual(card?.dropUpcoming, false)
        XCTAssertEqual(card?.seriesDir, "/lib/xmen")
        XCTAssertEqual(card?.subtitle, "In your library")
        XCTAssertNil(card?.follow)
    }

    func testShowcasePillNamesTheFranchise() {
        // Item 20: "The FF That Gamma Built" (Fantastic Four:
        // Incursions, a one-shot) must read "Fantastic Four
        // SERIES" — the web's showcasePill — not the raw
        // kicker ("SERIES · Marvel · One-Shot · New Series").
        let p = KHPitch(id: "fantastic-four-incursions-2026", pub: "Marvel",
                        ev: false, name: "Fantastic Four: Incursions",
                        kicker: "Marvel \u{00B7} One-Shot \u{00B7} New Series",
                        head: "The FF That Gamma Built", hook: "", cr: "",
                        cta: "", path: "/Documents/Fun & Games/Comics/Marvel/Fantastic Four: Incursions (2026)/Fantastic Four: Incursions (2026) #1.pdf",
                        dir: "/Documents/Fun & Games/Comics/Marvel/Fantastic Four: Incursions (2026)",
                        n: 1, years: "2026", k: "", tag: nil, evid: nil,
                        evparts: [], oneShot: true, sheetOnly: false, new: "2026-12-29")
        XCTAssertEqual(khShowcasePill(p, seriesName: "Fantastic Four: Incursions (2026)",
                                      seriesCount: 1,
                                      seriesFile: "Fantastic Four: Incursions (2026) #1.pdf",
                                      eventNames: []),
                       "Fantastic Four SERIES")
        // A plain multi-issue series whose name already says
        // it gets the bare kind.
        let asm = KHPitch(id: "p6-amazing-spider-man-2022", pub: "Marvel",
                          ev: false, name: "The Amazing Spider-Man",
                          kicker: "Marvel", head: "", hook: "", cr: "",
                          cta: "", path: "", dir: "/Documents/Fun & Games/Comics/Marvel/The Amazing Spider-Man (2022)",
                          n: 40, years: "2022", k: "", tag: nil, evid: nil,
                          evparts: [], oneShot: false, sheetOnly: false, new: nil)
        XCTAssertEqual(khShowcasePill(asm, seriesName: "The Amazing Spider-Man (2022)",
                                      seriesCount: 40, seriesFile: nil,
                                      eventNames: []),
                       "Spider-Man SERIES")
    }

    func testPartsLabelHidesOne() {
        // Item 19: never "1 parts".
        XCTAssertNil(khPartsLabel(1))
        XCTAssertNil(khPartsLabel(0))
        XCTAssertEqual(khPartsLabel(7), "7 parts")
    }

    func testEisnerPickRequiresOwned() {
        let s = series("/Documents/Fun & Games/Comics/Marvel/Daredevil (2011)", "Daredevil (2011)")
        var r = KHRNG(seed: "kh-more-test")
        let c = composer(series: [s]) { comp in
            comp.eisner = [
                KHEisnerEntry(relDir: "Marvel/Not Owned (2020)", award: "A", text: "T", src: nil),
                KHEisnerEntry(relDir: "Marvel/Daredevil (2011)", award: "2012 Eisner Award for Best Continuing Series",
                              text: "Mark Waid's Daredevil", src: "https://example.com"),
            ]
        }
        let pick = c.eisnerPick(using: &r)
        XCTAssertEqual(pick?.series.d, s.d)
        XCTAssertEqual(pick?.entry.text, "Mark Waid's Daredevil")
        let empty = composer(series: [])
        var r2 = KHRNG(seed: "kh-more-test")
        XCTAssertNil(empty.eisnerPick(using: &r2))
    }
}

// MARK: - enforceHome (§1 leftover: HOMECAP + cross-row dedupe)

final class EnforceHomeTests: XCTestCase {
    private func card(_ dir: String, path: String? = nil, byPath: Bool = false) -> KHHomeCard {
        KHHomeCard(seriesDir: dir, title: dir, subtitle: "", badge: nil,
                   coverKey: "", coverVersion: nil, hasLargeCover: false,
                   done: false, issuePath: path, dedupeByPath: byPath)
    }
    private func row(_ cards: [KHHomeCard]) -> KHHomeRow {
        KHHomeRow(title: "R", subtitle: "", cards: cards)
    }

    func testDedupeAcrossRows() {
        let units: [(id: Int, row: KHHomeRow)] = [
            (0, row([card("A"), card("B"), card("C")])),
            (1, row([card("B"), card("D"), card("E")])),
            (2, row([card("A"), card("D")])),
        ]
        let out = khEnforceHome(units: units, heroDir: nil)
        XCTAssertEqual(out.map { $0.id }, [0, 1])
        XCTAssertEqual(out[1].row.cards.map { $0.seriesDir }, ["D", "E"])
    }

    func testHeroSeedsSeen() {
        let units: [(id: Int, row: KHHomeRow)] = [
            (0, row([card("H"), card("A"), card("B")])),
        ]
        let out = khEnforceHome(units: units, heroDir: "H")
        XCTAssertEqual(out.first?.row.cards.map { $0.seriesDir }, ["A", "B"])
    }

    func testDroppedUnitStillClaimsSeen() {
        // Row 1 keeps only 1 new card after dedupe -> dropped,
        // but its kept card still blocks row 2 (the web adds
        // survivors to seen before the <2 check).
        let units: [(id: Int, row: KHHomeRow)] = [
            (0, row([card("A"), card("B"), card("C")])),
            (1, row([card("A"), card("Z")])),
            (2, row([card("Z"), card("Y"), card("X")])),
        ]
        let out = khEnforceHome(units: units, heroDir: nil)
        XCTAssertEqual(out.map { $0.id }, [0, 2])
        XCTAssertEqual(out[1].row.cards.map { $0.seriesDir }, ["Y", "X"])
    }

    func testCapAt12() {
        let units: [(id: Int, row: KHHomeRow)] = (0..<15).map { i in
            (i, row([card("S\(i)a"), card("S\(i)b")]))
        }
        let out = khEnforceHome(units: units, heroDir: nil)
        XCTAssertEqual(out.count, 12)
    }

    func testMilestoneCardsKeyByPath() {
        let units: [(id: Int, row: KHHomeRow)] = [
            (0, row([card("A", path: "/c/A/A #1.pdf", byPath: true),
                     card("A", path: "/c/A/A #2.pdf", byPath: true)])),
            (1, row([card("A"), card("B")])),
        ]
        // Milestone keys are per-path, so the plain series row
        // for A is NOT deduped against them.
        let out = khEnforceHome(units: units, heroDir: nil)
        XCTAssertEqual(out.map { $0.id }, [0, 1])
    }
}

    // MARK: Home Edition parsing (Item A, Dec 30)

    func testHomeEditionParsesFullShape() {
        let json: [String: Any] = [
            "edition": "2026-12-30-am",
            "generatedAt": "2026-12-30T09:05:00Z",
            "hero": ["pid": "p1", "art": "https://x/art.jpg", "logo": "https://x/logo.png"],
            "hero2": ["pid": "p2"],
            "rows": [
                ["title": "Three Picks For You", "kind": "picks",
                 "cards": [["t": "Alpha", "pid": "p3", "wide": true]]],
                ["title": "Some Row", "kind": "row",
                 "cards": [["t": "Beta", "mt": "12 issues", "series": "Beta (2020)",
                            "img": "/api/cover?k=abc&v=1"]]],
            ],
            "pitches": [
                "p1": ["id": "p1", "name": "Hero Series", "dir": "Hero Series (2020)", "head": "H"],
                "p3": ["id": "p3", "name": "Pick Series", "dir": "Pick Series (2021)"],
            ],
            "picksAlt": [
                [["t": "Alt", "pid": "p3", "wide": true]],
            ],
        ]
        let ed = khParseHomeEdition(json)
        XCTAssertNotNil(ed)
        XCTAssertEqual(ed?.label, "Morning Edition")
        XCTAssertEqual(ed?.hero?.id, "p1")
        XCTAssertEqual(ed?.heroArt, "https://x/art.jpg")
        XCTAssertEqual(ed?.hero2?.id, "p2")
        XCTAssertEqual(ed?.rows.count, 2)
        XCTAssertEqual(ed?.rows.first?.kind, "picks")
        XCTAssertEqual(ed?.rows.last?.cards.first?.series, "Beta (2020)")
        XCTAssertEqual(ed?.picksAlt.count, 1)
        XCTAssertEqual(ed?.pitches.count, 2)
    }

    func testHomeEditionEveningLabel() {
        let ed = khParseHomeEdition(["edition": "2026-12-30-pm", "rows": [], "pitches": [:]])
        XCTAssertEqual(ed?.label, "Evening Edition")
    }

    func testHomeEditionRejectsMalformed() {
        XCTAssertNil(khParseHomeEdition(["rows": []]))
        XCTAssertNil(khParseHomeEdition(["edition": "bogus", "rows": [], "pitches": [:]]))
        XCTAssertNil(khParseHomeEdition(["edition": "2026-12-30-am"]))
    }

    func testPitchFromJSONMapsFields() {
        let p = khPitchFromJSON(["id": "x", "name": "N", "dir": "D (2020)", "n": 7,
                                 "years": ["1963", "1970"], "evparts": ["a", "b"]])
        XCTAssertEqual(p.id, "x")
        XCTAssertEqual(p.n, 7)
        XCTAssertEqual(p.years, "1963–1970")
        XCTAssertEqual(p.evparts, ["a", "b"])
    }
