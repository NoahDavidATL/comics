import XCTest

/// Phase 2 (native series + issue pages) model tests: the
/// read-state transforms must match home.js setReads exactly, and
/// the progress / saved-list / label helpers pin the behavior the
/// native pages rely on. SeriesModel.swift and HomeModel.swift are
/// compiled into the test bundle directly (project.yml).
final class SeriesModelTests: XCTestCase {

    private func book(_ path: String) -> KHBookRow {
        KHBookRow(path: path, t: path, k: "", v: nil)
    }

    // MARK: khApplyReads (home.js setReads)

    func testMarkReadFromScratchUsesPageOne() {
        let out = khApplyReads([:], paths: ["/a.pdf"], read: true)
        XCTAssertEqual(out["/a.pdf"], KHReadState(page: 1, pages: 0, done: true))
    }

    func testMarkReadKeepsKnownPageCount() {
        // Web: [ (o[1] || o[0]) || 1, o[1] || 0, 1 ] — with pages
        // known, the saved page becomes the page count.
        let before = ["/a.pdf": KHReadState(page: 5, pages: 24, done: false)]
        let out = khApplyReads(before, paths: ["/a.pdf"], read: true)
        XCTAssertEqual(out["/a.pdf"], KHReadState(page: 24, pages: 24, done: true))
    }

    func testMarkReadWithoutPagesKeepsPage() {
        let before = ["/a.pdf": KHReadState(page: 7, pages: 0, done: false)]
        let out = khApplyReads(before, paths: ["/a.pdf"], read: true)
        XCTAssertEqual(out["/a.pdf"], KHReadState(page: 7, pages: 0, done: true))
    }

    func testMarkUnreadDeletesEntry() {
        let before = ["/a.pdf": KHReadState(page: 24, pages: 24, done: true),
                      "/b.pdf": KHReadState(page: 3, pages: 10, done: false)]
        let out = khApplyReads(before, paths: ["/a.pdf"], read: false)
        XCTAssertNil(out["/a.pdf"])
        XCTAssertEqual(out["/b.pdf"], KHReadState(page: 3, pages: 10, done: false))
    }

    func testMarkReadMultiplePaths() {
        let out = khApplyReads([:], paths: ["/a.pdf", "/b.pdf"], read: true)
        XCTAssertEqual(out.count, 2)
        XCTAssertTrue(out.values.allSatisfy { $0.done })
    }

    // MARK: khSeriesProgress

    func testProgressCountsAndNextUnread() {
        let books = [book("/1.pdf"), book("/2.pdf"), book("/3.pdf")]
        let reads = ["/1.pdf": KHReadState(page: 20, pages: 20, done: true),
                     "/2.pdf": KHReadState(page: 4, pages: 20, done: false)]
        let p = khSeriesProgress(books: books, reads: reads)
        XCTAssertEqual(p.total, 3)
        XCTAssertEqual(p.finished, 1)
        XCTAssertEqual(p.nextUnreadPath, "/2.pdf")
        XCTAssertFalse(p.allDone)
    }

    func testProgressAllDoneHasNoNext() {
        let books = [book("/1.pdf")]
        let reads = ["/1.pdf": KHReadState(page: 1, pages: 1, done: true)]
        let p = khSeriesProgress(books: books, reads: reads)
        XCTAssertTrue(p.allDone)
        XCTAssertNil(p.nextUnreadPath)
    }

    func testProgressEmptyList() {
        let p = khSeriesProgress(books: [], reads: [:])
        XCTAssertEqual(p.total, 0)
        XCTAssertFalse(p.allDone)
        XCTAssertNil(p.nextUnreadPath)
    }

    // MARK: khToggleSaved (home.js toggleSave)

    func testToggleSavedAddsToFront() {
        let r = khToggleSaved(["/b"], dir: "/a")
        XCTAssertEqual(r.list, ["/a", "/b"])
        XCTAssertTrue(r.isSaved)
    }

    func testToggleSavedRemoves() {
        let r = khToggleSaved(["/a", "/b"], dir: "/a")
        XCTAssertEqual(r.list, ["/b"])
        XCTAssertFalse(r.isSaved)
    }

    func testToggleSavedCapsAt200() {
        let many = (0..<250).map { "/s\($0)" }
        let r = khToggleSaved(many, dir: "/new")
        XCTAssertEqual(r.list.count, 200)
        XCTAssertEqual(r.list.first, "/new")
    }

    // MARK: Books payload (the issues-not-loading fix, Dec 30)

    /// The verbatim live response for Spider-Man & Wolverine
    /// (2003) — the series in Noah's screenshot. Before the
    /// fix, the app's request truncated the dir at its raw
    /// "&" and the backend answered {"books":[]}.
    func testDecodeBooksRealPayload() {
        let json = #"{"books":[{"path":"/Documents/Fun & Games/Comics/Marvel/Spider-Man & Wolverine (2003)/Spider-Man & Wolverine (2003) #1.pdf","t":"Spider-Man & Wolverine (2003) #1","k":"sm56u7wa9a","v":"mxx2fm49"},{"path":"/Documents/Fun & Games/Comics/Marvel/Spider-Man & Wolverine (2003)/Spider-Man & Wolverine (2003) #2.pdf","t":"Spider-Man & Wolverine (2003) #2","k":"1pzg1arceci","v":"mxx4jjq2"},{"path":"/Documents/Fun & Games/Comics/Marvel/Spider-Man & Wolverine (2003)/Spider-Man & Wolverine (2003) #3.pdf","t":"Spider-Man & Wolverine (2003) #3","k":"278urcxr4ry","v":"mxx8mnwf"},{"path":"/Documents/Fun & Games/Comics/Marvel/Spider-Man & Wolverine (2003)/Spider-Man & Wolverine (2003) #4.pdf","t":"Spider-Man & Wolverine (2003) #4","k":"24vrzimodgp","v":"mxxfkpl2"}]}"#
        let obj = try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
        let books = khDecodeBooks(obj)
        XCTAssertEqual(books.count, 4)
        XCTAssertEqual(books.first?.t, "Spider-Man & Wolverine (2003) #1")
        XCTAssertEqual(books.first?.k, "sm56u7wa9a")
        XCTAssertEqual(books.last?.v, "mxxfkpl2")
        XCTAssertTrue(books.allSatisfy { $0.path.hasSuffix(".pdf") })
    }

    func testDecodeBooksEmptyAndMalformed() {
        XCTAssertEqual(khDecodeBooks(["books": []]).count, 0)
        XCTAssertEqual(khDecodeBooks([:]).count, 0)
        XCTAssertEqual(khDecodeBooks(["books": [["t": "no path"]]]).count, 0)
    }

    func testBooksURLEncodesAmpersand() {
        let dir = "/Documents/Fun & Games/Comics/Marvel/Spider-Man & Wolverine (2003)"
        let url = khBooksURLString(origin: "https://example.com", dir: dir)!
        XCTAssertTrue(url.hasPrefix("https://example.com/api/discover/books?d="), url)
        XCTAssertTrue(url.contains("Fun%20%26%20Games"), url)
        XCTAssertFalse(url.contains("Fun & Games"), url)
        // Exactly one query item: the encoded dir.
        let comps = URLComponents(string: url)
        XCTAssertEqual(comps?.queryItems?.count, 1)
        XCTAssertEqual(comps?.queryItems?.first?.value, dir)
    }

    func testSeriesCoverFlowPreservesOrder() {
        let books = [book("/3.pdf"), book("/1.pdf"), book("/2.pdf")]
        let flow = khSeriesCoverFlow(books)
        XCTAssertEqual(flow.map { $0.path }, ["/3.pdf", "/1.pdf", "/2.pdf"])
        XCTAssertEqual(flow.map { $0.title }, ["/3.pdf", "/1.pdf", "/2.pdf"])
    }

    // MARK: Labels and state text

    func testIssueLabelStripsSeriesPrefix() {
        XCTAssertEqual(khIssueLabel(title: "Saga (2012) #4", seriesName: "Saga (2012)"), "#4")
        XCTAssertEqual(khIssueLabel(title: "Saga (2012)", seriesName: "Saga (2012)"), "Saga (2012)")
        XCTAssertEqual(khIssueLabel(title: "Other Book", seriesName: "Saga (2012)"), "Other Book")
    }

    func testBookStateText() {
        XCTAssertEqual(khBookStateText(nil), "")
        XCTAssertEqual(khBookStateText(KHReadState(page: 0, pages: 0, done: false)), "")
        XCTAssertEqual(khBookStateText(KHReadState(page: 24, pages: 24, done: true)), "Finished")
        XCTAssertEqual(khBookStateText(KHReadState(page: 12, pages: 48, done: false)), "Page 12 of 48")
        XCTAssertEqual(khBookStateText(KHReadState(page: 3, pages: 0, done: false)), "Page 3")
    }

    // Build 99, Item 3: only the year digits link. The
    // split pins all three label forms khReleaseLabel
    // produces — month+year, bare year, and the span,
    // where only the START year's digits link.
    func testReleaseLinkParts() {
        var p = khReleaseLinkParts(label: "Dec 2026", year: 2026)
        XCTAssertEqual(p.prefix, "Dec ")
        XCTAssertEqual(p.link, "2026")
        XCTAssertEqual(p.suffix, "")
        p = khReleaseLinkParts(label: "2026", year: 2026)
        XCTAssertEqual(p.prefix, "")
        XCTAssertEqual(p.link, "2026")
        XCTAssertEqual(p.suffix, "")
        p = khReleaseLinkParts(label: "2025-26", year: 2025)
        XCTAssertEqual(p.prefix, "")
        XCTAssertEqual(p.link, "2025")
        XCTAssertEqual(p.suffix, "-26")
        // A label without the year's digits renders no link.
        p = khReleaseLinkParts(label: "Unknown", year: 2026)
        XCTAssertEqual(p.prefix, "Unknown")
        XCTAssertEqual(p.link, "")
        XCTAssertEqual(p.suffix, "")
        // The parts always reassemble into the label.
        for (label, year) in [("Dec 2026", 2026), ("2025-26", 2025), ("2026", 2026)] {
            let q = khReleaseLinkParts(label: label, year: year)
            XCTAssertEqual(q.prefix + q.link + q.suffix, label)
        }
    }

    // Build 101, Item 18: the hero credit block is ONE
    // flow — the labeled credits with the Released
    // segment inline right after them, and only the
    // year digits carrying the year link.
    func testHeroCreditSegmentsCombineCreditsAndRelease() {
        let segs = khHeroCreditSegments(
            cr: "Written by A One. Drawn by B Two.",
            names: ["A One", "B Two"],
            release: (label: "Dec 2026", year: 2026))
        XCTAssertEqual(segs.map(\.text).joined(),
                       "Written By: A One. Drawn By: B Two. Released: Dec 2026")
        // Exactly one year-link segment: the digits alone.
        let yearSegs = segs.filter { $0.yearLink != nil }
        XCTAssertEqual(yearSegs.count, 1)
        XCTAssertEqual(yearSegs.first?.text, "2026")
        XCTAssertEqual(yearSegs.first?.yearLink, 2026)
        XCTAssertNil(yearSegs.first?.name)
        // Creator names still link; nothing else does.
        XCTAssertEqual(segs.filter { $0.name != nil }.map(\.text),
                       ["A One", "B Two"])
    }

    func testHeroCreditSegmentsSpanYear() {
        let segs = khHeroCreditSegments(
            cr: "Written by A One.", names: ["A One"],
            release: (label: "2025-26", year: 2025))
        XCTAssertEqual(segs.map(\.text).joined(),
                       "Written By: A One. Released: 2025-26")
        let yearSegs = segs.filter { $0.yearLink != nil }
        XCTAssertEqual(yearSegs.map(\.text), ["2025"])
        XCTAssertEqual(yearSegs.first?.yearLink, 2025)
        // The span suffix stays plain text.
        XCTAssertEqual(segs.last?.text, "-26")
        XCTAssertNil(segs.last?.yearLink)
    }

    // Build 105, Item 25: the credit labels are split
    // into their own small-caps segments; names, the
    // date text and the year link are untouched, and
    // the joined text is unchanged.
    func testHeroCreditSegmentsSmallCapLabels() {
        let segs = khHeroCreditSegments(
            cr: "Written by A One. Drawn by B Two.",
            names: ["A One", "B Two"],
            release: (label: "Dec 2026", year: 2026))
        XCTAssertEqual(segs.map(\.text).joined(),
                       "Written By: A One. Drawn By: B Two. Released: Dec 2026")
        XCTAssertEqual(segs.filter { $0.smallCaps }.map(\.text),
                       ["Written By:", "Drawn By:", "Released:"])
        XCTAssertTrue(segs.filter { $0.name != nil }.allSatisfy { !$0.smallCaps })
        XCTAssertTrue(segs.filter { $0.yearLink != nil }.allSatisfy { !$0.smallCaps })
        // The splitter itself, directly: case-insensitive
        // match, original text preserved, link segments
        // never re-segmented.
        let split = khSmallCapCreditLabels([
            KHCredSegment(text: "written by: A One. "),
            KHCredSegment(text: "Drawn By:", name: "Drawn By:"),
        ])
        XCTAssertEqual(split.map(\.text), ["written by:", " A One. ", "Drawn By:"])
        XCTAssertEqual(split.map(\.smallCaps), [true, false, false])
    }

    // Build 105, Item 26's precondition: when NO creator
    // name matches (Noah's build-104 screenshot — the
    // names were unknown to the credit index), the credit
    // body is one giant plain segment; the labels still
    // split out of it. What keeps it inside the hero's
    // text column is the flow layout's width-capped
    // measurement, not the segmentation.
    func testHeroCreditSegmentsNoNamesStillSplitsLabels() {
        let segs = khHeroCreditSegments(
            cr: "Written by Ethan S. Parker and Griffin Sheridan, drawn by Paco Medina.",
            names: [],
            release: (label: "Dec 2026", year: 2026))
        XCTAssertEqual(segs.map(\.text).joined(),
                       "Written By: Ethan S. Parker and Griffin Sheridan. Drawn By: Paco Medina. Released: Dec 2026")
        XCTAssertEqual(segs.filter { $0.smallCaps }.map(\.text),
                       ["Written By:", "Drawn By:", "Released:"])
        XCTAssertTrue(segs.allSatisfy { $0.name == nil })
    }

    func testHeroCreditSegmentsEdgeCases() {
        // Release alone: no leading separator. (Build
        // 105: the label is its own small-caps segment.)
        let relOnly = khHeroCreditSegments(
            cr: "", names: [], release: (label: "Dec 2026", year: 2026))
        XCTAssertEqual(relOnly.map(\.text).joined(), "Released: Dec 2026")
        XCTAssertEqual(relOnly.first?.text, "Released:")
        XCTAssertEqual(relOnly.first?.smallCaps, true)
        // Credits alone: unchanged, no year link.
        let credOnly = khHeroCreditSegments(
            cr: "Written by A One.", names: ["A One"], release: nil)
        XCTAssertEqual(credOnly.map(\.text).joined(), "Written By: A One.")
        XCTAssertTrue(credOnly.allSatisfy { $0.yearLink == nil })
        // A label without the year's digits: all plain.
        let noLink = khHeroCreditSegments(
            cr: "Written by A One.", names: ["A One"],
            release: (label: "Unknown", year: 2026))
        XCTAssertEqual(noLink.map(\.text).joined(),
                       "Written By: A One. Released: Unknown")
        XCTAssertTrue(noLink.allSatisfy { $0.yearLink == nil })
        // Neither: empty.
        XCTAssertTrue(khHeroCreditSegments(
            cr: "", names: [], release: nil).isEmpty)
    }
}

// MARK: - Item H #10: seriesDesc fallback

final class SeriesDescTests: XCTestCase {
    private func meta(_ b: String?) -> KHIssueMeta {
        KHIssueMeta(date: nil, w: nil, a: nil, cover: nil, blurb: b)
    }
    func testOwnEntryBlurbWins() {
        let iss = ["Marvel/X (2020)/X (2020) #1.pdf": meta("Own blurb"),
                   "Marvel/X (2020)/X (2020) #2.pdf": meta("Other")]
        XCTAssertEqual(khSeriesDesc(iss: iss, dir: "/Documents/Fun & Games/Comics/Marvel/X (2020)",
                                    firstPath: "/Documents/Fun & Games/Comics/Marvel/X (2020)/X (2020) #1.pdf"),
                       "Own blurb")
    }
    func testFirstIssueUnderDirFallback() {
        let iss = ["Marvel/Y (2021)/Y (2021) #2.pdf": meta("Second"),
                   "Marvel/Y (2021)/Y (2021) #10.pdf": meta("Tenth"),
                   "Marvel/Y (2021)/Y (2021) #1.pdf": meta("First")]
        // Natural order: #1 beats #10 (numeric-aware).
        XCTAssertEqual(khSeriesDesc(iss: iss, dir: "/Documents/Fun & Games/Comics/Marvel/Y (2021)",
                                    firstPath: nil),
                       "First")
    }
    func testEmptyWhenNoBlurbs() {
        let iss = ["Marvel/Z (2022)/Z (2022) #1.pdf": meta(nil)]
        XCTAssertEqual(khSeriesDesc(iss: iss, dir: "/Documents/Fun & Games/Comics/Marvel/Z (2022)",
                                    firstPath: nil), "")
    }
}
