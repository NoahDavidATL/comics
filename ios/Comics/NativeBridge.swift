import Foundation
import WebKit

/// Bridge between the Comics web app and the native download layer.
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
    private let store = OfflineComicStore.shared
    private let manager = BackgroundDownloadManager.shared

    override init() {
        super.init()
        manager.onEvent = { [weak self] event in self?.send(event) }
        PushNotificationManager.shared.onEvent = { [weak self] event in self?.send(event) }
    }

    /// Runs JavaScript in the page (used to tell the web app about push changes).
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
        version: 1,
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
        requestPushPermission: function () { return call('requestPushPermission'); }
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
        default:
            replyHandler(nil, "unknown command")
        }
    }

    private func send(_ event: [String: Any]) {
        guard let webView,
              let data = try? JSONSerialization.data(withJSONObject: event),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.__noahNativeEvent && window.__noahNativeEvent(\(json));", completionHandler: nil)
    }
}
