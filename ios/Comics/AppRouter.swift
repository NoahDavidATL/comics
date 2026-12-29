import SwiftUI

/// The four sections of the native tab shell. Each tab hosts its own web view
/// (this phase keeps the web content; the chrome and routing are native).
enum AppTab: Hashable {
    case home
    case library
    case search
    case downloads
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

    @Published var selectedTab: AppTab

    /// The tab selected at launch, after applying any cold-launch route.
    /// Only this tab's web view shows the native launch loading overlay.
    let launchTab: AppTab

    private var handlers: [AppTab: (AppTabRoute) -> Void] = [:]
    private var queuedRoutes: [AppTab: [AppTabRoute]] = [:]
    private var initialRoute: AppNavigationRouter.PendingRoute?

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
    /// where the reader has always opened.
    static func tab(for route: AppNavigationRouter.PendingRoute) -> AppTab {
        switch route {
        case .relativeURL(let relativePath):
            if relativePath == AppNavigationRouter.ShortcutType.downloads.relativePath {
                return .downloads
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
}
