
import XCTest

final class ReaderSpreadTests: XCTestCase {
    func testSpreadStepsMoveAWholeSpread() {
        // Cover stands alone, then 2-3, 4-5.
        XCTAssertEqual(khSpreadStep(page: 1, pageCount: 24, dir: 1), 2)
        XCTAssertEqual(khSpreadStep(page: 2, pageCount: 24, dir: 1), 4)
        XCTAssertEqual(khSpreadStep(page: 3, pageCount: 24, dir: 1), 4)
        // Previous opens page 3, which belongs to the 2–3 spread,
        // matching the web reader's spreadStep.
        XCTAssertEqual(khSpreadStep(page: 4, pageCount: 24, dir: -1), 3)
        XCTAssertEqual(khSpreadStep(page: 5, pageCount: 24, dir: -1), 3)
        XCTAssertEqual(khSpreadStep(page: 2, pageCount: 24, dir: -1), 1)
        XCTAssertNil(khSpreadStep(page: 1, pageCount: 24, dir: -1))
        XCTAssertNil(khSpreadStep(page: 24, pageCount: 24, dir: 1))
        XCTAssertEqual(khSpreadStep(page: 23, pageCount: 24, dir: 1), 24)
    }
}
