import SwiftUI
import UIKit

/// The app's shell (build 27). Noah's structure, in his words:
/// "The toolbar will have Back and Search. The Tab Bar will have
/// Home. Explore. Library." — and "all these buttons will be iOS
/// native nothing custom."
///
/// - TAB BAR: exactly three tabs — Home, Explore, Library — the
///   genuine system tab bar / sidebar (SwiftUI TabView, iOS 18 Tab
///   API, .sidebarAdaptable, declared at the window-group root with
///   no container wrappers, per Apple's iPhone Duo guidance: the
///   system owns placement — side presentation on the outer display
///   and in landscape, horizontal bars on the inner display in
///   portrait). There are NO sidebar-only items and no fourth tab:
///   Downloads, Following and My List are the Library page's own
///   sub-tabs, reached inside the Library tab, and Search is not a
///   tab at all. (Build 26's sidebar-only section is gone — Noah:
///   "I didn't say to add an overflow to the nav.")
/// - TOOLBAR: each tab's content sits in a NavigationStack whose
///   toolbar carries the shell's two action items, both genuine
///   system toolbar items — Back (leading, shown only when the
///   active tab's web view can go back) and Search (trailing,
///   always). On the Duo the system moves toolbars to the side,
///   so Back and Search sit up near the top of the side cluster,
///   separate from the navigation group, exactly as the HIG's
///   vertical-controls layout prescribes; on a regular iPhone they
///   are the standard top bar items. Search presents the native
///   search scene (SearchSceneView) as a full-screen cover.
///   Build 26's custom floating Back pill is deleted: toolbars
///   host action items natively, so Back is system-rendered and
///   system-placed now.
/// - NO RELOADS: selection is bound to AppRouter.selectedTab and
///   nothing in the shell loads content on selection. Each tab's
///   web view controller is created once and retained by AppRouter
///   for the app's lifetime (see obtainWebController), so switching
///   tabs — or re-tapping the selected tab, which changes nothing —
///   restores every page exactly as it was left.
/// - SELECTION CORRECTNESS (build 22's fix, kept): cross-section
///   links inside a web view route through the tab switch (see
///   ComicsWebViewController + SectionRouting), so the highlighted
///   tab is always the section on screen.
/// - CHROME FROM THE FIRST FRAME (build 101): the tab bar and
///   toolbar render immediately at launch and on every tab
///   switch — never gated on the launch overlay, a data load,
///   or any store state (Noah, Dec 30 2026: "Navigation popped
///   in late"). Build 19's launch gating, which hid both bars
///   until the launch page's ready signal, is superseded; the
///   reader route is the only thing that hides chrome.
/// - READER (build 27): while the active tab's web view is on
///   /read, ALL shell navigation hides — the reader gets the full
///   screen, and its own in-page header/controls (its Library
///   exit, thumbnails, page controls) are the way out. Chrome
///   restores the moment the web view leaves the reader route.
/// - The web layer's form contract is unchanged (kh-chrome-sidebar
///   / kh-chrome-bottom stamped per page), read from the real tab
///   bar's rendered frame — see AppRouter.updateSystemBar.
struct ComicsTabShell: View {
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        TabView(selection: $router.selectedTab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                tabContent { tabStack(.home) }
            }
            if router.searchIsNavigationTab {
                Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
                    tabContent { SearchSceneView(embeddedInTab: true) }
                }
            }
            Tab("Explore", systemImage: "safari.fill", value: AppTab.explore) {
                tabContent { tabStack(.explore) }
            }
            Tab("Library", systemImage: "books.vertical.fill", value: AppTab.library) {
                tabContent { tabStack(.library) }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .background {
            KHSearchNavigationProbe()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        }
        .onAppear { router.installNativePresenters() }
        .fullScreenCover(isPresented: $router.searchPresented, onDismiss: {
            router.searchCoverDismissed()
        }) {
            SearchSceneView()
        }
    }

    /// One tab's content: its retained web view inside a
    /// NavigationStack (the stack is what hosts the toolbar), with
    /// the chrome gate applied — the chrome is present from the
    /// first frame at launch and on tab switches, and hides only
    /// while the active tab is on the reader route (/read), when
    /// ALL shell navigation hides and the reader gets the full
    /// screen (Noah: "No navigation shown when the reader is open
    /// please"). The reader page's own header/controls are the
    /// page's UI and stay. Chrome restores the moment the web
    /// view leaves /read.
    private func tabContent<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .toolbar(chromeHidden ? .hidden : .visible, for: .tabBar)
            .toolbar(chromeHidden ? .hidden : .visible, for: .navigationBar)
    }

    /// Whether all shell navigation is currently hidden: only
    /// the reader route on the active tab (ShellChrome is the
    /// pure, tested form of this rule). Nothing about launch,
    /// loading, or data state factors in (build 101).
    private var chromeHidden: Bool {
        ShellChrome.chromeHidden(onReader: router.activeOnReader)
    }

    /// The tab's web view plus the toolbar Noah specified: Back
    /// and Search, both system toolbar items. Back appears only
    /// when the active tab can go back (the system's own pattern
    /// for back items) and invokes the web view's history through
    /// AppRouter; Search presents the native search scene.
    private func tabStack(_ tab: AppTab) -> some View {
        NavigationStack {
            Group {
                if tab == .home {
                    // Phase 1 (Dec 30 2026): the Home tab's root is
                    // the native Home surface; its retained web view
                    // stays underneath as the result layer (and keeps
                    // its own full-bleed inset handling inside
                    // HomeTabRootView).
                    HomeTabRootView()
                } else if tab == .library {
                    // Phase 4 (Dec 30 2026): same pattern for the
                    // Library tab's native root.
                    LibraryTabRootView()
                } else if tab == .explore {
                    // Phase 5 (Dec 30 2026): same pattern for the
                    // Explore tab's native root.
                    ExploreTabRootView()
                } else {
                    ComicsWebView(tab: tab)
                        .ignoresSafeArea()
                }
            }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if router.activeCanGoBack {
                            Button {
                                router.goBackOnActiveTab()
                            } label: {
                                Image(systemName: "chevron.backward")
                            }
                            .accessibilityLabel("Back")
                        }
                    }
                    if !router.searchIsNavigationTab {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                router.presentSearch()
                            } label: {
                                Image(systemName: "magnifyingglass")
                            }
                            .accessibilityLabel("Search")
                        }
                    }
                }
        }
    }
}

/// Detects the layout without wrapping or changing the system tab bar.
/// The closed Duo (right-edge rail only) always keeps its original rail.
enum KHSearchNavigation {
    static func currentWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let window = scene.windows.first(where: { $0.isKeyWindow }) {
                return window
            }
        }
        return scenes.flatMap { $0.windows }.first
    }

    static func usesBottomNavigation(_ window: UIWindow, previous: Bool?) -> Bool? {
        let size = window.bounds.size
        guard size.width > 0, size.height > 0 else { return previous }
        let insets = window.safeAreaInsets
        if size.height > size.width && insets.right >= 24 && insets.left < 20 {
            return false
        }
        if let frame = ComicsWebViewController.renderedTabBarFrame(in: window) {
            return SystemBarGeometry.reading(tabBarFrame: frame, windowSize: size).form == .bottomBar
        }
        if let previous { return previous }
        // The reader hides the bar. A narrow portrait screen without a
        // measured bar keeps the initial state conservative is avoided:
        // portrait layouts other than the closed Duo use the bottom bar.
        if size.height > size.width { return true }
        return AppRouter.shared.chromeForm == .sidebar ? false : true
    }
}

private struct KHSearchNavigationProbe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.schedule()
    }

    final class Controller: UIViewController {
        private var lastSize: CGSize = .zero
        private var pending = false

        override func loadView() {
            let probe = ProbeView()
            probe.controller = self
            probe.isUserInteractionEnabled = false
            probe.backgroundColor = .clear
            view = probe
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            schedule()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            schedule()
        }

        func schedule() {
            guard !pending else { return }
            pending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pending = false
                self.update()
            }
        }

        private func update() {
            guard let window = view.window else { return }
            let router = AppRouter.shared
            let resized = lastSize != window.bounds.size
            lastSize = window.bounds.size
            let previous = resized ? nil : router.bottomSearchNavigation
            if let enabled = KHSearchNavigation.usesBottomNavigation(window, previous: previous) {
                router.updateSearchNavigation(enabled)
            }
        }
    }

    final class ProbeView: UIView {
        weak var controller: Controller?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            controller?.schedule()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            controller?.schedule()
        }
        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            controller?.schedule()
        }
    }
}
