import UIKit
import CoreSpotlight

/// Routes Home Screen Quick Actions and CoreSpotlight taps into the web view
/// (or native offline reader when offline), queuing routes received during cold launch so the first web view load can open them directly.
final class AppNavigationRouter {
    static let shared = AppNavigationRouter()

    enum ShortcutType: String {
        case continueReading = "com.kody.comics.continue"
        case downloads = "com.kody.comics.downloads"
        case search = "com.kody.comics.search"

        var relativePath: String {
            switch self {
            case .continueReading: return "home#continue"
            case .downloads: return "library#downloads"
            case .search: return "home#search"
            }
        }
    }

    enum PendingRoute {
        case relativeURL(String)
        case comicPath(String)
    }

    private var pending: PendingRoute?
    var onRoute: ((PendingRoute) -> Void)? {
        didSet { flushPending() }
    }

    private init() {}

    @discardableResult
    func handleShortcut(_ item: UIApplicationShortcutItem) -> Bool {
        guard let shortcut = ShortcutType(rawValue: item.type) else { return false }
        dispatch(.relativeURL(shortcut.relativePath))
        return true
    }

    @discardableResult
    func handleUserActivity(_ userActivity: NSUserActivity) -> Bool {
        guard userActivity.activityType == CSSearchableItemActionType,
              let path = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              !path.isEmpty else {
            return false
        }
        dispatch(.comicPath(path))
        return true
    }

    /// CB-131: deliver immediately when already on the main thread (Quick Actions always arrive there)
    /// so a warm launch navigates without an extra run-loop delay.
    private func dispatch(_ route: PendingRoute) {
        if Thread.isMainThread {
            deliver(route)
        } else {
            DispatchQueue.main.async { self.deliver(route) }
        }
    }

    private func deliver(_ route: PendingRoute) {
        if let handler = onRoute {
            handler(route)
        } else {
            pending = route
        }
    }

    /// CB-131: a Quick Action (or Spotlight tap) that launched the app, taken before the web view's
    /// first load so the shortcut's own URL can be the initial WKWebView request.
    func takePendingRoute() -> PendingRoute? {
        let route = pending
        pending = nil
        return route
    }

    var hasPendingRoute: Bool { pending != nil }

    func flushPending() {
        let flush = {
            guard let route = self.pending, let handler = self.onRoute else { return }
            self.pending = nil
            handler(route)
        }
        if Thread.isMainThread { flush() } else { DispatchQueue.main.async(execute: flush) }
    }
}

/// Scene delegate attached by AppDelegate so warm-launch Home Screen Quick Actions
/// and CoreSpotlight continuations always reach AppNavigationRouter in a SwiftUI WindowGroup.
final class ComicsSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// CB-131: record a cold-launch Quick Action synchronously, before the web view makes its first load.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let shortcut = connectionOptions.shortcutItem {
            _ = AppNavigationRouter.shared.handleShortcut(shortcut)
        }
        for activity in connectionOptions.userActivities {
            _ = AppNavigationRouter.shared.handleUserActivity(activity)
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(AppNavigationRouter.shared.handleShortcut(shortcutItem))
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        _ = AppNavigationRouter.shared.handleUserActivity(userActivity)
    }
}
