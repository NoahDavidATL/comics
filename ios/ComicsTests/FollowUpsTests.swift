import XCTest

/// Follow-up batch tests (Items 1–4): CX_SETS parsing/titles/
/// gallery order, Smart Downloads eviction (the web's CB-146
/// pickEvictions), My List entry helpers for the server sync, and
/// the Guided reader's step-source order / progress shape. Every
/// expectation here was read from the web source (home.js,
/// offline.js, reader.js, src/app.js) — nothing invented.
final class FollowUpsTests: XCTestCase {

    // MARK: Item 1 — CX_SETS

    private func cxFixture() -> [String: Any] {
        let json = """
        {"v": 1,
         "artists": {
           "Alex Ross": [
             {"id": "ross-timeless", "name": "Timeless", "parts": "107 covers",
              "nodl": true, "theme": true,
              "items": [["Spider-Man", "Marvel/Spider-Man/Spider-Man #1.pdf", "https://img/1.jpg"],
                        ["Hulk", "Marvel/Hulk/Hulk #1.pdf", "https://img/2.jpg"]]},
             {"id": "ross-avx", "name": "Avengers vs. X-Men", "parts": "12",
              "items": [["AvX #1", "Marvel/AvX/AvX #1.pdf", "https://img/3.jpg"]]}
           ],
           "Arthur Adams": [
             {"id": "adams-os", "name": "Original Sin", "parts": "8", "cols": 4,
              "suffix": " Connecting Covers", "note": "A note.",
              "items": [["OS #1", "Marvel/OS/OS #1.pdf", ""]]}
           ]
         },
         "alias": {"alex ross": "Alex Ross", "arthur adams": "Arthur Adams"}}
        """
        return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    func testCXParse() {
        let (artists, alias) = khParseCXSets(cxFixture())
        XCTAssertEqual(artists.count, 2)
        XCTAssertEqual(artists["Alex Ross"]?.count, 2)
        let timeless = artists["Alex Ross"]?.first
        XCTAssertEqual(timeless?.id, "ross-timeless")
        XCTAssertEqual(timeless?.nodl, true)
        XCTAssertEqual(timeless?.theme, true)
        XCTAssertEqual(timeless?.items.count, 2)
        XCTAssertEqual(timeless?.items.first?.relPath, "Marvel/Spider-Man/Spider-Man #1.pdf")
        XCTAssertEqual(timeless?.items.first?.imageURL, "https://img/1.jpg")
        XCTAssertEqual(artists["Arthur Adams"]?.first?.cols, 4)
        XCTAssertEqual(artists["Arthur Adams"]?.first?.note, "A note.")
        XCTAssertEqual(alias["alex ross"], "Alex Ross")
    }

    func testCXDisplayTitle() {
        // The decoder computes set.title as the web renders it:
        // explicit title wins, else name + suffix, else name +
        // " Connecting Variants".
        let (artists, _) = khParseCXSets(cxFixture())
        XCTAssertEqual(khCXDisplayTitle((artists["Alex Ross"] ?? [])[1]),
                       "Avengers vs. X-Men Connecting Variants")
        XCTAssertEqual(khCXDisplayTitle((artists["Arthur Adams"] ?? [])[0]),
                       "Original Sin Connecting Covers")
        let titled = KHCXSet(id: "b", name: "X", suffix: " Connecting Covers",
                             theme: false, items: [], title: "Custom Title")
        XCTAssertEqual(khCXDisplayTitle(titled), "Custom Title")
    }

    func testCXIssuesWord() {
        XCTAssertEqual(khCXIssuesWord(1), "1 Issue")
        XCTAssertEqual(khCXIssuesWord(12), "12 Issues")
        XCTAssertEqual(khCXIssuesWord(107), "107 Issues")
    }

    func testCXArtistKeyAndAlias() {
        XCTAssertEqual(khCXArtistKey("  Alex   Ross "), "alex ross")
        XCTAssertEqual(khCXArtistKey("R.B. Silva"), "r.b. silva")
        let (_, alias) = khParseCXSets(cxFixture())
        XCTAssertEqual(khCXArtist(forName: "ALEX ROSS", alias: alias), "Alex Ross")
        XCTAssertNil(khCXArtist(forName: "Todd Nauck", alias: alias))
    }

    func testCXGalleryOrder() {
        let (artists, _) = khParseCXSets(cxFixture())
        let sets = artists["Alex Ross"] ?? []
        let owned: Set<String> = [
            "/Documents/Fun & Games/Comics/Marvel/Spider-Man/Spider-Man #1.pdf",
            "/Documents/Fun & Games/Comics/Marvel/AvX/AvX #1.pdf",
        ]
        let credited = [
            "/Documents/Fun & Games/Comics/Marvel/AvX/AvX #1.pdf",   // dup of a CX entry
            "/Documents/Fun & Games/Comics/Marvel/Zeta/Zeta #1.pdf",
        ]
        let list = khCXGalleryList(sets: sets, creditedPaths: credited) { owned.contains($0) }
        // CX first in set order (owned only: Hulk unowned drops),
        // then credited with the duplicate removed.
        XCTAssertEqual(list.map { $0.path }, [
            "/Documents/Fun & Games/Comics/Marvel/Spider-Man/Spider-Man #1.pdf",
            "/Documents/Fun & Games/Comics/Marvel/AvX/AvX #1.pdf",
            "/Documents/Fun & Games/Comics/Marvel/Zeta/Zeta #1.pdf",
        ])
        XCTAssertEqual(list.map { $0.variant }, [true, true, false])
        XCTAssertEqual(list[0].img, "https://img/1.jpg")
        XCTAssertEqual(list[2].img, "")
    }

    func testCXGalleryIndex() {
        let entries = [
            KHCXGalleryEntry(path: "/a.pdf", img: "v1", variant: true),
            KHCXGalleryEntry(path: "/a.pdf", img: "", variant: false),
            KHCXGalleryEntry(path: "/b.pdf", img: "", variant: false),
        ]
        XCTAssertEqual(khCXGalleryIndex(entries, path: "/a.pdf", img: "v1"), 0)
        XCTAssertEqual(khCXGalleryIndex(entries, path: "/a.pdf", img: ""), 0)
        XCTAssertEqual(khCXGalleryIndex(entries, path: "/b.pdf", img: ""), 2)
        XCTAssertEqual(khCXGalleryIndex(entries, path: "/zzz.pdf", img: ""), -1)
    }

    // MARK: Item 2 — Smart Downloads (offline.js pickEvictions)

    private func entry(_ path: String, smart: Bool, size: Int64, at: Double) -> KHSmartEntry {
        KHSmartEntry(path: path, size: size, savedAt: at * 1000, smart: smart)
    }

    func testSmartPrefsClamps() {
        var p = KHSmartPrefs.clamped(enabled: true, keepNext: 0, autoRemove: true, limitGb: 0.2)
        XCTAssertEqual(p.keepNext, 1)
        XCTAssertEqual(p.limitGb, 0.5, accuracy: 0.0001)
        p = KHSmartPrefs.clamped(enabled: true, keepNext: 9, autoRemove: true, limitGb: 12)
        XCTAssertEqual(p.keepNext, 3)
        XCTAssertEqual(p.limitGb, 10, accuracy: 0.0001)
        p = KHSmartPrefs.clamped(enabled: true, keepNext: 2, autoRemove: true, limitGb: 1.3)
        XCTAssertEqual(p.limitGb, 1.5, accuracy: 0.0001)
        p = KHSmartPrefs.clamped(enabled: true, keepNext: 2, autoRemove: true, limitGb: 1.24)
        XCTAssertEqual(p.limitGb, 1.0, accuracy: 0.0001)
    }

    func testSmartPrefsCopy() {
        let p = KHSmartPrefs(enabled: true, keepNext: 2, autoRemove: true, limitGb: 1.5)
        XCTAssertEqual(p.subtitle, "On · Next 2 Unread · 1.5 GB Limit")
        XCTAssertEqual(p.approxNote,
                       "Approximately 33 Issues · Removes Oldest Smart Downloads When Full.")
        let off = KHSmartPrefs(enabled: false, keepNext: 2, autoRemove: true, limitGb: 1.5)
        XCTAssertEqual(off.subtitle, "Off · Automatically Saves Next Unread Issues")
    }

    func testEvictDisabled() {
        let prefs = KHSmartPrefs(enabled: false, keepNext: 2, autoRemove: true, limitGb: 0.5)
        let es = [entry("/a", smart: true, size: 900_000_000, at: 1)]
        XCTAssertEqual(khSmartEvictions(entries: es, finished: ["/a"], prefs: prefs), [])
    }

    func testEvictFinishedSmartOnly() {
        // Rule 1: finished smart downloads go even under the cap;
        // unfinished smart and finished MANUAL downloads stay.
        let prefs = KHSmartPrefs(enabled: true, keepNext: 2, autoRemove: true, limitGb: 10)
        let es = [entry("/done-smart", smart: true, size: 10, at: 1),
                  entry("/open-smart", smart: true, size: 10, at: 2),
                  entry("/done-manual", smart: false, size: 10, at: 3)]
        let out = khSmartEvictions(entries: es,
                                   finished: ["/done-smart", "/done-manual"],
                                   prefs: prefs)
        XCTAssertEqual(out, ["/done-smart"])
    }

    func testEvictOverCapOldestFirst() {
        // Rule 2: total of ALL downloads counts; evict smart,
        // oldest first, until under. Manual bytes count but the
        // manual file is never evicted.
        let gb = 1_073_741_824.0
        let prefs = KHSmartPrefs(enabled: true, keepNext: 2, autoRemove: false, limitGb: 1.0)
        let es = [entry("/manual", smart: false, size: Int64(0.6 * gb), at: 1),
                  entry("/old", smart: true, size: Int64(0.3 * gb), at: 2),
                  entry("/mid", smart: true, size: Int64(0.3 * gb), at: 3),
                  entry("/new", smart: true, size: Int64(0.3 * gb), at: 4)]
        // Total 1.5 GB > 1.0: evict /old (1.2), still over, evict
        // /mid (0.9) — stop. /new survives.
        let out = khSmartEvictions(entries: es, finished: [], prefs: prefs)
        XCTAssertEqual(out, ["/old", "/mid"])
    }

    func testEvictBothRulesInOrder() {
        // Rule 1 evictions land first (manifest order), then the
        // cap pass sees the reduced total.
        let gb = 1_073_741_824.0
        let prefs = KHSmartPrefs(enabled: true, keepNext: 2, autoRemove: true, limitGb: 1.0)
        let es = [entry("/fin", smart: true, size: Int64(0.5 * gb), at: 5),
                  entry("/old", smart: true, size: Int64(0.4 * gb), at: 1),
                  entry("/new", smart: true, size: Int64(0.4 * gb), at: 9)]
        // Rule 1 removes /fin → total 0.8 GB ≤ cap → no rule 2.
        let out = khSmartEvictions(entries: es, finished: ["/fin"], prefs: prefs)
        XCTAssertEqual(out, ["/fin"])
    }

    // MARK: Item 3 — My List entry helpers

    func testSavedEntryKinds() {
        let list = ["/Documents/Fun & Games/Comics/Marvel/X (2020)",
                    "bk:/Documents/Fun & Games/Comics/Marvel/X (2020)/X (2020) #1.pdf",
                    "up:12345"]
        XCTAssertEqual(khSavedDirs(list),
                       ["/Documents/Fun & Games/Comics/Marvel/X (2020)"])
        XCTAssertTrue(khIsOnList(list, path: "/Documents/Fun & Games/Comics/Marvel/X (2020)/X (2020) #1.pdf"))
        XCTAssertFalse(khIsOnList(list, path: "/other.pdf"))
    }

    func testToggleSavedEntry() {
        var list: [String] = []
        var r = khToggleSavedEntry(list, entry: "bk:/a.pdf")
        list = r.list
        XCTAssertTrue(r.isSaved)
        XCTAssertEqual(list, ["bk:/a.pdf"])
        r = khToggleSavedEntry(list, entry: "/dir")
        list = r.list
        XCTAssertEqual(list, ["/dir", "bk:/a.pdf"])   // unshift, like the web
        r = khToggleSavedEntry(list, entry: "bk:/a.pdf")
        list = r.list
        XCTAssertFalse(r.isSaved)
        XCTAssertEqual(list, ["/dir"])
    }

    // MARK: Item 4 — Guided reader model

    func testParsePageSteps() {
        let steps = khParsePageSteps([
            "panels": [["x": 0.0, "y": 0.0, "w": 0.5, "h": 0.5],
                       ["x": 0.5, "y": 0.0, "w": 0.5, "h": 0.5]],
            "fallback": "split",
            "gutter": "white",
        ])
        XCTAssertEqual(steps?.panels.count, 2)
        XCTAssertEqual(steps?.fallback, "split")
        XCTAssertEqual(steps?.gutter, "white")
        XCTAssertNil(khParsePageSteps(["panels": []]))
        XCTAssertNil(khParsePageSteps([:]))
    }

    func testStepsSourceOrder() {
        // A hand correction beats everything, even page 1.
        XCTAssertEqual(khStepsSource(page: 1, hasFix: true, hasCached: false,
                                     isMagazine: false, mode: "guided"), .fix)
        XCTAssertEqual(khStepsSource(page: 3, hasFix: true, hasCached: true,
                                     isMagazine: false, mode: "guided"), .fix)
        // Page 1 is the cover rule.
        XCTAssertEqual(khStepsSource(page: 1, hasFix: false, hasCached: true,
                                     isMagazine: false, mode: "guided"), .cover)
        // Cached panels next.
        XCTAssertEqual(khStepsSource(page: 3, hasFix: false, hasCached: true,
                                     isMagazine: false, mode: "guided"), .cached)
        // Magazines outside guided never detect.
        XCTAssertEqual(khStepsSource(page: 3, hasFix: false, hasCached: false,
                                     isMagazine: true, mode: "page"), .wholePage)
        // Everything else detects live.
        XCTAssertEqual(khStepsSource(page: 3, hasFix: false, hasCached: false,
                                     isMagazine: false, mode: "guided"), .detect)
        XCTAssertEqual(khStepsSource(page: 3, hasFix: false, hasCached: false,
                                     isMagazine: true, mode: "guided"), .detect)
    }

    func testGuidedFinished() {
        XCTAssertFalse(khGuidedFinished(page: 5, pages: 5, panel: 0, stepsOnPage: 3))
        XCTAssertFalse(khGuidedFinished(page: 5, pages: 5, panel: 1, stepsOnPage: 3))
        XCTAssertTrue(khGuidedFinished(page: 5, pages: 5, panel: 2, stepsOnPage: 3))
        XCTAssertFalse(khGuidedFinished(page: 4, pages: 5, panel: 2, stepsOnPage: 3))
        // Unknown step count never finishes early.
        XCTAssertFalse(khGuidedFinished(page: 5, pages: 5, panel: 0, stepsOnPage: 0))
    }

    func testDefaultReaderMode() {
        XCTAssertEqual(khDefaultReaderMode(isMagazine: false), "guided")
        XCTAssertEqual(khDefaultReaderMode(isMagazine: true), "page")
    }

    func testProgressSaveGuidedBody() {
        var save = khProgressSave(id: "id1", path: "/p.pdf", title: "T",
                                  pageIndex: 4, pageCount: 10,
                                  sid: "s", seq: 7)
        save.panel = 2
        save.rect = KHPanelRect(x: 0.1, y: 0.2, w: 0.3, h: 0.4)
        save.mode = "guided"
        let body = save.body
        XCTAssertEqual(body["panel"] as? Int, 2)
        XCTAssertEqual(body["mode"] as? String, "guided")
        let rect = body["rect"] as? [String: Double]
        XCTAssertEqual(rect?["x"] ?? 0, 0.1, accuracy: 0.0001)
        XCTAssertEqual(rect?["h"] ?? 0, 0.4, accuracy: 0.0001)
        // The plain page-mode save carries a null rect and panel 0.
        let plain = khProgressSave(id: "id1", path: "/p.pdf", title: "T",
                                   pageIndex: 0, pageCount: 10, sid: "s", seq: 1)
        XCTAssertTrue(plain.body["rect"] is NSNull)
        XCTAssertEqual(plain.body["panel"] as? Int, 0)
    }
}

// MARK: - Dec 30 fix batch: Font Awesome icon paths (item 18)

final class FAIconPathTests: XCTestCase {
    /// Every web icon's path data parses, and its bounding box
    /// matches the shape the web's viewBox implies (the filled
    /// glyphs span most of their viewBox; the info glyph is
    /// the narrow 192-wide one with its arc-drawn dot).
    func testFAIconPathsParseToExpectedShapes() {
        let cases: [(KHFAIconDef, Double, Double)] = [
            (KHFA.plus, 448, 512), (KHFA.check, 448, 512),
            (KHFA.arrowDown, 384, 512), (KHFA.info, 192, 512),
            (KHFA.bell, 448, 512), (KHFA.bolt, 448, 512),
            (KHFA.book, 448, 512),
            (KHFA.trash, 448, 512), (KHFA.xmark, 384, 512),
            (KHFA.ellipsisVertical, 128, 512),
            (KHFA.thumbsDown, 512, 512), (KHFA.thumbsUp, 512, 512),
            (KHFA.fire, 448, 512),
            (KHFA.listUl, 512, 512), (KHFA.grip, 512, 512),
            (KHFA.bellStroke, 24, 24), (KHFA.plusStroke, 24, 24),
            (KHFA.saveImage, 24, 24), (KHFA.xStroke, 24, 24),
        ]
        for (def, w, h) in cases {
            let cmds = KHPathParser.parse(def.path)
            XCTAssertFalse(cmds.isEmpty, "empty parse for \(w)x\(h)")
            XCTAssertEqual(cmds.first.map { c in
                if case .move = c { return true }
                return false
            }, true, "first command must be a move")
            let bb = khPathBBox(cmds)
            // Curve CONTROL points can overshoot the viewBox
            // (the rendered curve stays inside): a smooth
            // cubic's reflected control point on the info
            // glyph reaches y=526 in a 512 box. Tolerance 4%.
            let tol = max(w, h) * 0.04
            XCTAssertGreaterThan(bb.minX, -tol)
            XCTAssertGreaterThan(bb.minY, -tol)
            XCTAssertLessThan(bb.maxX, w + tol)
            XCTAssertLessThan(bb.maxY, h + tol)
            XCTAssertGreaterThanOrEqual(bb.maxX - bb.minX, w * 0.5)
            XCTAssertGreaterThanOrEqual(bb.maxY - bb.minY, h * 0.5)
        }
    }

    func testInfoGlyphDotArcResolves() {
        // INFOI's dot is two arcs forming a full circle at
        // (96, 80) r48 — the parser must resolve arc commands.
        let cmds = KHPathParser.parse(KHFA.info.path)
        let arcs = cmds.filter { if case .arc = $0 { return true }; return false }
        XCTAssertEqual(arcs.count, 2)
        let bb = khPathBBox(cmds)
        XCTAssertEqual(bb.maxY, 512, accuracy: 16)
    }

    func testArrowDownPointsDown() {
        // fa-arrow-down: the arrowhead is at the BOTTOM
        // (max y ≈ 483 of 512) and the shaft starts near 32.
        let bb = khPathBBox(KHPathParser.parse(KHFA.arrowDown.path))
        XCTAssertGreaterThan(bb.maxY, 470)
        XCTAssertLessThan(bb.minY, 40)
    }
}

// MARK: - Item H #6: Smart Downloads selection (runSmart port)

final class SmartSelectTests: XCTestCase {
    private func prefs(_ keep: Int = 2) -> KHSmartPrefs {
        KHSmartPrefs(enabled: true, keepNext: keep, autoRemove: true, limitGb: 1.5)
    }
    private func ctx(books: [String], reads: [String: KHReadState],
                     saved: Set<String> = [], order: KHReadingOrderRecord? = nil,
                     manual: Set<String> = []) -> KHSmartContext {
        KHSmartContext(reads: reads, activeDirs: ["/S"], activePaths: [],
                       booksByDir: ["/S": books], order: order,
                       saved: saved, active: [], failed: [], skipped: [],
                       manual: manual)
    }

    func testNextUnreadAfterFinishedAnchor() {
        // #1 finished, #2/#3/#4 unread: keepNext 2 after the
        // anchor (#1) → #2 and #3.
        let books = ["/S/a #1.pdf", "/S/a #2.pdf", "/S/a #3.pdf", "/S/a #4.pdf"]
        let c = ctx(books: books, reads: [books[0]: KHReadState(page: 20, pages: 20, done: true)])
        XCTAssertEqual(khSmartSelectWants(ctx: c, prefs: prefs(), room: 3),
                       [books[1], books[2]])
    }

    func testInProgressAnchorDownloadsItselfFirst() {
        // #2 in progress (not saved): it comes first, then
        // the next 2 unread.
        let books = ["/S/a #1.pdf", "/S/a #2.pdf", "/S/a #3.pdf", "/S/a #4.pdf", "/S/a #5.pdf"]
        let c = ctx(books: books, reads: [
            books[0]: KHReadState(page: 20, pages: 20, done: true),
            books[1]: KHReadState(page: 5, pages: 20, done: false)])
        XCTAssertEqual(khSmartSelectWants(ctx: c, prefs: prefs(), room: 3),
                       [books[1], books[2], books[3]])
    }

    func testSavedCountsTowardKeepNextButDoesNotPush() {
        // #2 already saved: it counts toward keepNext (the
        // web counts every not-finished book), so only #2 is
        // considered and nothing is enqueued beyond it.
        let books = ["/S/a #1.pdf", "/S/a #2.pdf", "/S/a #3.pdf"]
        let c = ctx(books: books,
                    reads: [books[0]: KHReadState(page: 20, pages: 20, done: true)],
                    saved: [books[1]])
        XCTAssertEqual(khSmartSelectWants(ctx: c, prefs: prefs(1), room: 3), [])
    }

    func testRoomCapsWants() {
        let books = ["/S/a #1.pdf", "/S/a #2.pdf", "/S/a #3.pdf", "/S/a #4.pdf"]
        let c = ctx(books: books, reads: [books[0]: KHReadState(page: 20, pages: 20, done: true)])
        XCTAssertEqual(khSmartSelectWants(ctx: c, prefs: prefs(3), room: 1), [books[1]])
    }

    func testOrderContextFollowsTheOrder() {
        // Reading inside an order: the next order paths win
        // over the series' own next issues.
        let s = ["/S/a #1.pdf", "/S/a #2.pdf", "/S/a #3.pdf"]
        let other = "/T/b #1.pdf"
        let order = KHReadingOrderRecord(name: "Ev", paths: [s[0], other, s[2]])
        let c = ctx(books: s,
                    reads: [s[0]: KHReadState(page: 20, pages: 20, done: true)],
                    order: order)
        var c2 = c
        c2.activePaths = [s[0]]
        XCTAssertEqual(khSmartSelectWants(ctx: c2, prefs: prefs(), room: 3),
                       [other, s[2]])
    }

    func testDisabledPrefsSelectNothing() {
        let books = ["/S/a #1.pdf", "/S/a #2.pdf"]
        let c = ctx(books: books, reads: [books[0]: KHReadState(page: 20, pages: 20, done: true)])
        let off = KHSmartPrefs(enabled: false, keepNext: 2, autoRemove: true, limitGb: 1.5)
        XCTAssertEqual(khSmartSelectWants(ctx: c, prefs: off, room: 3), [])
    }
}

// MARK: - Item I/N: release label + credit format

final class ReleaseMonthTests: XCTestCase {
    private func iss(_ pairs: [(String, String)]) -> [String: KHIssueMeta] {
        Dictionary(uniqueKeysWithValues: pairs.map { ($0.0, KHIssueMeta(date: $0.1)) })
    }
    private let root = "/Documents/Fun & Games/Comics/"

    func testSingleBookMonthYear() {
        let m = iss([("S/a #1.pdf", "2026-12-02")])
        let r = khReleaseLabel(iss: m, paths: [root + "S/a #1.pdf"])
        XCTAssertEqual(r?.label, "Dec 2026")
        XCTAssertEqual(r?.year, 2026)
    }

    func testSingleMonthRunUsesMonth() {
        let m = iss([("S/a #1.pdf", "2026-12-02"), ("S/a #2.pdf", "2026-12-20")])
        let r = khReleaseLabel(iss: m, paths: [root + "S/a #1.pdf", root + "S/a #2.pdf"])
        XCTAssertEqual(r?.label, "Dec 2026")
    }

    func testCrossYearRunUsesSpan() {
        let m = iss([("S/a #1.pdf", "2025-11-02"), ("S/a #2.pdf", "2026-02-20")])
        let r = khReleaseLabel(iss: m, paths: [root + "S/a #1.pdf", root + "S/a #2.pdf"])
        XCTAssertEqual(r?.label, "2025-26")
        XCTAssertEqual(r?.year, 2025)
    }

    func testSameYearRunUsesYear() {
        let m = iss([("S/a #1.pdf", "2026-01-02"), ("S/a #2.pdf", "2026-09-20")])
        let r = khReleaseLabel(iss: m, paths: [root + "S/a #1.pdf", root + "S/a #2.pdf"])
        XCTAssertEqual(r?.label, "2026")
    }

    func testNoDatesIsNil() {
        XCTAssertNil(khReleaseLabel(iss: [:], paths: ["/x/a #1.pdf"]))
    }

    func testCreditTextLabeledForm() {
        XCTAssertEqual(
            khCreditText("Written by Ethan S. Parker and Griffin Sheridan, drawn by Paco Medina."),
            "Written By: Ethan S. Parker and Griffin Sheridan. Drawn By: Paco Medina.")
        XCTAssertEqual(
            khCreditText("Written by Jim Krueger and Alex Ross; drawn by Doug Braithwaite."),
            "Written By: Jim Krueger and Alex Ross. Drawn By: Doug Braithwaite.")
        XCTAssertEqual(
            khCreditText("Written by Cody Ziglar, drawn by Federico Vicentini. Cover by Dike Ruan."),
            "Written By: Cody Ziglar. Drawn By: Federico Vicentini. Cover By: Dike Ruan.")
        XCTAssertEqual(khCreditText("Cover by Francisco Herrera."),
                       "Cover By: Francisco Herrera.")
        XCTAssertEqual(khCreditText(""), "")
    }

    func testHeroTextReserve() {
        XCTAssertEqual(khHeroTextReserve(390), 44)
        XCTAssertEqual(khHeroTextReserve(1000), 420, accuracy: 0.001)
    }

    // Build 99, Items 1+2: the hero text column is a hard
    // width with rail-aware insets — the reserve follows
    // the rail to whichever side it floats, at compact
    // widths too, and the logo's max width IS the column
    // width (the whole mark fits inside it).
    func testHeroTextColumnNoRail() {
        let c = khHeroTextColumn(cardWidth: 390, railSide: nil, railStrip: 0)
        XCTAssertEqual(c.leading, 16, accuracy: 0.001)
        XCTAssertEqual(c.trailing, 60, accuracy: 0.001) // 16 + 44 reserve
        XCTAssertEqual(c.width, 314, accuracy: 0.001)
        let w = khHeroTextColumn(cardWidth: 1000, railSide: nil, railStrip: 0)
        XCTAssertEqual(w.trailing, 436, accuracy: 0.001) // 16 + 420
        XCTAssertEqual(w.width, 548, accuracy: 0.001)
    }

    func testHeroTextColumnClearsTheRailOnItsOwnSide() {
        // The Duo pose: rail on the RIGHT, strip 90 (the
        // screenshot's layout) — the trailing inset grows
        // past the flat 44pt reserve to clear the strip.
        let t = khHeroTextColumn(cardWidth: 390, railSide: .trailing, railStrip: 90)
        XCTAssertEqual(t.leading, 16, accuracy: 0.001)
        XCTAssertEqual(t.trailing, 86, accuracy: 0.001) // 16 + max(44, 90-20)
        XCTAssertEqual(t.width, 288, accuracy: 0.001)
        // Rail on the LEFT (iPad sidebar): the leading
        // inset carries the clearance instead.
        let l = khHeroTextColumn(cardWidth: 390, railSide: .leading, railStrip: 90)
        XCTAssertEqual(l.leading, 86, accuracy: 0.001)
        XCTAssertEqual(l.trailing, 60, accuracy: 0.001)
        XCTAssertEqual(l.width, 244, accuracy: 0.001)
        // A thin strip never shrinks the base reserve.
        let thin = khHeroTextColumn(cardWidth: 390, railSide: .trailing, railStrip: 40)
        XCTAssertEqual(thin.trailing, 60, accuracy: 0.001)
        // The parts always sum to the card width.
        for c in [t, l, thin] {
            XCTAssertEqual(c.leading + c.width + c.trailing, 390, accuracy: 0.001)
        }
    }

    func testHeroLogoMaxWidthIsTheColumnWidth() {
        XCTAssertEqual(
            khHeroLogoMaxWidth(cardWidth: 390, railSide: nil, railStrip: 0),
            314, accuracy: 0.001)
        XCTAssertEqual(
            khHeroLogoMaxWidth(cardWidth: 390, railSide: .trailing, railStrip: 90),
            khHeroTextColumn(cardWidth: 390, railSide: .trailing, railStrip: 90).width,
            accuracy: 0.001)
    }

    // Build 99, Item 9: the character page's Start button
    // shows the web's readLabel — "Start Reading #30",
    // one line — derived from the book's path and state.
    func testCharStartButtonLabelIsTheWebReadLabel() {
        let p = "Marvel/Amazing Spider-Man (1999)/Amazing Spider-Man (1999) #30.pdf"
        XCTAssertEqual(khReadLabel(started: false, path: p), "Start Reading #30")
        XCTAssertEqual(khReadLabel(started: true, path: p), "Continue Reading #30")
    }
}

extension ReleaseMonthTests {
    func testCreditTextNoFalseMarkerInsideName() {
        XCTAssertEqual(
            khCreditText("Written by Stuart Moore, drawn by Jae Lee."),
            "Written By: Stuart Moore. Drawn By: Jae Lee.")
    }
}

// MARK: - Item K: wide-row spacing + spotlight titles

final class WideSpacingTests: XCTestCase {
    private func card(_ d: String) -> KHHomeCard {
        KHHomeCard(seriesDir: d, title: d, subtitle: "", badge: nil,
                   coverKey: "k", coverVersion: nil, hasLargeCover: false, done: false)
    }
    private func slider(_ t: String) -> KHHomeRow {
        KHHomeRow(title: t, subtitle: "", cards: [card(t)])
    }
    private func wide(_ t: String) -> KHHomeRow {
        KHHomeRow(title: t, subtitle: "", cards: [card(t)], pitchIds: ["p-" + t])
    }

    func testStackedWidesGetTwoSlidersBetween() {
        let out = khSpaceWideRows([wide("W1"), wide("W2"), slider("S1"), slider("S2"), slider("S3")])
        XCTAssertEqual(out.map { $0.title }, ["W1", "S1", "S2", "W2", "S3"])
    }

    func testAlreadySpacedOrderUnchanged() {
        let input = [wide("W1"), slider("S1"), slider("S2"), wide("W2")]
        XCTAssertEqual(khSpaceWideRows(input).map { $0.title }, ["W1", "S1", "S2", "W2"])
    }

    func testNoSlidersAvailableLeavesOrder() {
        let input = [wide("W1"), wide("W2")]
        XCTAssertEqual(khSpaceWideRows(input).map { $0.title }, ["W1", "W2"])
    }

    func testFeedThreeDoesNotStackOnWide() {
        let feed: [KHFeedItem] = [.row(wide("W1")), .three, .row(slider("S1")), .row(slider("S2")), .row(slider("S3"))]
        let out = khSpaceFeed(feed)
        // S1 and S2 are pulled between W1 and Three.
        XCTAssertEqual(out.count, 5)
        XCTAssertEqual(out[0], .row(wide("W1")))
        XCTAssertEqual(out[3], .three)
    }

    func testSpotlightTitles() {
        var writer = KHCreatorCredit()
        writer.writerDirs = ["/a", "/b", "/c"]
        writer.artistDirs = ["/a"]
        XCTAssertEqual(khSpotlightTitle(name: "Al Ewing", credit: writer),
                       "Writer Spotlight: Al Ewing")
        var artist = KHCreatorCredit()
        artist.artistDirs = ["/a", "/b"]
        artist.writerDirs = ["/a"]
        XCTAssertEqual(khSpotlightTitle(name: "Paco Medina", credit: artist),
                       "Artist Spotlight: Paco Medina")
        var coverOnly = KHCreatorCredit()
        coverOnly.coverPaths = ["/a/1.pdf", "/a/2.pdf"]
        XCTAssertEqual(khSpotlightTitle(name: "Alex Ross", credit: coverOnly),
                       "Cover Artist Spotlight: Alex Ross")
        var mixed = KHCreatorCredit()
        mixed.writerDirs = ["/a", "/b"]
        mixed.artistDirs = ["/c", "/d"]
        XCTAssertEqual(khSpotlightTitle(name: "Jack Kirby", credit: mixed),
                       "Creator Spotlight: Jack Kirby")
        XCTAssertEqual(khSpotlightTitle(name: "Unknown", credit: nil),
                       "Creator Spotlight: Unknown")
    }
}

final class HeroCreditFallbackTests: XCTestCase {
    private let root = "/Documents/Fun & Games/Comics/"

    func testEmptyPitchCreditUsesIssueWritersAndArtists() {
        let iss: [String: KHIssueMeta] = [
            "Disney/Scrooge McDuck/a.pdf": KHIssueMeta(date: "2023-09-19", w: "Giovan Battista Carpi", a: "Giovan Battista Carpi"),
            "Disney/Team-Ups & Anthologies/b.pdf": KHIssueMeta(date: "2023-03-21", w: "Alessandro Sisti, Guido Scala", a: "Andrea Freccero"),
        ]
        let text = khHeroCreditSource(
            cr: "",
            paths: [
                root + "Disney/Scrooge McDuck/a.pdf",
                root + "Disney/Team-Ups & Anthologies/b.pdf",
            ],
            iss: iss)
        XCTAssertEqual(
            text,
            "Written by Giovan Battista Carpi, Alessandro Sisti and Guido Scala, drawn by Giovan Battista Carpi and Andrea Freccero.")
        XCTAssertEqual(
            khHeroCreditSource(cr: "Written by Jonathan Hickman, drawn by Stefano Caselli.", paths: [], iss: iss),
            "Written by Jonathan Hickman, drawn by Stefano Caselli.")
    }

    func testEventReleaseUsesPitchYears() {
        let r = khHeroShowcaseRelease(
            isEvent: true, oneShot: false, years: "2023–2024",
            paths: [], iss: [:])
        XCTAssertEqual(r?.label, "2023–24")
        XCTAssertEqual(r?.year, 2023)
    }

    func testShowcaseReleaseRangeFormatsAndSingleYears() {
        let cases = [
            ("2023–2024", "2023–24"),
            ("2023-2024", "2023–24"),
            ("2023–24", "2023–24"),
            ("1999–2000", "1999–00"),
            ("2023", "2023"),
            ("2023–2023", "2023"),
            ("2023–present", "2023–present"),
        ]
        for (input, expected) in cases {
            let r = khHeroShowcaseRelease(
                isEvent: true, oneShot: false, years: input,
                paths: [], iss: [:])
            XCTAssertEqual(r?.label, expected, input)
        }
    }

    func testHeroCreatorLinksUseExistingLibraryCredits() {
        let root = khComicsRoot
        let iss: [String: KHIssueMeta] = [
            "Disney/Scrooge McDuck/a.pdf": KHIssueMeta(date: "2023-09-19",
                w: "Giovan Battista Carpi", a: "Giovan Battista Carpi"),
            "Unknown/Series/b.pdf": KHIssueMeta(date: "2023-09-19",
                w: "Missing Creator", a: nil),
        ]
        let pages = khHeroCreatorPageIndex(
            iss: iss, validDirs: [root + "Disney/Scrooge McDuck"])
        let credit = "Written by giovan battista carpi and Missing Creator, drawn by Giovan Battista Carpi."
        let names = khHeroLinkedCreatorNames(cr: credit, pages: pages)
        let segments = khHeroCreditSegments(cr: credit, names: names, release: nil)
        XCTAssertEqual(segments.compactMap { $0.name },
                       ["Giovan Battista Carpi", "Giovan Battista Carpi"])
        XCTAssertNil(pages["missing creator"])
    }

    func testOneShotReleaseUsesMonthAndYear() {
        let iss = ["S/a.pdf": KHIssueMeta(date: "2023-09-19")]
        let r = khHeroShowcaseRelease(
            isEvent: false, oneShot: true, years: "",
            paths: [root + "S/a.pdf"], iss: iss)
        XCTAssertEqual(r?.label, "Sep 2023")
    }

    func testSeriesSpanAbbreviatesEndYear() {
        let iss = [
            "S/a #1.pdf": KHIssueMeta(date: "2009-02-04"),
            "S/a #2.pdf": KHIssueMeta(date: "2011-07-27"),
        ]
        let r = khHeroShowcaseRelease(
            isEvent: false, oneShot: false, years: "",
            paths: [root + "S/a #1.pdf", root + "S/a #2.pdf"], iss: iss)
        XCTAssertEqual(r?.label, "2009–11")
    }

    func testRailInsetClearsFlushTrailingRail() {
        // Closed Duo: strip about 72pt, text block already
        // inset 12pt, card flush with the trailing edge.
        let need = khHeroRailTrailingInset(strip: 72, outerTrailing: 12, cardTrailingGap: 0)
        XCTAssertEqual(need, 68, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(need + 12, 72 + 8)
    }
}
