import SwiftUI
import UIKit

/// The app's tab shell (build 22): the custom rail is GONE. Noah's
/// instruction, with Apple's iPhone Duo guidance as the reference:
/// "Just follow the iOS standard. Don't guess."
///
/// The chrome is the genuine system tab bar / sidebar — a SwiftUI
/// TabView with the iOS 18 Tab API, declared as the root of the
/// window group with no container wrappers around it (builds 16–18
/// nested it inside this shell's GeometryReader/ZStack overlay
/// structure, and inside that structure the system's Duo bar
/// placement never engaged: the closed Duo got a compact bottom bar
/// and the shell spent builds 17–21 measuring, mirroring and finally
/// replacing the bar with a custom one — the exact custom-bar path
/// Apple's Duo guidance says not to take). The system owns
/// placement: side presentation on the outer display and in
/// landscape, standard horizontal bars on the inner display in
/// portrait, per the HIG. No placement is forced from here — no
/// mode setting, no size-class override, no prefersRail driver. The
/// style is .sidebarAdaptable, the standard style that supports the
/// TabSection hierarchy below; the system still chooses bar vs
/// sidebar per pose.
///
/// - Core tabs, Noah's order: Home, Search, Explore, Library.
///   Search uses the standard search role, so the system gives it
///   its separated/pinned treatment (the compact pill's separate
///   Search circle in the Duo presentation).
/// - Sidebar-only destinations: Downloads, My List and Following —
///   Library sub-views with their own web views — declared in a
///   TabSection with the standard documented default visibility
///   (.hidden for the tab bar — Apple's own TabSection example),
///   so they never appear in the bottom bar. (Build 22's first CI
///   run used a nonexistent .sidebarOnly Visibility member; the
///   documented form is .hidden, and with customization never
///   enabled the section tabs stay sidebar-only in practice.) In bottom-bar form they stay reachable as the Library
///   page's own sub-tabs, exactly as before. (Removable: delete a
///   Tab from the section and its case in AppTab.)
/// - Selection is the system's own, bound to AppRouter.selectedTab.
///   Cross-section links inside a web view route through the tab
///   switch (see ComicsWebViewController), so the highlighted item
///   is always the tab on screen — the build 21 bug (Library page
///   open, Home highlighted) cannot recur through in-web navigation.
/// - Back is the shell's ONE floating element: the sidebar cannot
///   host an action item, so Back rides as the top segment of the
///   same cluster — its own glass circle directly above the system
///   bar's pill, positioned from the bar's ACTUAL rendered frame
///   (published per tab by the web view controllers through
///   AppRouter), in sidebar and bottom forms alike. Noah, Dec 30:
///   "I want the back button in the sidebar and then the
///   navigation icons in the sidebar. That's it." Scroll-to-Top's
///   native pill is retired with the rail: the web layer's own
///   scroll-to-top button works in every form.
/// - Launch gating (build 19's fix, kept): while the launch
///   overlay is up, the tab bar is hidden via the standard toolbar
///   visibility modifier and the Back pill is not drawn, so no
///   navigation appears over the loading screen.
/// - The web layer's form contract is unchanged (kh-chrome-sidebar
///   / kh-chrome-bottom stamped per page), but the form now comes
///   from the real bar's frame — see AppRouter.updateSystemBar.
struct ComicsTabShell: View {
    @ObservedObject private var router = AppRouter.shared
    @State private var keyboardVisible = false

    var body: some View {
        TabView(selection: $router.selectedTab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                tabContent { ComicsWebView(tab: .home) }
            }
            Tab(value: AppTab.search, role: .search) {
                tabContent { SearchTabRootView() }
            }
            Tab("Explore", systemImage: "safari.fill", value: AppTab.explore) {
                tabContent { ComicsWebView(tab: .explore) }
            }
            Tab("Library", systemImage: "books.vertical.fill", value: AppTab.library) {
                tabContent { ComicsWebView(tab: .library) }
            }
            TabSection("Library") {
                Tab("Downloads", systemImage: "arrow.down.circle.fill", value: AppTab.downloads) {
                    tabContent { ComicsWebView(tab: .downloads) }
                }
                Tab("My List", systemImage: "bookmark.fill", value: AppTab.myList) {
                    tabContent { ComicsWebView(tab: .myList) }
                }
                Tab("Following", systemImage: "person.2.fill", value: AppTab.following) {
                    tabContent { ComicsWebView(tab: .following) }
                }
            }
            .defaultVisibility(.hidden, for: .tabBar)
        }
        .tabViewStyle(.sidebarAdaptable)
        .overlay { backPillOverlay }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
    }

    /// Every tab's content carries the launch gate: while the launch
    /// overlay is up (cold launch, launch tab selected), the system
    /// bar is hidden through the standard visibility modifier, so no
    /// navigation shows over the loading screen. The gate is
    /// AppRouter.launchOverlayVisible, cleared by the launch
    /// controller as its overlay starts fading.
    private func tabContent<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .toolbar(router.launchOverlayVisible ? .hidden : .visible, for: .tabBar)
    }

    // MARK: Back pill — top segment of the bar's cluster

    private var showBackPill: Bool {
        router.activeCanGoBack
            && !router.launchOverlayVisible
            && router.chromeBarFrame != .zero
            && !(router.chromeForm == .bottomBar && keyboardVisible)
    }

    @ViewBuilder
    private var backPillOverlay: some View {
        GeometryReader { geo in
            if showBackPill {
                backPill
                    .position(backPillCenter(in: geo))
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .allowsHitTesting(showBackPill)
        .animation(.easeInOut(duration: 0.22), value: router.activeCanGoBack)
        .animation(.easeInOut(duration: 0.22), value: router.launchOverlayVisible)
    }

    /// The pill's centre, derived from the system bar's actual
    /// frame: directly above the bar on its own axis — above the
    /// sidebar pill in sidebar form (Back first, navigation icons
    /// below it, one cluster), above the bar's trailing end in
    /// bottom form. A full-height sidebar has no "above", so the
    /// pill takes the top of the axis inside the strip instead.
    private func backPillCenter(in geo: GeometryProxy) -> CGPoint {
        let frame = router.chromeBarFrame
        let half: CGFloat = 22
        var center: CGPoint
        if router.chromeForm == .sidebar {
            if router.systemBarReading?.isCompactPill == true {
                center = CGPoint(x: frame.midX, y: frame.minY - 12 - half)
            } else {
                center = CGPoint(x: frame.midX, y: geo.safeAreaInsets.top + half + 6)
            }
        } else {
            center = CGPoint(x: frame.maxX - 28, y: frame.minY - 12 - half)
        }
        center.x = min(max(center.x, half + 4), geo.size.width - half - 4)
        center.y = min(max(center.y, half + 4), geo.size.height - half - 4)
        return center
    }

    private var backPill: some View {
        Button {
            router.goBackOnActiveTab()
        } label: {
            Image(systemName: "chevron.backward")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .frame(width: 44, height: 44)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().fill(Color.black.opacity(0.45)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
                }
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }
}
