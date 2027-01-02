
import XCTest

final class ReaderPageFitTests: XCTestCase {
    func testFullPageFitsBetweenBars() {
        XCTAssertTrue(khReaderFitsPagesBetweenBars(mode: "full", fill: false))
        XCTAssertTrue(khReaderFitsPagesBetweenBars(mode: "", fill: false))
    }

    func testGuidedAndFillKeepFullScreen() {
        XCTAssertFalse(khReaderFitsPagesBetweenBars(mode: "guided", fill: false))
        XCTAssertFalse(khReaderFitsPagesBetweenBars(mode: "full", fill: true))
        XCTAssertFalse(khReaderFitsPagesBetweenBars(mode: "guided", fill: true))
    }
}
