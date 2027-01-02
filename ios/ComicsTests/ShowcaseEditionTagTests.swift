import XCTest

final class ShowcaseEditionTagTests: XCTestCase {
    private let dir = "/Documents/Fun & Games/Comics/Archie/Jughead (2015-2017)"

    private func jughead(_ extra: [String: Any] = [:]) -> [String: Any] {
        var p: [String: Any] = [
            "id": "jughead", "pub": "Archie", "name": "Jughead",
            "kicker": "Archie · 16 issues", "n": 16,
            "dir": dir, "path": dir + "/Jughead (2015-2017) #1.pdf",
            "tag": "Cool without being cool"
        ]
        for (key, value) in extra { p[key] = value }
        return p
    }

    private func pill(_ p: KHPitch, count: Int = 0) -> String {
        khShowcasePill(p, seriesName: nil, seriesCount: count,
                       seriesFile: nil, eventNames: [])
    }

    func testEditionProvidesPublishedShowcaseLabel() {
        let raw = jughead(["showcaseTag": "SERIES", "seriesCount": 16,
                           "showcasePill": "Archie SERIES"])
        let ed = khParseHomeEdition([
            "edition": "2027-01-01-pm",
            "hero": ["pid": "jughead"],
            "rows": [],
            "pitches": ["jughead": raw]
        ])
        XCTAssertEqual(ed?.hero?.showcaseTag, "SERIES")
        XCTAssertEqual(ed?.hero?.seriesCount, 16)
        XCTAssertEqual(ed?.hero?.tag, "Cool without being cool")
        guard let p = ed?.hero else { return XCTFail("missing edition hero") }
        XCTAssertEqual(pill(p), "Archie SERIES")

        let custom = khPitchFromJSON(jughead(["showcaseTag": "MINISERIES"]))
        XCTAssertEqual(pill(custom, count: 16), "Archie MINISERIES")
        let full = khPitchFromJSON(jughead(["showcaseTag": "SERIES",
                                            "showcasePill": "Riverdale Collection"]))
        XCTAssertEqual(pill(full), "Riverdale Collection")
    }

    func testOlderEditionUsesSeriesCountWithoutLoadedLibrary() {
        XCTAssertEqual(pill(khPitchFromJSON(jughead())), "Archie SERIES")

        var noCount = jughead()
        noCount.removeValue(forKey: "n")
        XCTAssertEqual(pill(khPitchFromJSON(noCount)), "Archie SERIES")

        let publishedCount = khPitchFromJSON(jughead(["n": 0, "kicker": "Archie",
                                                      "seriesCount": 16]))
        XCTAssertEqual(pill(publishedCount), "Archie SERIES")

        let library = [dir: 16]
        let alternate = khPitchFromJSON(jughead(["dir": "Archie/Jughead (2015-2017)/"]))
        XCTAssertEqual(khShowcaseLibrarySeries(alternate, byDir: library), 16)
        let missing = khPitchFromJSON(jughead(["dir": ""]))
        XCTAssertEqual(khShowcaseLibrarySeries(missing, byDir: library), 16)
    }

    func testSingleIssueBookAndEventFallbacksRemainDistinct() {
        let single = jughead(["n": 1, "kicker": "Archie · 1 issue"])
        XCTAssertEqual(pill(khPitchFromJSON(single)), "Archie ISSUE")

        var book = single
        book["path"] = dir + "/Jughead Collection.pdf"
        XCTAssertEqual(pill(khPitchFromJSON(book)), "Archie BOOK")

        let event = khPitchFromJSON(jughead(["ev": true, "kicker": "Archie event · 4 parts"]))
        XCTAssertEqual(pill(event), "Archie EVENT")

        let oneShot = khPitchFromJSON(jughead(["n": 1, "kicker": "Archie", "oneShot": true]))
        XCTAssertEqual(pill(oneShot), "Archie SERIES")
    }
}
