import SwiftUI

/// Native tab shell for the app. Each tab hosts its own ComicsWebView, so every
/// section keeps its own page and scroll position when switching tabs.
/// The content still comes from the web app in this phase; the navigation
/// chrome, selection state and routing are native.
///
/// The chrome is drawn by the app, not by the system tab bar (which is
/// hidden): on a compact portrait window a floating bottom bar with icons
/// and labels; on a regular-width or landscape window a compact floating
/// rail on the trailing edge, vertically centered (slightly below center
/// for thumb reach). The rail is just the four tabs in a capsule, plus —
/// only while the selected tab can actually go back — a standalone Back
/// circle floating above the capsule as its own group. There is no
/// scroll-to-top in the rail: the pages' own movable scroll-to-top button
/// already provides it. In the bottom-bar layout the pages' own Back
/// (top-left) and scroll-to-top buttons are likewise the ones used.
struct ComicsTabShell: View {
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private struct TabItem {
        let tab: AppTab
        let title: String
        let icon: String
        let selectedIcon: String
    }

    /// The site's sections, in the site's order.
    private let tabs: [TabItem] = [
        TabItem(tab: .home, title: "Home", icon: "house", selectedIcon: "house.fill"),
        TabItem(tab: .search, title: "Search", icon: "magnifyingglass", selectedIcon: "magnifyingglass"),
        TabItem(tab: .explore, title: "Explore", icon: "safari", selectedIcon: "safari.fill"),
        TabItem(tab: .library, title: "Library", icon: "books.vertical", selectedIcon: "books.vertical.fill"),
    ]

    private let accent = Color(red: 0.38, green: 0.65, blue: 1.0)

    var body: some View {
        GeometryReader { geo in
            // The rail follows the same signal the system tab bar used when it
            // chose its sidebar form on Noah's device: a regular-width size
            // class. Aspect ratio alone misses a regular-width portrait
            // window, which is exactly where the sidebar belongs. A compact
            // window in landscape also gets the rail, matching the system's
            // landscape pill.
            let landscape = horizontalSizeClass == .regular || geo.size.width > geo.size.height
            TabView(selection: $router.selectedTab) {
                ComicsWebView(tab: .home)
                    .ignoresSafeArea(edges: .top)
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(AppTab.home)

                ComicsWebView(tab: .search)
                    .ignoresSafeArea(edges: .top)
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    .tag(AppTab.search)

                ComicsWebView(tab: .explore)
                    .ignoresSafeArea(edges: .top)
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Label("Explore", systemImage: "safari.fill") }
                    .tag(AppTab.explore)

                ComicsWebView(tab: .library)
                    .ignoresSafeArea(edges: .top)
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { Label("Library", systemImage: "books.vertical.fill") }
                    .tag(AppTab.library)
            }
            .toolbar(.hidden, for: .tabBar)
            .overlay(alignment: .bottom) {
                if !landscape { bottomBar(geo) }
            }
            .overlay(alignment: .trailing) {
                if landscape { rail(geo) }
            }
        }
    }

    // MARK: Portrait bottom bar

    private func bottomBar(_ geo: GeometryProxy) -> some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.tab) { item in
                let selected = router.selectedTab == item.tab
                Button {
                    selectTab(item.tab)
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: selected ? item.selectedIcon : item.icon)
                            .font(.system(size: 21))
                        Text(item.title)
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(selected ? accent : Color.white.opacity(0.72))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background {
                        if selected {
                            Capsule().fill(Color.white.opacity(0.16))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color.black.opacity(0.45)))
        }
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
        .frame(maxWidth: 430)
        .padding(.horizontal, 14)
        .padding(.bottom, max(10, geo.safeAreaInsets.bottom - 6))
    }

    // MARK: Trailing rail (regular-width / landscape)

    private func rail(_ geo: GeometryProxy) -> some View {
        VStack(spacing: 14) {
            if router.activeCanGoBack {
                railBackCircle
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }

            VStack(spacing: 4) {
                ForEach(tabs, id: \.tab) { item in
                    railTabButton(item)
                }
            }
            .padding(.vertical, 8)
            .frame(width: 62)
            .background { railBackground }
            .overlay { railBorder }
            .shadow(color: .black.opacity(0.4), radius: 14, x: -4)
        }
        .animation(.easeInOut(duration: 0.22), value: router.activeCanGoBack)
        // The overlay's .trailing alignment already centers the stack
        // vertically; nudge it a little below center for thumb reach.
        .offset(y: 30)
        .padding(.trailing, geo.safeAreaInsets.trailing + 10)
    }

    /// Standalone Back button: its own frosted circle, floating above the
    /// tab capsule as a separate group. It exists only while the selected
    /// tab's web view can go back — never shown greyed out.
    private var railBackCircle: some View {
        Button {
            router.goBackOnActiveTab()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .frame(width: 48, height: 48)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().fill(Color.black.opacity(0.45)))
                }
                .overlay(Circle().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 14, x: -4)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }

    private var railBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(Color.black.opacity(0.45)))
    }

    private var railBorder: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
    }

    private func railTabButton(_ item: TabItem) -> some View {
        let selected = router.selectedTab == item.tab
        return Button {
            selectTab(item.tab)
        } label: {
            railTabIcon(item, selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
    }

    /// One tap path for both chrome layouts. Re-tapping the already-selected
    /// Search tab reopens its sheet (selection alone wouldn't change, so the
    /// tap would otherwise do nothing).
    private func selectTab(_ tab: AppTab) {
        if tab == router.selectedTab {
            if tab == .search { router.reopenSearchOnActiveTab() }
        } else {
            router.selectedTab = tab
        }
    }

    private func railTabIcon(_ item: TabItem, selected: Bool) -> some View {
        Image(systemName: selected ? item.selectedIcon : item.icon)
            .font(.system(size: 21))
            .foregroundStyle(selected ? accent : Color.white.opacity(0.78))
            .frame(width: 48, height: 48)
            .background { railTabHighlight(selected: selected) }
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private func railTabHighlight(selected: Bool) -> some View {
        if selected {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.16))
        }
    }

}
