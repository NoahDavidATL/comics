import XCTest

final class ShowcaseTitleAndEditionTests: XCTestCase {
    private let jughead: [String: Any] = [
        "id": "jughead",
        "pub": "Archie",
        "dir": "/Documents/Fun & Games/Comics/Archie/Jughead (2015-2017)",
        "path": "/Documents/Fun & Games/Comics/Archie/Jughead (2015-2017)/Jughead (2015-2017) #1.pdf",
        "head": "Jughead vs. the new principal."
    ]

    func testMissingShowcaseNameFallsBackToSeriesTitle() {
        let p = khPitchFromJSON(jughead)
        XCTAssertEqual(khHeroTitle(p), "Jughead")
        XCTAssertEqual(khHeroTitle(p, seriesName: "Jughead (2015)"), "Jughead")

        var named = jughead
        named["name"] = "Spectacular Spider-Man"
        XCTAssertEqual(khHeroTitle(khPitchFromJSON(named)), "Spectacular Spider-Man")

        named["name"] = "   "
        XCTAssertEqual(khHeroTitle(khPitchFromJSON(named)), "Jughead")

        var noDir = jughead
        noDir.removeValue(forKey: "dir")
        XCTAssertEqual(khHeroTitle(khPitchFromJSON(noDir)), "Jughead")
        XCTAssertFalse(khHeroTitle(khPitchFromJSON(["id": "empty"])).isEmpty)
        XCTAssertEqual(khHeroTitle(khPitchFromJSON(["id": "empty", "head": "Headline"])), "Headline")
    }

    func testOnlyCurrentEditionCanBeShownAtLaunch() {
        let evening = ISO8601DateFormatter().date(from: "2027-01-02T00:42:00Z")!
        let ed: [String: Any] = [
            "edition": "2027-01-01-pm",
            "generatedAt": "2027-01-01T22:13:08Z",
            "hero": ["pid": "jughead"],
            "rows": [],
            "pitches": ["jughead": jughead]
        ]
        XCTAssertNotNil(khUsableHomeEdition(ed, now: evening))

        var old = ed
        old["edition"] = "2027-01-01-am"
        XCTAssertNil(khUsableHomeEdition(old, now: evening))

        var stale = ed
        stale["stale"] = true
        XCTAssertNil(khUsableHomeEdition(stale, now: evening))

        var missing = ed
        missing["pitches"] = [String: Any]()
        XCTAssertNil(khUsableHomeEdition(missing, now: evening))

        let nextMorning = ISO8601DateFormatter().date(from: "2027-01-02T09:01:00Z")!
        XCTAssertNil(khUsableHomeEdition(ed, now: nextMorning))
    }
}
