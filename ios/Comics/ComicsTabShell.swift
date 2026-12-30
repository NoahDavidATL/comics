import SwiftUI

/// Native tab shell for the app. Each tab hosts its own ComicsWebView, so every
/// section keeps its own page and scroll position when switching tabs.
/// The content still comes from the web app in this phase; the navigation
/// chrome, selection state and routing are native.
///
/// The chrome is drawn by the app, not by the system tab bar (which is
/// hidden): in portrait a floating bottom bar with icons and labels, in
/// landscape a floating rail on the trailing edge whose bottom edge lines up
/// with the bottom of the content. The rail also carries the Back button
/// (above the tabs) and the Scroll-to-Top button (below the tabs), acting on
/// the selected tab's web view. In portrait those two controls stay where
/// they have always been: the web pages' own Back (top-left) and floating
/// scroll-to-top buttons.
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
                    router.selectedTab = item.tab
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

    // MARK: Landscape trailing rail

    private func rail(_ geo: GeometryProxy) -> some View {
        VStack(spacing: 10) {
            railUtilityButton(systemImage: "chevron.left", enabled: router.activeCanGoBack) {
                router.goBackOnActiveTab()
            }

            VStack(spacing: 4) {
                ForEach(tabs, id: \.tab) { item in
                    railTabButton(item)
                }
            }

            Spacer(minLength: 8)

            railUtilityButton(systemImage: "arrow.up", enabled: true) {
                router.scrollToTopOnActiveTab()
            }
        }
        .padding(.vertical, 10)
        .frame(width: 62)
        .frame(maxHeight: .infinity)
        .background { railBackground }
        .overlay { railBorder }
        .shadow(color: .black.opacity(0.4), radius: 14, x: -4)
        .padding(.top, geo.safeAreaInsets.top + 8)
        .padding(.bottom, geo.safeAreaInsets.bottom + 8)
        .padding(.trailing, geo.safeAreaInsets.trailing + 10)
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
            router.selectedTab = item.tab
        } label: {
            railTabIcon(item, selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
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

    private func railUtilityButton(systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.white.opacity(0.10)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }
}
