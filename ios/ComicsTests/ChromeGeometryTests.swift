import XCTest

// The test target compiles ONLY Comics/ChromeGeometry.swift (see
// ios/project.yml) — the pure routing/layout logic — so these tests
// pin the invariants without WebKit or SwiftUI. A second group at
// the bottom checks the shell's source wiring directly (the shell
// itself needs the full app to build, which the workflow's archive
// step covers).

final class ChromeGeometryTests: XCTestCase {

    // MARK: Measured-bar reserve (build 24)

    /// The bottom reserve comes from the system's own bar frame,
    /// measured on device — never from a hand-tuned constant.
    func testBottomBarHeightsComeFromTheRealBar() {
        XCTAssertEqual(
            ChromeGeometry.measuredBottomReserve(
                tabBarMinY: 700, rootHeight: 844, safeAreaBottom: 34),
            144, accuracy: 0.5)
        XCTAssertEqual(
            ChromeGeometry.measuredBottomReserve(
                tabBarMinY: 1080, rootHeight: 1180, safeAreaBottom: 20),
            100, accuracy: 0.5)
        XCTAssertNil(ChromeGeometry.measuredBottomReserve(
            tabBarMinY: .infinity, rootHeight: 844, safeAreaBottom: 34))
        XCTAssertNil(ChromeGeometry.measuredBottomReserve(
            tabBarMinY: 900, rootHeight: 844, safeAreaBottom: 34))
    }

    /// A web view always extends under the bars; the reserve lives
    /// in the page, not in the web view's frame.
    func testWebViewTopInsetIsZero() {
        XCTAssertEqual(ChromeGeometry.webViewTopInset, 0)
    }

    // MARK: Rail cluster layout (build 22, geometry retained)

    /// Portrait Duo, rail visible: the cluster is the system bar's
    /// frame lifted clear of it.
    func testRailClusterLayout() {
        let cluster = ChromeGeometry.railCluster(
            tabBarFrame: CGRect(x: 0, y: 700, width: 72, height: 320),
            containerSize: CGSize(width: 540, height: 800))
        XCTAssertEqual(cluster, CGRect(x: 0, y: 372, width: 72, height: 320))
    }

    /// No visible rail yet (bottom bar form / unlaid-out): no
    /// cluster.
    func testRailClusterIgnoresUnmeasuredFrames() {
        XCTAssertNil(ChromeGeometry.railCluster(
            tabBarFrame: .null, containerSize: CGSize(width: 390, height: 844)))
        XCTAssertNil(ChromeGeometry.railCluster(
            tabBarFrame: CGRect(x: 0, y: 700, width: 390, height: 49),
            containerSize: CGSize(width: 390, height: 844)))
        XCTAssertNil(ChromeGeometry.railCluster(
            tabBarFrame: CGRect(x: 0, y: 700, width: 72, height: 320),
            containerSize: .zero))
    }

    // MARK: Back visibility

    func testRailBackVisibility() {
        XCTAssertFalse(ChromeGeometry.railBackVisible(
            canGoBack: false, launchOverlayVisible: false))
        XCTAssertTrue(ChromeGeometry.railBackVisible(
            canGoBack: true, launchOverlayVisible: false))
        XCTAssertFalse(ChromeGeometry.railBackVisible(
            canGoBack: true, launchOverlayVisible: true))
    }

    // MARK: Bottom reserve source

    func testBottomReservePrefersTheMeasuredBar() {
        XCTAssertEqual(
            ChromeGeometry.bottomReserve(measuredBarHeight: 144, launchOverlayVisible: false),
            144, accuracy: 0.5)
    }

    func testBottomReserveKeepsTheLastMeasuredHeight() {
        XCTAssertEqual(
            ChromeGeometry.bottomReserve(measuredBarHeight: nil, launchOverlayVisible: false),
            ChromeGeometry.bottomReserveFallback, accuracy: 0.5)
        XCTAssertEqual(
            ChromeGeometry.bottomReserve(measuredBarHeight: nil, launchOverlayVisible: true),
            ChromeGeometry.bottomReserveFallback, accuracy: 0.5)
    }

    // MARK: Section routing (builds 22/26, simplified build 27)

    func testFamiliesKeepTheirOwnSections() {
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/home", fragment: nil), .home)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/", fragment: nil), .home)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/series/x", fragment: nil), .home)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/search", fragment: nil), .search)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/search", fragment: "x"), .search)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/explore", fragment: nil), .explore)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/event/secret-wars", fragment: nil), .explore)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/library", fragment: nil), .library)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/library", fragment: "pr"), .library)
        // The Library page's sub-views are the Library family's own —
        // they are not destinations (build 27).
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/library", fragment: "downloads"), .library)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/library", fragment: "following"), .library)
        XCTAssertEqual(SectionRouting.sectionFamily(forPath: "/library", fragment: "saved"), .library)
    }

    /// Same-section opens return nil: the web view navigates in
    /// place and nothing reloads or reroutes.
    func testSameSectionOpensStayInPlace() {
        XCTAssertNil(SectionRouting.resolveTarget(path: "/series/x", fragment: nil, current: .home))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/explore", fragment: nil, current: .explore))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: nil, current: .library))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "downloads", current: .library))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .library))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "saved", current: .library))
    }

    func testCrossSectionOpensReroute() {
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/explore", fragment: nil, current: .home), .explore)
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/library", fragment: nil, current: .home), .library)
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/home", fragment: nil, current: .library), .home)
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/series/x", fragment: nil, current: .library), .home)
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/event/x", fragment: nil, current: .home), .explore)
    }

    /// Library sub-view links from another section land on the one
    /// Library tab; the fragment rides along in the delivered route
    /// and the Library page shows its own sub-view.
    func testCrossSectionLibraryLinksLandOnTheLibraryTab() {
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/library", fragment: "downloads", current: .home), .library)
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .explore), .library)
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/library", fragment: "saved", current: .home), .library)
    }

    /// The search scene's result layer never reroutes: its base page
    /// is another section's by design, and /search URLs stay put.
    func testSearchURLsNeverReroute() {
        XCTAssertNil(SectionRouting.resolveTarget(path: "/search", fragment: nil, current: .home))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/search", fragment: nil, current: .explore))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/search", fragment: nil, current: .library))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/home", fragment: nil, current: .search))
    }

    func testNonAppPathsDoNotReroute() {
        XCTAssertNil(SectionRouting.resolveTarget(path: "/about", fragment: nil, current: .home))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/read/abc", fragment: nil, current: .home))
    }

    /// The no-reload invariant, at the routing layer: a reroute
    /// target is NEVER the tab already showing. A self-target would
    /// make the shell re-deliver a route to the visible tab — the
    /// shape of build 26's reload-on-return bug.
    func testResolveTargetNeverReturnsCurrent() {
        let paths = ["/", "/home", "/series/x", "/explore", "/event/x", "/library", "/search", "/about"]
        let fragments: [String?] = [nil, "downloads", "following", "saved", "pr"]
        for current in TabLayout.allDestinations {
            for path in paths {
                for fragment in fragments {
                    let target = SectionRouting.resolveTarget(
                        path: path, fragment: fragment, current: current)
                    XCTAssertNotEqual(target, current,
                        "resolveTarget returned the current tab (\(current)) for \(path)#\(fragment ?? "")")
                }
            }
        }
    }

    // MARK: Tab layout (build 27)

    /// Noah's structure: the tab bar holds exactly Home, Explore,
    /// Library — no fourth item, no sidebar-only destinations.
    func testNavigationGroupIsExactlyHomeExploreLibrary() {
        XCTAssertEqual(TabLayout.navigationTabs, [.home, .explore, .library])
        XCTAssertEqual(TabLayout.navigationTabs.count, 3)
        XCTAssertFalse(TabLayout.navigationTabs.contains(.search))
    }

    /// Search is a separate element (the toolbar's Search button /
    /// the search presentation), never a member of the group.
    func testSearchIsSeparateFromTheNavigationGroup() {
        XCTAssertEqual(TabLayout.searchDestination, .search)
        XCTAssertFalse(TabLayout.navigationTabs.contains(TabLayout.searchDestination))
        XCTAssertEqual(TabLayout.allDestinations, [.home, .search, .explore, .library])
        XCTAssertEqual(Set(TabLayout.allDestinations).count, 4)
    }

    // MARK: Search filter selection (build 27)

    /// The search form opens unfiltered: a search runs across
    /// everything until the user narrows it in the filter sheet.
    func testSearchFilterSelectionDefaultsToUnfiltered() {
        let s = SearchFilterSelection()
        XCTAssertTrue(s.isDefault)
        XCTAssertEqual(s.activeCount, 0)
        XCTAssertEqual(s.format, .all)
        XCTAssertEqual(s.publisher, "")
        XCTAssertFalse(s.hasFirstIssue)
        XCTAssertFalse(s.notStarted)
    }

    func testSearchFilterSelectionActiveCount() {
        XCTAssertEqual(SearchFilterSelection(publisher: "Marvel").activeCount, 1)
        XCTAssertEqual(SearchFilterSelection(format: .magazines).activeCount, 1)
        XCTAssertEqual(SearchFilterSelection(hasFirstIssue: true).activeCount, 1)
        XCTAssertEqual(SearchFilterSelection(notStarted: true).activeCount, 1)
        XCTAssertEqual(
            SearchFilterSelection(format: .comics, publisher: "DC",
                                  hasFirstIssue: true, notStarted: true).activeCount, 4)
        XCTAssertFalse(SearchFilterSelection(publisher: "Marvel").isDefault)
    }

    // MARK: Tab selection reporting

    func testSelectionBindingReportsUserTaps() {
        let controller = TabSelectionController(initial: .home)
        var reported: [TabDestination] = []
        controller.onUserSelect = { reported.append($0) }
        controller.binding.wrappedValue = .explore
        XCTAssertEqual(controller.selection, .explore)
        XCTAssertEqual(reported, [.explore])
    }

    func testProgrammaticSelectionDoesNotReportATap() {
        let controller = TabSelectionController(initial: .home)
        var reported: [TabDestination] = []
        controller.onUserSelect = { reported.append($0) }
        controller.selectProgrammatically(.library)
        XCTAssertEqual(controller.selection, .library)
        XCTAssertTrue(reported.isEmpty)
    }

    // MARK: Shell wiring (source checks)
    //
    // The shell needs the full app to run, so these pin build 27's
    // wiring in the sources: exactly three tabs and no sidebar-only
    // section, Search presented (not a tab), the search scene's
    // dismissal affordances, and the filter sheet's Apple pattern.
    // The workflow still compiles and archives the real thing.

    private func comicsSource(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()          // ComicsTests/
            .deletingLastPathComponent()          // ios/
            .appendingPathComponent("Comics")
            .appendingPathComponent(name)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testShellHasExactlyThreeTabsAndNoSidebarSection() throws {
        let shell = try comicsSource("ComicsTabShell.swift")
        XCTAssertFalse(shell.contains("TabSection"),
                       "sidebar-only destinations are banned (build 27)")
        XCTAssertEqual(shell.components(separatedBy: "Tab(value:").count - 1, 3)
        XCTAssertTrue(shell.contains("sidebarAdaptable"))
    }

    func testSearchIsPresentedNotATab() throws {
        let shell = try comicsSource("ComicsTabShell.swift")
        XCTAssertTrue(shell.contains("fullScreenCover"))
        XCTAssertTrue(shell.contains("presentSearch()"))
        XCTAssertFalse(shell.contains("Tab(value: AppTab.search"))
    }

    func testSearchSceneDismissalWiring() throws {
        let view = try comicsSource("NativeSearchView.swift")
        XCTAssertTrue(view.contains("scrollDismissesKeyboard"))
        XCTAssertTrue(view.contains("dismissSearch()"))
        XCTAssertTrue(view.contains("goBackOnSearch()"))
    }

    func testFilterSheetUsesApplesSheetPattern() throws {
        let view = try comicsSource("NativeSearchView.swift")
        XCTAssertTrue(view.contains("presentationDetents([.medium, .large])"))
        XCTAssertTrue(view.contains("presentationDragIndicator(.visible)"))
    }

    func testSearchFormHasNoFilterControlsAndNoLoadingGate() throws {
        let view = try comicsSource("NativeSearchView.swift")
        XCTAssertFalse(view.contains("Loading library"))
        XCTAssertFalse(view.contains("filterBar"))
    }
}
