import XCTest
import CoreGraphics

/// Pins for build 22's two pure decision cores: the section routing
/// that keeps the system bar's selection matched to the content on
/// screen, and the derivation of the web layer's chrome form from
/// the real system tab bar's rendered frame. These run in CI BEFORE
/// the archive step; a failure blocks the TestFlight upload.
final class ChromeGeometryTests: XCTestCase {

    // MARK: Section routing — which section a URL belongs to

    func testSectionForPath() {
        XCTAssertEqual(SectionRouting.section(forPath: "/"), .home)
        XCTAssertEqual(SectionRouting.section(forPath: ""), .home)
        XCTAssertEqual(SectionRouting.section(forPath: "/home"), .home)
        XCTAssertEqual(SectionRouting.section(forPath: "/home/"), .home)
        XCTAssertEqual(SectionRouting.section(forPath: "/library"), .library)
        XCTAssertEqual(SectionRouting.section(forPath: "/library/"), .library)
        XCTAssertEqual(SectionRouting.section(forPath: "/explore"), .explore)
    }

    func testSectionNeutralPaths() {
        // The reader overlays whichever section launched it; auth and
        // unknown paths must never move the selection either.
        XCTAssertNil(SectionRouting.section(forPath: "/read"))
        XCTAssertNil(SectionRouting.section(forPath: "/-/auth/login"))
        XCTAssertNil(SectionRouting.section(forPath: "/settings"))
        XCTAssertNil(SectionRouting.section(forPath: "/libraryx"))
    }

    func testLibrarySubTabForFragment() {
        // The site's own route vocabulary, verified against its
        // client code: #downloads and #following initialise the
        // Library tab at boot; My List is its 'saved' tab.
        XCTAssertEqual(SectionRouting.librarySubTab(forFragment: "downloads"), .downloads)
        XCTAssertEqual(SectionRouting.librarySubTab(forFragment: "following"), .following)
        XCTAssertEqual(SectionRouting.librarySubTab(forFragment: "saved"), .myList)
        XCTAssertNil(SectionRouting.librarySubTab(forFragment: "search"))
        XCTAssertNil(SectionRouting.librarySubTab(forFragment: "continue"))
        XCTAssertNil(SectionRouting.librarySubTab(forFragment: nil))
        XCTAssertNil(SectionRouting.librarySubTab(forFragment: ""))
    }

    func testFamilies() {
        XCTAssertEqual(SectionRouting.family(of: .home), .home)
        XCTAssertEqual(SectionRouting.family(of: .explore), .explore)
        XCTAssertEqual(SectionRouting.family(of: .library), .library)
        // The sidebar-only destinations are Library sub-views.
        XCTAssertEqual(SectionRouting.family(of: .downloads), .library)
        XCTAssertEqual(SectionRouting.family(of: .following), .library)
        XCTAssertEqual(SectionRouting.family(of: .myList), .library)
        // Search is exempt: its web layer's base page is Home by design.
        XCTAssertNil(SectionRouting.family(of: .search))
    }

    // MARK: The rerouting decision (the build 21 selection bug)

    func testCrossSectionOpensReroute() {
        // The screenshot bug itself: the Library page opened inside
        // the Home tab's web view must route to the Library tab.
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: nil, current: .home),
            .library)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/", fragment: nil, current: .library),
            .home)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/home", fragment: nil, current: .explore),
            .home)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/explore", fragment: nil, current: .home),
            .explore)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/explore", fragment: nil, current: .downloads),
            .explore)
    }

    func testCrossSectionLibraryLinksPickTheirSubView() {
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .home),
            .following)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "downloads", current: .explore),
            .downloads)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "saved", current: .home),
            .myList)
        // A non-sub-view fragment still lands on the core Library tab.
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "classic", current: .home),
            .library)
    }

    func testSameSectionOpensStayInPlace() {
        XCTAssertNil(SectionRouting.resolveTarget(path: "/", fragment: nil, current: .home))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/home", fragment: "search", current: .home))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/home", fragment: "continue", current: .home))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/explore", fragment: nil, current: .explore))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: nil, current: .library))
        // Section-neutral pages never reroute from anywhere.
        XCTAssertNil(SectionRouting.resolveTarget(path: "/read", fragment: nil, current: .home))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/read", fragment: nil, current: .library))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/settings", fragment: nil, current: .home))
    }

    func testLibraryFamilySubViewSwitches() {
        // From the core Library tab, a link into a sub-view routes to
        // that sub-view's sidebar destination…
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "downloads", current: .library),
            .downloads)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .library),
            .following)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "saved", current: .library),
            .myList)
        // …between sub-views likewise…
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .downloads),
            .following)
        // …but a plain Library URL is shared ground for the whole
        // family — it is every sub-view's own start page (the My List
        // web view loads exactly this), so it never reroutes…
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: nil, current: .downloads))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: nil, current: .myList))
        // …and a sub-view's own URL stays in place.
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "downloads", current: .downloads))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .following))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "saved", current: .myList))
    }

    func testSearchLayerIsExempt() {
        // The Search tab's web view loads the Home page as its base
        // and opens results in place; none of that may move selection.
        XCTAssertNil(SectionRouting.resolveTarget(path: "/", fragment: nil, current: .search))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: nil, current: .search))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .search))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/explore", fragment: nil, current: .search))
    }

    // MARK: System bar form — derived from the real bar's frame

    func testDuoSidePillReadsAsSidebar() {
        // The Duo's vertical presentation: a compact pill on the
        // trailing edge of the 412×915 outer-display window.
        let reading = SystemBarGeometry.reading(
            tabBarFrame: CGRect(x: 322, y: 327, width: 78, height: 261),
            windowSize: CGSize(width: 412, height: 915))
        XCTAssertEqual(reading.form, .sidebar)
        XCTAssertEqual(reading.occupiedStrip, 90, accuracy: 0.001) // 412 − 322
        XCTAssertTrue(reading.isCompactPill)
    }

    func testFullHeightSidebarReadsAsSidebar() {
        // The iPad-style sidebar: a full-height strip on the leading edge.
        let reading = SystemBarGeometry.reading(
            tabBarFrame: CGRect(x: 0, y: 0, width: 302, height: 1112),
            windowSize: CGSize(width: 834, height: 1112))
        XCTAssertEqual(reading.form, .sidebar)
        XCTAssertEqual(reading.occupiedStrip, 302, accuracy: 0.001)
        XCTAssertFalse(reading.isCompactPill)
    }

    func testBottomBarsReadAsBottomForm() {
        // Floating bottom bar (iOS 26 pill) on the Duo's inner
        // display in portrait.
        let floating = SystemBarGeometry.reading(
            tabBarFrame: CGRect(x: 14, y: 823, width: 384, height: 68),
            windowSize: CGSize(width: 412, height: 915))
        XCTAssertEqual(floating.form, .bottomBar)
        XCTAssertEqual(floating.occupiedStrip, 92, accuracy: 0.001) // 915 − 823
        XCTAssertFalse(floating.isCompactPill)

        // Full-width iPhone bar.
        let iphone = SystemBarGeometry.reading(
            tabBarFrame: CGRect(x: 0, y: 769, width: 393, height: 83),
            windowSize: CGSize(width: 393, height: 852))
        XCTAssertEqual(iphone.form, .bottomBar)
        XCTAssertEqual(iphone.occupiedStrip, 83, accuracy: 0.001)
    }

    func testUnreadBarIsConservative() {
        // Before the bar has laid out there is nothing to report:
        // bottom form, no strip — never a phantom sidebar.
        let reading = SystemBarGeometry.reading(
            tabBarFrame: .zero,
            windowSize: CGSize(width: 412, height: 915))
        XCTAssertEqual(reading.form, .bottomBar)
        XCTAssertEqual(reading.occupiedStrip, 0, accuracy: 0.001)
        XCTAssertFalse(reading.isCompactPill)
    }
}
