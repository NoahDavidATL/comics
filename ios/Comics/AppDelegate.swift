import UIKit
import BackgroundTasks

final class AppDelegate: NSObject, UIApplicationDelegate {
    static let refreshTaskID = "com.noahkronemeyer.comics.refresh"

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Recreate the background session early so iOS can deliver finished downloads.
        BackgroundDownloadManager.shared.activate()
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskID, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            Self.handleRefresh(refresh)
        }
        return true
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
