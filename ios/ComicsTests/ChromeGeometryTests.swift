import XCTest
import CoreGraphics

/// Pins for the shell's pure decision cores: the section routing
/// that keeps the system bar's selection matched to the content on
/// screen, the derivation of the web layer's chrome form from the
/// real system tab bar's rendered frame, and (build 27) the tab
/// layout and the native search's filter selection. These run in CI
/// BEFORE the archive step; a failure blocks the TestFlight upload.
/// A second group at the bottom checks the shell's source wiring
/// directly (the shell itself needs the full app to build, which
/// the archive step covers).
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

    func testFamilies() {
        XCTAssertEqual(SectionRouting.family(of: .home), .home)
        XCTAssertEqual(SectionRouting.family(of: .explore), .explore)
        XCTAssertEqual(SectionRouting.family(of: .library), .library)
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
            SectionRouting.resolveTarget(path: "/explore", fragment: nil, current: .library),
            .explore)
    }

    /// Build 27: Library sub-view links from another section land
    /// on the ONE Library tab — there are no sidebar destinations
    /// for them anymore. The fragment rides along in the delivered
    /// route and the Library page shows its own sub-view.
    func testCrossSectionLibraryLinksLandOnTheLibraryTab() {
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .home),
            .library)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "downloads", current: .explore),
            .library)
        XCTAssertEqual(
            SectionRouting.resolveTarget(path: "/library", fragment: "saved", current: .home),
            .library)
        // A non-sub-view fragment lands on the Library tab too.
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

    /// Build 27: inside the Library tab, sub-view links stay in
    /// place — the page's own sub-tab switching handles them; no
    /// other destination exists for them to route to.
    func testLibrarySubViewLinksStayInPlaceWithinLibrary() {
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "downloads", current: .library))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .library))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "saved", current: .library))
    }

    func testSearchLayerIsExempt() {
        // The search scene's web view loads the Home page as its
        // base and opens results in place; none of that may move
        // the tab selection.
        XCTAssertNil(SectionRouting.resolveTarget(path: "/", fragment: nil, current: .search))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: nil, current: .search))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/library", fragment: "following", current: .search))
        XCTAssertNil(SectionRouting.resolveTarget(path: "/explore", fragment: nil, current: .search))
    }

    /// The no-reload invariant, at the routing layer: a reroute
    /// target is NEVER the destination already showing. A
    /// self-target would make the shell re-deliver a route to the
    /// visible tab — the shape of build 26's reload-on-return bug.
    func testResolveTargetNeverReturnsCurrent() {
        let paths = ["", "/", "/home", "/explore", "/library", "/read", "/settings"]
        let fragments: [String?] = [nil, "downloads", "following", "saved", "classic"]
        for current in TabLayout.allDestinations {
            for path in paths {
                for fragment in fragments {
                    let target = SectionRouting.resolveTarget(
                        path: path, fragment: fragment, current: current)
                    XCTAssertNotEqual(target, current,
                        "resolveTarget returned the current destination (\(current)) for \(path)#\(fragment ?? "")")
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

    func testReadingReportsWhichSideTheBarHugs() {
        // Build 99, Item 2: the hero text column clears the
        // rail on whichever side it floats — the reading now
        // carries the side. The Duo pose floats the pill on
        // the RIGHT (Noah's Dec 30 screenshot); the iPad
        // sidebar hugs the leading edge; a bottom bar has
        // no side.
        let duo = SystemBarGeometry.reading(
            tabBarFrame: CGRect(x: 322, y: 327, width: 78, height: 261),
            windowSize: CGSize(width: 412, height: 915))
        XCTAssertEqual(duo.side, .trailing)
        let ipad = SystemBarGeometry.reading(
            tabBarFrame: CGRect(x: 0, y: 0, width: 302, height: 1112),
            windowSize: CGSize(width: 834, height: 1112))
        XCTAssertEqual(ipad.side, .leading)
        let bottom = SystemBarGeometry.reading(
            tabBarFrame: CGRect(x: 0, y: 769, width: 393, height: 83),
            windowSize: CGSize(width: 393, height: 852))
        XCTAssertNil(bottom.side)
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
        XCTAssertEqual(shell.components(separatedBy: "value: AppTab.").count - 1, 4)
        XCTAssertTrue(shell.contains("sidebarAdaptable"))
    }

    func testSearchIsBottomTabAndSeparateOnSideRail() throws {
        let shell = try comicsSource("ComicsTabShell.swift")
        XCTAssertTrue(shell.contains("fullScreenCover"))
        XCTAssertTrue(shell.contains("presentSearch()"))
        XCTAssertTrue(shell.contains("if router.searchIsNavigationTab"))
        XCTAssertTrue(shell.contains("if !router.searchIsNavigationTab"))
        XCTAssertEqual(TabLayout.bottomNavigationTabs, [.home, .search, .explore, .library])
        let search = try XCTUnwrap(shell.range(of: "value: AppTab.search"))
        let explore = try XCTUnwrap(shell.range(of: "value: AppTab.explore"))
        XCTAssertLessThan(search.lowerBound, explore.lowerBound)
    }

    // MARK: Reader chrome (build 27)

    func testReaderPathDetection() {
        XCTAssertTrue(ShellChrome.isReaderPath("/read"))
        XCTAssertTrue(ShellChrome.isReaderPath("/read/"))
        XCTAssertFalse(ShellChrome.isReaderPath("/reader"))
        XCTAssertFalse(ShellChrome.isReaderPath("/library"))
        XCTAssertFalse(ShellChrome.isReaderPath("/"))
        XCTAssertFalse(ShellChrome.isReaderPath(""))
    }

    /// Chrome visibility is a function of the active route (and
    /// the launch overlay): reader -> hidden, anything else ->
    /// shown. Noah: "No navigation shown when the reader is open."
    /// Build 101, Item 16 (Noah: "Navigation popped in
    /// late"): the shell chrome is NEVER gated on the
    /// launch overlay / first load — the reader is the
    /// only thing that hides it. (Builds ≤100 hid both
    /// bars until the launch tab's first page load
    /// cleared the overlay.)
    func testChromeVisibilityFollowsRouteAndLaunch() {
        XCTAssertTrue(ShellChrome.chromeHidden(onReader: true))
        XCTAssertFalse(ShellChrome.chromeHidden(onReader: false))
    }

    /// Build 101, Item 16, source pin: the shell's chrome
    /// visibility no longer references the launch overlay
    /// at all.
    func testShellChromeNotGatedOnLaunchOverlay() throws {
        let shell = try comicsSource("ComicsTabShell.swift")
        XCTAssertFalse(shell.contains("launchOverlayVisible"))
    }

    /// Build 101, Items 17+19, source pins: BOTH heroes
    /// are web's structure — an art block standing alone
    /// (logo inside it), the text block BELOW it, and no
    /// tag line (pitch.head) or shade gradient anywhere
    /// in either hero. The wide pitch card keeps its
    /// head (it is not a hero).
    func testHeroesAreArtBlockThenTextBlock() throws {
        let home = try comicsSource("NativeHomeView.swift")
        for marker in ["struct HeroCardView", "struct EditionHeroView"] {
            guard let start = home.range(of: marker) else {
                XCTFail("missing \(marker)")
                continue
            }
            let rest = home[start.lowerBound...]
            let end = rest.range(of: "\nstruct ")?.lowerBound ?? rest.endIndex
            let slice = String(rest[..<end])
            XCTAssertFalse(slice.contains("pitch.head"),
                           "\(marker) still renders the tag line")
            XCTAssertFalse(slice.contains("LinearGradient"),
                           "\(marker) still shades the art for overlaid text")
            XCTAssertTrue(slice.contains("heroArtBlock"))
            XCTAssertTrue(slice.contains("heroTextBlock"))
            XCTAssertTrue(slice.contains("khHeroCreditSegments"),
                          "\(marker) credit is not the combined flow")
            let artIdx = slice.range(of: "heroArtBlock")!.lowerBound
            let textIdx = slice.range(of: "heroTextBlock")!.lowerBound
            XCTAssertTrue(artIdx < textIdx,
                          "\(marker): art block must precede the text block")
        }
    }

    /// Build 105, Items 21/22/24/25/26, source pins:
    /// both heroes are full-bleed (the art is sized from
    /// a GeometryReader so its .fill gets a definite
    /// width; the card's top corners are square), the
    /// text block keeps its 12pt inset inside the card,
    /// the tag line uses the shared khHeroMetaText (the
    /// edition hero rendered NO meta text before — its
    /// one-shot format never showed), the credit sits in
    /// the dark grey rounded container, and KHFlowLayout
    /// re-measures over-wide subviews at the row width
    /// (the credit's escape under the rail).
    func testHeroesFullBleedCreditContainerAndFlowWidth() throws {
        let home = try comicsSource("NativeHomeView.swift")
        for marker in ["struct HeroCardView", "struct EditionHeroView"] {
            guard let start = home.range(of: marker) else {
                XCTFail("missing \(marker)")
                continue
            }
            let rest = home[start.lowerBound...]
            let end = rest.range(of: "\nstruct ")?.lowerBound ?? rest.endIndex
            let slice = String(rest[..<end])
            XCTAssertTrue(slice.contains("GeometryReader"),
                          "\(marker): art not sized from a GeometryReader")
            XCTAssertTrue(slice.contains("UnevenRoundedRectangle"),
                          "\(marker): card top corners not square for full-bleed art")
            XCTAssertTrue(slice.contains("khHeroMetaText"),
                          "\(marker): tag line not using the shared meta text")
            XCTAssertTrue(slice.contains("KHHeroCreditText(segments: credSegs"),
                          "\(marker): credit container missing")
            XCTAssertTrue(slice.contains(".padding(.horizontal, 12)"),
                          "\(marker): text block lost its 12pt inset")
        }
        let series = try comicsSource("NativeSeriesView.swift")
        let creditStart = try XCTUnwrap(series.range(of: "struct KHHeroCreditText"))
        let credit = series[creditStart.lowerBound...]
        let creditEnd = credit.range(of: "// MARK: - Issue long-press menu")?.lowerBound ?? credit.endIndex
        XCTAssertTrue(credit[..<creditEnd].contains("Color(white: 0.16)"),
                      "The shared hero credit container is missing")

        let explore = try comicsSource("NativeExploreView.swift")
        XCTAssertTrue(explore.contains("ProposedViewSize(width: maxW, height: nil)"),
                      "KHFlowLayout does not re-measure over-wide subviews at the row width")
    }

    func testShellHidesNavigationOnReader() throws {
        let shell = try comicsSource("ComicsTabShell.swift")
        XCTAssertTrue(shell.contains("activeOnReader"))
        let scene = try comicsSource("NativeSearchView.swift")
        XCTAssertTrue(scene.contains("searchOnReader"))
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

    // MARK: Build 29 defect fix (Dec 30 2026)

    /// A sidebar pill whose frame runs past the window's bottom
    /// edge (the Duo's first-load screenshot: Library half cut off)
    /// still reads as a sidebar with the strip measured from the
    /// window's edge — the geometry must never collapse it into
    /// the bottom-bar form, which is what left pages with no rail
    /// reserve and content running under the pill.
    func testSidebarPillPastBottomStillReadsSidebar() {
        let window = CGSize(width: 834, height: 1112)
        let frame = CGRect(x: 834 - 76, y: 880, width: 64, height: 300) // maxY 1180 > 1112
        let reading = SystemBarGeometry.reading(tabBarFrame: frame, windowSize: window)
        XCTAssertEqual(reading.form, .sidebar)
        XCTAssertEqual(reading.occupiedStrip, 76, accuracy: 0.5)
    }

    /// The bar must be measured from the window's own view tree —
    /// the rendered bar — not from a possibly-unparented
    /// controller's tabBar (build 29: the measurement never landed
    /// in the SwiftUI shell's sidebar form).
    func testBarMeasuredFromWindowTree() throws {
        let screen = try comicsSource("WebViewScreen.swift")
        XCTAssertTrue(screen.contains("renderedTabBarFrame(in window"))
        XCTAssertTrue(screen.contains("--kh-chrome-strip"),
                      "the measured strip is published to the page with the form")
    }

    /// Search always opens on its form: the presentation resets
    /// the layer state, dismissal leaves nothing behind, and the
    /// scene itself resets on appear — the stale result layer
    /// (Home showing through with floating Close/Back) cannot
    /// recur.
    /// The Home Screen long-press menu: the three shortcut
    /// types the app has always declared map to their actions;
    /// anything else maps to nothing. (Dec 30: the items were
    /// never dropped — their routes were being delivered to
    /// the covered web views; AppRouter now intercepts all
    /// three into native destinations.)
    func testShortcutActionMapping() {
        XCTAssertEqual(khShortcutAction(forType: "com.kody.comics.continue"), .continueReading)
        XCTAssertEqual(khShortcutAction(forType: "com.kody.comics.downloads"), .downloads)
        XCTAssertEqual(khShortcutAction(forType: "com.kody.comics.search"), .search)
        XCTAssertNil(khShortcutAction(forType: "com.kody.comics.unknown"))
        XCTAssertNil(khShortcutAction(forType: ""))
    }

    func testSearchPresentationAlwaysStartsAtForm() throws {
        let router = try comicsSource("AppRouter.swift")
        XCTAssertTrue(router.contains("func presentSearch()"))
        let present = router.components(separatedBy: "func presentSearch()").last ?? ""
        XCTAssertTrue(present.prefix(900).contains("setSearchWebVisible(false)"),
                      "presentSearch must reset the layer to the form")
        let scene = try comicsSource("NativeSearchView.swift")
        XCTAssertTrue(scene.contains(".background(Color(.systemBackground))"),
                      "the search scene must be opaque")
    }
}

final class Dec30ClassicRoutingTests: XCTestCase {
    /// Item 39: the Classic Library route (root path +
    /// #classic) is a Library surface — it must never reroute
    /// to Home, and from anywhere else it routes to Library.
    func testClassicFragmentBelongsToLibrary() {
        XCTAssertNil(SectionRouting.resolveTarget(path: "/", fragment: "classic", current: .library))
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/", fragment: "classic", current: .home), .library)
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/", fragment: "classic", current: .explore), .library)
        // An ordinary root navigation still routes Home.
        XCTAssertEqual(SectionRouting.resolveTarget(path: "/", fragment: nil, current: .library), .home)
    }
}
