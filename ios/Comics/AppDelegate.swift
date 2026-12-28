import UIKit
import BackgroundTasks
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate {
    static let refreshTaskID = "com.kody.comics.refresh"

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Recreate the background session early so iOS can deliver finished downloads.
        BackgroundDownloadManager.shared.activate()
        // CB-119: notification delegate + APNs re-registration when already allowed.
        PushNotificationManager.shared.activate()
        // Index any already-saved offline comics in CoreSpotlight.
        OfflineComicStore.shared.reindexAllInSpotlight()
        // Handle cold-launch Home Screen Quick Action, if present.
        if let shortcut = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            _ = AppNavigationRouter.shared.handleShortcut(shortcut)
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskID, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            Self.handleRefresh(refresh)
        }
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let shortcut = options.shortcutItem {
            _ = AppNavigationRouter.shared.handleShortcut(shortcut)
        }
        for activity in options.userActivities {
            _ = AppNavigationRouter.shared.handleUserActivity(activity)
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = ComicsSceneDelegate.self
        return config
    }

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(AppNavigationRouter.shared.handleShortcut(shortcutItem))
    }

    func application(
        _ application: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
    ) -> Bool {
        AppNavigationRouter.shared.handleUserActivity(userActivity)
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushNotificationManager.shared.didRegister(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        PushNotificationManager.shared.didFailToRegister(error: error)
    }

    /// iOS relaunched (or woke) the app because background downloads finished.
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        BackgroundDownloadManager.shared.handleEvents(for: identifier, completionHandler: completionHandler)
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        Self.scheduleRefresh()
    }

    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Periodic wake: restart any download that was interrupted, then finish.
    private static func handleRefresh(_ task: BGAppRefreshTask) {
        scheduleRefresh()
        let manager = BackgroundDownloadManager.shared
        task.expirationHandler = { task.setTaskCompleted(success: false) }
        manager.resumeInterruptedDownloads {
            task.setTaskCompleted(success: true)
        }
    }
}
