import XCTest

/// CB-169: Home's personal rows (Continue Reading, My List,
/// Followed Issues) start from the reader's own lists and look
/// up only the series those lists name. A counting fake store
/// proves the full series list is never iterated, and the rows
/// match the previous full-scan implementation on fixture data.
final class HomePersonalFromHistoryTests: XCTestCase {

    /// Fake library: iterating `allSeries` counts as a full scan.
    final class CountingStore {
        let allSeries: [KHSeriesLite]
        let byDir: [String: KHSeriesLite]
        private(set) var fullScans = 0
        private(set) var lookups = 0
        init(_ series: [KHSeriesLite]) {
            allSeries = series
            var m: [String: KHSeriesLite] = [:]
            for s in series where m[s.d] == nil { m[s.d] = s }
            byDir = m
        }
        func scanAll() -> [KHSeriesLite] { fullScans += 1; return allSeries }
        func series(dir: String) -> KHSeriesLite? { lookups += 1; return byDir[dir] }
    }

    private func lite(_ d: String, _ n: String, c: Int = 3) -> KHSeriesLite {
        KHSeriesLite(d: d, n: n, p: "Marvel", c: c, k: "k" + n, v: "1", lg: false,
                     f: d + "/1.pdf", m: false, one: false, ni: nil, nb: nil,
                     dup: false, deep: true, hasCover: true)
    }

    private let root = "/Documents/Fun & Games/Comics/Marvel/"

    private func fixture() -> [KHSeriesLite] {
        var out: [KHSeriesLite] = []
        for i in 0..<2000 {
            out.append(lite(root + "Filler \(i) (2001)", "Filler \(i) (2001)"))
        }
        out.append(lite(root + "X-Men (2024)", "X-Men (2024)", c: 2))
        out.append(lite(root + "Daredevil (2019)", "Daredevil (2019)"))
        out.append(lite(root + "Saga", "Saga"))
        out.append(lite(root + "Tony Stark: Iron Man (2018)", "Tony Stark: Iron Man (2018)"))
        return out
    }

    private func follow(_ id: String, _ t: String, _ y: String, no: String = "#1") -> KHPrefFollow {
        KHPrefFollow(id: id, t: t, y: y, no: no, fri: "2027-01-06", img: "https://x/\(id).jpg")
    }

    /// The pre-CB-169 Followed Issues builder: every follow
    /// scanned every series.
    private func legacyFollowed(_ follows: [KHPrefFollow], _ store: CountingStore, today: Date) -> KHHomeRow? {
        guard !follows.isEmpty else { return nil }
        let liteSeries = store.scanAll()
        let cards = follows.map { f -> KHHomeCard in
            let ownedF = liteSeries.contains { s in
                var name = s.n.lowercased()
                var year = ""
                if let range = name.range(of: #"\(\d{4}[^)]*\)\s*$"#, options: .regularExpression) {
                    year = String(name[range.lowerBound...].dropFirst().prefix(4))
                    name = String(name[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                }
                return name == f.t.lowercased() && (f.y.isEmpty || year == f.y)
            }
            return KHHomeCard(
                seriesDir: "", title: f.t + (f.y.isEmpty ? "" : " (\(f.y))") + (f.no.isEmpty ? "" : " " + f.no),
                subtitle: khFollowStatus(owned: ownedF, fri: f.fri, today: today),
                badge: khInDays(fri: f.fri), coverKey: "", coverVersion: nil,
                hasLargeCover: false, done: false,
                imageURL: f.img.isEmpty ? nil : f.img,
                dropId: Int(f.id), follow: f)
        }
        return KHHomeRow(title: "Followed Issues", subtitle: "\(follows.count) followed", cards: cards)
    }

    /// The pre-CB-169 My List builder: copied every series and the
    /// whole by-dir map, then ran the composer's savedRow.
    private func legacySaved(_ savedList: [String], _ store: CountingStore,
                             reads: [String: KHReadState],
                             ups: [Int: (issue: KHDropIssue, fri: String)]) -> KHHomeRow? {
        guard !savedList.isEmpty else { return nil }
        let liteSeries = store.scanAll()
        var byDir: [String: KHSeriesLite] = [:]
        for s in store.scanAll() { byDir[s.d] = s }
        let composer = KHHomeComposer(
            series: liteSeries, byDir: byDir, reads: reads, pitches: [],
            chars: [], creators: [], eventsNamed: [],
            ratings: KHRatingsEngine(ratings: [:], series: [], chars: [], events: [], issues: [:]),
            edition: khEdition(at: Date()), heroDir: nil, nameByRegex: [:],
            iss: [:], eisner: [], r9CharNames: [], charIntros: [:],
            creatorIndex: [:], issuePaths: [], coverPaths: [],
            yrs: [:], events: [], eventOwned: [:], locations: [])
        return composer.savedRow(savedList: savedList, ups: ups)
    }

    func testFollowedRowMatchesLegacyWithoutScanningSeries() {
        var store = CountingStore(fixture())
        let follows = [
            follow("1", "X-Men", "2024"),
            follow("2", "x-men", "1991"),
            follow("3", "Saga", ""),
            follow("4", "Daredevil", ""),
            follow("5", "Unknown Series", "2020", no: ""),
        ]
        let today = Date()
        let legacy = legacyFollowed(follows, store, today: today)
        XCTAssertGreaterThan(store.fullScans, 0, "legacy builder scanned the series list")
        store = CountingStore(fixture())
        let index = khFollowOwnedIndex(seriesNames: store.allSeries.map { $0.n })
        let now = khPersonalFollowedRow(follows: follows, ownedIndex: index, today: today)
        XCTAssertEqual(store.fullScans, 0)
        XCTAssertEqual(now, legacy)
        XCTAssertEqual(now?.cards.count, 5)
    }

    func testMyListMatchesLegacyAndOnlyLooksUpSavedSeries() {
        let store = CountingStore(fixture())
        let saved = [
            "bk:" + root + "Saga/Saga #3.pdf",
            root + "X-Men (2024)",
            root + "Tony Stark: Iron Man (2018)",
            root + "Missing (1999)",
            "up:42",
            root + "Daredevil (2019)",
        ]
        let reads: [String: KHReadState] = [
            root + "X-Men (2024)/X-Men #1.pdf": KHReadState(page: 20, pages: 20, done: true),
            root + "X-Men (2024)/X-Men #2.pdf": KHReadState(page: 20, pages: 20, done: true),
            root + "Daredevil (2019)/Daredevil #1.pdf": KHReadState(page: 3, pages: 20, done: false),
        ]
        let ups: [Int: (issue: KHDropIssue, fri: String)] = [
            42: (issue: KHDropIssue(id: 42, t: "Avengers", y: nil, no: "#5", print: "",
                                    avail: "", img: "", readable: nil, available: nil,
                                    inLibrary: nil, hasPathKey: false, pathEmpty: true),
                 fri: "2027-01-08")
        ]
        let legacy = legacySaved(saved, store, reads: reads, ups: ups)
        XCTAssertGreaterThan(store.fullScans, 0)

        let fresh = CountingStore(fixture())
        let now = khPersonalSavedRow(savedList: saved, seriesForDir: { fresh.series(dir: $0) },
                                     reads: reads, ups: ups)
        XCTAssertEqual(fresh.fullScans, 0, "My List must not iterate the series list")
        XCTAssertLessThanOrEqual(fresh.lookups, saved.count, "only saved series are looked up")
        XCTAssertEqual(now, legacy)
        XCTAssertEqual(now?.cards.count, 5)
        XCTAssertTrue(now?.cards.contains { $0.seriesDir == root + "X-Men (2024)" && $0.done } ?? false)
    }

    func testEmptyListsProduceNoRows() {
        XCTAssertNil(khPersonalFollowedRow(follows: [], ownedIndex: [:]))
        XCTAssertNil(khPersonalSavedRow(savedList: [], seriesForDir: { _ in nil }, reads: [:], ups: [:]))
    }

    func testFollowOwnedIndexMatchesScan() {
        let names = ["X-Men (2024)", "X-Men (1991)", "Saga", "saga (2012)", "Daredevil (2019) Vol. 2"]
        let idx = khFollowOwnedIndex(seriesNames: names)
        for (t, y) in [("X-Men", "2024"), ("X-Men", "2000"), ("X-Men", ""), ("Saga", "2012"), ("Saga", ""), ("Nobody", "")] {
            let f = follow("9", t, y)
            let scan = names.contains { n in
                let k = khFollowNameYear(n)
                return k.name == f.t.lowercased() && (f.y.isEmpty || k.year == f.y)
            }
            XCTAssertEqual(khFollowOwned(f, index: idx), scan, "\(t) \(y)")
        }
    }

    /// Launch-cost check: building the personal rows stays well
    /// under a frame budget and scales with the reader's lists,
    /// not the library.
    func testPersonalRowsAreFastOnLargeLibrary() {
        let store = CountingStore(fixture())
        let index = khFollowOwnedIndex(seriesNames: store.allSeries.map { $0.n })
        let follows = (0..<40).map { follow("\($0)", "Filler \($0)", "2001") }
        let saved = (0..<60).map { root + "Filler \($0) (2001)" }
        let t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0..<50 {
            _ = khPersonalFollowedRow(follows: follows, ownedIndex: index)
            _ = khPersonalSavedRow(savedList: saved, seriesForDir: { store.series(dir: $0) }, reads: [:], ups: [:])
        }
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000 / 50
        print("CB169 personal rows: \(ms) ms per build")
        XCTAssertEqual(store.fullScans, 0)
        XCTAssertLessThan(ms, 50)
    }
}
