import SwiftUI
import UIKit

/// The shell's destinations. The tab bar holds exactly three tabs —
/// Home, Explore, Library (build 27, Noah: "The toolbar will have
/// Back and Search. The Tab Bar will have Home. Explore. Library.").
/// Search is not a tab: it is a toolbar item that presents the
/// native search scene, whose web view is a result layer hosted by
/// the scene, not by a tab. The .search case remains as that web
/// view's internal role (its routing exemption, its chrome and
/// opener registrations), never as a selectable tab. Downloads,
/// Following and My List are not destinations at all: they are the
/// Library page's own sub-tabs, reached inside the Library tab.
enum AppTab: Hashable {
    case home
    case search
    case explore
    case library
}

extension AppTab {
    /// The pure routing destination this tab represents
    /// (SectionRouting in ChromeGeometry.swift decides cross-section
    /// opens over these).
    var destination: TabDestination {
        switch self {
        case .home: return .home
        case .search: return .search
        case .explore: return .explore
        case .library: return .library
        }
    }

    static func fromDestination(_ destination: TabDestination) -> AppTab {
        switch destination {
        case .home: return .home
        case .search: return .search
        case .explore: return .explore
        case .library: return .library
        }
    }
}

/// A route delivered to one tab's web view by AppRouter.
enum AppTabRoute {
    /// A Quick Action or CoreSpotlight route from AppNavigationRouter.
    case navigation(AppNavigationRouter.PendingRoute)
    /// A push notification tap carrying a site-relative url.
    case push(String)
}

/// Shared routing model for the native tab shell.
///
/// AppRouter owns the two single-recipient hooks that used to point at the one
/// web view — AppNavigationRouter.onRoute and PushNotificationManager.openURL —
/// and fans routes out to the right tab: it selects the tab, then delivers the
/// route to that tab's web view controller, queueing it if the tab has not been
/// visited yet (SwiftUI creates each tab's controller on first selection).
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    @Published var selectedTab: AppTab {
        willSet {
            if newValue == .search && selectedTab != .search {
                tabBeforeSearch = selectedTab
            }
        }
        didSet {
            refreshActiveCanGoBack()
            activeScrolledDown = scrolledDownByTab[selectedTab] ?? false
            activeOnReader = onReaderByTab[selectedTab] ?? false
            applyActiveSystemBar()
        }
    }

    /// The tab selected at launch, after applying any cold-launch route.
    /// Only this tab's web view shows the native launch loading overlay.
    let launchTab: AppTab
    /// True when the cold launch targeted Search, Continue Reading
    /// or a comic, so an offline launch leaves it alone.
    private(set) var launchExemptFromOfflineRoute = false
    private var offlineLaunchHandled = false

    /// CB-144: opening the app with no internet goes straight to
    /// Library > Downloads. Only at launch, and only if the reader
    /// hasn't already moved somewhere.
    func routeOfflineLaunchIfNeeded(offline: Bool) {
        guard !offlineLaunchHandled else { return }
        offlineLaunchHandled = true
        guard khOfflineLaunchRoutesToDownloads(
            offline: offline, launchExempt: launchExemptFromOfflineRoute) else { return }
        guard selectedTab == .home else { return }
        requestLibraryDownloads()
    }

    /// Whether the launch tab's native launch overlay is still up (cold
    /// launch only). The overlay lives inside the launch tab's web view,
    /// underneath the native roots; this state tracks its fade for that
    /// web layer's own bookkeeping. Starts true — every process start is
    /// a cold launch into ComicsTabShell with the overlay up — and the
    /// launch tab's controller clears it from dismissLaunchOverlay(), the
    /// single funnel every dismissal path goes through (ready signal,
    /// 30-second fallback, load failure).
    ///
    /// Build 101: this no longer gates the shell's chrome. Builds
    /// 19–100 hid the tab bar and toolbar while it was true (build
    /// 19, Noah, Dec 29 2026: "Expect no navigation to appear during
    /// loading screen"), which made the navigation pop in only once
    /// the first page load landed — Noah, Dec 30 2026: "Navigation
    /// popped in late." The chrome is in the first frame now; only
    /// the reader route hides it (ShellChrome.chromeHidden).
    @Published private(set) var launchOverlayVisible = true

    func setLaunchOverlayVisible(_ visible: Bool) {
        if launchOverlayVisible != visible { launchOverlayVisible = visible }
    }

    /// Whether the selected tab's web view can go back. The standalone Back
    /// button shows itself from this; each tab's controller keeps its own
    /// value current via updateCanGoBack.
    @Published private(set) var activeCanGoBack = false

    /// Whether the selected tab's web view is scrolled well down its page.
    /// The shell's Scroll-to-Top pill shows itself from this; each tab's
    /// controller keeps its own value current via updateScrolledDown.
    @Published private(set) var activeScrolledDown = false

    /// Which form the SYSTEM chrome took (build 22: the real tab bar /
    /// sidebar — the shell no longer draws or decides the chrome).
    /// Each tab's controller reads the actual tab bar's rendered frame
    /// on every layout pass and reports it via updateSystemBar; the
    /// form published here is derived from that frame
    /// (SystemBarGeometry), so what each page is stamped with
    /// (kh-chrome-sidebar / kh-chrome-bottom, which the site's sheet
    /// insets key on) always describes the bar that is really on
    /// screen, in either pose — never a shell-side guess. (When the
    /// form described a guessed footprint instead, the search sheet
    /// inset for a rail that wasn't there — Dec 29, 2026, item 12.)
    enum ChromeForm {
        case sidebar
        case bottomBar
    }

    @Published private(set) var chromeForm: ChromeForm = .bottomBar

    /// The system tab bar's frame in window coordinates, as rendered
    /// for the active tab (build 22). The shell's one remaining
    /// floating element — the Back pill — positions itself from this
    /// frame, so it clusters with the real bar in every pose.
    @Published private(set) var chromeBarFrame: CGRect = .zero

    /// The active tab's bar reading (form + occupied strip + pill
    /// shape), derived from chromeBarFrame by SystemBarGeometry.
    @Published private(set) var systemBarReading: SystemBarGeometry.Reading?

    private var systemBarFrameByTab: [AppTab: CGRect] = [:]
    private var systemBarWindowByTab: [AppTab: CGSize] = [:]

    /// A tab's controller reports the real tab bar's frame (window
    /// coordinates) and the window size on every layout pass.
    func updateSystemBar(frame: CGRect, windowSize: CGSize, for tab: AppTab) {
        systemBarFrameByTab[tab] = frame
        systemBarWindowByTab[tab] = windowSize
        if tab == selectedTab { applyActiveSystemBar() }
    }

    private func applyActiveSystemBar() {
        guard let frame = systemBarFrameByTab[selectedTab],
              let windowSize = systemBarWindowByTab[selectedTab] else { return }
        // An empty frame means "the bar is not laid out right now"
        // (first layout, or hidden behind the launch overlay /
        // reader) — never let it stomp a reading the pages are
        // already stamped with back to the bottom-bar default.
        if frame.isEmpty && systemBarReading != nil { return }
        let reading = SystemBarGeometry.reading(tabBarFrame: frame, windowSize: windowSize)
        if systemBarReading != reading { systemBarReading = reading }
        if chromeBarFrame != frame { chromeBarFrame = frame }
        let form: ChromeForm = reading.form == .sidebar ? .sidebar : .bottomBar
        if chromeForm != form { chromeForm = form }
    }

    private var handlers: [AppTab: (AppTabRoute) -> Void] = [:]
    private var queuedRoutes: [AppTab: [AppTabRoute]] = [:]
    private var initialRoute: AppNavigationRouter.PendingRoute?
    private var canGoBackByTab: [AppTab: Bool] = [:]
    private var scrolledDownByTab: [AppTab: Bool] = [:]
    private var onReaderByTab: [AppTab: Bool] = [:]

    /// Whether the selected tab's web view is on the reader route
    /// (/read). While it is, the shell hides ALL navigation — tab
    /// bar, sidebar, toolbar — and the reader gets the full screen
    /// (ShellChrome.chromeHidden). The reader page's own header and
    /// controls are the page's UI and stay, including its exit.
    @Published private(set) var activeOnReader = false

    /// Whether the search scene's web view is on the reader route —
    /// the scene's toolbar (Back/Close) hides then too.
    @Published private(set) var searchOnReader = false

    // MARK: Home Screen Quick Actions (Dec 30 2026)
    //
    // The long-press menu's items (Continue Reading / Downloads
    // / Search) were declared all along, but their routes were
    // delivered to the tabs' WEB views — which sit under the
    // native roots, so Continue Reading and Downloads navigated
    // invisibly (Search survived: dispatch intercepts it). The
    // native destinations are token bumps the native roots
    // observe: Downloads selects the Library tab and switches
    // the native Library to its Downloads section; Continue
    // Reading selects Home and asks the native Home to open
    // its top Continue Reading item.

    @Published private(set) var downloadsShortcutToken = 0
    @Published private(set) var continueShortcutToken = 0

    func requestLibraryDownloads() {
        selectTab(.library)
        showNativeLibraryRoot()
        downloadsShortcutToken += 1
    }

    func requestContinueReading() {
        selectTab(.home)
        showNativeHomeRoot()
        continueShortcutToken += 1
    }

    /// A destination's web view reports whether it is on the reader
    /// route whenever its URL changes.
    func updateOnReader(_ onReader: Bool, for tab: AppTab) {
        onReaderByTab[tab] = onReader
        if tab == selectedTab, activeOnReader != onReader { activeOnReader = onReader }
        if tab == .search, searchOnReader != onReader { searchOnReader = onReader }
    }
    private var chromeActions: [AppTab: (goBack: () -> Void, scrollToTop: () -> Void)] = [:]

    private init() {
        // A Quick Action or Spotlight tap that cold-launched the app was queued in
        // AppNavigationRouter before any UI existed. Take it now: the tab it targets
        // starts selected and uses the route as its first load (see takeInitialRoute).
        let launchRoute = AppNavigationRouter.shared.takePendingRoute()
        let startTab = launchRoute.map { Self.tab(for: $0) } ?? .home
        launchTab = startTab
        selectedTab = startTab
        // A cold-launch Continue Reading / Downloads Quick Action
        // targets the NATIVE roots, not a web first load: keep it
        // out of initialRoute and replay it as a token request
        // once the UI is up (the native roots also check the
        // tokens on appear, so an early bump is never lost).
        var launchShortcut: KHShortcutAction? = nil
        if case .relativeURL(let rel) = launchRoute {
            if rel == AppNavigationRouter.ShortcutType.downloads.relativePath {
                launchShortcut = .downloads
            } else if rel == AppNavigationRouter.ShortcutType.continueReading.relativePath {
                launchShortcut = .continueReading
            }
        }
        initialRoute = launchShortcut == nil ? launchRoute : nil
        // Offline launch (web launchExempt): a launch that targets
        // Search, Continue Reading or a specific comic keeps its
        // destination instead of going to Downloads.
        if launchRoute != nil { launchExemptFromOfflineRoute = true }
        if let launchShortcut {
            DispatchQueue.main.async { [weak self] in
                switch launchShortcut {
                case .downloads: self?.requestLibraryDownloads()
                case .continueReading: self?.requestContinueReading()
                case .search: break
                }
            }
        }

        AppNavigationRouter.shared.onRoute = { [weak self] route in
            self?.dispatch(.navigation(route))
        }
        PushNotificationManager.shared.openURL = { [weak self] raw in
            self?.dispatch(.push(raw))
        }
    }

    /// Which tab a router route belongs to. Spotlight comic taps go to Home,
    /// where the reader has always opened. The Downloads Quick Action belongs
    /// to the Library tab: its route (library#downloads) is delivered there
    /// and opens the Library page at its Downloads section. The Search
    /// Quick Action maps to Home only for launch-tab purposes — dispatch
    /// intercepts it and presents the search scene instead of delivering
    /// it to a tab (there is no Search tab anymore).
    static func tab(for route: AppNavigationRouter.PendingRoute) -> AppTab {
        switch route {
        case .relativeURL(let relativePath):
            if relativePath == AppNavigationRouter.ShortcutType.downloads.relativePath {
                return .library
            }
            return .home
        case .comicPath:
            return .home
        }
    }

    /// Select a tab — the ONLY way programmatic selection changes.
    /// Selecting the already-selected tab is a complete no-op, and
    /// selection itself never loads or reloads anything: each tab's
    /// web view controller is created once and retained for the
    /// app's lifetime (see obtainWebController), so switching tabs
    /// and coming back restores the page exactly as it was left —
    /// scroll position, loaded images, page state (build 27, Noah:
    /// "When I tap home don't reload anything").
    func selectTab(_ tab: AppTab) {
        guard selectedTab != tab else { return }
        selectedTab = tab
    }

    /// Item N: the "Released: Dec 2026" label links to
    /// that year in Explore → Years. Uses the same
    /// kh.gsYear hand-off the global search uses, plus a
    /// kh.gsTab request the Explore root consumes.
    func openExploreYear(_ year: Int) {
        UserDefaults.standard.set(year, forKey: "kh.gsYear")
        UserDefaults.standard.set("Years", forKey: "kh.gsTab")
        selectTab(.explore)
    }

    /// Select the route's tab and deliver the route to its web view,
    /// queueing it if that tab has not been created yet. Push taps go to
    /// the Home tab, where the pages they point at have always opened.
    /// The Search Quick Action is the one exception: it presents the
    /// native search scene and is delivered nowhere.
    func dispatch(_ route: AppTabRoute) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.dispatch(route) }
            return
        }
        if case .navigation(.relativeURL(let rel)) = route {
            if rel == AppNavigationRouter.ShortcutType.search.relativePath {
                presentSearch()
                return
            }
            if rel == AppNavigationRouter.ShortcutType.downloads.relativePath {
                requestLibraryDownloads()
                return
            }
            if rel == AppNavigationRouter.ShortcutType.continueReading.relativePath {
                requestContinueReading()
                return
            }
        }
        let tab: AppTab
        switch route {
        case .navigation(let pendingRoute):
            tab = Self.tab(for: pendingRoute)
        case .push:
            tab = .home
        }
        selectTab(tab)
        if let handler = handlers[tab] {
            handler(route)
        } else {
            queuedRoutes[tab, default: []].append(route)
        }
    }

    /// Open a site-relative URL in a SPECIFIC tab (build 22): the
    /// cross-section rerouting entry point. When a link inside one
    /// tab's web view opens another section (SectionRouting decides),
    /// the web view cancels its in-place load and the open is
    /// delivered here instead — the target tab is selected and its
    /// web view receives the URL as a route, exactly like a Quick
    /// Action route, so the system bar's selection always matches
    /// the content on screen.
    func openInTab(_ tab: AppTab, relativeURL: String) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.openInTab(tab, relativeURL: relativeURL) }
            return
        }
        selectTab(tab)
        let route = AppTabRoute.navigation(.relativeURL(relativeURL))
        if let handler = handlers[tab] {
            handler(route)
        } else {
            queuedRoutes[tab, default: []].append(route)
        }
    }

    /// The cold-launch route aimed at `tab`, if any. Called by the tab's web view
    /// controller as it loads, so the route becomes its first page instead of the
    /// tab's start page. Consumed on first ask.
    func takeInitialRoute(for tab: AppTab) -> AppNavigationRouter.PendingRoute? {
        guard let route = initialRoute, Self.tab(for: route) == tab else { return nil }
        initialRoute = nil
        return route
    }

    // MARK: Retained web view controllers (build 27)

    private var webControllers: [AppTab: ComicsWebViewController] = [:]

    /// Each destination's web view controller, created exactly once
    /// and retained for the app's lifetime. The shell's representable
    /// asks here instead of constructing, so a tab's WKWebView can
    /// never be recreated — and therefore never reloaded — by view
    /// identity churn in the shell: leaving a tab and coming back
    /// shows the same web view, exactly as it was left.
    func reloadRetainedWebViews() {
        for controller in webControllers.values {
            controller.reloadForAdmin()
        }
    }

    func obtainWebController(for tab: AppTab) -> ComicsWebViewController {
        if let existing = webControllers[tab] { return existing }
        let controller = ComicsWebViewController()
        controller.appTab = tab
        webControllers[tab] = controller
        return controller
    }

    /// Register a tab's web view controller as the handler for its routes.
    /// Any routes queued while the tab did not exist yet are delivered now.
    func register(tab: AppTab, handler: @escaping (AppTabRoute) -> Void) {
        handlers[tab] = handler
        let pending = queuedRoutes[tab] ?? []
        queuedRoutes[tab] = nil
        for route in pending {
            handler(route)
        }
    }

    // MARK: Toolbar actions (Back / Scroll to Top)

    /// Register a tab's Back and Scroll-to-Top actions with the shell chrome,
    /// along with the web view's current canGoBack.
    func registerChrome(tab: AppTab, canGoBack: Bool, goBack: @escaping () -> Void, scrollToTop: @escaping () -> Void) {
        chromeActions[tab] = (goBack: goBack, scrollToTop: scrollToTop)
        updateCanGoBack(canGoBack, for: tab)
    }

    /// A tab's web view reports its canGoBack whenever it changes.
    func updateCanGoBack(_ value: Bool, for tab: AppTab) {
        canGoBackByTab[tab] = value
        if tab == selectedTab { refreshActiveCanGoBack() }
        if tab == .search, searchCanGoBack != value { searchCanGoBack = value }
    }

    /// A tab's web view reports whether it is scrolled well down whenever
    /// that crosses the shell's threshold (the controller throttles it to
    /// threshold crossings, so this is not called per scroll tick).
    func updateScrolledDown(_ value: Bool, for tab: AppTab) {
        scrolledDownByTab[tab] = value
        if tab == selectedTab { activeScrolledDown = value }
    }

    /// The rail's Back button: go back in the selected tab's web view.
    func goBackOnActiveTab() {
        chromeActions[selectedTab]?.goBack()
    }

    /// The rail's Scroll-to-Top button: scroll the selected tab's web view.
    func scrollToTopOnActiveTab() {
        chromeActions[selectedTab]?.scrollToTop()
    }

    // MARK: Native Search scene (build 27)
    //
    // Search is a toolbar item, not a tab: the tabs' toolbar Search
    // button (and the Search Quick Action, intercepted in dispatch)
    // presents the native search scene as a full-screen cover. The
    // scene pairs the native search form with the search web view as
    // a result layer: searchWebVisible says which of the two is
    // showing. The scene's own toolbar carries Back (live while the
    // result layer is up) and Close, so the scene is always
    // escapable — the build 26 trap (keyboard up, no bar reachable,
    // tap-outside dead) cannot recur: the form dismisses its
    // keyboard on any blank tap, and Close sits in the toolbar
    // above the keyboard's reach problem entirely.

    /// Whether the native search scene is presented.
    @Published var searchPresented = false

    /// Bottom navigation (open Duo / wide): Home, Search, Explore,
    /// Library. The closed Duo's side rail keeps its three tabs and
    /// its separate round Search button (Noah, Jan 1 2027).
    @Published private(set) var bottomSearchNavigation: Bool? = nil
    private var tabBeforeSearch: AppTab = .home
    private var transferCoverToSearchTab = false
    private var preservedSearchWeb = false
    private var preserveSearchOnAppear = false

    var searchIsNavigationTab: Bool {
        if let known = bottomSearchNavigation { return known }
        if let window = KHSearchNavigation.currentWindow() {
            return KHSearchNavigation.usesBottomNavigation(window, previous: nil) ?? false
        }
        return false
    }

    func updateSearchNavigation(_ enabled: Bool) {
        let previous = searchIsNavigationTab
        guard bottomSearchNavigation != enabled else { return }
        bottomSearchNavigation = enabled
        guard previous != enabled else { return }

        if !enabled && selectedTab == .search {
            // Folding closed: keep the current search visible in the
            // rail layout's existing full-screen Search scene.
            preserveSearchOnAppear = true
            preservedSearchWeb = searchWebVisible
            selectedTab = tabBeforeSearch
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.searchIsNavigationTab {
                    self.selectedTab = .search
                } else {
                    self.searchPresented = true
                }
            }
        } else if enabled && searchPresented {
            transferCoverToSearchTab = true
            preservedSearchWeb = searchWebVisible
            searchPresented = false
        }
    }

    func searchCoverDismissed() {
        guard transferCoverToSearchTab else { return }
        transferCoverToSearchTab = false
        preserveSearchOnAppear = true
        if searchIsNavigationTab {
            selectedTab = .search
        } else {
            searchPresented = true
        }
    }

    /// Whether the scene is showing its web result layer (true) or
    /// the native search form (false).
    @Published private(set) var searchWebVisible = false

    /// Whether the search web view can go back — drives the scene
    /// toolbar's Back item alongside searchWebVisible.
    @Published private(set) var searchCanGoBack = false

    private var searchNativeOpener: (([String: Any], @escaping (Bool) -> Void) -> Void)?
    private var searchOfflineOpener: ((String) -> Bool)?
    private var searchRootShower: (() -> Void)?

    func presentSearch() {
        // Every presentation starts at the native form (build 29
        // defect fix, Dec 30 2026): the layer state used to survive
        // across presentations, so reopening Search after a result
        // had been opened landed on the stale result layer — the
        // search web view sitting on its start page (Home) with the
        // scene's toolbar floating over it: "Search is up but isn't
        // shown." The form is the scene's root; a presentation
        // always begins there.
        setSearchWebVisible(false)
        preserveSearchOnAppear = false
        if searchIsNavigationTab {
            if searchPresented { searchPresented = false }
            selectTab(.search)
            return
        }
        if !searchPresented { searchPresented = true }
    }

    func dismissSearch() {
        preserveSearchOnAppear = false
        if searchPresented {
            searchPresented = false
        } else if selectedTab == .search {
            selectedTab = tabBeforeSearch
        }
        // Leave no layer state behind for the next presentation.
        setSearchWebVisible(false)
    }

    func searchSceneAppeared() {
        if preserveSearchOnAppear {
            preserveSearchOnAppear = false
            setSearchWebVisible(preservedSearchWeb)
        } else {
            setSearchWebVisible(false)
        }
    }

    func setSearchWebVisible(_ visible: Bool) {
        if searchWebVisible != visible { searchWebVisible = visible }
    }

    func registerSearchNativeOpener(_ opener: @escaping ([String: Any], @escaping (Bool) -> Void) -> Void) {
        searchNativeOpener = opener
    }

    func registerSearchOfflineOpener(_ opener: @escaping (String) -> Bool) {
        searchOfflineOpener = opener
    }

    func registerSearchRootShower(_ shower: @escaping () -> Void) {
        searchRootShower = shower
    }

    /// Pop the search scene back to its native form (the result
    /// layer's Back chain ends here).
    func showNativeSearchRoot() {
        if let shower = searchRootShower {
            shower()
        } else {
            setSearchWebVisible(false)
        }
    }

    /// The search scene toolbar's Back: the search web view's own
    /// registered back chain (web history first, then the native
    /// form).
    func goBackOnSearch() {
        chromeActions[.search]?.goBack()
    }

    /// A page inside a web view reports that the site's own search
    /// sheet was dismissed. Inside the search scene's result layer
    /// that pops back to the native form; anywhere else it changes
    /// nothing — Search is a toolbar item now, always tappable, so
    /// no selection repair is needed (the build 14 stranding this
    /// once fixed cannot recur).
    func searchSheetDismissed(from tab: AppTab) {
        if tab == .search, searchWebVisible {
            showNativeSearchRoot()
            return
        }
        // Same rule on the Home tab's result layer (Phase 1): when
        // the site's own search sheet closes there, the layer's
        // business is done — return to the native Home root.
        if tab == .home, homeWebVisible {
            showNativeHomeRoot()
            return
        }
        if tab == .library, libraryWebVisible {
            showNativeLibraryRoot()
            return
        }
        if tab == .explore, exploreWebVisible {
            showNativeExploreRoot()
        }
    }

    /// Open a result from the native search form through the web
    /// hook (__khNativeOpen) in the search scene's web view.
    func openFromNativeSearch(_ spec: [String: Any], completion: @escaping (Bool) -> Void) {
        // Native presenters get first refusal, exactly as on the
        // Home surface.
        if nativeFirstRefusal(spec) {
            completion(true)
            return
        }
        guard let opener = searchNativeOpener else {
            completion(false)
            return
        }
        opener(spec, completion)
    }

    /// First refusal for every native surface: when a registered
    /// presenter owns the spec's kind (series, issue, event,
    /// creator, character/topic shelf), it presents and the open
    /// is handled — the web hook never sees it.
    func nativeFirstRefusal(_ spec: [String: Any]) -> Bool {
        guard let kind = spec["kind"] as? String else { return false }
        switch kind {
        case "series":
            if let dir = spec["dir"] as? String,
               let presenter = nativeSeriesPresenter {
                return presenter(dir)
            }
        case "issue":
            if let path = spec["path"] as? String,
               let presenter = nativeIssuePresenter {
                return presenter(path)
            }
        case "event":
            if let id = spec["id"] as? String,
               let presenter = nativeEventPresenter {
                return presenter(id)
            }
        case "creator", "creatorAny":
            if let name = spec["name"] as? String,
               let presenter = nativeCreatorPresenter {
                return presenter(name)
            }
        case "char":
            if let name = spec["name"] as? String,
               let rx = spec["rx"] as? String {
                return presentShelfModal(name: name, rx: rx, kind: "char")
            }
        case "topic":
            if let name = spec["name"] as? String,
               let rx = spec["rx"] as? String,
               let presenter = nativeShelfPresenter {
                return presenter(name, rx)
            }
        default:
            break
        }
        return false
    }

    /// Present the native offline reader for a downloaded issue.
    /// Returns false when no presenter is registered.
    func openOfflineFromSearch(_ path: String) -> Bool {
        searchOfflineOpener?(path) ?? false
    }

    private func refreshActiveCanGoBack() {
        // While a native tab root covers its tab's web view, the
        // web view's history is not the user's Back story — the
        // native root has nowhere to go back to, so Back hides.
        if selectedTab == .home && !homeWebVisible {
            activeCanGoBack = false
            return
        }
        if selectedTab == .library && !libraryWebVisible {
            activeCanGoBack = false
            return
        }
        if selectedTab == .explore && !exploreWebVisible {
            activeCanGoBack = false
            return
        }
        // Item 39: while a tab's WEB layer is showing, Back is
        // ALWAYS available — the back chain falls through the
        // web view's history to the native root, so there is
        // always a way back to native. Hiding Back whenever the
        // web view happened to have no history (e.g. the
        // Classic Library, a fresh full-page load) trapped the
        // user in the web layer with no exit at all.
        activeCanGoBack = true
    }

    // MARK: Native Home (Phase 1, Dec 30 2026)
    //
    // The Home tab pairs its retained web view (the result layer —
    // pages not yet native open there through __khNativeOpen) with
    // the native Home surface, exactly the Search scene's pattern:
    // homeWebVisible says which of the two is showing. The web
    // view's Back chain ends at the native root (wired in the Home
    // web view's controller, like Search).

    /// Whether the Home tab is showing its web result layer (true)
    /// or the native Home surface (false).
    @Published private(set) var homeWebVisible = false

    private var homeNativeOpener: (([String: Any], @escaping (Bool) -> Void) -> Void)?
    private var homeOfflineOpener: ((String) -> Bool)?
    private var homeRootShower: (() -> Void)?

    func setHomeWebVisible(_ visible: Bool) {
        if homeWebVisible != visible {
            homeWebVisible = visible
            refreshActiveCanGoBack()
        }
    }

    func registerHomeNativeOpener(_ opener: @escaping ([String: Any], @escaping (Bool) -> Void) -> Void) {
        homeNativeOpener = opener
    }

    func registerHomeOfflineOpener(_ opener: @escaping (String) -> Bool) {
        homeOfflineOpener = opener
    }

    func registerHomeRootShower(_ shower: @escaping () -> Void) {
        homeRootShower = shower
    }

    /// Pop the Home tab back to its native root (the result layer's
    /// Back chain ends here).
    func showNativeHomeRoot() {
        if let shower = homeRootShower {
            shower()
        } else {
            setHomeWebVisible(false)
        }
    }

    /// The Home toolbar's Back while the web layer is up: the Home
    /// web view's registered back chain (web history first, then
    /// the native root).
    func goBackOnHome() {
        chromeActions[.home]?.goBack()
    }

    /// Open a result from the native Home surface through the web
    /// hook (__khNativeOpen) in the Home tab's web view. Native
    /// presenters (Phase 2 series pages, Phase 3 reader) get first
    /// refusal for the kinds they own.
    func openFromNativeHome(_ spec: [String: Any], completion: @escaping (Bool) -> Void) {
        if nativeFirstRefusal(spec) {
            completion(true)
            return
        }
        guard let opener = homeNativeOpener else {
            completion(false)
            return
        }
        opener(spec, completion)
    }

    /// Present the native offline reader for a downloaded issue
    /// from the Home surface. Returns false when no presenter is
    /// registered (the caller falls back to the web layer).
    func openOfflineFromHome(_ path: String) -> Bool {
        homeOfflineOpener?(path) ?? false
    }

    // MARK: Native Library (Phase 4, Dec 30 2026)
    //
    // The Library tab pairs its retained web view (result layer)
    // with the native Library surface, the Home pattern exactly.

    /// Whether the Library tab is showing its web result layer
    /// (true) or the native Library surface (false).
    @Published private(set) var libraryWebVisible = false

    private var libraryNativeOpener: (([String: Any], @escaping (Bool) -> Void) -> Void)?
    private var libraryOfflineOpener: ((String) -> Bool)?
    private var libraryRootShower: (() -> Void)?

    /// Item 39: the native Library's "Go to Classic Library"
    /// button — show the Library tab's web layer AND take it
    /// straight to the classic page (the root path with the
    /// #classic fragment), instead of landing on the web
    /// Library page to tap the same link a second time.
    func openClassicLibrary() {
        setLibraryWebVisible(true)
        openInTab(.library, relativeURL: "#classic")
    }

    /// Guest "Sign in with Kody" on the native Library: the same
    /// login URL the web Library's guest bar uses
    /// (/-/auth/login?app=comics&return_to=…), opened in the
    /// Library tab's web layer, which keeps the Kody sign-in flow
    /// in-app and returns to the Library afterwards.
    func openKodySignIn() {
        setLibraryWebVisible(true)
        let ret = "/library".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "/library"
        openInTab(.library, relativeURL: "/-/auth/login?app=comics&return_to=\(ret)")
    }

    func setLibraryWebVisible(_ visible: Bool) {
        if libraryWebVisible != visible {
            libraryWebVisible = visible
            refreshActiveCanGoBack()
        }
    }

    func registerLibraryNativeOpener(_ opener: @escaping ([String: Any], @escaping (Bool) -> Void) -> Void) {
        libraryNativeOpener = opener
    }

    func registerLibraryOfflineOpener(_ opener: @escaping (String) -> Bool) {
        libraryOfflineOpener = opener
    }

    func registerLibraryRootShower(_ shower: @escaping () -> Void) {
        libraryRootShower = shower
    }

    func showNativeLibraryRoot() {
        if let shower = libraryRootShower {
            shower()
        } else {
            setLibraryWebVisible(false)
        }
    }

    /// Open a result from the native Library through the web hook
    /// in the Library tab's web view, with native presenters
    /// getting first refusal exactly as on Home/Search.
    func openFromNativeLibrary(_ spec: [String: Any], completion: @escaping (Bool) -> Void) {
        if nativeFirstRefusal(spec) {
            completion(true)
            return
        }
        guard let opener = libraryNativeOpener else {
            completion(false)
            return
        }
        opener(spec, completion)
    }

    /// Present the native offline reader for a downloaded issue
    /// from the Library surface.
    func openOfflineFromLibrary(_ path: String) -> Bool {
        libraryOfflineOpener?(path) ?? false
    }

    // MARK: Native Explore (Phase 5, Dec 30 2026)
    //
    // The Explore tab pairs its retained web view (result layer)
    // with the native Explore surface, the Home/Library pattern.

    /// Whether the Explore tab is showing its web result layer
    /// (true) or the native Explore surface (false).
    @Published private(set) var exploreWebVisible = false

    private var exploreNativeOpener: (([String: Any], @escaping (Bool) -> Void) -> Void)?
    private var exploreOfflineOpener: ((String) -> Bool)?
    private var exploreRootShower: (() -> Void)?

    func setExploreWebVisible(_ visible: Bool) {
        if exploreWebVisible != visible {
            exploreWebVisible = visible
            refreshActiveCanGoBack()
        }
    }

    func registerExploreNativeOpener(_ opener: @escaping ([String: Any], @escaping (Bool) -> Void) -> Void) {
        exploreNativeOpener = opener
    }

    func registerExploreOfflineOpener(_ opener: @escaping (String) -> Bool) {
        exploreOfflineOpener = opener
    }

    func registerExploreRootShower(_ shower: @escaping () -> Void) {
        exploreRootShower = shower
    }

    func showNativeExploreRoot() {
        if let shower = exploreRootShower {
            shower()
        } else {
            setExploreWebVisible(false)
        }
    }

    /// Open a result from the native Explore through the web hook
    /// in the Explore tab's web view, native presenters first.
    func openFromNativeExplore(_ spec: [String: Any], completion: @escaping (Bool) -> Void) {
        if nativeFirstRefusal(spec) {
            completion(true)
            return
        }
        guard let opener = exploreNativeOpener else {
            completion(false)
            return
        }
        opener(spec, completion)
    }

    /// Present the native offline reader for a downloaded issue
    /// from the Explore surface.
    func openOfflineFromExplore(_ path: String) -> Bool {
        exploreOfflineOpener?(path) ?? false
    }

    // MARK: Native surface presenters (Phases 2-3)
    //
    // Later phases register first-refusal presenters for series and
    // issue opens; every native surface's open call funnels through
    // openFromNativeHome / openFromNativeSearch-style hooks, so a
    // kind goes native the moment its presenter registers, with no
    // call-site changes.

    private var nativeSeriesPresenter: ((String) -> Bool)?
    private var nativeIssuePresenter: ((String) -> Bool)?
    private var nativeEventPresenter: ((String) -> Bool)?
    private var nativeCreatorPresenter: ((String) -> Bool)?
    private var nativeShelfPresenter: ((String, String) -> Bool)?

    func registerNativeSeriesPresenter(_ presenter: @escaping (String) -> Bool) {
        nativeSeriesPresenter = presenter
    }

    func registerNativeIssuePresenter(_ presenter: @escaping (String) -> Bool) {
        nativeIssuePresenter = presenter
    }

    func registerNativeEventPresenter(_ presenter: @escaping (String) -> Bool) {
        nativeEventPresenter = presenter
    }

    func registerNativeCreatorPresenter(_ presenter: @escaping (String) -> Bool) {
        nativeCreatorPresenter = presenter
    }

    func registerNativeShelfPresenter(_ presenter: @escaping (String, String) -> Bool) {
        nativeShelfPresenter = presenter
    }

    /// Open a series natively if a presenter is registered.
    func presentNativeSeries(_ dir: String) -> Bool {
        nativeSeriesPresenter?(dir) ?? false
    }

    /// Open an issue natively if a presenter is registered.
    func presentNativeIssue(_ path: String) -> Bool {
        nativeIssuePresenter?(path) ?? false
    }

    /// Open an event page natively if a presenter is registered.
    func presentNativeEvent(_ id: String) -> Bool {
        nativeEventPresenter?(id) ?? false
    }

    /// Open a creator page natively if a presenter is registered.
    /// Section a creator page should open on: "writer", "artist",
    /// or "covers". Nil opens at the top. Sections are never reordered.
    var creatorEntrySection: String? = nil

    func presentNativeCreator(_ name: String, section: String? = nil) -> Bool {
        creatorEntrySection = section
        return nativeCreatorPresenter?(name) ?? false
    }

    /// Open a character/topic shelf natively if registered.
    func presentNativeShelf(name: String, rx: String) -> Bool {
        nativeShelfPresenter?(name, rx) ?? false
    }

    // MARK: Modal native surfaces (Phase 2+)
    //
    // Series pages (and later native surfaces) present as a
    // full-screen modal hosting their own NavigationStack — the
    // standard pattern for a self-contained drill-in flow reached
    // from several different hosts (Home, Search, Library,
    // Explore). Inside the stack, issue pages are ordinary pushes
    // (Noah's pending pinned-vs-separate question: the Apple
    // default — a separate pushed issue view — is what ships).

    /// The topmost presented view controller in the key window.
    func khTopViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        let key = windows.first { $0.isKeyWindow } ?? windows.first
        var top = key?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    private var presentersInstalled = false

    /// Register the modal presenters for the surfaces that exist.
    /// Idempotent; called by the shell when it appears.
    func installNativePresenters() {
        guard !presentersInstalled else { return }
        presentersInstalled = true
        registerNativeSeriesPresenter { [weak self] dir in
            self?.presentSeriesModal(dir) ?? false
        }
        registerNativeIssuePresenter { path in
            KHOnlineReader.present(path: path)
        }
        registerNativeEventPresenter { [weak self] id in
            self?.presentEventModal(id) ?? false
        }
        registerNativeCreatorPresenter { [weak self] name in
            self?.presentCreatorModal(name) ?? false
        }
        registerNativeShelfPresenter { [weak self] name, rx in
            self?.presentShelfModal(name: name, rx: rx) ?? false
        }
    }

    /// Present the native event page (Phase 5).
    @discardableResult
    func presentEventModal(_ id: String) -> Bool {
        guard let top = khTopViewController() else { return false }
        var host: UIHostingController<NativeEventRootView>!
        host = UIHostingController(rootView: NativeEventRootView(id: id) {
            host.dismiss(animated: true)
        })
        host.modalPresentationStyle = .fullScreen
        top.present(host, animated: true)
        return true
    }

    /// Present the native creator/artist page (Phase 5).
    @discardableResult
    func presentCreatorModal(_ name: String) -> Bool {
        guard let top = khTopViewController() else { return false }
        var host: UIHostingController<NativeCreatorRootView>!
        host = UIHostingController(rootView: NativeCreatorRootView(name: name) {
            host.dismiss(animated: true)
        })
        host.modalPresentationStyle = .fullScreen
        top.present(host, animated: true)
        return true
    }

    /// Present a character/topic shelf page (Phase 5).
    @discardableResult
    func presentShelfModal(name: String, rx: String, kind: String = "topic") -> Bool {
        guard let top = khTopViewController() else { return false }
        var host: UIHostingController<NativeShelfRootView>!
        host = UIHostingController(rootView: NativeShelfRootView(name: name, rx: rx, kind: kind) {
            host.dismiss(animated: true)
        })
        host.modalPresentationStyle = .fullScreen
        top.present(host, animated: true)
        return true
    }

    /// Present the native series page for a directory. Returns
    /// false only when there is no window to present from.
    @discardableResult
    func presentSeriesModal(_ dir: String) -> Bool {
        guard let top = khTopViewController() else { return false }
        var host: UIHostingController<NativeSeriesRootView>!
        host = UIHostingController(rootView: NativeSeriesRootView(dir: dir) {
            host.dismiss(animated: true)
        })
        host.modalPresentationStyle = .fullScreen
        top.present(host, animated: true)
        return true
    }
}
