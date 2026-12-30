import Foundation
import CoreGraphics

/// Pure geometry, native-match metrics, and lens math for the custom
/// chrome (build 21). Everything in this file is free of SwiftUI/UIKit
/// view types so the ComicsTests target can pin it: the form decision,
/// the rail anchor, the capsule metrics, and the hover-lens math all
/// live here as plain functions over CGFloats.
///
/// Build 21 fixes, in one place:
///
/// - PLACEMENT. Build 20 anchored the rail at
///   `windowWidth - trailingInset - margin`: on the closed Duo the
///   window reports the hinge-side dead zone as a large trailing
///   safe-area inset, but the WKWebView (and therefore the visible
///   panel) spans the FULL window width — the site's own pages lay out
///   to the window's right edge, which is the visible panel edge. The
///   inset subtraction parked the rail ~one dead-zone width inside the
///   panel, over the page content. The anchor is now the active tab's
///   web view right edge in window coordinates (published by
///   ComicsWebViewController on every layout pass); the old formula
///   survives only as the pre-registration fallback.
/// - WIDTH. Build 19/20's capsule was 64pt wide because it copied the
///   horizontal bar's height. Transposing the measured iOS 26 bar
///   metrics (device captures of the Phone app's tab bar: bar 62.9–64.3
///   pt thick, resting indicator 56 pt = 0.89× the bar, inset 4 pt,
///   capsule floats ~20–21 pt off the screen edge) to the vertical
///   sidebar gives a 56 pt capsule: the indicator's own cross size,
///   with the same 4 pt concentric inset. Noah, Dec 30 2026: the 64 pt
///   capsule "is too big. It should be a 1 to 1 match."
/// - HOVER. The lens math below replaces build 19's stepped highlight
///   (spring to hovered item, icon 1.22×) with the native continuous
///   model measured from the same captures: the lens follows the finger
///   continuously on a 0.30 s spring at 1.06× its offset from the bar's
///   centre, grows to 1.135× the bar's cross size and one slot + 16 pt
///   along the axis (≤66 ms formation), stretches elastically with its
///   lag behind the finger, magnifies the item under it up to
///   1.21 × 1.10, and settles onto the item under the finger on release
///   over ~0.36 s. The spring is integrated by an explicit stepper so
///   the shipped motion is exactly the tested motion.
enum ChromeMetrics {
    /// Distance from the visible panel edge to the rail capsule — the
    /// native floating bar sits ~20–21 pt off the screen edge.
    static let edgeMargin: CGFloat = 20
    /// The strip the site reserves for the rail (navmode.js railq()).
    /// The rail's footprint (edgeMargin + railWidth = 76) must stay
    /// inside it so page content never runs under the rail.
    static let siteRailReserve: CGFloat = 84

    // Sidebar capsule, transposed from the measured native bar.
    static let railWidth: CGFloat = 56
    /// Cross-axis inset of the items/oval inside the capsule: the
    /// native resting indicator is inset 4 pt from the bar.
    static let railCrossPadding: CGFloat = 4
    /// Along-axis end padding of the capsule.
    static let railEndPadding: CGFloat = 6
    static let railItemHeight: CGFloat = 46
    static var railItemWidth: CGFloat { railWidth - railCrossPadding * 2 }
    static var railHeight: CGFloat {
        railEndPadding * 2 + railItemHeight * 4 + itemSpacing * 3
    }

    // Bottom bar: the native bar's own thickness and indicator inset.
    static let barHeight: CGFloat = 64
    static let barCrossPadding: CGFloat = 4
    static let barEndPadding: CGFloat = 6
    static var barItemHeight: CGFloat { barHeight - barCrossPadding * 2 }

    static let itemSpacing: CGFloat = 2
    static let utilitySize: CGFloat = 44
    static let clusterSpacing: CGFloat = 12

    // Continuous lens (native measurements, iOS 26 tab bar).
    /// Held lens cross size as a multiple of the resting oval's.
    static let lensCrossGrowth: CGFloat = 1.135
    /// Held lens along size = one slot plus this many points.
    static let lensAlongExtra: CGFloat = 16
    /// The lens's offset from the bar's centre is this multiple of the
    /// finger's offset (it leads the finger slightly).
    static let lensOvershootGain: CGFloat = 1.06
    /// How far past the end slots the lens centre may travel.
    static let lensEndTravel: CGFloat = 12
    /// Follow spring while dragging (response seconds / damping ratio).
    static let lensTrailResponse: CGFloat = 0.30
    static let lensTrailDamping: CGFloat = 0.75
    /// Settle spring after release: subsides over ~0.33–0.46 s natively.
    static let lensSettleResponse: CGFloat = 0.36
    static let lensSettleDamping: CGFloat = 0.72
    /// Growth spring on touch-down (native formation is ≤66 ms; the
    /// spring's visible rise is governed by this response).
    static let lensGrowResponse: CGFloat = 0.38
    static let lensGrowDamping: CGFloat = 0.85
    /// Peak icon magnification under the lens (along × cross).
    static let lensMagnifyAlong: CGFloat = 1.21
    static let lensMagnifyCross: CGFloat = 1.10
}

enum ChromeGeometry {
    /// Rail vs bottom bar — Noah's rule (Dec 29, 2026, 22:40 EST),
    /// moved here verbatim from ComicsTabShell so tests can pin the
    /// device matrix. Duo-closed portrait and iPhone portrait are both
    /// compact-width portrait windows, so size classes cannot tell them
    /// apart; the decision uses posture first, geometry as fallback:
    ///
    /// - Landscape, any device: rail.
    /// - Portrait with a large trailing safe-area inset: rail. On the
    ///   closed Duo the system reports the dead hinge-side region as a
    ///   trailing inset (~165px in the item-12 work); no iPhone in
    ///   portrait reports any trailing inset, and the open Duo's
    ///   spanned window ends at a real screen edge (inset 0).
    /// - Portrait matching the Duo's single-panel window (412×915pt):
    ///   rail, as a fallback if the inset is ever not reported. The box
    ///   (405–420 × 900–930) contains no iPhone portrait size — the
    ///   nearest, 414×896, fails the height floor.
    /// - Any other portrait window: bottom bar (Duo open portrait,
    ///   every iPhone portrait).
    static func prefersRail(width: CGFloat, height: CGFloat, trailingInset: CGFloat) -> Bool {
        if width > height { return true }
        if trailingInset > 40 { return true }
        if width >= 405, width <= 420, height >= 900, height <= 930 { return true }
        return false
    }

    /// The visible right edge of the panel in window coordinates: the
    /// active tab's web view right edge when it has registered (the web
    /// view spans the full window to the visible panel edge). Before
    /// any web view has laid out, fall back to the build-20 formula —
    /// the safe-area edge — so the first frames are merely conservative,
    /// never off-panel.
    static func visibleRightEdge(webViewRightEdge: CGFloat?, containerWidth: CGFloat, trailingInset: CGFloat) -> CGFloat {
        webViewRightEdge ?? (containerWidth - trailingInset)
    }

    /// The rail cluster's centre: its right edge sits `edgeMargin`
    /// inside the visible right edge; vertically centred slightly
    /// below centre (build 19 placement, unchanged).
    static func railClusterCenter(containerSize: CGSize, visibleRight: CGFloat) -> CGPoint {
        CGPoint(
            x: visibleRight - ChromeMetrics.edgeMargin - ChromeMetrics.railWidth / 2,
            y: containerSize.height / 2 + 30
        )
    }

    /// The nav pill's frame within the cluster (the pill is the
    /// cluster's last element, so its bottom is the cluster's bottom).
    /// This is the frame the shell publishes to the web layer, so the
    /// published reserve describes the strip the rail actually
    /// occupies: frame.maxX + edgeMargin == visibleRight.
    static func railPillFrame(clusterCenter: CGPoint, clusterHeight: CGFloat) -> CGRect {
        CGRect(
            x: clusterCenter.x - ChromeMetrics.railWidth / 2,
            y: clusterCenter.y + clusterHeight / 2 - ChromeMetrics.railHeight,
            width: ChromeMetrics.railWidth,
            height: ChromeMetrics.railHeight
        )
    }

    /// The full strip the rail occupies, measured from the visible
    /// right edge: edge margin + capsule width.
    static var railStripWidth: CGFloat {
        ChromeMetrics.edgeMargin + ChromeMetrics.railWidth
    }
}

/// A single spring-integrated value. The lens is driven by stepping
/// this at 60 Hz from a timer rather than by SwiftUI's animation
/// system, so the motion the tests verify is the motion that ships.
struct SpringValue {
    var value: CGFloat
    var velocity: CGFloat = 0

    init(_ value: CGFloat) {
        self.value = value
    }

    /// One semi-implicit Euler step toward `target`. `response` is the
    /// spring's period in seconds (as in SwiftUI's spring(response:)),
    /// `dampingRatio` its damping fraction (1 = critical).
    mutating func step(target: CGFloat, dt: CGFloat, response: CGFloat, dampingRatio: CGFloat) {
        let omega = 2 * CGFloat.pi / response
        let stiffness = omega * omega
        let damping = 2 * dampingRatio * omega
        let acceleration = stiffness * (target - value) - damping * velocity
        velocity += acceleration * dt
        value += velocity * dt
    }

    func isSettled(target: CGFloat) -> Bool {
        abs(value - target) < 0.5 && abs(velocity) < 8
    }
}

/// The continuous-lens math, generic over the pill's axis so the rail
/// (vertical) and the bottom bar (horizontal) share it. All coordinates
/// are along-axis points inside the pill unless named otherwise.
enum LensMath {
    /// Centre of item `index` along the pill's axis.
    static func itemCenter(index: Int, itemExtent: CGFloat, spacing: CGFloat, endPadding: CGFloat) -> CGFloat {
        endPadding + itemExtent / 2 + CGFloat(index) * (itemExtent + spacing)
    }

    /// Which item a point is over, or nil when the finger has slid past
    /// either end or wandered too far off the pill sideways — releasing
    /// out there changes nothing, like the native bar. (The build-19
    /// guards, preserved: ±36 pt sideways, 24 pt past the ends.)
    static func index(atAlong along: CGFloat, across: CGFloat, pillAlong: CGFloat, pillAcross: CGFloat,
                      itemExtent: CGFloat, spacing: CGFloat, endPadding: CGFloat, count: Int) -> Int? {
        guard across > -36, across < pillAcross + 36 else { return nil }
        guard along > -24, along < pillAlong + 24 else { return nil }
        let raw = (along - endPadding + spacing / 2) / (itemExtent + spacing)
        return min(max(Int(raw.rounded(.down)), 0), count - 1)
    }

    /// The nearest item to an along-axis position, always defined —
    /// used for the haptic tick while sliding and for the settle target
    /// when a release lands between items.
    static func nearestIndex(along: CGFloat, itemExtent: CGFloat, spacing: CGFloat, endPadding: CGFloat, count: Int) -> Int {
        let raw = (along - endPadding + spacing / 2) / (itemExtent + spacing)
        return min(max(Int(raw.rounded(.down)), 0), count - 1)
    }

    /// Where the lens wants to be for a finger at `fingerAlong`: the
    /// finger's offset from the pill's centre, amplified by the native
    /// 1.06 gain, clamped so the lens never travels more than
    /// `lensEndTravel` past the end slots. Continuous in the finger
    /// position — no stepping.
    static func lensTarget(fingerAlong: CGFloat, pillCenter: CGFloat, firstCenter: CGFloat, lastCenter: CGFloat) -> CGFloat {
        let raw = pillCenter + ChromeMetrics.lensOvershootGain * (fingerAlong - pillCenter)
        return min(max(raw, firstCenter - ChromeMetrics.lensEndTravel), lastCenter + ChromeMetrics.lensEndTravel)
    }

    /// Elastic elongation for a given lag between the lens and its
    /// target: 1 at rest, rising with lag, hard-bounded so a fast
    /// flick can never stretch the lens past 1.42×.
    static func stretch(forLag lag: CGFloat) -> CGFloat {
        1 + min(abs(lag) / 170, 0.42)
    }

    /// Icon magnification at `distance` from the lens centre: the
    /// native peak (1.21 along × 1.10 cross) under the lens, falling
    /// smoothly to 1 at one pitch away.
    static func magnification(distance: CGFloat, pitch: CGFloat) -> (along: CGFloat, cross: CGFloat) {
        let t = max(0, 1 - abs(distance) / pitch)
        let f = t * t
        return (1 + (ChromeMetrics.lensMagnifyAlong - 1) * f,
                1 + (ChromeMetrics.lensMagnifyCross - 1) * f)
    }

    /// Held-lens size along the axis: one slot at rest, slot + 16 pt
    /// fully formed (the native held size).
    static func lensAlongSize(itemExtent: CGFloat, growth: CGFloat) -> CGFloat {
        itemExtent + ChromeMetrics.lensAlongExtra * growth
    }

    /// Held-lens size across the axis: the resting oval's cross size,
    /// growing to 1.135× (the native held lens stands proud of the bar
    /// by the difference).
    static func lensCrossSize(itemCross: CGFloat, growth: CGFloat) -> CGFloat {
        itemCross * (1 + (ChromeMetrics.lensCrossGrowth - 1) * growth)
    }
}
