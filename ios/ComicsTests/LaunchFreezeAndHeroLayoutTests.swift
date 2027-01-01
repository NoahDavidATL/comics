import XCTest

final class LaunchFreezeAndHeroLayoutTests: XCTestCase {

    func testHeroConstrainedWidthNeverExceedsWindowWidth() {
        // Stale unfolded width (820pt) on a closed iPhone Duo (390pt) must clamp to 390pt.
        XCTAssertEqual(khHeroConstrainedWidth(measured: 820, windowWidth: 390), 390, accuracy: 0.01)
        // Before geometry reports (0), fall back to windowWidth.
        XCTAssertEqual(khHeroConstrainedWidth(measured: 0, windowWidth: 390), 390, accuracy: 0.01)
        // Normal width smaller than window is preserved.
        XCTAssertEqual(khHeroConstrainedWidth(measured: 360, windowWidth: 390), 360, accuracy: 0.01)
    }

    func testHeroArtFrameWidthMatchesViewportWithoutOverflow() {
        // Full-bleed hero fills exactly the closed Duo width (390pt) and never overflows.
        XCTAssertEqual(khHeroArtFrameWidth(containerWidth: 390, windowWidth: 390), 390, accuracy: 0.01)
        // Oversized container proposal must still clamp to window width.
        XCTAssertEqual(khHeroArtFrameWidth(containerWidth: 640, windowWidth: 390), 390, accuracy: 0.01)
    }

    func testHeroTextColumnClearsClosedDuoTrailingRail() {
        let cardWidth = khHeroConstrainedWidth(measured: 390, windowWidth: 390)
        let textArea = max(0, cardWidth - 24)
        let railStrip = 72.0
        var col = khHeroTextColumn(cardWidth: textArea, railSide: .trailing, railStrip: railStrip)
        let need = khHeroRailTrailingInset(strip: railStrip, outerTrailing: 12, cardTrailingGap: 0)
        if need > col.trailing {
            let extra = need - col.trailing
            col.trailing = need
            col.width = max(0, col.width - extra)
        }
        // Leading + width + trailing + 24pt card inset must not exceed window width.
        XCTAssertLessThanOrEqual(col.leading + col.width + col.trailing + 24, 390.01)
        // Text & credits box right edge (12 + leading + width) must clear the 72pt trailing rail.
        let textMaxX = 12 + col.leading + col.width
        XCTAssertLessThanOrEqual(textMaxX, 390 - railStrip - 7.9)
    }

    func testHeroShowcasePathsUsesPreindexedBooksWithoutFullScan() {
        let pitch = KHPitch(
            id: "test-series",
            pub: "Marvel",
            ev: false,
            name: "Spider-Man",
            kicker: "",
            head: "",
            hook: "",
            cr: "",
            cta: "Start Reading",
            path: "",
            dir: "/Documents/Fun & Games/Comics/Marvel/Spider-Man",
            n: 2,
            years: "2024",
            k: "",
            tag: nil,
            evid: nil,
            evparts: [],
            oneShot: false,
            sheetOnly: false,
            new: nil,
            src: []
        )
        let preindexed = [
            "Marvel/Spider-Man/Spider-Man #1.pdf",
            "Marvel/Spider-Man/Spider-Man #2.pdf"
        ]
        // Pass empty iss dictionary: when preindexed seriesBooks are supplied,
        // khHeroShowcasePaths returns them directly without scanning iss.
        let paths = khHeroShowcasePaths(pitch: pitch, events: [], iss: [:], seriesBooks: preindexed)
        XCTAssertEqual(paths, preindexed)
    }

    func testStackedHeroUsesFullWidthOnOpenDuoPortrait() {
        let c = khHeroStackedTextColumn(cardWidth: 669 - 24, railSide: nil,
                                        railStrip: 0, trailingSafeInset: 0,
                                        cardTrailingGap: 0, artworkWidth: 669)
        XCTAssertEqual(c.leading, 16, accuracy: 0.001)
        XCTAssertEqual(c.trailing, 16, accuracy: 0.001)
        XCTAssertEqual(c.width, 669 - 56, accuracy: 0.001)
    }

    func testStackedHeroClearsClosedDuoRail() {
        for side: KHBarSide? in [.trailing, nil] {
            let c = khHeroStackedTextColumn(cardWidth: 466 - 24, railSide: side,
                                            railStrip: side == nil ? 0 : 84,
                                            trailingSafeInset: 84,
                                            cardTrailingGap: 0, artworkWidth: 466)
            let right = 12 + c.leading + c.width
            XCTAssertLessThanOrEqual(right, 466 - 84 - 8 + 0.001)
            XCTAssertEqual(c.leading + c.width + c.trailing, 466 - 24, accuracy: 0.001)
        }
        let initial = khHeroStackedTextColumn(cardWidth: 466 - 24, railSide: nil,
                                              railStrip: 0, trailingSafeInset: 0,
                                              cardTrailingGap: 0, artworkWidth: 466)
        XCTAssertEqual(initial.trailing, 60, accuracy: 0.001)
    }

    func testEditionParsesPerShowcaseFocalPositions() throws {
        let json: [String: Any] = [
            "edition": "2027-01-01-am",
            "rows": [],
            "hero": ["pid": "disney", "art": "/a.jpg", "focalY": 0],
            "hero2": ["pid": "other", "art": "/b.jpg"],
            "pitches": [
                "disney": ["id": "disney", "focalY": 0],
                "other": ["id": "other"]
            ]
        ]
        let ed = try XCTUnwrap(khParseHomeEdition(json))
        XCTAssertEqual(ed.heroFocalY, 0)
        XCTAssertNil(ed.hero2FocalY)
        XCTAssertEqual(ed.hero?.focalY, 0)
        XCTAssertNil(khFocalY(nil))
        XCTAssertNil(khFocalY(-0.1))
        XCTAssertNil(khFocalY(1.1))
        XCTAssertNil(khFocalY(true))
        XCTAssertEqual(khFocalY(0.75), 0.75)
    }

}
