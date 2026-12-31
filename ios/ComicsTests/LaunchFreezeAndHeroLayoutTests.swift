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
            src: nil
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
}
