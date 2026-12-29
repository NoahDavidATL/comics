import SwiftUI

/// Native tab shell for the app. Each tab hosts its own ComicsWebView, so every
/// section keeps its own page and scroll position when switching tabs.
/// The content still comes from the web app in this phase; the tab bar,
/// selection state and routing are native.
struct ComicsTabShell: View {
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        TabView(selection: $router.selectedTab) {
            ComicsWebView(tab: .home)
                .ignoresSafeArea(edges: .top)
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)

            ComicsWebView(tab: .library)
                .ignoresSafeArea(edges: .top)
                .tabItem { Label("Library", systemImage: "books.vertical.fill") }
                .tag(AppTab.library)

            ComicsWebView(tab: .search)
                .ignoresSafeArea(edges: .top)
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(AppTab.search)

            ComicsWebView(tab: .downloads)
                .ignoresSafeArea(edges: .top)
                .tabItem { Label("Downloads", systemImage: "arrow.down.circle.fill") }
                .tag(AppTab.downloads)
        }
    }
}
