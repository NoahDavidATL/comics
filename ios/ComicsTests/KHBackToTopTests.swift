import XCTest
import UIKit
import WebKit

final class KHBackToTopTests: XCTestCase {
    func testOpenLandscapeVisibility() {
        let landscape = CGSize(width: 1010, height: 710)
        XCTAssertFalse(KHBackToTopLayout.shouldShow(window: landscape, offset: -20, insetTop: 20, height: 710))
        XCTAssertFalse(KHBackToTopLayout.shouldShow(window: landscape, offset: 280, insetTop: 20, height: 710))
        XCTAssertTrue(KHBackToTopLayout.shouldShow(window: landscape, offset: 281, insetTop: 20, height: 710))
    }

    func testOtherLayoutsDoNotReceiveNativeLandscapeControl() {
        for size in [CGSize(width: 710, height: 1010), CGSize(width: 380, height: 800), CGSize(width: 800, height: 380)] {
            XCTAssertFalse(KHBackToTopLayout.shouldShow(window: size, offset: 1200, insetTop: 0, height: size.height))
        }
    }

    @MainActor
    func testScrollViewsAndListsReturnToAdjustedTop() {
        for scroll in [UIScrollView(), UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout()), UITableView()] as [UIScrollView] {
            scroll.frame = CGRect(x: 0, y: 0, width: 920, height: 710)
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.contentInset = UIEdgeInsets(top: 24, left: 0, bottom: 0, right: 0)
            scroll.contentSize = CGSize(width: 920, height: 3000)
            scroll.contentOffset = CGPoint(x: 0, y: 800)
            let content = UIView(frame: CGRect(x: 0, y: 0, width: 900, height: 2000))
            scroll.addSubview(content)

            let horizontal = UIScrollView(frame: CGRect(x: 0, y: 0, width: 900, height: 220))
            horizontal.contentSize = CGSize(width: 2400, height: 220)
            content.addSubview(horizontal)
            let card = UIView()
            horizontal.addSubview(card)

            XCTAssertTrue(KHBackToTop.isPageScroll(scroll))
            XCTAssertFalse(KHBackToTop.isPageScroll(horizontal))
            XCTAssertTrue(KHBackToTop.page(at: content).scroll === scroll)
            XCTAssertTrue(KHBackToTop.page(at: card).scroll === scroll)

            KHBackToTop.scrollToTop(scroll, animated: false)
            XCTAssertEqual(scroll.contentOffset.y, -scroll.adjustedContentInset.top, accuracy: 0.5)
        }
    }

    @MainActor
    func testWebPagesKeepTheirOwnControl() {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 920, height: 710))
        let result = KHBackToTop.page(at: web.scrollView)
        XCTAssertTrue(result.web)
        XCTAssertNil(result.scroll)
    }

    func testInstalledAtAppLaunch() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Comics/ComicsApp.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("KHBackToTop.shared.start()"))
    }
}
