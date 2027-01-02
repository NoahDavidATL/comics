import XCTest

final class ReaderPageTurnTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "cb204.pageturn." + UUID().uuidString
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testPageTurnDefaultsToSlideAndPersists() {
        let d = freshDefaults()
        XCTAssertEqual(khStoredPageTurn(d), .slide)
        khSavePageTurn(.curl, d)
        XCTAssertEqual(khStoredPageTurn(d), .curl)
        // A new reader reads the same stored choice.
        XCTAssertEqual(d.string(forKey: khReaderPageTurnKey), "curl")
        khSavePageTurn(.slide, d)
        XCTAssertEqual(khStoredPageTurn(d), .slide)
    }

    func testCurlIsDisabledInGuidedViewAndFillScreen() {
        XCTAssertTrue(khReaderCurlActive(turn: .curl, mode: "page", fill: false))
        XCTAssertFalse(khReaderCurlActive(turn: .curl, mode: "guided", fill: false))
        XCTAssertFalse(khReaderCurlActive(turn: .curl, mode: "page", fill: true))
        XCTAssertFalse(khReaderCurlActive(turn: .slide, mode: "page", fill: false))
        // Leaving Guided View restores the saved Curl choice.
        let d = freshDefaults()
        khSavePageTurn(.curl, d)
        XCTAssertTrue(khReaderCurlActive(turn: khStoredPageTurn(d), mode: "page", fill: false))
    }

    func testTwoPageSpineKeepsCoverAlone() {
        XCTAssertEqual(khCurlLeaves(page: 0, pageCount: 10, duo: true), [.leadingBlank, .page(0)])
        XCTAssertEqual(khCurlLeaves(page: 1, pageCount: 10, duo: true), [.page(1), .page(2)])
        XCTAssertEqual(khCurlLeaves(page: 2, pageCount: 10, duo: true), [.page(1), .page(2)])
        XCTAssertEqual(khCurlLeaves(page: 4, pageCount: 10, duo: true), [.page(3), .page(4)])
        XCTAssertEqual(khCurlLeaves(page: 9, pageCount: 10, duo: true), [.page(9), .trailingBlank])
        XCTAssertEqual(khCurlLeaves(page: 3, pageCount: 10, duo: false), [.page(3)])
        XCTAssertEqual(khCurlCurrentPage([.leadingBlank, .page(0)]), 0)
    }
}
