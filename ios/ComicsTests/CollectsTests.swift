import XCTest

/// §4/§5 ports: bookCollects / bookLabel / bookAlsoCollects /
/// collectedStart / placeCollectedBooks / lgyTag and the
/// CB-134 one-shot/ongoing rules, pinned against home.js.
final class CollectsTests: XCTestCase {

    private let dir = "/Documents/Fun & Games/Comics/Marvel/Absolute Batman (2024)"
    private func issue(_ n: Int) -> String { "\(dir)/Absolute Batman (2024) #\(n).pdf" }
    private let book = "/Documents/Fun & Games/Comics/Marvel/Absolute Batman (2024)/Absolute Batman (2024) Vol. 1.pdf"

    private func issWith(col: String?, for path: String) -> [String: KHIssueMeta] {
        let rel = String(path.dropFirst("/Documents/Fun & Games/Comics/".count))
        return [rel: KHIssueMeta(col: col)]
    }

    func testPathFmtAndBookFile() {
        XCTAssertEqual(khPathFmt(issue(3)), "i")
        XCTAssertEqual(khPathFmt(book), "b")
        XCTAssertTrue(khIsBookFile(book))
        XCTAssertFalse(khIsBookFile(issue(3)))
        XCTAssertFalse(khIsBookFile("/Documents/Fun & Games/Magazines/Time/Time Vol. 1.pdf"))
    }

    func testCollectsPlainRange() {
        // A collects string starting with a digit (or without
        // ';') is used verbatim, as the main entry.
        let iss = issWith(col: "1–6", for: book)
        XCTAssertEqual(khBookLabel(book, siblings: [book], iss: iss),
                       "Book · Collects Issues 1–6")
        XCTAssertEqual(khBookAlsoCollects(book, siblings: [book], iss: iss), "")
        XCTAssertEqual(khCollectedStart(book, siblings: [book], iss: iss), 1)
    }

    func testCollectsNamedSegments() {
        // CB-103's example shape: annuals before the main run;
        // the main series issues come first, extras fold into
        // (+N more) on the pill and the Also line.
        let col = "Absolute Batman 2025 Annual 1; Absolute Batman 15–18; Absolute Batman: Ark M 1"
        let iss = issWith(col: col, for: book)
        let sp = khBookCollects(book, siblings: [book], iss: iss)
        XCTAssertEqual(sp.main, ["15–18"])
        XCTAssertEqual(sp.extra.count, 2)
        XCTAssertEqual(khBookLabel(book, siblings: [book], iss: iss),
                       "Book · Collects Issues 15–18 (+2 more)")
        XCTAssertTrue(khBookAlsoCollects(book, siblings: [book], iss: iss)
            .hasPrefix("Also collects: "))
    }

    func testCollectsSingleBookInference() {
        // No col text: a lone book whose file stem equals the
        // folder name (year stripped) over a complete 1...N run
        // infers "1–N" — the web's exact rule (bookCollects:
        // file stem === folder). A "Vol. 1" book does NOT
        // qualify: its stem carries the volume suffix.
        let lone = "\(dir)/Absolute Batman.pdf"
        let siblings = [lone] + (1...6).map { issue($0) }
        XCTAssertEqual(khBookLabel(lone, siblings: siblings, iss: [:]),
                       "Book · Collects Issues 1–6")
        XCTAssertEqual(khBookLabel(book, siblings: [book] + (1...6).map { issue($0) },
                                   iss: [:]), "Book")
        // A gap breaks the inference.
        let gapped = [lone] + [1, 2, 4].map { issue($0) }
        XCTAssertEqual(khBookLabel(lone, siblings: gapped, iss: [:]), "Book")
        // Two books: no inference.
        let two = siblings + ["\(dir)/Absolute Batman (2024) Vol. 2.pdf"]
        XCTAssertEqual(khBookLabel(lone, siblings: two, iss: [:]), "Book")
    }

    func testPlaceCollectedBooks() {
        // The Vol. 1 book collecting 1–6 sits before issue #7;
        // issues keep their order otherwise.
        let siblings = [issue(7), issue(8), book] + (1...6).map { issue($0) }
        let iss = issWith(col: "1–6", for: book)
        let placed = khPlaceCollectedBooks([issue(7), issue(8), book], iss: iss)
        XCTAssertEqual(placed, [book, issue(7), issue(8)])
        // Books-only list orders by collected start.
        let b2 = "\(dir)/Absolute Batman (2024) Vol. 2.pdf"
        var iss2 = iss
        iss2[String(b2.dropFirst("/Documents/Fun & Games/Comics/".count))] = KHIssueMeta(col: "7–12")
        XCTAssertEqual(khPlaceCollectedBooks([b2, book], iss: iss2), [book, b2])
        _ = siblings
    }

    func testLgyTag() {
        let asm = "/Documents/Fun & Games/Comics/Marvel/Amazing Spider-Man (1999)/Amazing Spider-Man (1999) #30.pdf"
        XCTAssertEqual(khLgyTag(asm), "(LGY #471)")
        let beyond = "/Documents/Fun & Games/Comics/Marvel/Amazing Spider-Man (1999)/Amazing Spider-Man (1999) #59.pdf"
        XCTAssertEqual(khLgyTag(beyond), "")
        let other = "/Documents/Fun & Games/Comics/Marvel/X-Men (2020)/X-Men (2020) #1.pdf"
        XCTAssertEqual(khLgyTag(other), "")
    }

    func testVolumeNumOf() {
        XCTAssertEqual(khVolumeNumOf("/x/S Vol. 3.pdf"), 3)
        XCTAssertEqual(khVolumeNumOf("/x/S Book Two.pdf"), 2)
        XCTAssertNil(khVolumeNumOf("/x/S #3.pdf"))
    }

    // MARK: CB-134

    private func lite(_ n: String, c: Int = 5, ni: Int? = nil, nb: Int? = nil,
                      m: Bool = false) -> KHSeriesLite {
        KHSeriesLite(d: "/Documents/Fun & Games/Comics/Marvel/" + n, n: n, p: "Marvel",
                     c: c, k: "", v: nil, lg: false, f: nil, m: m, one: false,
                     ni: ni, nb: nb, dup: false, deep: true, hasCover: true)
    }

    func testOneShotRules() {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.timeZone = TimeZone(identifier: "America/New_York")
        let today = fmt.date(from: "2026-12-30")!
        // Single issue, no book, no later drop → one-shot →
        // never ongoing.
        let single = lite("One Special (2026)", c: 1, ni: 1, nb: 0)
        XCTAssertTrue(khSeriesIsOneShotFull(single, pitch: nil, soon: [], latest: []))
        XCTAssertFalse(khSeriesIsOngoing(single, pitch: nil, soon: [], latest: [],
                                         yrs: nil, iss: [:], today: today))
        // A magazine is never ongoing.
        XCTAssertFalse(khSeriesIsOngoing(lite("Mag (2026)", m: true), pitch: nil,
                                         soon: [], latest: [], yrs: nil, iss: [:], today: today))
        // Started this year, multi-issue → ongoing by the
        // start-year fallback.
        let fresh = lite("Fresh Series (2026)", c: 4, ni: 4, nb: 0)
        XCTAssertTrue(khSeriesIsOngoing(fresh, pitch: nil, soon: [], latest: [],
                                        yrs: nil, iss: [:], today: today))
        // Old series, no recent dates, no drops → not ongoing.
        let old = lite("Old Series (2010)", c: 40, ni: 40, nb: 0)
        XCTAssertFalse(khSeriesIsOngoing(old, pitch: nil, soon: [], latest: [],
                                         yrs: nil, iss: [:], today: today))
        // Recent issue date (within 6 months) → ongoing.
        let rel = "Marvel/Old Series (2010)/Old Series (2010) #40.pdf"
        let iss: [String: KHIssueMeta] = [rel: KHIssueMeta(date: "2026-11-01")]
        XCTAssertTrue(khSeriesIsOngoing(old, pitch: nil, soon: [], latest: [],
                                        yrs: nil, iss: iss, today: today))
    }

    func testSeriesHasDrop() {
        let s = lite("Fresh Series (2026)", c: 4, ni: 4, nb: 0)
        let week = KHDropWeek(fri: "2027-01-02", issues: [
            KHDropIssue(id: 1, t: "Fresh Series", y: 2026, no: "#5", print: "",
                        avail: "", img: "", readable: nil, available: nil,
                        inLibrary: nil, hasPathKey: false, pathEmpty: true),
            KHDropIssue(id: 2, t: "Other", y: 2026, no: "#1", print: "",
                        avail: "", img: "", readable: nil, available: nil,
                        inLibrary: nil, hasPathKey: false, pathEmpty: true),
        ])
        XCTAssertTrue(khSeriesHasDrop(s, weeks: [week]))
        XCTAssertTrue(khSeriesHasDrop(s, weeks: [week], minNumber: 2))
        XCTAssertFalse(khSeriesHasDrop(s, weeks: [week], minNumber: 6))
        XCTAssertFalse(khSeriesHasDrop(lite("Fresh Series (2026)", c: 4), weeks: []))
    }
}

extension CollectsTests {
    func testCredSegments() {
        let segs = khCredSegments("Written by Brian Michael Bendis, art by Alex Maleev",
                                  names: ["Brian Michael Bendis", "Alex Maleev", "Brian"])
        XCTAssertEqual(segs.filter { $0.name != nil }.map { $0.name },
                       ["Brian Michael Bendis", "Alex Maleev"])
        XCTAssertEqual(segs.map { $0.text }.joined(),
                       "Written by Brian Michael Bendis, art by Alex Maleev")
        // Word boundaries: 'Al' inside 'Maleev' never links,
        // and names under 4 chars are ignored entirely.
        let segs2 = khCredSegments("Alex Maleev", names: ["Al", "Maleev"])
        XCTAssertEqual(segs2.filter { $0.name != nil }.map { $0.name }, ["Maleev"])
        XCTAssertEqual(khCredSegments("Nothing here", names: ["Nobody"]),
                       [KHCredSegment(text: "Nothing here")])
    }
}

extension CollectsTests {
    func testFormatBytes() {
        XCTAssertEqual(khFormatBytes(0), "0 MB")
        XCTAssertEqual(khFormatBytes(500), "1 KB")
        XCTAssertEqual(khFormatBytes(2_500_000), "2 MB")
        XCTAssertEqual(khFormatBytes(24_600_000), "23 MB")
        XCTAssertEqual(khFormatBytes(3_221_225_472), "3.0 GB")
        XCTAssertEqual(khFormatBytes(12_884_901_888), "12 GB")
    }
}
