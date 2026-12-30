import SwiftUI

/// The four sections of the native tab shell, in the site's own order:
/// Home, Search, Explore, Library. Each tab hosts its own web view
/// (this phase keeps the web content; the chrome and routing are native).
/// Downloads is not a tab: it is a section of Library, reached through the
/// Downloads Quick Action (see tab(for:)).
enum AppTab: Hashable {
    case home
    case search
    case explore
    case library
    /// Sidebar-only destinations (build 22): Library sub-views with
    /// their own web views, declared in the system sidebar's Library
    /// section (TabSection) and kept out of the bottom tab bar by the
    /// standard sidebar-only visibility. In bottom-bar form they stay
    /// reachable exactly as before — as the Library page's own
    /// sub-tabs.
    case downloads
    case following
    case myList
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
        case .downloads: return .downloads
        case .following: return .following
        case .myList: return .myList
        }
    }

    static func fromDestination(_ destination: TabDestination) -> AppTab {
        switch destination {
        case .home: return .home
        case .search: return .search
        case .explore: return .explore
        case .library: return .library
        case .downloads: return .downloads
        case .following: return .following
        case .myList: return .myList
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
        didSet {
            refreshActiveCanGoBack()
            activeScrolledDown = scrolledDownByTab[selectedTab] ?? false
            applyActiveSystemBar()
        }
    }

    /// The tab selected at launch, after applying any cold-launch route.
    /// Only this tab's web view shows the native launch loading overlay.
    let launchTab: AppTab

    /// Whether the launch tab's native launch overlay is still up (cold
    /// launch only). The shell draws NO custom chrome while this is true:
    /// the overlay lives inside the launch tab's web view, underneath the
    /// shell's chrome layer, so in build 19 the nav pill floated over the
    /// loading screen (Noah, Dec 29 2026: "Expect no navigation to appear
    /// during loading screen"). Starts true — every process start is a
    /// cold launch into ComicsTabShell with the overlay up — and the
    /// launch tab's controller clears it from dismissLaunchOverlay(), the
    /// single funnel every dismissal path goes through (ready signal,
    /// 30-second fallback, load failure), at the moment the overlay begins
    /// its 0.45s fade, so the chrome fades in with the content reveal.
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
    private var chromeActions: [AppTab: (goBack: () -> Void, scrollToTop: () -> Void)] = [:]

    private init() {
        // A Quick Action or Spotlight tap that cold-launched the app was queued in
        // AppNavigationRouter before any UI existed. Take it now: the tab it targets
        // starts selected and uses the route as its first load (see takeInitialRoute).
        let launchRoute = AppNavigationRouter.shared.takePendingRoute()
        initialRoute = launchRoute
        let startTab = launchRoute.map { Self.tab(for: $0) } ?? .home
        launchTab = startTab
        selectedTab = startTab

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
    /// and opens the Library page at its Downloads section.
    static func tab(for route: AppNavigationRouter.PendingRoute) -> AppTab {
        switch route {
        case .relativeURL(let relativePath):
            if relativePath == AppNavigationRouter.ShortcutType.downloads.relativePath {
                return .library
            }
            if relativePath == AppNavigationRouter.ShortcutType.search.relativePath {
                return .search
            }
            return .home
        case .comicPath:
            return .home
        }
    }

    /// Select the route's tab and deliver the route to its web view,
    /// queueing it if that tab has not been created yet. Push taps go to
    /// the Home tab, where the pages they point at have always opened.
    func dispatch(_ route: AppTabRoute) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.dispatch(route) }
            return
        }
        let tab: AppTab
        switch route {
        case .navigation(let pendingRoute):
            tab = Self.tab(for: pendingRoute)
        case .push:
            tab = .home
        }
        selectedTab = tab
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
        selectedTab = tab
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

    // MARK: Custom chrome (landscape rail Back / Scroll to Top)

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

    // MARK: Search sheet lifecycle

    private var searchReopener: (() -> Void)?

    /// The Search tab's controller registers how to (re)open its search UI.
    func registerSearchReopener(_ reopen: @escaping () -> Void) {
        searchReopener = reopen
    }

    /// The Search tab's page reports that its search sheet was dismissed.
    /// Search is a transient overlay, not a place: selection returns to the
    /// Home tab, so the rail/bar highlight follows the content the user is
    /// actually looking at and the Search button is tappable again (its tab
    /// re-appears, which reopens the sheet). Reported by Noah on build 14:
    /// after dismissing Search, the Search icon stayed highlighted and
    /// tapping it did nothing, stranding him out of Search.
    func searchSheetDismissed(from tab: AppTab) {
        guard tab == .search, selectedTab == .search else { return }
        // Native Search: a dismissal inside the Search tab's web layer
        // pops back to the native search root instead of leaving the tab.
        if searchWebVisible {
            showNativeSearchRoot()
            return
        }
        selectedTab = .home
    }

    /// Tapping the Search button while the Search tab is already selected:
    /// selection doesn't change, so explicitly reopen the sheet (backstop
    /// for a dismissal the page didn't report).
    func reopenSearchOnActiveTab() {
        guard selectedTab == .search else { return }
        searchReopener?()
    }

    // MARK: Native Search (Search tab root)
    //
    // The Search tab's root is a native SwiftUI search screen; its web
    // view becomes a layer shown when a result opens. searchWebVisible
    // drives the layer and the Back affordance: while the layer is up,
    // Back is live even when the web view itself cannot go back (Back
    // then pops back to the native search root).
    @Published private(set) var searchWebVisible = false
    private var searchNativeOpener: (([String: Any], @escaping (Bool) -> Void) -> Void)?
    private var searchOfflineOpener: ((String) -> Bool)?
    private var searchRootShower: (() -> Void)?

    func setSearchWebVisible(_ visible: Bool) {
        if searchWebVisible != visible { searchWebVisible = visible }
        refreshActiveCanGoBack()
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

    func showNativeSearchRoot() {
        if let shower = searchRootShower {
            shower()
        } else {
            setSearchWebVisible(false)
        }
    }

    /// Open a result from the native search screen through the web
    /// hook (__khNativeOpen) in the Search tab's web view.
    func openFromNativeSearch(_ spec: [String: Any], completion: @escaping (Bool) -> Void) {
        guard let opener = searchNativeOpener else {
            completion(false)
            return
        }
        opener(spec, completion)
    }

    /// Present the native offline reader for a downloaded issue.
    /// Returns false when no presenter is registered.
    func openOfflineFromSearch(_ path: String) -> Bool {
        searchOfflineOpener?(path) ?? false
    }

    private func refreshActiveCanGoBack() {
        activeCanGoBack = (canGoBackByTab[selectedTab] ?? false)
            || (selectedTab == .search && searchWebVisible)
    }
}
