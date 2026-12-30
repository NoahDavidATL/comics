import XCTest
import CoreGraphics

/// Pins for the continuous-lens hover math (build 21): the lens
/// follows the finger continuously (never stepped), stretches within
/// bounds, magnifies like the native lens, commits the item under the
/// finger on release, and treats slide-off releases as no-ops. The
/// geometry constants are the rail's: 46pt items, 2pt spacing, 6pt
/// end padding, 202pt pill, four items — centres at 29 / 77 / 125 /
/// 173 along the axis.
final class LensMathTests: XCTestCase {
    private let item: CGFloat = 46
    private let spacing: CGFloat = 2
    private let endPad: CGFloat = 6
    private let pillAlong: CGFloat = 202
    private let pillAcross: CGFloat = 56
    private let count = 4

    private func center(_ i: Int) -> CGFloat {
        LensMath.itemCenter(index: i, itemExtent: item, spacing: spacing, endPadding: endPad)
    }

    func testItemCenters() {
        XCTAssertEqual(center(0), 29, accuracy: 0.001)
        XCTAssertEqual(center(1), 77, accuracy: 0.001)
        XCTAssertEqual(center(2), 125, accuracy: 0.001)
        XCTAssertEqual(center(3), 173, accuracy: 0.001)
    }

    // MARK: Lens target — continuous, amplified, clamped

    func testLensTargetIsContinuous() {
        // Sweep the finger in half-point steps across all four items:
        // the target must move strictly monotonically, in steps no
        // larger than the finger's own (× the 1.06 gain) — no plateaus
        // and no jumps, i.e. NOT the old stepped highlight.
        var previous = LensMath.lensTarget(fingerAlong: 29, pillCenter: 101,
                                           firstCenter: center(0), lastCenter: center(3))
        var finger: CGFloat = 29.5
        while finger <= 173 {
            let target = LensMath.lensTarget(fingerAlong: finger, pillCenter: 101,
                                             firstCenter: center(0), lastCenter: center(3))
            XCTAssertGreaterThan(target, previous)
            XCTAssertLessThanOrEqual(target - previous, 0.54)
            previous = target
            finger += 0.5
        }
    }

    func testLensTargetAmplifiesOffset() {
        // 1.06× the finger's offset from the pill's centre.
        XCTAssertEqual(
            LensMath.lensTarget(fingerAlong: 151, pillCenter: 101, firstCenter: center(0), lastCenter: center(3)),
            154, accuracy: 0.001)
        XCTAssertEqual(
            LensMath.lensTarget(fingerAlong: 51, pillCenter: 101, firstCenter: center(0), lastCenter: center(3)),
            48, accuracy: 0.001)
        XCTAssertEqual(
            LensMath.lensTarget(fingerAlong: 101, pillCenter: 101, firstCenter: center(0), lastCenter: center(3)),
            101, accuracy: 0.001)
    }

    func testLensTargetClampedPastEnds() {
        XCTAssertEqual(
            LensMath.lensTarget(fingerAlong: -500, pillCenter: 101, firstCenter: center(0), lastCenter: center(3)),
            center(0) - ChromeMetrics.lensEndTravel, accuracy: 0.001)
        XCTAssertEqual(
            LensMath.lensTarget(fingerAlong: 10000, pillCenter: 101, firstCenter: center(0), lastCenter: center(3)),
            center(3) + ChromeMetrics.lensEndTravel, accuracy: 0.001)
    }

    // MARK: Stretch — elastic but bounded

    func testStretchBounded() {
        XCTAssertEqual(LensMath.stretch(forLag: 0), 1, accuracy: 0.001)
        XCTAssertEqual(LensMath.stretch(forLag: 42.5), 1.25, accuracy: 0.001)
        XCTAssertEqual(LensMath.stretch(forLag: 10000), 1.42, accuracy: 0.001)
        XCTAssertLessThan(LensMath.stretch(forLag: 10), LensMath.stretch(forLag: 50))
        XCTAssertLessThan(LensMath.stretch(forLag: 50), LensMath.stretch(forLag: 85))
        for lag: CGFloat in [0, 1, 10, 100, 1000, 100000] {
            XCTAssertGreaterThanOrEqual(LensMath.stretch(forLag: lag), 1)
            XCTAssertLessThanOrEqual(LensMath.stretch(forLag: lag), 1.42)
        }
    }

    // MARK: Magnification — native peak, smooth falloff

    func testMagnification() {
        let pitch = item + spacing
        let peak = LensMath.magnification(distance: 0, pitch: pitch)
        XCTAssertEqual(peak.along, 1.21, accuracy: 0.001)
        XCTAssertEqual(peak.cross, 1.10, accuracy: 0.001)
        let edge = LensMath.magnification(distance: pitch, pitch: pitch)
        XCTAssertEqual(edge.along, 1, accuracy: 0.001)
        XCTAssertEqual(edge.cross, 1, accuracy: 0.001)
        let beyond = LensMath.magnification(distance: pitch * 2, pitch: pitch)
        XCTAssertEqual(beyond.along, 1, accuracy: 0.001)
        let mid = LensMath.magnification(distance: pitch / 2, pitch: pitch)
        XCTAssertEqual(mid.along, 1.0525, accuracy: 0.001)
        XCTAssertGreaterThan(LensMath.magnification(distance: 12, pitch: pitch).along,
                             LensMath.magnification(distance: 24, pitch: pitch).along)
    }

    // MARK: Held-lens size

    func testLensSizes() {
        XCTAssertEqual(LensMath.lensAlongSize(itemExtent: item, growth: 0), 46, accuracy: 0.001)
        XCTAssertEqual(LensMath.lensAlongSize(itemExtent: item, growth: 1), 62, accuracy: 0.001)
        XCTAssertEqual(LensMath.lensCrossSize(itemCross: 48, growth: 0), 48, accuracy: 0.001)
        XCTAssertEqual(LensMath.lensCrossSize(itemCross: 48, growth: 1), 54.48, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.lensCrossGrowth, 1.135, accuracy: 0.0001)
        XCTAssertEqual(ChromeMetrics.lensAlongExtra, 16, accuracy: 0.001)
        XCTAssertEqual(ChromeMetrics.lensOvershootGain, 1.06, accuracy: 0.0001)
    }

    // MARK: Commit / no-op — the item under the finger, or nothing

    private func index(along: CGFloat, across: CGFloat) -> Int? {
        LensMath.index(atAlong: along, across: across, pillAlong: pillAlong, pillAcross: pillAcross,
                       itemExtent: item, spacing: spacing, endPadding: endPad, count: count)
    }

    func testCommitPicksItemUnderFinger() {
        XCTAssertEqual(index(along: center(0), across: 28), 0)
        XCTAssertEqual(index(along: center(1), across: 28), 1)
        XCTAssertEqual(index(along: center(2), across: 28), 2)
        XCTAssertEqual(index(along: center(3), across: 28), 3)
        // Within the 24pt end tolerance the end item still commits.
        XCTAssertEqual(index(along: pillAlong + 20, across: 28), 3)
        XCTAssertEqual(index(along: -20, across: 28), 0)
    }

    func testSlideOffIsNoOp() {
        // Past either end beyond the tolerance: no commit.
        XCTAssertNil(index(along: -30, across: 28))
        XCTAssertNil(index(along: pillAlong + 30, across: 28))
        // Too far sideways off the pill: no commit.
        XCTAssertNil(index(along: center(1), across: pillAcross + 40))
        XCTAssertNil(index(along: center(1), across: -40))
    }

    func testNearestIndexClamps() {
        XCTAssertEqual(LensMath.nearestIndex(along: center(2), itemExtent: item, spacing: spacing,
                                             endPadding: endPad, count: count), 2)
        XCTAssertEqual(LensMath.nearestIndex(along: -100, itemExtent: item, spacing: spacing,
                                             endPadding: endPad, count: count), 0)
        XCTAssertEqual(LensMath.nearestIndex(along: 10000, itemExtent: item, spacing: spacing,
                                             endPadding: endPad, count: count), 3)
    }

    // MARK: The springs — the shipped motion is the tested motion

    func testTrailSpringFollowsContinuously() {
        // Finger sweeps the pill at 1pt per frame; the lens centre
        // must move in small increments (no jumps, no stepping).
        var lens = SpringValue(center(0))
        let dt: CGFloat = 1.0 / 60.0
        var finger = center(0)
        while finger <= center(3) {
            let target = LensMath.lensTarget(fingerAlong: finger, pillCenter: 101,
                                             firstCenter: center(0), lastCenter: center(3))
            let before = lens.value
            lens.step(target: target, dt: dt,
                      response: ChromeMetrics.lensTrailResponse,
                      dampingRatio: ChromeMetrics.lensTrailDamping)
            XCTAssertLessThan(abs(lens.value - before), 4)
            finger += 1
        }
        // And it ends up tracking the finger's amplified target.
        XCTAssertGreaterThan(lens.value, center(3) - 24)
    }

    func testSettleSpringConvergesWithSquash() {
        // Release over item 3 from item 0: the settle spring converges
        // onto item 3's centre, overshooting slightly on the way (the
        // native squash), and reports settled within ~1.5 s.
        var lens = SpringValue(center(0))
        let dt: CGFloat = 1.0 / 60.0
        var maxValue: CGFloat = lens.value
        var settledAtStep: Int?
        for step in 0..<120 {
            lens.step(target: center(3), dt: dt,
                      response: ChromeMetrics.lensSettleResponse,
                      dampingRatio: ChromeMetrics.lensSettleDamping)
            maxValue = max(maxValue, lens.value)
            if settledAtStep == nil, lens.isSettled(target: center(3)) {
                settledAtStep = step
            }
        }
        XCTAssertNotNil(settledAtStep)
        XCTAssertLessThan(settledAtStep ?? 999, 90)
        XCTAssertGreaterThan(maxValue, center(3) + 1)
        XCTAssertEqual(lens.value, center(3), accuracy: 0.5)
    }
}
