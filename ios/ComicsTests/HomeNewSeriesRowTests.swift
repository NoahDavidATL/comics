import XCTest

final class HomeNewSeriesRowTests: XCTestCase {
    func testLayoutMatchesWebNewSeriesRow() {
        XCTAssertEqual(KHNewSeriesLayout.cardWidth, 280)
        XCTAssertEqual(KHNewSeriesLayout.spacing, 12)
        XCTAssertEqual(KHNewSeriesLayout.inset, 16)
    }

    func testClosedDuoShowsNextCardAndClearsRail() {
        let window = 466.0
        let rail = 72.0
        let firstEnd = KHNewSeriesLayout.inset + KHNewSeriesLayout.cardWidth
        let nextStart = firstEnd + KHNewSeriesLayout.spacing
        XCTAssertLessThan(firstEnd, window - rail)
        XCTAssertLessThan(nextStart, window - rail)

        // The active card's text is fully visible.
        XCTAssertEqual(KHNewSeriesLayout.visibleTextWidth(
            textMinX: 128, textWidth: 158, windowWidth: window, rail: rail), 158)
        // Text extending into the rail is hidden from the rail onward.
        XCTAssertEqual(KHNewSeriesLayout.visibleTextWidth(
            textMinX: 350, textWidth: 158, windowWidth: window, rail: rail), 40)
        XCTAssertEqual(KHNewSeriesLayout.visibleTextWidth(
            textMinX: 420, textWidth: 158, windowWidth: window, rail: rail), 0)
        // No rail: nothing is hidden.
        XCTAssertEqual(KHNewSeriesLayout.visibleTextWidth(
            textMinX: 420, textWidth: 158, windowWidth: window, rail: 0), 158)
    }
}
