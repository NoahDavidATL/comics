import SwiftUI

/// The app's tab shell (Dec 29, 2026): Noah tried a custom floating tab bar /
/// rail for one evening and sent it back — "scrap the custom rail, go back to
/// the DEFAULT iOS sidebar/tab bar" (the native adaptive TabView chrome with
/// its tap-and-hold-and-slide gesture). So this shell is deliberately plain:
/// a stock TabView whose selection is driven by AppRouter, one
/// ComicsWebView per tab, and the system renders its own bottom bar or
/// floating sidebar depending on size class.
///
/// The one piece of custom chrome that survives is item 3's Back button: a
/// standalone frosted circle that floats just ABOVE the native bar (above
/// the bottom bar in compact portrait; above the floating sidebar in
/// regular-width / landscape), shown only while the selected tab's web view
/// can actually go back — absent, never greyed, when it can't.
///
/// Each tab keeps its own web view (and scroll / navigation state) alive,
/// and the top safe area stays ignored so pages run full-bleed under the
/// status area the way the site's own chrome expects; the native bar's own
/// area is respected by the TabView layout itself.
struct ComicsTabShell: View {
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private struct TabItem {
        let tab: AppTab
        let title: String
        let systemImage: String
    }

    /// Noah's order (Dec 29, 2026): Home, Search, Explore, Library.
    private let tabs: [TabItem] = [
        TabItem(tab: .home, title: "Home", systemImage: "house.fill"),
        TabItem(tab: .search, title: "Search", systemImage: "magnifyingglass"),
        TabItem(tab: .explore, title: "Explore", systemImage: "safari.fill"),
        TabItem(tab: .library, title: "Library", systemImage: "books.vertical.fill"),
    ]

    var body: some View {
        GeometryReader { proxy in
            // The native chrome takes its floating-sidebar form in regular
            // width and in landscape; the Back button's perch follows it.
            let sidebarForm = horizontalSizeClass == .regular || proxy.size.width > proxy.size.height
            ZStack {
                TabView(selection: $router.selectedTab) {
                    ForEach(tabs, id: \.tab) { item in
                        ComicsWebView(tab: item.tab)
                            .tabItem {
                                Label(item.title, systemImage: item.systemImage)
                            }
                            .tag(item.tab)
                    }
                }
                .ignoresSafeArea(edges: .top)

                if router.activeCanGoBack {
                    backButton
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: sidebarForm ? .trailing : .bottomTrailing)
                        .offset(y: sidebarForm ? -150 : 0)
                        .padding(.trailing, 10)
                        .padding(.bottom, sidebarForm ? 0 : 92)
                        .transition(.opacity)
                }
            }
        }
    }

    /// Item 3's standalone Back: a frosted circle in its own grouping,
    /// layered over (never inside) the native bar.
    private var backButton: some View {
        Button {
            router.goBackOnActiveTab()
        } label: {
            Image(systemName: "chevron.backward")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }
}
