import Foundation

/// Following from a native screen registers this phone for push
/// alerts the way the web does inside the app (home.js
/// askPushOnFollow → askNativePush): ask iOS for permission unless
/// it was denied, and once granted post the APNs token with the
/// current follows to /api/push/sub.
enum KHFollowPush {
    static func registerOnFollow() {
        let mgr = PushNotificationManager.shared
        mgr.currentStatus { status in
            guard status != "denied" else { return }
            mgr.requestPermission { payload in
                guard (payload["status"] as? String) == "granted",
                      let token = payload["token"] as? String, !token.isEmpty else {
                    // Token may arrive later; didRegister posts it.
                    if (payload["status"] as? String) == "granted" {
                        UserDefaults.standard.set(true, forKey: pendingKey)
                    }
                    return
                }
                Task { @MainActor in await post(token: token) }
            }
        }
    }

    static let pendingKey = "kh.pushSubPending"

    /// Called when APNs hands over a token.
    static func tokenArrived(_ token: String) {
        guard UserDefaults.standard.bool(forKey: pendingKey) else { return }
        UserDefaults.standard.set(false, forKey: pendingKey)
        Task { @MainActor in await post(token: token) }
    }

    @MainActor
    static func post(token: String) async {
        let store = NativeSearchStore.shared
        let body = khPushSubBody(token: token,
                                 follows: store.follows.map {
                                     ["id": $0.id, "t": $0.t, "y": $0.y, "no": $0.no, "fri": $0.fri, "img": $0.img]
                                 },
                                 creators: store.watchedCreators, chars: store.watchedChars,
                                 locs: store.watchedLocs, series: store.watchedSeries)
        _ = await store.postJSONStatus(khSiteOrigin + "/api/push/sub", body)
    }
}

