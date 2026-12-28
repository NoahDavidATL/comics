import SwiftUI
import WebKit
import SafariServices
import Network

enum ComicsSite {
    static let home = URL(string: "https://comics--noah.kody.run/")!
    static let appHost = "comics--noah.kody.run"
    /// Sign in with Kody leaves the app host for kody.codes and comes back, so it stays in the web view.
    static let inAppHosts: Set<String> = ["comics--noah.kody.run", "kody.codes", "www.kody.codes"]

    static func staysInApp(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return true }
        if scheme == "about" || scheme == "blob" || scheme == "data" { return true }
        guard scheme == "https" || scheme == "http", let host = url.host?.lowercased() else { return false }
        return inAppHosts.contains(host)
    }
}

struct ComicsWebView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> ComicsWebViewController { ComicsWebViewController() }
    func updateUIViewController(_ controller: ComicsWebViewController, context: Context) {}
}

final class ComicsWebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private var webView: WKWebView!
    private let bridge = NativeBridge()
    private let monitor = NWPathMonitor()
    private var isOnline = true
    private var showingOfflinePage = false
    private var lastRequested: URL = ComicsSite.home

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // persistent cookies, localStorage and caches
        config.allowsInlineMediaPlayback = true
        config.applicationNameForUserAgent = "NoahComicsApp/1.0"
        let controller = config.userContentController
        controller.addUserScript(WKUserScript(source: NativeBridge.userScriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addScriptMessageHandler(bridge, contentWorld: .page, name: NativeBridge.handlerName)

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.underPageBackgroundColor = .black
        // Let the page's own viewport-fit=cover + env(safe-area-inset-*) handle the notch and home indicator.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = true
        // No pull-to-refresh: it would fight the reader's own gestures.
        webView.scrollView.refreshControl = nil
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        view.addSubview(webView)
        bridge.webView = webView
        PushNotificationManager.shared.openURL = { [weak self] raw in self?.openPushURL(raw) }

        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.isOnline = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "com.kody.comics.network"))

        BackgroundDownloadManager.shared.activate()
        load(ComicsSite.home)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        BackgroundDownloadManager.shared.refreshCookies()
    }

    private func load(_ url: URL) {
        lastRequested = url
        webView.load(URLRequest(url: url))
    }

    // MARK: navigation

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
        if navigationAction.targetFrame?.isMainFrame ?? true, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            if !ComicsSite.staysInApp(url) {
                decisionHandler(.cancel)
                present(SFSafariViewController(url: url), animated: true)
                return
            }
            if navigationAction.targetFrame != nil { lastRequested = url }
        } else if let scheme = url.scheme?.lowercased(), !["https", "http", "about", "blob", "data"].contains(scheme) {
            decisionHandler(.cancel)
            UIApplication.shared.open(url)
            return
        }
        decisionHandler(.allow)
    }

    /// Links that open a new window (target=_blank).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        if ComicsSite.staysInApp(url) {
            webView.load(navigationAction.request)
        } else if let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            present(SFSafariViewController(url: url), animated: true)
        } else {
            UIApplication.shared.open(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        showingOfflinePage = false
        BackgroundDownloadManager.shared.refreshCookies()
        if let host = webView.url?.host?.lowercased(), host == ComicsSite.appHost {
            PushNotificationManager.shared.markWebReady()
        }
    }

    /// CB-119: a tapped notification carries a site-relative url (e.g. read?path=...).
    /// Only pages on the Comics site open in the web view.
    private func openPushURL(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let target: URL?
        if let absolute = URL(string: trimmed), let scheme = absolute.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            target = absolute
        } else {
            target = URL(string: trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed, relativeTo: ComicsSite.home)?.absoluteURL
        }
        guard let target, target.host?.lowercased() == ComicsSite.appHost else { return }
        showingOfflinePage = false
        load(target)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }

    /// If the site can't be reached (no network, and nothing cached to show), show a dark offline page
    /// that lists the comics saved on this device and offers Retry.
    private func handleLoadFailure(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if (ns.domain == "WebKitErrorDomain" && ns.code == 102) { return } // interrupted by another load
        guard !showingOfflinePage else { return }
        showingOfflinePage = true
        let items = OfflineComicStore.shared.entries().sorted { $0.savedAt > $1.savedAt }
        let rows = items.map { "<li>\(Self.escape($0.title.isEmpty ? ($0.path as NSString).lastPathComponent : $0.title))</li>" }.joined()
        let list = items.isEmpty
            ? "<p class=\"muted\">No comics are saved on this device yet.</p>"
            : "<h2>Saved on this device</h2><ul>\(rows)</ul><p class=\"muted\">Connect to the internet and tap Retry to open them.</p>"
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <style>
        body{margin:0;background:#000;color:#eee;font:17px -apple-system,system-ui,sans-serif;padding:calc(40px + env(safe-area-inset-top)) 24px 40px}
        h1{font-size:28px;margin:0 0 8px} h2{font-size:15px;text-transform:uppercase;letter-spacing:.06em;color:#aaa;margin-top:32px}
        ul{padding-left:20px;line-height:1.6} .muted{color:#999}
        button{margin-top:24px;font:600 17px -apple-system;color:#000;background:#fff;border:0;border-radius:999px;padding:12px 28px}
        </style></head><body>
        <h1>Comics</h1><p class="muted">You're offline and the Comics library isn't available right now.</p>
        \(list)
        <button onclick="location.href='\(lastRequested.absoluteString)'">Retry</button>
        </body></html>
        """
        webView.loadHTMLString(html, baseURL: ComicsSite.home)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: JS dialogs (so confirm/alert in the site still work)

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }
}
