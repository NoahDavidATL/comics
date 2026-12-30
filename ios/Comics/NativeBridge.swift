import Foundation
import UIKit
import WebKit
import Photos

/// Bridge between the Comics web app and the native iOS layer.
///
/// The injected script defines window.NoahComicsNative. Each call posts a
/// message to the "noahComics" handler and gets a Promise reply
/// (WKScriptMessageHandlerWithReply). Byte ranges of saved comics are returned
/// as base64 slices, one requested range at a time (typically 64 KB to 1 MB),
/// never the whole file.
///
/// Why not a local URL? WKWebView treats custom schemes (comics-local://) as
/// insecure, and since iOS 18 it also blocks http://127.0.0.1 from an https
/// page as mixed content, so fetch() from https://comics--noah.kody.run cannot
/// read either. The reply channel has no such restriction.
final class NativeBridge: NSObject, WKScriptMessageHandlerWithReply {
    static let handlerName = "noahComics"
    static let maxRangeBytes: Int64 = 8 * 1024 * 1024

    weak var webView: WKWebView?
    weak var presentingViewController: UIViewController?
    var onWebAppReady: (() -> Void)?
    var onOpenOfflineComic: ((String) -> Bool)?
    var onSearchDismissed: (() -> Void)?

    private let store = OfflineComicStore.shared
    private let manager = BackgroundDownloadManager.shared

    /// Weak box so the event broadcast below can reach every live bridge.
    private struct WeakBridge {
        weak var value: NativeBridge?
    }

    /// One bridge now exists per tab web view. Download and push events used to
    /// be delivered to the app's single bridge; they are broadcast to every live
    /// bridge instead, so whichever tab the user is looking at hears about them.
    private static var liveBridges: [WeakBridge] = []
    private static var eventBroadcastInstalled = false

    override init() {
        super.init()
        Self.liveBridges = Self.liveBridges.filter { $0.value != nil }
        Self.liveBridges.append(WeakBridge(value: self))
        guard !Self.eventBroadcastInstalled else { return }
        Self.eventBroadcastInstalled = true
        manager.onEvent = { event in
            for bridge in Self.liveBridges {
                bridge.value?.send(event)
            }
        }
        PushNotificationManager.shared.onEvent = { event in
            for bridge in Self.liveBridges {
                bridge.value?.send(event)
            }
        }
    }

    /// Runs JavaScript in the page (used to tell the web app about push/download/nav changes).
    func sendEvent(_ event: [String: Any]) { send(event) }

    static let userScriptSource = #"""
    (function () {
      if (window.NoahComicsNative) return;
      var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.noahComics;
      if (!handler) return;
      function call(cmd, args) {
        try { return Promise.resolve(handler.postMessage(Object.assign({ cmd: cmd }, args || {}))); }
        catch (e) { return Promise.reject(e); }
      }
      function b64ToBytes(b64) {
        var bin = atob(b64 || '');
        var out = new Uint8Array(bin.length);
        for (var i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
        return out;
      }
      var listeners = [];
      window.NoahComicsNative = {
        isNative: true,
        platform: 'ios',
        version: 2,
        startDownload: function (opts) { return call('startDownload', { opts: opts || {} }); },
        cancelDownload: function (path) { return call('cancelDownload', { path: path }); },
        deleteDownload: function (path) { return call('deleteDownload', { path: path }); },
        listDownloads: function () { return call('listDownloads'); },
        hasDownload: function (path) { return call('hasDownload', { path: path }).then(function (r) { return !!(r && r.has); }); },
        getRecord: function (path) { return call('getRecord', { path: path }); },
        getSkeleton: function (path) {
          return call('getSkeleton', { path: path }).then(function (r) { return r && r.b64 ? b64ToBytes(r.b64) : null; });
        },
        readRange: function (path, begin, end) {
          return call('readRange', { path: path, begin: begin, end: end }).then(function (r) { return r && r.b64 ? b64ToBytes(r.b64) : null; });
        },
        onEvent: function (fn) { if (typeof fn === 'function') listeners.push(fn); },
        pushSupported: true,
        getPushStatus: function () { return call('getPushStatus'); },
        requestPushPermission: function () { return call('requestPushPermission'); },
        openOfflineComic: function (path) { return call('openOfflineComic', { path: path }); },
        webAppReady: function () { return call('webAppReady'); },
        searchDismissed: function () { return call('searchDismissed'); },
        setKeepAwake: function (enabled) { return call('setKeepAwake', { enabled: !!enabled }); },
        haptic: function (style) { return call('haptic', { style: style || 'light' }); },
        share: function (opts) { return call('share', { opts: opts || {} }); },
        saveToPhotos: function (opts) { return call('saveToPhotos', { opts: opts || {} }); },
        indexSpotlight: function (items) { return call('indexSpotlight', { items: Array.isArray(items) ? items : [] }); }
      };
      window.KodyNative = window.NoahComicsNative;
      window.__noahNativeEvent = function (evt) {
        for (var i = 0; i < listeners.length; i++) { try { listeners[i](evt); } catch (e) {} }
        try { window.dispatchEvent(new CustomEvent('noah-native', { detail: evt })); } catch (e) {}
      };
    })();
    """#

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void
    ) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else {
            replyHandler(nil, "bad message")
            return
        }
        let path = body["path"] as? String ?? ""
        switch cmd {
        case "startDownload":
            let o = body["opts"] as? [String: Any] ?? [:]
            guard let p = o["path"] as? String, !p.isEmpty else { replyHandler(["ok": false, "error": "Missing path"], nil); return }
            manager.start(.init(
                path: p,
                title: o["title"] as? String ?? "",
                series: o["series"] as? String ?? "",
                seriesDir: o["seriesDir"] as? String ?? "",
                issueNum: o["issueNum"] as? String ?? "",
                coverUrl: o["coverUrl"] as? String ?? "",
                smart: o["smart"] as? Bool ?? false,
                pages: (o["pages"] as? NSNumber)?.intValue
            ))
            replyHandler(["ok": true, "started": true], nil)
        case "cancelDownload":
            manager.cancel(path: path)
            replyHandler(["ok": true], nil)
        case "deleteDownload":
            manager.delete(path: path)
            replyHandler(["ok": true], nil)
        case "listDownloads":
            manager.snapshot { snap in replyHandler(snap, nil) }
        case "hasDownload":
            replyHandler(["has": store.has(path)], nil)
        case "getRecord":
            guard let entry = store.entry(for: path), store.has(path) else { replyHandler(NSNull(), nil); return }
            var e: [String: Any] = [
                "path": entry.path, "title": entry.title, "sizeBytes": entry.size, "downloadedAt": entry.savedAt,
                "rev": entry.rev, "id": entry.id, "series": entry.series, "seriesDir": entry.seriesDir,
                "issueNum": entry.issueNum, "coverUrl": entry.coverUrl, "smart": entry.smart,
            ]
            if let pages = entry.pages { e["pages"] = pages }
            let meta = store.metaJSON(path) ?? ["id": entry.id, "name": entry.title, "rev": entry.rev, "size": entry.size]
            replyHandler(["entry": e, "meta": meta], nil)
        case "getSkeleton":
            if let data = store.skeletonData(path) {
                replyHandler(["b64": data.base64EncodedString()], nil)
            } else {
                replyHandler(NSNull(), nil)
            }
        case "readRange":
            let begin = (body["begin"] as? NSNumber)?.int64Value ?? -1
            let end = (body["end"] as? NSNumber)?.int64Value ?? -1
            guard end > begin, end - begin <= Self.maxRangeBytes else { replyHandler(NSNull(), nil); return }
            DispatchQueue.global(qos: .userInitiated).async {
                let data = self.store.readRange(path: path, begin: begin, end: end)
                DispatchQueue.main.async {
                    if let data { replyHandler(["b64": data.base64EncodedString()], nil) }
                    else { replyHandler(NSNull(), nil) }
                }
            }
        case "getPushStatus":
            PushNotificationManager.shared.statusPayload { payload in replyHandler(payload, nil) }
        case "requestPushPermission":
            PushNotificationManager.shared.requestPermission { payload in replyHandler(payload, nil) }
        case "openOfflineComic":
            DispatchQueue.main.async {
                let opened = self.onOpenOfflineComic?(path) ?? false
                replyHandler(["ok": opened], nil)
            }
        case "webAppReady":
            DispatchQueue.main.async {
                self.onWebAppReady?()
                replyHandler(["ok": true], nil)
            }
        case "searchDismissed":
            DispatchQueue.main.async {
                self.onSearchDismissed?()
                replyHandler(["ok": true], nil)
            }
        case "setKeepAwake":
            let enabled = body["enabled"] as? Bool ?? false
            DispatchQueue.main.async {
                UIApplication.shared.isIdleTimerDisabled = enabled
                replyHandler(["ok": true, "enabled": enabled], nil)
            }
        case "haptic":
            let style = (body["style"] as? String ?? "light").lowercased()
            DispatchQueue.main.async {
                Self.triggerHaptic(style)
                replyHandler(["ok": true], nil)
            }
        case "share":
            let opts = body["opts"] as? [String: Any] ?? [:]
            handleShare(opts: opts, replyHandler: replyHandler)
        case "saveToPhotos":
            let opts = body["opts"] as? [String: Any] ?? [:]
            handleSaveToPhotos(opts: opts, replyHandler: replyHandler)
        case "indexSpotlight":
            let items = body["items"] as? [[String: Any]] ?? []
            store.indexSpotlightItems(items)
            replyHandler(["ok": true, "count": items.count], nil)
        default:
            replyHandler(nil, "unknown command")
        }
    }

    // MARK: Haptics

    private static func triggerHaptic(_ style: String) {
        switch style {
        case "medium":
            let g = UIImpactFeedbackGenerator(style: .medium)
            g.prepare()
            g.impactOccurred()
        case "heavy":
            let g = UIImpactFeedbackGenerator(style: .heavy)
            g.prepare()
            g.impactOccurred()
        case "soft":
            let g = UIImpactFeedbackGenerator(style: .soft)
            g.prepare()
            g.impactOccurred()
        case "rigid":
            let g = UIImpactFeedbackGenerator(style: .rigid)
            g.prepare()
            g.impactOccurred()
        case "selection":
            let g = UISelectionFeedbackGenerator()
            g.prepare()
            g.selectionChanged()
        case "success":
            let g = UINotificationFeedbackGenerator()
            g.prepare()
            g.notificationOccurred(.success)
        case "warning":
            let g = UINotificationFeedbackGenerator()
            g.prepare()
            g.notificationOccurred(.warning)
        case "error":
            let g = UINotificationFeedbackGenerator()
            g.prepare()
            g.notificationOccurred(.error)
        default:
            let g = UIImpactFeedbackGenerator(style: .light)
            g.prepare()
            g.impactOccurred()
        }
    }

    // MARK: Native Share Sheet & Save to Photos

    private func resolveImage(from opts: [String: Any], completion: @escaping (UIImage?) -> Void) {
        if let rawB64 = opts["imageBase64"] as? String, !rawB64.isEmpty {
            let cleaned: String
            if let comma = rawB64.firstIndex(of: ","), rawB64.hasPrefix("data:") {
                cleaned = String(rawB64[rawB64.index(after: comma)...])
            } else {
                cleaned = rawB64
            }
            if let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters),
               let img = UIImage(data: data) {
                completion(img)
                return
            }
        }
        if let urlStr = opts["imageUrl"] as? String, !urlStr.isEmpty {
            let resolved: URL?
            if let abs = URL(string: urlStr), abs.scheme?.lowercased() == "https" || abs.scheme?.lowercased() == "http" {
                resolved = abs
            } else {
                resolved = URL(string: urlStr.hasPrefix("/") ? String(urlStr.dropFirst()) : urlStr, relativeTo: ComicsSite.home)?.absoluteURL
            }
            if let url = resolved {
                URLSession.shared.dataTask(with: url) { data, _, _ in
                    let img = data.flatMap { UIImage(data: $0) }
                    DispatchQueue.main.async { completion(img) }
                }.resume()
                return
            }
        }
        completion(nil)
    }

    private func handleShare(opts: [String: Any], replyHandler: @escaping (Any?, String?) -> Void) {
        resolveImage(from: opts) { [weak self] image in
            DispatchQueue.main.async {
                guard let self, let vc = self.presentingViewController else {
                    replyHandler(["ok": false, "error": "No active screen"], nil)
                    return
                }
                var items: [Any] = []
                if let image { items.append(image) }
                if let text = opts["text"] as? String, !text.isEmpty { items.append(text) }
                if let urlStr = opts["url"] as? String, let u = URL(string: urlStr) { items.append(u) }
                if items.isEmpty, let title = opts["title"] as? String, !title.isEmpty { items.append(title) }
                guard !items.isEmpty else {
                    replyHandler(["ok": false, "error": "Nothing to share"], nil)
                    return
                }
                let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
                if let pop = activity.popoverPresentationController {
                    pop.sourceView = vc.view
                    pop.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 1, height: 1)
                    pop.permittedArrowDirections = []
                }
                vc.present(activity, animated: true) {
                    replyHandler(["ok": true], nil)
                }
            }
        }
    }

    private func handleSaveToPhotos(opts: [String: Any], replyHandler: @escaping (Any?, String?) -> Void) {
        resolveImage(from: opts) { image in
            guard let image else {
                DispatchQueue.main.async { replyHandler(["ok": false, "error": "Could not load image"], nil) }
                return
            }
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                guard status == .authorized || status == .limited else {
                    DispatchQueue.main.async { replyHandler(["ok": false, "error": "Photos permission denied"], nil) }
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }) { success, error in
                    DispatchQueue.main.async {
                        if success {
                            Self.triggerHaptic("success")
                            replyHandler(["ok": true], nil)
                        } else {
                            replyHandler(["ok": false, "error": error?.localizedDescription ?? "Could not save image"], nil)
                        }
                    }
                }
            }
        }
    }

    private func send(_ event: [String: Any]) {
        guard let webView,
              let data = try? JSONSerialization.data(withJSONObject: event),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__noahNativeEvent && window.__noahNativeEvent(\(json));", completionHandler: nil)
    }
}
