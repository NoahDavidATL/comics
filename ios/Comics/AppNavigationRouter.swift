import UIKit
import CoreSpotlight

/// Routes Home Screen Quick Actions and CoreSpotlight taps into the web view
/// (or native offline reader when offline), queuing routes received during cold launch.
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

    private func dispatch(_ route: PendingRoute) {
        DispatchQueue.main.async {
            if let handler = self.onRoute {
                handler(route)
            } else {
                self.pending = route
            }
        }
    }

    func flushPending() {
        DispatchQueue.main.async {
            guard let route = self.pending, let handler = self.onRoute else { return }
            self.pending = nil
            handler(route)
        }
    }
}

/// Scene delegate attached by AppDelegate so warm-launch Home Screen Quick Actions
/// and CoreSpotlight continuations always reach AppNavigationRouter in a SwiftUI WindowGroup.
final class ComicsSceneDelegate: NSObject, UIWindowSceneDelegate {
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
