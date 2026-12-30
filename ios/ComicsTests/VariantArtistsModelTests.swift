import XCTest

/// Batch D (§11): the variant-artist page model — parser,
/// vaOwnedPath, resolved sets, filter pills, the VA gallery
/// list, and createdByNames. Expectations read from home.js
/// (vaOwnedPath / renderVariantArtist / vaGalleryListFrom /
/// createdByNames) and the live variant-artists.json shape.
final class VariantArtistsModelTests: XCTestCase {

    private func payload() -> [String: Any] {
        [
            "artists": [
                "Test Artist": [
                    "default": "variants",
                    "issues": [
                        ["Marvel/A (2020)/A (2020) #1.pdf", 1, "img-var-1"],
                        ["Marvel/A (2020)/A (2020) #2.pdf", 0, "img-cov-2"],
                        ["Marvel/B (2021)/B (2021) #1.pdf", 1, "img-var-3",
                         ["Marvel/B-Alt (2021)/B-Alt (2021) #1.pdf"]],
                        ["Marvel/Gone (2022)/Gone (2022) #1.pdf", 1, "img-gone"],
                    ],
                    "sets": [
                        ["name": "Connected Variants", "kind": "panorama",
                         "dl": "test-connected",
                         "items": [
                            ["Marvel/A (2020)/A (2020) #1.pdf", "img-set-1"],
                            ["Marvel/A (2020)/A (2020) #2.pdf"],
                            ["Marvel/Gone (2022)/Gone (2022) #1.pdf", "img-set-gone"],
                         ]],
                        ["name": "Empty Set", "kind": "theme",
                         "items": [["Marvel/Gone (2022)/Gone (2022) #1.pdf"]]],
                    ],
                ] as [String: Any],
            ],
        ]
    }

    private var dirs: Set<String> {
        [khComicsRoot + "Marvel/A (2020)", khComicsRoot + "Marvel/B-Alt (2021)"]
    }
    private var iix: [String: [String]] {
        ["Marvel/A (2020)": ["A (2020) #1.pdf", "A (2020) #2.pdf"],
         "Marvel/B-Alt (2021)": ["B-Alt (2021) #1.pdf"]]
    }

    func testParse() {
        let all = khParseVariantArtists(payload())
        let a = all["Test Artist"]
        XCTAssertEqual(a?.defaultMode, "variants")
        XCTAssertEqual(a?.issues.count, 4)
        XCTAssertEqual(a?.issues[0].isVariant, true)
        XCTAssertEqual(a?.issues[1].isVariant, false)
        XCTAssertEqual(a?.issues[2].altPaths, ["Marvel/B-Alt (2021)/B-Alt (2021) #1.pdf"])
        XCTAssertEqual(a?.sets.count, 2)
        XCTAssertEqual(a?.sets[0].dl, "test-connected")
        XCTAssertEqual(a?.sets[0].items.count, 3)
        XCTAssertEqual(a?.sets[0].items[1].img, nil)
    }

    func testOwnedIssuesResolveAltsAndDropMissing() {
        let a = khParseVariantArtists(payload())["Test Artist"]!
        let owned = khVAOwnedIssues(a, seriesDirs: dirs, iixRaw: iix)
        XCTAssertEqual(owned.map { $0.relPath }, [
            "Marvel/A (2020)/A (2020) #1.pdf",
            "Marvel/A (2020)/A (2020) #2.pdf",
            "Marvel/B-Alt (2021)/B-Alt (2021) #1.pdf",
        ])
        XCTAssertEqual(owned.map { $0.isVariant }, [true, false, true])
    }

    func testOwnedPathNeedsTheFileInTheIndex() {
        let a = khParseVariantArtists(payload())["Test Artist"]!
        var thin = iix
        thin["Marvel/A (2020)"] = ["A (2020) #2.pdf"]
        let owned = khVAOwnedIssues(a, seriesDirs: dirs, iixRaw: thin)
        XCTAssertEqual(owned.map { $0.relPath }, [
            "Marvel/A (2020)/A (2020) #2.pdf",
            "Marvel/B-Alt (2021)/B-Alt (2021) #1.pdf",
        ])
        // No index at all: the dir check alone decides.
        let noIndex = khVAOwnedIssues(a, seriesDirs: dirs, iixRaw: nil)
        XCTAssertEqual(noIndex.count, 3)
    }

    func testResolvedSets() {
        let a = khParseVariantArtists(payload())["Test Artist"]!
        let owned = khVAOwnedIssues(a, seriesDirs: dirs, iixRaw: iix)
        let sets = khVAResolvedSets(a, owned: owned)
        XCTAssertEqual(sets.count, 1)
        XCTAssertEqual(sets[0].name, "Connected Variants")
        XCTAssertEqual(sets[0].dl, "test-connected")
        // Item 1 takes the set image; item 2 falls back to the
        // record image; the unowned item drops.
        XCTAssertEqual(sets[0].items.map { $0.img }, ["img-set-1", "img-cov-2"])
    }

    func testPillsAndFilter() {
        let a = khParseVariantArtists(payload())["Test Artist"]!
        let owned = khVAOwnedIssues(a, seriesDirs: dirs, iixRaw: iix)
        let pills = khVAPills(a, owned: owned)
        // default 'variants' leads with Variant Covers.
        XCTAssertEqual(pills.map { $0.mode }, ["variants", "all", "cover"])
        XCTAssertEqual(pills.map { $0.count }, [2, 3, 1])
        XCTAssertEqual(khVADefaultMode(a), "variants")
        XCTAssertEqual(khVAFilter(owned, mode: "variants").count, 2)
        XCTAssertEqual(khVAFilter(owned, mode: "cover").count, 1)
        XCTAssertEqual(khVAFilter(owned, mode: "all").count, 3)
    }

    func testGalleryList() {
        let a = khParseVariantArtists(payload())["Test Artist"]!
        let owned = khVAOwnedIssues(a, seriesDirs: dirs, iixRaw: iix)
        let gal = [khComicsRoot + "Marvel/A (2020)/A (2020) #1.pdf",
                   khComicsRoot + "Marvel/C (2019)/C (2019) #7.pdf"]
        let list = khVAGalleryList(a, owned: owned, galPaths: gal)
        // The set's differing image leads as an alt entry.
        XCTAssertEqual(list.first?.img, "img-set-1")
        XCTAssertEqual(list.first?.alt, true)
        // Then all owned issues in order.
        XCTAssertEqual(list.filter { !$0.alt }.map { $0.img },
                       ["img-var-1", "img-cov-2", "img-var-3", ""])
        // The credited cover not already present appends last.
        XCTAssertEqual(list.last?.path, khComicsRoot + "Marvel/C (2019)/C (2019) #7.pdf")
        XCTAssertEqual(khVAGalleryIndex(list,
                                        path: khComicsRoot + "Marvel/A (2020)/A (2020) #1.pdf",
                                        img: "img-set-1"), 0)
        XCTAssertEqual(khVAGalleryIndex(list,
                                        path: khComicsRoot + "Marvel/A (2020)/A (2020) #1.pdf",
                                        img: ""), 1)
        XCTAssertEqual(khVAGalleryIndex(list, path: "/nope.pdf", img: ""), -1)
    }

    func testCreatedByNames() {
        XCTAssertEqual(khCreatedByNames("Stan Lee and Jack Kirby"),
                       ["Stan Lee", "Jack Kirby"])
        XCTAssertEqual(khCreatedByNames("Stan Lee, Jack Kirby & Steve Ditko (editor)"),
                       ["Stan Lee", "Jack Kirby", "Steve Ditko"])
        XCTAssertEqual(khCreatedByNames("A One; B Two and C Three"),
                       ["A One", "B Two", "C Three"])
        XCTAssertEqual(khCreatedByNames("Stan Lee and Stan Lee"), ["Stan Lee"])
        XCTAssertEqual(khCreatedByNames(""), [])
    }
}
