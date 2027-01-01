import XCTest

/// Phase 4 (native Library) model tests: A–Z sectioning with the
/// "#" bucket last, publisher grouping under the format toggle,
/// Following status text, and Downloads grouping/totals.
final class LibraryModelTests: XCTestCase {

    private func lite(_ n: String, p: String = "Marvel", m: Bool = false, d: String? = nil) -> KHSeriesLite {
        KHSeriesLite(d: d ?? "/lib/" + n, n: n, p: p, c: 3, k: "", v: nil, lg: false,
                     f: nil, m: m, one: true, ni: nil, nb: nil, dup: false, deep: true,
                     hasCover: true)
    }

    func testAZKey() {
        XCTAssertEqual(khAZKey("Saga (2012)"), "S")
        XCTAssertEqual(khAZKey("batman"), "B")
        XCTAssertEqual(khAZKey("1602"), "#")
        XCTAssertEqual(khAZKey("  X-Men"), "X")
        XCTAssertEqual(khAZKey(""), "#")
        // Item H #17: the web's azKey files a leading "The "
        // under the next word.
        XCTAssertEqual(khAZKey("The Avengers (2012)"), "A")
        XCTAssertEqual(khAZKey("the walking dead"), "W")
        XCTAssertEqual(khAZKey("Theatre"), "T")
    }

    func testAZSectionsSortAndHashLast() {
        let sections = khAZSections([lite("Saga"), lite("1602"), lite("Batman"), lite("Aquaman")])
        XCTAssertEqual(sections.map { $0.letter }, ["A", "B", "S", "#"])
        XCTAssertEqual(sections[0].rows.map { $0.n }, ["Aquaman"])
    }

    func testAZSectionsSortMonthsInCalendarOrder() {
        let months = ["January", "February", "March", "April", "May", "June",
                      "July", "August", "September", "October", "November", "December"]
        let expected = months.map { "A Year Of Marvels: \($0) Infinite Comic (2016)" }
        let shuffled = expected.sorted { $0 > $1 }
        let sections = khAZSections(shuffled.map { lite($0) })
        XCTAssertEqual(sections.map { $0.letter }, ["A"])
        XCTAssertEqual(sections.first?.rows.map { $0.n }, expected)

        // Years are ignored when matching month titles, as on the web.
        let years = khAZSections([
            lite("A Year Of Marvels: April Infinite Comic (2016)"),
            lite("A Year Of Marvels: February Infinite Comic (2017)")
        ])
        XCTAssertEqual(years.first?.rows.map { $0.n }, [
            "A Year Of Marvels: February Infinite Comic (2017)",
            "A Year Of Marvels: April Infinite Comic (2016)"
        ])

        // Titles that do not differ only by month keep alphabetical order.
        let other = khAZSections([lite("Aquaman"), lite("Ant-Man"), lite("April Showers"), lite("April Rain")])
        XCTAssertEqual(other.first?.rows.map { $0.n }, ["Ant-Man", "April Rain", "April Showers", "Aquaman"])
    }

    func testPublisherGroupsFormatFilter() {
        let pool = [lite("A"), lite("B"), lite("Mag A", p: "Zine", m: true), lite("C", p: "DC")]
        let comics = khPublisherGroups(pool, format: .comics)
        XCTAssertEqual(Set(comics.map { $0.name }), ["Marvel", "DC"])
        let mags = khPublisherGroups(pool, format: .magazines)
        XCTAssertEqual(mags.map { $0.name }, ["Zine"])
        let all = khPublisherGroups(pool, format: .all)
        XCTAssertEqual(all.first?.name, "Marvel") // biggest group first
        XCTAssertEqual(all.first?.series.count, 2)
    }

    func testFollowStatusOwnedWins() {
        XCTAssertEqual(khFollowStatus(owned: true, fri: "2026-01-02", today: Date()), "In your library")
    }

    func testFollowStatusDates() {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.timeZone = TimeZone(identifier: "America/New_York")
        let today = fmt.date(from: "2026-12-30")!
        let future = khFollowStatus(owned: false, fri: "2027-01-06", today: today)
        XCTAssertTrue(future.contains("In 7 days"), future)
        let tomorrow = khFollowStatus(owned: false, fri: "2026-12-31", today: today)
        XCTAssertTrue(tomorrow.contains("In 1 day"), tomorrow)
        let due = khFollowStatus(owned: false, fri: "2026-12-25", today: today)
        XCTAssertTrue(due.hasPrefix("Due "), due)
        XCTAssertEqual(khFollowStatus(owned: false, fri: "junk", today: today), "")
    }

    // MARK: View mode toggle (Dec 30)

    func testViewModeDefaultsToCover() {
        let defaults = UserDefaults(suiteName: "kh-test-viewmode-default")!
        defaults.removeObject(forKey: KHLibraryViewMode.defaultsKey)
        XCTAssertEqual(KHLibraryViewMode.stored(in: defaults), .cover)
    }

    func testViewModePersistsAndRejectsGarbage() {
        let defaults = UserDefaults(suiteName: "kh-test-viewmode-persist")!
        KHLibraryViewMode.list.store(in: defaults)
        XCTAssertEqual(KHLibraryViewMode.stored(in: defaults), .list)
        KHLibraryViewMode.cover.store(in: defaults)
        XCTAssertEqual(KHLibraryViewMode.stored(in: defaults), .cover)
        defaults.set("Sideways", forKey: KHLibraryViewMode.defaultsKey)
        XCTAssertEqual(KHLibraryViewMode.stored(in: defaults), .cover)
    }

    /// Both A–Z presentations are fed by the same section
    /// data: the sections the indexed list renders are the
    /// sections the cover grid renders.
    func testAZSectionsFeedBothModes() {
        let sections = khAZSections([lite("Saga"), lite("Batman"), lite("Aquaman")])
        XCTAssertEqual(sections.map { $0.letter }, ["A", "B", "S"])
        XCTAssertEqual(sections.flatMap { $0.rows }.count, 3)
    }

    // MARK: Downloaded cover resolution (Dec 30)

    func testDownloadCoverURLResolution() {
        let origin = "https://example.com"
        // Absolute URLs pass through untouched.
        XCTAssertEqual(khDownloadCoverURL(entryCoverUrl: "https://cdn.example.com/c.jpg",
                                          origin: origin, fallback: "fb"),
                       "https://cdn.example.com/c.jpg")
        // The web layer's root-relative URLs resolve against
        // the site origin (the blank-downloaded-covers fix).
        XCTAssertEqual(khDownloadCoverURL(entryCoverUrl: "/api/cover?k=a&v=b",
                                          origin: origin, fallback: "fb"),
                       "https://example.com/api/cover?k=a&v=b")
        XCTAssertEqual(khDownloadCoverURL(entryCoverUrl: "api/cover?k=a&v=b",
                                          origin: origin, fallback: "fb"),
                       "https://example.com/api/cover?k=a&v=b")
        // Empty / unusable values fall back.
        XCTAssertEqual(khDownloadCoverURL(entryCoverUrl: "", origin: origin, fallback: "fb"), "fb")
        XCTAssertEqual(khDownloadCoverURL(entryCoverUrl: "notaurl", origin: origin, fallback: "fb"), "fb")
        XCTAssertNil(khDownloadCoverURL(entryCoverUrl: "", origin: origin, fallback: nil))
    }

    func testDownloadGroupsAndByteText() {
        let items: [(path: String, seriesDir: String, series: String, size: Int64, savedAt: Double)] = [
            (path: "/s1/a.pdf", seriesDir: "/s1", series: "S1", size: 100, savedAt: 10),
            (path: "/s1/b.pdf", seriesDir: "/s1", series: "S1", size: 250, savedAt: 20),
            (path: "/s2/a.pdf", seriesDir: "/s2", series: "S2", size: 50, savedAt: 15),
        ]
        let groups = khDownloadGroups(items)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.first?.seriesDir, "/s1") // latest activity first
        XCTAssertEqual(groups.first?.totalSize, 350)
        XCTAssertEqual(groups.first?.paths.count, 2)
        XCTAssertEqual(khByteText(500), "500 B")
        XCTAssertEqual(khByteText(2 * 1_048_576), "2 MB")
        XCTAssertEqual(khByteText(1_073_741_824), "1.0 GB")
    }
}

/// Item D (Dec 30): the Library section order — sanitize,
/// landing selection, default fallback. The persistence
/// round-trip is sanitize(setLibOrder input) == what
/// loadReads applies from the server's libOrder (both sides
/// run the same rule; the server's cleanLibOrder mirrors it).
final class LibOrderTests: XCTestCase {

    func testSanitizeKeepsFullPermutation() {
        XCTAssertEqual(khLibOrderSanitized(["downloads", "az"]),
                       ["downloads", "az", "pub", "saved", "following"])
    }

    func testSanitizeDropsUnknownAndDupes() {
        XCTAssertEqual(khLibOrderSanitized(["az", "bogus", "az", "pub", "saved", "following", "downloads"]),
                       khLibOrderDefault)
    }

    func testSanitizeEmptyIsDefault() {
        XCTAssertEqual(khLibOrderSanitized([]), khLibOrderDefault)
        XCTAssertEqual(khLibOrderDefault, ["az", "pub", "saved", "following", "downloads"])
    }

    func testRoundTrip() {
        let stored = khLibOrderSanitized(["following", "downloads", "az", "pub", "saved"])
        XCTAssertEqual(khLibOrderSanitized(stored), stored)
    }

    func testLandingIsFirstVisibleSlot() {
        XCTAssertEqual(khLibLandingKey(order: ["downloads", "az", "pub", "saved", "following"],
                                       visible: ["az", "pub", "saved", "following", "downloads"]),
                       "downloads")
    }

    func testLandingSkipsHiddenMyList() {
        // My List first in the order but hidden (empty saved
        // list): landing falls to the next visible slot.
        XCTAssertEqual(khLibLandingKey(order: ["saved", "following", "az", "pub", "downloads"],
                                       visible: ["az", "pub", "following", "downloads"]),
                       "following")
    }

    func testLandingFallsBackToFirstVisible() {
        // An empty stored order sanitizes to the default, so
        // the default's first visible slot wins.
        XCTAssertEqual(khLibLandingKey(order: [], visible: ["pub", "az"]), "az")
        XCTAssertNil(khLibLandingKey(order: khLibOrderDefault, visible: []))
    }
}

final class LibraryIndexTests: XCTestCase {
    func testIndexFollowsLibraryOrder() {
        let letters = khLibraryIndexLetters(["A", "B", "#"])
        XCTAssertEqual(letters.count, 27)
        XCTAssertEqual(letters.first, "A")
        XCTAssertEqual(letters[25], "Z")
        XCTAssertEqual(letters.last, "#")
    }

    func testMissingLettersSnapToNearestSection() {
        let sections = ["A", "D", "J", "X", "#"]
        XCTAssertEqual(khLibraryNearestSection(to: "J", sections: sections), 2)
        XCTAssertEqual(khLibraryNearestSection(to: "B", sections: sections), 0)
        XCTAssertEqual(khLibraryNearestSection(to: "C", sections: sections), 1)
        XCTAssertEqual(khLibraryNearestSection(to: "E", sections: sections), 1)
        XCTAssertEqual(khLibraryNearestSection(to: "G", sections: sections), 2)
        XCTAssertEqual(khLibraryNearestSection(to: "Z", sections: ["A", "X"]), 1)
        XCTAssertEqual(khLibraryNearestSection(to: "A", sections: ["C"]), 0)
        XCTAssertEqual(khLibraryNearestSection(to: "#", sections: ["A", "#"]), 1)
        XCTAssertNil(khLibraryNearestSection(to: "A", sections: []))
    }
}
