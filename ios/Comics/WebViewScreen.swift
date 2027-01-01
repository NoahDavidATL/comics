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
    var tab: AppTab = .home

    func makeUIViewController(context: Context) -> ComicsWebViewController {
        // Retained by AppRouter (build 27): the same controller —
        // and the same WKWebView, with its page exactly as left —
        // comes back every time. A fresh controller here would mean
        // a fresh load, which is the reload Noah banned.
        AppRouter.shared.obtainWebController(for: tab)
    }
    func updateUIViewController(_ controller: ComicsWebViewController, context: Context) {}
}

final class ComicsWebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private var webView: WKWebView!
    private let bridge = NativeBridge()
    private let monitor = NWPathMonitor()
    private var isOnline = true
    private var showingOfflinePage = false
    private var lastRequested: URL = ComicsSite.home

    /// Which destination of the native shell this web view belongs
    /// to; set before the view loads (by AppRouter, which creates
    /// and retains these controllers).
    var appTab: AppTab = .home

    /// A cold-launch Search Quick Action: present the native search
    /// scene once this (Home) view has appeared.
    private var pendingPresentSearch = false

    /// A cold-launch Spotlight route whose comic is already downloaded: the native
    /// offline reader is presented over the home page once this view has appeared.
    private var pendingOfflineComicPath: String?

    private var launchOverlay: UIView?
    private var launchOverlayDismissed = false
    /// The launch overlay stays up until BOTH the first navigation has
    /// finished and the web app itself has signalled ready — didFinish alone
    /// fires when the bare document loads, well before the home content has
    /// rendered, which used to leave a big blank screen (Noah, Dec 29 2026).
    private var launchWebAppReady = false
    private var launchNavigationFinished = false
    private var launchDismissScheduled = false

    /// Keeps AppRouter's picture of this web view's canGoBack current for the
    /// toolbar's Back button.
    private var canGoBackObservation: NSKeyValueObservation?

    /// Keeps AppRouter's picture of this web view's scroll depth current
    /// for the shell's Scroll-to-Top pill. The pages scroll in the web
    /// view's own scroll view (window scrolling), so the native side can
    /// see the depth directly — no page-side scroll reporting needed.
    private var scrollObservation: NSKeyValueObservation?
    private var lastScrolledDown = false

    /// Watches the web view's URL for section switches that bypass the
    /// navigation policy delegate (the site's router changing the path
    /// via history.pushState), so those opens can still be routed
    /// through the tab switch (build 22). lastObservedPath separates
    /// real path changes from fragment-only ones, which are
    /// same-section business and never reroute here.
    private var urlObservation: NSKeyValueObservation?
    private var lastObservedPath: String?

    /// The bounded poller that taps the Library page's own 'saved'
    /// tab once it renders, when a route targets the My List
    /// sub-view (see beginSavedTabSelection).
    private var savedTabGeneration = 0
    private var savedTabDeadline: Date?

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        let launchBg = UIColor(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)
        view.backgroundColor = launchBg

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
        webView.backgroundColor = launchBg
        webView.scrollView.backgroundColor = launchBg
        webView.underPageBackgroundColor = launchBg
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
        bridge.presentingViewController = self
        bridge.onWebAppReady = { [weak self] in
            guard let self else { return }
            self.launchWebAppReady = true
            self.maybeDismissLaunchOverlay()
        }
        bridge.onOpenOfflineComic = { [weak self] path in self?.openOfflineComic(path: path) ?? false }
        bridge.onSearchDismissed = { [weak self] in
            guard let self else { return }
            AppRouter.shared.searchSheetDismissed(from: self.appTab)
        }

        // Only the tab the app launched into shows the native launch overlay.
        if appTab == AppRouter.shared.launchTab {
            setupLaunchOverlay(background: launchBg)
        }

        // PushNotificationManager.openURL is owned by AppRouter, which selects the
        // Home tab and delivers the tap to this controller as an AppTabRoute.push.

        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.isOnline = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "com.kody.comics.network"))

        BackgroundDownloadManager.shared.activate()
        // A Home Screen Quick Action that launched the app loads its own screen first,
        // instead of loading the tab's start page and navigating again once it finishes.
        // AppRouter took the launch route out of AppNavigationRouter; if it was aimed at
        // this tab, it becomes this tab's first load. Warm routes (Quick Actions,
        // Spotlight, push) arrive through AppRouter registration below.
        let launchRoute = AppRouter.shared.takeInitialRoute(for: appTab)
        if let route = launchRoute, case .comicPath(let path) = route, OfflineComicStore.shared.has(path) {
            // Spotlight only indexes downloaded comics: open the local file in the
            // native reader (presented in viewDidAppear) over a home page base,
            // instead of sending the web view to the /read page for a local file.
            pendingOfflineComicPath = path
            load(ComicsSite.home)
        } else if let route = launchRoute, case .relativeURL(let rel) = route,
                  rel == AppNavigationRouter.ShortcutType.search.relativePath {
            // Search Quick Action cold launch: there is no Search
            // tab — the launch tab is Home. Load its start page and
            // present the native search scene once it has appeared.
            pendingPresentSearch = true
            load(startURL)
        } else if let route = launchRoute, let url = initialURL(for: route) {
            load(url)
        } else {
            load(startURL)
        }
        AppRouter.shared.register(tab: appTab) { [weak self] route in
            self?.applyTabRoute(route)
        }

        // Feed the toolbar: its Back button acts on this web view
        // (enabled only while it can go back) and its Scroll-to-Top
        // action scrolls this web view.
        canGoBackObservation = webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] observed, _ in
            guard let self else { return }
            AppRouter.shared.updateCanGoBack(observed.canGoBack, for: self.appTab)
        }
        scrollObservation = webView.scrollView.observe(\.contentOffset, options: [.new]) { [weak self] scrollView, _ in
            guard let self else { return }
            // Report only threshold crossings (~600pt down), not every
            // scroll tick: the shell just needs to know whether its
            // Scroll-to-Top pill belongs on screen.
            let down = scrollView.contentOffset.y > 600
            if down != self.lastScrolledDown {
                self.lastScrolledDown = down
                AppRouter.shared.updateScrolledDown(down, for: self.appTab)
            }
        }
        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] observed, _ in
            guard let self, let url = observed.url else { return }
            // The reader route hides all shell navigation while it
            // is showing (ShellChrome); the report is per tab and
            // AppRouter surfaces the active tab's value.
            AppRouter.shared.updateOnReader(ShellChrome.isReaderPath(url.path), for: self.appTab)
            self.handlePossibleCrossSectionURL(url)
        }
        // Back chain: web history first. For the search scene's
        // result layer, the end of history pops back to the native
        // search form instead.
        AppRouter.shared.registerChrome(tab: appTab, canGoBack: webView.canGoBack, goBack: { [weak self] in
            guard let self else { return }
            if self.webView.canGoBack {
                self.webView.goBack()
            } else if self.appTab == .search {
                AppRouter.shared.showNativeSearchRoot()
            } else if self.appTab == .home {
                AppRouter.shared.showNativeHomeRoot()
            } else if self.appTab == .library {
                AppRouter.shared.showNativeLibraryRoot()
            } else if self.appTab == .explore {
                AppRouter.shared.showNativeExploreRoot()
            }
        }, scrollToTop: { [weak self] in
            self?.scrollWebViewToTop()
        })
        if appTab == .home {
            // Native Home (Phase 1): opens from the native Home
            // surface arrive as __khNativeOpen specs for this web
            // view — the Home tab's result layer — and a successful
            // open brings the layer forward. Downloaded issues open
            // in the native reader.
            AppRouter.shared.registerHomeNativeOpener { [weak self] spec, done in
                guard let self else { done(false); return }
                guard let data = try? JSONSerialization.data(withJSONObject: spec),
                      let json = String(data: data, encoding: .utf8) else {
                    done(false)
                    return
                }
                self.webView.evaluateJavaScript("window.__khNativeOpen ? window.__khNativeOpen(\(json)) : false") { result, _ in
                    let ok = (result as? NSNumber)?.boolValue ?? false
                    if ok { AppRouter.shared.setHomeWebVisible(true) }
                    done(ok)
                }
            }
            AppRouter.shared.registerHomeOfflineOpener { [weak self] path in
                self?.openOfflineComic(path: path) ?? false
            }
        }
        if appTab == .library {
            // Native Library (Phase 4): opens that have no native
            // surface arrive as __khNativeOpen specs for this web
            // view — the Library tab's result layer.
            AppRouter.shared.registerLibraryNativeOpener { [weak self] spec, done in
                guard let self else { done(false); return }
                guard let data = try? JSONSerialization.data(withJSONObject: spec),
                      let json = String(data: data, encoding: .utf8) else {
                    done(false)
                    return
                }
                self.webView.evaluateJavaScript("window.__khNativeOpen ? window.__khNativeOpen(\(json)) : false") { result, _ in
                    let ok = (result as? NSNumber)?.boolValue ?? false
                    if ok { AppRouter.shared.setLibraryWebVisible(true) }
                    done(ok)
                }
            }
            AppRouter.shared.registerLibraryOfflineOpener { [weak self] path in
                self?.openOfflineComic(path: path) ?? false
            }
        }
        if appTab == .explore {
            // Native Explore (Phase 5): opens that have no native
            // surface arrive as __khNativeOpen specs for this web
            // view — the Explore tab's result layer.
            AppRouter.shared.registerExploreNativeOpener { [weak self] spec, done in
                guard let self else { done(false); return }
                guard let data = try? JSONSerialization.data(withJSONObject: spec),
                      let json = String(data: data, encoding: .utf8) else {
                    done(false)
                    return
                }
                self.webView.evaluateJavaScript("window.__khNativeOpen ? window.__khNativeOpen(\(json)) : false") { result, _ in
                    let ok = (result as? NSNumber)?.boolValue ?? false
                    if ok { AppRouter.shared.setExploreWebVisible(true) }
                    done(ok)
                }
            }
            AppRouter.shared.registerExploreOfflineOpener { [weak self] path in
                self?.openOfflineComic(path: path) ?? false
            }
        }
        if appTab == .search {
            // Native Search: result taps from the native search form
            // arrive as __khNativeOpen specs for this web view, and
            // downloaded issues open in the native reader.
            AppRouter.shared.registerSearchNativeOpener { [weak self] spec, done in
                guard let self else { done(false); return }
                guard let data = try? JSONSerialization.data(withJSONObject: spec),
                      let json = String(data: data, encoding: .utf8) else {
                    done(false)
                    return
                }
                self.webView.evaluateJavaScript("window.__khNativeOpen ? window.__khNativeOpen(\(json)) : false") { result, _ in
                    done((result as? NSNumber)?.boolValue ?? false)
                }
            }
            AppRouter.shared.registerSearchOfflineOpener { [weak self] path in
                self?.openOfflineComic(path: path) ?? false
            }
        }
    }

    /// Scroll the web view to the top the way the site's own Back to Top button
    /// does: an open sheet scrolls itself, otherwise the page scrolls.
    private func scrollWebViewToTop() {
        let script = """
        (function () {
          var wraps = document.querySelectorAll('.sheet-wrap');
          for (var i = wraps.length - 1; i >= 0; i--) {
            if (!wraps[i].hidden) {
              var sh = wraps[i].querySelector('.sheet');
              if (sh) { sh.scrollTo({ top: 0, behavior: 'smooth' }); return 'sheet'; }
            }
          }
          window.scrollTo({ top: 0, behavior: 'smooth' });
          return 'page';
        })()
        """
        webView.evaluateJavaScript(script)
    }

    /// The page this destination opens at when no launch route
    /// overrides it. (The Downloads / Following / My List sub-views
    /// have no start URLs of their own — they are the Library page's
    /// sub-tabs, reached by routes delivered to the Library tab:
    /// library#downloads and library#following are honoured by the
    /// site's hash router at boot, and library#saved arms the
    /// saved-tab tap in applyTabRoute.)
    private var startURL: URL {
        switch appTab {
        case .home:
            return ComicsSite.home
        case .search:
            // The native search scene's result layer: it just loads
            // Home — the native form is the scene's root, and result
            // pages open here through __khNativeOpen.
            return ComicsSite.home
        case .explore:
            return siteURL("explore") ?? ComicsSite.home
        case .library:
            return siteURL("library") ?? ComicsSite.home
        }
    }

    /// Routes delivered by AppRouter for this tab.
    func applyTabRoute(_ route: AppTabRoute) {
        switch route {
        case .navigation(let route):
            handleRouterRoute(route)
        case .push(let raw):
            openPushURL(raw)
        }
        // A route into the Library page's My List sub-view
        // (library#saved): the site does not initialise that
        // sub-tab from the hash, so tap the page's own saved tab
        // once it renders (see beginSavedTabSelection).
        if appTab == .library,
           case .navigation(.relativeURL(let rel)) = route,
           rel.split(separator: "#").last == "saved" {
            beginSavedTabSelection()
        }
    }

    /// The site URL a launch route should open directly.
    private func initialURL(for route: AppNavigationRouter.PendingRoute) -> URL? {
        switch route {
        case .relativeURL(let rel):
            return siteURL(rel)
        case .comicPath(let path):
            var comps = URLComponents(url: ComicsSite.home.appendingPathComponent("read"), resolvingAgainstBaseURL: false)
            comps?.queryItems = [URLQueryItem(name: "path", value: path)]
            return comps?.url
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        BackgroundDownloadManager.shared.refreshCookies()
        AppNavigationRouter.shared.flushPending()
        if pendingPresentSearch {
            pendingPresentSearch = false
            AppRouter.shared.presentSearch()
        }
        if let path = pendingOfflineComicPath {
            pendingOfflineComicPath = nil
            openOfflineComic(path: path)
        }
    }

    // MARK: Native Launch Loading Overlay

    private func setupLaunchOverlay(background: UIColor) {
        let overlay = UIView(frame: view.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.backgroundColor = background

        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let iconImage = Self.loadBundledAppIcon() {
            let iconView = UIImageView(image: iconImage)
            iconView.contentMode = .scaleAspectFit
            iconView.layer.cornerRadius = 20
            iconView.clipsToBounds = true
            iconView.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                iconView.widthAnchor.constraint(equalToConstant: 84),
                iconView.heightAnchor.constraint(equalToConstant: 84),
            ])
            stack.addArrangedSubview(iconView)
        }

        let wordmark = UILabel()
        wordmark.text = "Comics"
        wordmark.textColor = .white
        wordmark.font = .systemFont(ofSize: 28, weight: .bold)
        stack.addArrangedSubview(wordmark)

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = UIColor.white.withAlphaComponent(0.75)
        spinner.startAnimating()
        stack.addArrangedSubview(spinner)

        overlay.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
        ])

        view.addSubview(overlay)
        launchOverlay = overlay
        // Track the overlay's state on the router (cleared in
        // dismissLaunchOverlay). Build 101: this state no longer
        // gates the shell's chrome — the tab bar and toolbar are
        // in the first frame regardless; the overlay only covers
        // this web view while its first page loads.
        AppRouter.shared.setLaunchOverlayVisible(true)

        // Last-resort fallback so the overlay can never get permanently stuck
        // if the page stalls outright. It is deliberately generous: Noah asked
        // for the spinner to stay until the page is actually ready, so this
        // only fires when readiness never arrives at all.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30.0) { [weak self] in
            self?.dismissLaunchOverlay()
        }
    }

    /// Dismisses the launch overlay once the page is genuinely ready to be
    /// seen: first navigation finished AND the web app's ready signal
    /// received. A short settle beat lets the first paint land, then the
    /// overlay fades out over the rendered page.
    private func maybeDismissLaunchOverlay() {
        guard launchWebAppReady, launchNavigationFinished, !launchDismissScheduled else { return }
        launchDismissScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.dismissLaunchOverlay()
        }
    }

    private static func loadBundledAppIcon() -> UIImage? {
        if let img = UIImage(named: "LaunchIcon") { return img }
        if let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String],
           let last = files.last,
           let img = UIImage(named: last) {
            return img
        }
        return UIImage(named: "AppIcon")
    }

    private func dismissLaunchOverlay() {
        guard !launchOverlayDismissed, let overlay = launchOverlay else { return }
        launchOverlayDismissed = true
        // Every dismissal path funnels through here (the ready-signal path
        // via maybeDismissLaunchOverlay, the 30s fallback, and load
        // failure). Build 101: the router state cleared here is the
        // overlay's own bookkeeping only — the shell's chrome has
        // been on screen since the first frame and does not fade
        // in with the overlay anymore.
        AppRouter.shared.setLaunchOverlayVisible(false)
        UIView.animate(withDuration: 0.45, delay: 0, options: [.curveEaseOut]) {
            overlay.alpha = 0
        } completion: { _ in
            overlay.removeFromSuperview()
            self.launchOverlay = nil
        }
    }

    // MARK: Offline Native Reader & App Routing

    @discardableResult
    private func openOfflineComic(path: String) -> Bool {
        guard let entry = OfflineComicStore.shared.entry(for: path),
              OfflineComicStore.shared.has(path) else {
            return false
        }
        let reader = OfflineComicReaderViewController(
            entry: entry,
            fileURL: OfflineComicStore.shared.fileURL(path)
        )
        // These opens (Search's downloaded results, the web view's
        // offline opens, Spotlight) used to keep progress only in
        // the reader's local page key. Save it the same way the
        // online presenter does, so it reaches the server (or the
        // durable queue while offline).
        KHOfflineProgressSync.wire(reader: reader, entry: entry, path: path)
        // Downloaded comics open instantly from the local copy: seed
        // the resume page from what is already on the device (the
        // local page key and the cached reads), never waiting on
        // the network.
        KHOfflineProgressSync.seedResumeLocally(path: path)
        let resumeKey = "offlineReaderPage:" + OfflineComicStore.key(for: path)
        reader.resumePageIndex = UserDefaults.standard.integer(forKey: resumeKey)
        present(reader, animated: true)
        return true
    }

    private func handleRouterRoute(_ route: AppNavigationRouter.PendingRoute) {
        switch route {
        case .relativeURL(let rel):
            if rel == AppNavigationRouter.ShortcutType.search.relativePath {
                // Search routes present the native search scene
                // (AppRouter.dispatch intercepts the Quick Action
                // before delivery; this covers any other path one
                // could arrive by). Inside the scene's own web view
                // the route just pops back to the native form.
                if appTab == .search {
                    AppRouter.shared.showNativeSearchRoot()
                } else {
                    AppRouter.shared.presentSearch()
                }
                return
            }
            openAppURL(rel)
        case .comicPath(let path):
            // Spotlight only indexes downloaded comics, so a Spotlight tap means the
            // PDF is already on this device: open it in the native reader regardless
            // of connectivity. The web /read page is only for comics not downloaded;
            // loading it for a local file could stall on a blank page when the
            // backend is slow, even though the file was on the phone all along.
            if OfflineComicStore.shared.has(path) {
                openOfflineComic(path: path)
                return
            }
            var comps = URLComponents(url: ComicsSite.home.appendingPathComponent("read"), resolvingAgainstBaseURL: false)
            comps?.queryItems = [URLQueryItem(name: "path", value: path)]
            if let url = comps?.url {
                showingOfflinePage = false
                load(url)
            }
        }
    }

    private func load(_ url: URL) {
        lastRequested = url
        webView.load(URLRequest(url: url))
    }

    func reloadForAdmin() {
        guard isViewLoaded, let webView, let url = webView.url,
              url.host?.lowercased() == URL(string: khSiteOrigin)?.host?.lowercased(),
              !url.path.hasPrefix("/read") else { return }
        let script = """
        try {
          localStorage.removeItem('kh:cache');
          localStorage.removeItem('kh:iix');
          localStorage.setItem('kh:catalog-fresh', String(Date.now() + 11 * 60 * 1000));
          var keys = [];
          for (var i = 0; i < sessionStorage.length; i++) {
            var k = sessionStorage.key(i);
            if (k && k.indexOf('kh:bk:') === 0) keys.push(k);
          }
          keys.forEach(function(k) { sessionStorage.removeItem(k); });
          if (sync) document.cookie = 'kc_index_sync=' + encodeURIComponent(sync) + '; Path=/; Max-Age=86400; SameSite=Lax';
          if (window.caches) {
            var names = await caches.keys();
            await Promise.all(names.filter(function(k) {
              return k.indexOf('kc-shell-') === 0 || k.indexOf('kc-lib-') === 0;
            }).map(function(k) { return caches.delete(k); }));
          }
          if (window.indexedDB) {
            await new Promise(function(resolve) {
              var timer = setTimeout(resolve, 1500);
              var done = function() { clearTimeout(timer); resolve(); };
              var rq = indexedDB.open('kc-json', 1);
              rq.onupgradeneeded = function() {
                var db = rq.result;
                if (!db.objectStoreNames.contains('kv')) db.createObjectStore('kv');
              };
              rq.onsuccess = function() {
                try {
                  var db = rq.result;
                  if (!db.objectStoreNames.contains('kv')) { db.close(); done(); return; }
                  var tx = db.transaction('kv', 'readwrite');
                  tx.objectStore('kv').clear();
                  tx.oncomplete = tx.onerror = tx.onabort = function() { db.close(); done(); };
                } catch (e) { done(); }
              };
              rq.onerror = rq.onblocked = done;
            });
          }
        } catch (e) {}
        return true;
        """
        let sync = UserDefaults.standard.string(forKey: "kh.indexSync") ?? ""
        webView.callAsyncJavaScript(script, arguments: ["sync": sync], in: nil, in: .page) { [weak self] _ in
            guard let self, let webView = self.webView, let current = webView.url,
                  !current.path.hasPrefix("/read") else { return }
            webView.reloadFromOrigin()
        }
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
            // Cross-section opens route through the tab switch
            // (build 22): when a navigation would take THIS tab's web
            // view into another section (SectionRouting decides),
            // cancel the in-place load and deliver the URL to that
            // section's own tab instead, so the system bar's
            // selection always matches the content on screen. Only
            // the visible tab reroutes, and the search scene's result
            // layer is exempt (its base page is another section's by
            // design; SectionRouting returns nil for it). Reloads
            // never reroute.
            let reroutable: [WKNavigationType] = [.linkActivated, .other, .backForward]
            if reroutable.contains(navigationAction.navigationType),
               AppRouter.shared.selectedTab == appTab,
               url.host?.lowercased() == ComicsSite.appHost,
               let target = SectionRouting.resolveTarget(
                   path: url.path, fragment: url.fragment, current: appTab.destination),
               target != appTab.destination {
                decisionHandler(.cancel)
                cancelSavedTabSelection()
                AppRouter.shared.openInTab(
                    AppTab.fromDestination(target),
                    relativeURL: Self.relativeString(for: url))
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

    // MARK: Cross-section routing fallback (build 22)

    /// Section switches that bypass decidePolicyFor — the site's
    /// router changing the path via history.pushState — surface here
    /// as URL changes. When the visible tab's web view lands on a
    /// different section's path, route the open through the tab
    /// switch after the fact: select the section's tab, deliver the
    /// URL there, and put this web view back on its own section by
    /// unwinding the history entry.
    ///
    /// The restore NEVER loads (build 27): a pushState entry is
    /// same-document, so history traversal re-renders this tab's
    /// own section from the live document — no fetch, no reload,
    /// page state intact. (Build 26 loaded the start page outright
    /// when there was no back item; that full reload on an ordinary
    /// return is exactly what Noah banned.)
    ///
    /// Path-level only: a fragment-only change (the Quick Action
    /// hash trick, in-page hash views like #search / #continue)
    /// never flips — lastObservedPath tracks that distinction.
    private func handlePossibleCrossSectionURL(_ url: URL) {
        let previousPath = lastObservedPath
        lastObservedPath = url.path
        guard previousPath != url.path,
              appTab != .search,
              AppRouter.shared.selectedTab == appTab,
              url.host?.lowercased() == ComicsSite.appHost,
              let target = SectionRouting.resolveTarget(
                  path: url.path, fragment: url.fragment, current: appTab.destination),
              target != appTab.destination else { return }
        AppRouter.shared.openInTab(
            AppTab.fromDestination(target),
            relativeURL: Self.relativeString(for: url))
        if webView.canGoBack {
            webView.goBack()
        } else {
            webView.evaluateJavaScript("if (window.history.length > 1) { window.history.back(); }")
        }
    }

    /// The site-relative route string for a same-host URL, in the
    /// shape AppNavigationRouter routes use ("library#downloads").
    /// The root path maps to "home" — the site's own route name for
    /// its home page; a bare "" is not a loadable route.
    private static func relativeString(for url: URL) -> String {
        var rel = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        if rel.isEmpty { rel = "home" }
        if let query = url.query, !query.isEmpty { rel += "?" + query }
        if let fragment = url.fragment, !fragment.isEmpty { rel += "#" + fragment }
        return rel
    }

    // MARK: Library 'saved' sub-view selection

    /// A route into the Library page's My List sub-view
    /// (library#saved) shows the page's 'saved' tab. The site does
    /// not initialise that tab from a URL hash (its hash router
    /// honours #downloads / #following at boot only), so this web
    /// view taps the page's own tab button once it renders — the
    /// site's own delegated click handler does the rest, exactly as
    /// for a user's tap (the site itself uses the same
    /// programmatic-click pattern for its #pr tab). If the list is
    /// empty the site renders no My List tab at all, and the page
    /// simply stays on A–Z, which is the site's own fallback.
    /// Bounded retries while the page finishes rendering its tab
    /// bar.
    private func beginSavedTabSelection() {
        guard appTab == .library else { return }
        savedTabGeneration += 1
        savedTabDeadline = Date().addingTimeInterval(6)
        attemptSavedTabSelection()
    }

    private func cancelSavedTabSelection() {
        savedTabGeneration += 1
        savedTabDeadline = nil
    }

    private func attemptSavedTabSelection() {
        guard let deadline = savedTabDeadline else { return }
        if Date() > deadline {
            savedTabDeadline = nil
            return
        }
        let generation = savedTabGeneration
        let script = """
        (function () {
          var b = document.querySelector('.seg [data-tab="saved"]');
          if (!b) return 'missing';
          if (b.getAttribute('aria-selected') === 'true') return 'already';
          b.click();
          return 'clicked';
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self, self.savedTabGeneration == generation, self.savedTabDeadline != nil else { return }
            let state = result as? String
            if state == "clicked" || state == "already" {
                self.savedTabDeadline = nil
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.savedTabGeneration == generation else { return }
                self.attemptSavedTabSelection()
            }
        }
    }

    // MARK: System chrome form (build 22)

    /// The last chrome form this controller stamped on its page.
    private var reportedChromeForm: AppRouter.ChromeForm?
    /// The last occupied strip (pt) stamped alongside the form.
    private var reportedChromeStrip: Int?

    /// The chrome is the REAL system tab bar / sidebar (build 22), so
    /// there is a system bar to measure — and this controller does:
    /// it reads the tab bar's rendered frame from its own
    /// UITabBarController and reports it through AppRouter, which
    /// derives the form from the frame. This controller just keeps
    /// its page stamped with that form (kh-chrome-sidebar /
    /// kh-chrome-bottom on <html>, which the site's sheet-inset logic
    /// keys on). Layout passes are when posture/rotation changes
    /// land, so the reading and the stamp refresh here as well as on
    /// didFinish.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Publish the REAL system tab bar's frame in window
        // coordinates (build 22): the chrome is the system component
        // now, so the form the pages are stamped with is read from
        // the bar the system actually rendered for this window in
        // this pose, never decided or modelled by the shell. Layout
        // passes are when posture/rotation changes land, so the
        // reading refreshes here as well as on didFinish.
        if let window = view.window, let frame = Self.renderedTabBarFrame(in: window) {
            AppRouter.shared.updateSystemBar(frame: frame, windowSize: window.bounds.size, for: appTab)
        }
        // Also follows the tab bar after the reader hides and restores it.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.view.window else { return }
            let router = AppRouter.shared
            if let enabled = KHSearchNavigation.usesBottomNavigation(window, previous: router.bottomSearchNavigation) {
                router.updateSearchNavigation(enabled)
            }
        }
        let form = AppRouter.shared.chromeForm
        let strip = Self.chromeStrip()
        if form != reportedChromeForm || strip != reportedChromeStrip {
            reportedChromeForm = form
            reportedChromeStrip = strip
            applyChromeFormToPage()
        }
    }

    /// The bar the system actually rendered, found in the window's
    /// own view tree (build 29 defect fix, Dec 30 2026). The old
    /// code read `tabBarController.tabBar` from this controller —
    /// but in the SwiftUI TabView shell the embedded controllers
    /// are not reliably parented under a UITabBarController, and in
    /// the sidebar form the controller's tabBar is not the rendered
    /// pill at all, so the measurement never landed: the form read
    /// as a bottom bar on every page, the site never applied its
    /// rail reserve (kh-rail keys on kh-chrome-sidebar), and page
    /// content ran full-width under the floating pill and off the
    /// right edge of the screen. The rendered bar lives in the
    /// window; measure it there.
    static func renderedTabBarFrame(in window: UIWindow) -> CGRect? {
        var found: CGRect? = nil
        func walk(_ view: UIView) {
            if found != nil { return }
            if let bar = view as? UITabBar, !bar.isHidden, bar.alpha > 0.01,
               bar.bounds.width > 0, bar.bounds.height > 0 {
                let frame = bar.convert(bar.bounds, to: window)
                if frame.intersects(window.bounds) {
                    found = frame
                    return
                }
            }
            for sub in view.subviews { walk(sub) }
        }
        walk(window)
        return found
    }

    /// The occupied strip the active window's bar takes on its
    /// side, from the router's current reading — published to the
    /// page alongside the form class so the reserve the site
    /// applies is the measured one.
    private static func chromeStrip() -> Int {
        guard AppRouter.shared.chromeForm == .sidebar,
              let reading = AppRouter.shared.systemBarReading else { return 0 }
        return Int(reading.occupiedStrip.rounded())
    }

    private func applyChromeFormToPage() {
        guard let form = reportedChromeForm else { return }
        let sidebar = form == .sidebar ? "true" : "false"
        let strip = reportedChromeStrip ?? 0
        let script = """
        document.documentElement.classList.toggle('kh-chrome-sidebar', \(sidebar));
        document.documentElement.classList.toggle('kh-chrome-bottom', !\(sidebar));
        document.documentElement.style.setProperty('--kh-chrome-strip', '\(strip)px');
        """
        webView.evaluateJavaScript(script)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        showingOfflinePage = false
        // A fresh page starts with no kh-chrome-* class; stamp the shell's
        // current form even if no layout pass has intervened since load.
        reportedChromeForm = AppRouter.shared.chromeForm
        reportedChromeStrip = Self.chromeStrip()
        applyChromeFormToPage()
        BackgroundDownloadManager.shared.refreshCookies()
        if let url = webView.url, url.host?.lowercased() == ComicsSite.appHost {
            PushNotificationManager.shared.markWebReady()
            // Safety reset: if we navigated away from the reader, ensure screen sleep is re-enabled.
            if !url.path.hasPrefix("/read") {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
        if appTab == .library { attemptSavedTabSelection() }
        launchNavigationFinished = true
        maybeDismissLaunchOverlay()
    }

    /// CB-119: a tapped notification carries a site-relative url (e.g. read?path=...).
    private func openPushURL(_ raw: String) {
        openAppURL(raw)
    }

    /// Opens a site-relative or same-host URL (from push notifications or Home Screen Quick Actions).
    private func siteURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let target: URL?
        if let absolute = URL(string: trimmed), let scheme = absolute.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            target = absolute
        } else {
            target = URL(string: trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed, relativeTo: ComicsSite.home)?.absoluteURL
        }
        guard let target, target.host?.lowercased() == ComicsSite.appHost else { return nil }
        return target
    }

    private func openAppURL(_ raw: String) {
        guard let target = siteURL(raw) else { return }
        showingOfflinePage = false
        // Warm route onto the page already showing, changing only the hash
        // (e.g. /library -> /library#downloads). Setting the hash fires the
        // site's hashchange handler, which shows the named sub-view without
        // reloading the page.
        if let current = webView.url,
           current.host?.lowercased() == ComicsSite.appHost,
           !showingOfflinePage,
           !webView.isLoading,
           target.fragment != nil,
           current.path == target.path,
           current.query == target.query,
           current.fragment != target.fragment,
           let fragment = target.fragment,
           let data = try? JSONSerialization.data(withJSONObject: [fragment]),
           let literal = String(data: data, encoding: .utf8) {
            lastRequested = target
            webView.evaluateJavaScript("location.hash = " + literal + "[0];")
            return
        }
        load(target)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadFailure(error)
    }

    /// If the site can't be reached (no network, and nothing cached to show), show a dark offline page
    /// where every saved comic can be tapped to read immediately in the native offline Comic Reader.
    private func handleLoadFailure(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if (ns.domain == "WebKitErrorDomain" && ns.code == 102) { return } // interrupted by another load
        dismissLaunchOverlay()
        guard !showingOfflinePage else { return }
        showingOfflinePage = true
        let items = OfflineComicStore.shared.entries().sorted { $0.savedAt > $1.savedAt }
        let rows = items.map { entry -> String in
            let title = entry.title.isEmpty ? (entry.path as NSString).lastPathComponent : entry.title
            let subtitle = entry.series.isEmpty ? "Saved on this device" : entry.series
            let pathAttr = Self.escapeAttr(entry.path)
            return """
            <button type="button" class="comic-card" data-path="\(pathAttr)">
              <span class="comic-title">\(Self.escape(title))</span>
              <span class="comic-sub">\(Self.escape(subtitle))</span>
            </button>
            """
        }.joined()
        let list = items.isEmpty
            ? "<p class=\"muted\">No comics are saved on this device yet.</p>"
            : "<h2>Saved on this device</h2><p class=\"muted\">Tap any saved comic below to read offline.</p><div class=\"cards\">\(rows)</div>"
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <style>
        body{margin:0;background:#0b0b0f;color:#eee;font:17px -apple-system,system-ui,sans-serif;padding:calc(40px + env(safe-area-inset-top)) 20px calc(40px + env(safe-area-inset-bottom))}
        h1{font-size:28px;margin:0 0 8px} h2{font-size:13px;text-transform:uppercase;letter-spacing:.08em;color:#9a9aa6;margin:28px 0 8px}
        .muted{color:#9a9aa6;margin:0 0 16px;font-size:15px;line-height:1.45}
        .cards{display:flex;flex-direction:column;gap:10px;margin-top:12px}
        .comic-card{display:flex;flex-direction:column;align-items:flex-start;gap:4px;width:100%;text-align:left;padding:14px 16px;background:#17171f;border:1px solid rgba(255,255,255,.08);border-radius:14px;color:#fff;font:inherit;-webkit-tap-highlight-color:transparent}
        .comic-card:active{background:#22222e}
        .comic-title{font-size:16px;font-weight:600;line-height:1.3}
        .comic-sub{font-size:13px;color:#9a9aa6}
        .retry{margin-top:24px;font:600 16px -apple-system;color:#000;background:#fff;border:0;border-radius:999px;padding:12px 26px}
        </style></head><body>
        <h1>Comics</h1><p class="muted">You're offline and the Comics library isn't available right now.</p>
        \(list)
        <button class="retry" onclick="location.href='\(lastRequested.absoluteString)'">Retry</button>
        <script>
        document.querySelectorAll('.comic-card').forEach(function(btn){
          btn.addEventListener('click', function(){
            var p = btn.getAttribute('data-path');
            if (p && window.NoahComicsNative && window.NoahComicsNative.openOfflineComic) {
              window.NoahComicsNative.openOfflineComic(p);
            }
          });
        });
        </script>
        </body></html>
        """
        webView.loadHTMLString(html, baseURL: ComicsSite.home)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttr(_ s: String) -> String {
        escape(s)
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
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
