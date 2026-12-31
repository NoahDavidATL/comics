import Foundation
import UIKit
import UserNotifications

/// CB-119: native APNs push notifications for the Comics iPhone app.
///
/// The web app asks through the bridge (getPushStatus / requestPushPermission).
/// Permission is requested with [.alert, .sound, .badge]; once granted the app
/// registers with APNs and the hex device token goes back to the web view,
/// which stores it on the server through /api/push/sub.
final class PushNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushNotificationManager()
    private static let tokenDefaultsKey = "com.kody.comics.apnsToken"

    /// Sends a bridge event ({ type: "push", ... }) to the web view.
    var onEvent: (([String: Any]) -> Void)?
    /// Opens a notification's url payload in the web view.
    var openURL: ((String) -> Void)?

    private(set) var token: String? = UserDefaults.standard.string(forKey: PushNotificationManager.tokenDefaultsKey)
    private var pendingOpenURL: String?
    private var tokenWaiters: [(String?) -> Void] = []
    private var webReady = false

    // MARK: status

    static func statusName(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral: return "granted"
        case .denied: return "denied"
        case .notDetermined: return "notDetermined"
        @unknown default: return "notDetermined"
        }
    }

    func currentStatus(_ completion: @escaping (String) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let name = Self.statusName(settings.authorizationStatus)
            DispatchQueue.main.async { completion(name) }
        }
    }

    func statusPayload(_ completion: @escaping ([String: Any]) -> Void) {
        currentStatus { [weak self] status in
            var out: [String: Any] = ["ok": true, "status": status, "supported": true]
            if let token = self?.token { out["token"] = token } else { out["token"] = NSNull() }
            completion(out)
        }
    }

    /// Called at launch: become the notification delegate, and refresh the APNs
    /// registration when permission was already granted (tokens can change).
    func activate() {
        UNUserNotificationCenter.current().delegate = self
        currentStatus { status in
            if status == "granted" { UIApplication.shared.registerForRemoteNotifications() }
        }
    }

    /// Shows the iOS permission prompt when the choice has not been made yet,
    /// registers with APNs when granted, and replies with { status, token }.
    func requestPermission(_ completion: @escaping ([String: Any]) -> Void) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            guard let self else { return }
            if settings.authorizationStatus == .denied {
                DispatchQueue.main.async { self.statusPayload(completion) }
                return
            }
            center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
                DispatchQueue.main.async {
                    if let error {
                        completion(["ok": false, "status": "denied", "error": error.localizedDescription, "token": NSNull()])
                        return
                    }
                    guard granted else {
                        self.statusPayload { payload in
                            var p = payload
                            self.onEvent?(["type": "push", "status": p["status"] ?? "denied", "token": NSNull()])
                            completion(p)
                        }
                        return
                    }
                    UIApplication.shared.registerForRemoteNotifications()
                    self.waitForToken(timeout: 10) { token in
                        var out: [String: Any] = ["ok": true, "status": "granted"]
                        if let token { out["token"] = token } else { out["token"] = NSNull() }
                        completion(out)
                    }
                }
            }
        }
    }

    private func waitForToken(timeout: TimeInterval, _ completion: @escaping (String?) -> Void) {
        if let token { completion(token); return }
        tokenWaiters.append(completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self, !self.tokenWaiters.isEmpty else { return }
            let waiters = self.tokenWaiters
            self.tokenWaiters.removeAll()
            waiters.forEach { $0(self.token) }
        }
    }

    // MARK: APNs registration callbacks (from AppDelegate)

    func didRegister(deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        token = hex
        UserDefaults.standard.set(hex, forKey: Self.tokenDefaultsKey)
        let waiters = tokenWaiters
        tokenWaiters.removeAll()
        waiters.forEach { $0(hex) }
        KHFollowPush.tokenArrived(hex)
        onEvent?(["type": "push", "status": "granted", "token": hex])
    }

    func didFailToRegister(error: Error) {
        let waiters = tokenWaiters
        tokenWaiters.removeAll()
        waiters.forEach { $0(nil) }
        onEvent?(["type": "push", "status": "error", "error": error.localizedDescription])
    }

    // MARK: notification taps

    /// The web view finished loading the site; deliver a tap that arrived earlier.
    func markWebReady() {
        webReady = true
        if let url = pendingOpenURL {
            pendingOpenURL = nil
            openURL?(url)
        }
    }

    private static func urlPayload(_ userInfo: [AnyHashable: Any]) -> String? {
        if let s = userInfo["url"] as? String, !s.isEmpty { return s }
        if let data = userInfo["data"] as? [String: Any], let s = data["url"] as? String, !s.isEmpty { return s }
        return nil
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Banners, sounds and badges show even while the app is open.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let url = Self.urlPayload(response.notification.request.content.userInfo) else { return }
        onEvent?(["type": "pushOpen", "url": url])
        if webReady, let openURL { openURL(url) } else { pendingOpenURL = url }
    }
}
