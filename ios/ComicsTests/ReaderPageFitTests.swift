import XCTest

final class ReaderPageFitTests: XCTestCase {
    func testFullPageFitsTheFullScreenEvenWithControlsShowing() {
        XCTAssertFalse(khReaderFitsPagesBetweenBars(mode: "full", fill: false))
        XCTAssertFalse(khReaderFitsPagesBetweenBars(mode: "", fill: false))
        XCTAssertFalse(khReaderFitsPagesBetweenBars(mode: "guided", fill: false))
        XCTAssertFalse(khReaderFitsPagesBetweenBars(mode: "full", fill: true))
    }

    func testPageClearsTheClosedDuoRailAndUsesFullHeight() {
        let insets = khReaderPageSideInsets(safeLeft: 0, safeRight: 0, railLeft: 0, railRight: 96)
        XCTAssertEqual(insets.left, 0)
        XCTAssertEqual(insets.right, 96)
        let rect = khReaderFittedPageRect(container: CGSize(width: 1000, height: 1400),
                                          pageSize: CGSize(width: 1000, height: 1500), pagesAcross: 1)
        XCTAssertEqual(rect.height, 1400, accuracy: 0.5)
        XCTAssertEqual(rect.minY, 0, accuracy: 0.5)
    }

    func testSpreadPagesMeetAtTheSpine() {
        // Landscape container wider than two pages: each page is height-limited,
        // and the pair is centered, so the pages touch at the middle.
        let rect = khReaderFittedPageRect(container: CGSize(width: 1400, height: 1000),
                                          pageSize: CGSize(width: 650, height: 1000), pagesAcross: 2)
        XCTAssertEqual(rect.height, 1000, accuracy: 0.5)
        XCTAssertEqual(rect.width, 1300, accuracy: 0.5)
        XCTAssertEqual(rect.midX, 700, accuracy: 0.5)
        XCTAssertEqual(khCurlLeafAlignment(leafIndex: 0, leafCount: 2), .spineRight)
        XCTAssertEqual(khCurlLeafAlignment(leafIndex: 1, leafCount: 2), .spineLeft)
        XCTAssertEqual(khCurlLeafAlignment(leafIndex: 0, leafCount: 1), .center)
    }

    func testSwipeTurnsPagesOnlyWhenZoomedOut() {
        XCTAssertTrue(khReaderSwipeTurnsPage(scale: 1, fitScale: 1))
        XCTAssertFalse(khReaderSwipeTurnsPage(scale: 2, fitScale: 1))
    }
}
