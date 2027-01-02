import XCTest

final class RatingMenuTests: XCTestCase {
    func testSelectSwitchAndClearRating() {
        for first in [-1, 1, 2] {
            var rating = khNextRating(current: 0, tapped: first)
            XCTAssertEqual(rating, first)
            for next in [-1, 1, 2] where next != rating {
                rating = khNextRating(current: rating, tapped: next)
                XCTAssertEqual(rating, next)
            }
            rating = khNextRating(current: rating, tapped: rating)
            XCTAssertEqual(rating, 0)
        }
    }
}
