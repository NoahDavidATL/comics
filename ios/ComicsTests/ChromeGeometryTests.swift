import XCTest
import CoreGraphics

/// Pins for the chrome form decision, the rail anchor geometry, and
/// the native-match capsule metrics (build 21). These run in CI
/// BEFORE the archive step; a failure blocks the TestFlight upload.
final class ChromeGeometryTests: XCTestCase {

    // MARK: Form decision — the device matrix (Noah's rule, 8cb04d7)

    func testDuoClosedPortraitIsRail() {
        // 412×915 single-panel window; the hinge dead zone reported as
        // a large trailing inset, at either observed magnitude.
        XCTAssertTrue(ChromeGeometry.prefersRail(width: 412, height: 915, trailingInset: 89))
        XCTAssertTrue(ChromeGeometry.prefersRail(width: 412, height: 915, trailingInset: 165))
        // Geometry fallback: same window, inset not reported.
        XCTAssertTrue(ChromeGeometry.prefersRail(width: 412, height: 915, trailingInset: 0))
    }

    func testDuoOpenPortraitIsBottomBar() {
        XCTAssertFalse(ChromeGeometry.prefersRail(width: 834, height: 1112, trailingInset: 0))
    }

    func testIPhonePortraitIsBottomBar() {
        XCTAssertFalse(ChromeGeometry.prefersRail(width: 393, height: 852, trailingInset: 0))
        XCTAssertFalse(ChromeGeometry.prefersRail(width: 430, height: 932, trailingInset: 0))
        // The near-miss: 414×896 must NOT fall in the Duo geometry box
        // (it fails the 900pt height floor).
        XCTAssertFalse(ChromeGeometry.prefersRail(width: 414, height: 896, trailingInset: 0))
    }

    func testLandscapeIsRail() {
        XCTAssertTrue(ChromeGeometry.prefersRail(width: 852, height: 393, trailingInset: 0))
        XCTAssertTrue(ChromeGeometry.prefersRail(width: 932, height: 430, trailingInset: 0))
        XCTAssertTrue(ChromeGeometry.prefersRail(width: 1112, height: 834, trailingInset: 0))
    }

    // MARK: Rail anchor — the visible right edge, not the safe-area edge

    func testVisibleRightEdgePrefersWebViewEdge() {
        // Duo closed: the web view spans the full 412pt window; the
        // 89pt trailing inset is the dead zone and must NOT move the
        // anchor (that subtraction was the build-20 bug).
        XCTAssertEqual(
            ChromeGeometry.visibleRightEdge(webViewRightEdge: 412, containerWidth: 412, trailingInset: 89),
            412, accuracy: 0.001)
    }

    func testVisibleRightEdgeFallbackBeforeRegistration() {
        // Before any web view has laid out, fall back to the safe-area
        // edge (conservative, never off-panel).
        XCTAssertEqual(
            ChromeGeometry.visibleRightEdge(webViewRightEdge: nil, containerWidth: 412, trailingInset: 89),
            323, accuracy: 0.001)
    }

    func testDuoClosedClusterCenter() {
        let center = ChromeGeometry.railClusterCenter(
            containerSize: CGSize(width: 412, height: 915), visibleRight: 412)
        XCTAssertEqual(center.x, 364, accuracy: 0.001)   // 412 − 20 margin − 28 half-width
        XCTAssertEqual(center.y, 487.5, accuracy: 0.001) // centred, 30pt below centre
    }

    func testDuoClosedPillFrameHugsVisibleEdge() {
        let center = ChromeGeometry.railClusterCenter(
            containerSize: CGSize(width: 412, height: 915), visibleRight: 412)
        // Cluster with the Back pill showing (rail + 44 + 12 spacing).
        let frame = ChromeGeometry.railPillFrame(
            clusterCenter: center, clusterHeight: ChromeMetrics.railHeight + 56)
        XCTAssertEqual(frame.maxX, 392, accuracy: 0.001)
        // The published frame + the edge margin lands exactly on the
        // visible edge: the web layer's reserve describes the strip
        // the rail actually occupies.
        XCTAssertEqual(frame.maxX + ChromeMetrics.edgeMargin, 412, accuracy: 0.001)
        // Regression pin: build 20's anchor put the pill's right edge
        // at 412 − 89 (inset) − 10 (margin) = 313, over the content.
        XCTAssertGreaterThan(frame.maxX, 313)
    }

    func testAnchorIsStateIndependent() {
        // Plain Home (no utility pills) vs sheet open (Back pill
        // showing): same anchor, same strip — only the pill's y moves
        // with the cluster's composition.
        let center = ChromeGeometry.railClusterCenter(
            containerSize: CGSize(width: 412, height: 915), visibleRight: 412)
        let home = ChromeGeometry.railPillFrame(clusterCenter: center, clusterHeight: ChromeMetrics.railHeight)
        let sheet = ChromeGeometry.railPillFrame(
            clusterCenter: center, clusterHeight: ChromeMetrics.railHeight + 56)
        XCTAssertEqual(home.maxX, sheet.maxX, accuracy: 0.001)
        XCTAssertEqual(home.width, sheet.width, accuracy: 0.001)
        XCTAssertEqual(home.maxX, 392, accuracy: 0.001)
    }

    func testRailStripFitsSiteReserve() {
        // The strip the rail occupies (margin + capsule) must stay
        // inside the 84pt the site reserves for it.
        XCTAssertEqual(ChromeGeometry.railStripWidth, 76, accuracy: 0.001)
        XCTAssertLessThanOrEqual(ChromeGeometry.railStripWidth, ChromeMetrics.siteRailReserve)
    }

    // MARK: Capsule metrics — the 1:1 native-match constants

    func testRailMetricsPinned() {
        XCTAssertEqual(ChromeMetrics.railWidth, 56, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.railItemWidth, 48, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.railItemHeight, 46, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.itemSpacing, 2, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.railCrossPadding, 4, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.railEndPadding, 6, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.railHeight, 202, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.edgeMargin, 20, accuracy: 0.001)
    }

    func testSelectedOvalInsetIsConcentric() {
        // The oval's inset from the capsule equals the cross padding on
        // every side: capsule radius − oval radius == inset.
        let inset = (ChromeMetrics.railWidth - ChromeMetrics.railItemWidth) / 2
        XCTAssertEqual(inset, ChromeMetrics.railCrossPadding, accuracy: 0.001)
        XCTAssertEqual(inset, 4, accuracy: 0.001)
    }

    func testBottomBarMetricsPinned() {
        // The native bar's own thickness and indicator inset.
        XCTAssertEqual(ChromeMetrics.barHeight, 64, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.barItemHeight, 56, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.barCrossPadding, 4, accuracy: 0.001)
    }
}
