import XCTest
import CoreGraphics

final class GuidedPinchZoomTests: XCTestCase {
    private let viewport = CGSize(width: 400, height: 800)

    func testPinchInKeepsPointUnderFingers() {
        var z = KHGuidedPinchZoom()
        let base = CGRect(x: 0, y: 0, width: 800, height: 1200)
        z.reset(to: base)
        let anchor = CGPoint(x: 200, y: 300)
        let f = z.pinch(start: base, factor: 2, from: anchor, to: anchor, viewport: viewport)
        XCTAssertTrue(z.active)
        XCTAssertEqual(f.width, 1600, accuracy: 0.01)
        XCTAssertEqual((anchor.x - f.minX) / f.width, (anchor.x - base.minX) / base.width, accuracy: 0.001)
        XCTAssertEqual((anchor.y - f.minY) / f.height, (anchor.y - base.minY) / base.height, accuracy: 0.001)
    }

    func testPinchingOutPastPanelFitReturnsToPanel() {
        var z = KHGuidedPinchZoom()
        let base = CGRect(x: -100, y: -200, width: 800, height: 1200)
        z.reset(to: base)
        let c = CGPoint(x: 200, y: 400)
        let zoomed = z.pinch(start: base, factor: 2, from: c, to: c, viewport: viewport)
        _ = z.pinch(start: zoomed, factor: 0.1, from: c, to: c, viewport: viewport)
        XCTAssertFalse(z.active)
        _ = z.finish()
        XCTAssertEqual(z.current, base)
    }

    func testZoomLimitPanAndResetForNextPanel() {
        var z = KHGuidedPinchZoom()
        let base = CGRect(x: 0, y: 0, width: 800, height: 1200)
        z.reset(to: base)
        let c = CGPoint(x: 200, y: 400)
        let f = z.pinch(start: base, factor: 100, from: c, to: c, viewport: viewport)
        XCTAssertEqual(f.width, base.width * 6, accuracy: 0.01)
        let p = z.pan(start: f, translation: CGPoint(x: 10000, y: 10000), viewport: viewport)
        XCTAssertEqual(p.minX, 0, accuracy: 0.01)
        XCTAssertEqual(p.minY, 0, accuracy: 0.01)
        let next = CGRect(x: -50, y: -600, width: 700, height: 1000)
        z.reset(to: next)
        XCTAssertFalse(z.active)
        XCTAssertEqual(z.current, next)
    }
}
