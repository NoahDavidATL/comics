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
        let controller = ComicsWebViewController()
        controller.appTab = tab
        return controller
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

    /// Which tab of the native shell this web view belongs to; set before the view loads.
    var appTab: AppTab = .home
    private var didAutoFocusSearch = false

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

    /// CB-131: set while a Search Quick Action should bring up the keyboard once #kh-q exists.
    private var searchKeyboardGeneration = 0
    private var searchKeyboardDeadline: Date?
    /// While the search focus poller runs: how many times the field was still
    /// missing, and whether the one-time location.hash nudge has been used.
    private var searchKeyboardAttempts = 0
    private var searchHashNudged = false

    /// Keeps AppRouter's picture of this web view's canGoBack current for the
    /// landscape rail's Back button.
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

    /// My List tab: the bounded poller that taps the Library page's
    /// own 'saved' tab once it renders (see beginMyListTabSelection).
    private var myListGeneration = 0
    private var myListDeadline: Date?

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
        // CB-131: a Home Screen Quick Action that launched the app loads its own screen first,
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
        } else if let route = launchRoute, let url = initialURL(for: route) {
            if appTab == .search, case .relativeURL(let rel) = route, rel == AppNavigationRouter.ShortcutType.search.relativePath {
                // Search Quick Action cold launch: the native search
                // root is already this tab's root — just load Home in
                // the (hidden) result layer.
                load(startURL)
            } else {
                if case .relativeURL(let rel) = route, rel == AppNavigationRouter.ShortcutType.search.relativePath {
                    beginSearchKeyboardFocus()
                }
                load(url)
            }
        } else {
            load(startURL)
        }
        AppRouter.shared.register(tab: appTab) { [weak self] route in
            self?.applyTabRoute(route)
        }

        // Feed the custom chrome: the landscape rail's Back button acts on this
        // web view (enabled only while it can go back) and its Scroll-to-Top
        // button scrolls this web view.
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
            self.handlePossibleCrossSectionURL(url)
        }
        if appTab == .search {
            // Back chain for the Search tab's web layer: web history
            // first, then pop back to the native search root.
            AppRouter.shared.registerChrome(tab: appTab, canGoBack: webView.canGoBack, goBack: { [weak self] in
                guard let self else { return }
                if self.webView.canGoBack {
                    self.webView.goBack()
                } else {
                    AppRouter.shared.showNativeSearchRoot()
                }
            }, scrollToTop: { [weak self] in
                self?.scrollWebViewToTop()
            })
            // Native Search: result taps from the native search screen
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
        } else {
            AppRouter.shared.registerChrome(tab: appTab, canGoBack: webView.canGoBack, goBack: { [weak self] in
                self?.webView.goBack()
            }, scrollToTop: { [weak self] in
                self?.scrollWebViewToTop()
            })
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

    /// The page this tab opens at when no launch route overrides it.
    private var startURL: URL {
        switch appTab {
        case .home:
            return ComicsSite.home
        case .search:
            // Native Search (Dec 29 2026): the tab's root is the native
            // search screen; this web view is its result layer, so it
            // just loads Home — no khsection=search sheet boot. (The
            // Search Quick Action lands on the native root directly.)
            return ComicsSite.home
        case .explore:
            return siteURL("explore") ?? ComicsSite.home
        case .library:
            return siteURL("library") ?? ComicsSite.home
        case .downloads:
            // The site's hash router initialises the Library tab from
            // #downloads at boot (and the Downloads Quick Action uses
            // the same route).
            return siteURL("library#downloads") ?? ComicsSite.home
        case .following:
            // Same: #following is honoured by the Library boot code
            // (and the site's follow notifications link here).
            return siteURL("library#following") ?? ComicsSite.home
        case .myList:
            // My List is the Library page's 'saved' tab. Unlike the
            // two above, the site does NOT initialise it from a hash,
            // so this web view loads the Library page and then taps
            // the page's own My List tab (beginMyListTabSelection) —
            // the same thing a user's tap does.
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
        if appTab == .myList { beginMyListTabSelection() }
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
        // The Search tab's root is the native search screen, which
        // focuses its own field; the web view underneath needs no
        // focus management (CB-131's web-sheet machinery is retired
        // for this tab).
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
        // Keep the shell's chrome hidden while this overlay is up (it is
        // cleared in dismissLaunchOverlay). The router already starts in
        // this state at cold launch; set it here too so the overlay and
        // the gate can never disagree.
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
        // failure), so this is the one place the shell's chrome gate
        // opens: the chrome fades in over the same 0.45s as the overlay's
        // fade-out, reading as a single transition.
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
        present(reader, animated: true)
        return true
    }

    private func handleRouterRoute(_ route: AppNavigationRouter.PendingRoute) {
        switch route {
        case .relativeURL(let rel):
            if rel == AppNavigationRouter.ShortcutType.search.relativePath {
                if appTab == .search {
                    // Search Quick Action: the native search root is
                    // the destination — pop the web layer back to it.
                    AppRouter.shared.showNativeSearchRoot()
                    return
                }
                beginSearchKeyboardFocus()
            } else {
                cancelSearchKeyboardFocus()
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
            // view into another section (SectionRouting decides —
            // including a Library sub-view's sidebar destination),
            // cancel the in-place load and deliver the URL to that
            // section's own tab instead, so the system bar's
            // selection always matches the content on screen. Only
            // the visible tab reroutes, and the Search tab's result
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
                cancelMyListTabSelection()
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
    /// URL there, and put this web view back on its own section
    /// (history back when possible — which also unwinds the
    /// pushState entry — otherwise its start page).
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
            load(startURL)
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

    // MARK: My List tab selection (build 22)

    /// The My List sidebar destination shows the Library page's
    /// 'saved' tab. The site does not initialise that tab from a URL
    /// hash (its hash router honours #downloads / #following at boot
    /// only), so this web view taps the page's own tab button once it
    /// renders — the site's own delegated click handler does the
    /// rest, exactly as for a user's tap (the site itself uses the
    /// same programmatic-click pattern for its #pr tab). If the list
    /// is empty the site renders no My List tab at all, and the page
    /// simply stays on A–Z, which is the site's own fallback.
    /// Modelled on the CB-131 search-focus poller: bounded retries
    /// while the page finishes rendering its tab bar.
    private func beginMyListTabSelection() {
        guard appTab == .myList else { return }
        myListGeneration += 1
        myListDeadline = Date().addingTimeInterval(6)
        attemptMyListTabSelection()
    }

    private func cancelMyListTabSelection() {
        myListGeneration += 1
        myListDeadline = nil
    }

    private func attemptMyListTabSelection() {
        guard let deadline = myListDeadline else { return }
        if Date() > deadline {
            myListDeadline = nil
            return
        }
        let generation = myListGeneration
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
            guard let self, self.myListGeneration == generation, self.myListDeadline != nil else { return }
            let state = result as? String
            if state == "clicked" || state == "already" {
                self.myListDeadline = nil
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.myListGeneration == generation else { return }
                self.attemptMyListTabSelection()
            }
        }
    }

    // MARK: System chrome form (build 22)

    /// The last chrome form this controller stamped on its page.
    private var reportedChromeForm: AppRouter.ChromeForm?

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
        // now, so the form the pages are stamped with — and the
        // strip the Back pill clusters against — is read from the
        // bar the system actually rendered for this window in this
        // pose, never decided or modelled by the shell. Layout
        // passes are when posture/rotation changes land, so the
        // reading refreshes here as well as on didFinish.
        if let tabBarController = tabBarController, let window = view.window {
            let bar = tabBarController.tabBar
            let frame = bar.convert(bar.bounds, to: window)
            AppRouter.shared.updateSystemBar(frame: frame, windowSize: window.bounds.size, for: appTab)
        }
        let form = AppRouter.shared.chromeForm
        if form != reportedChromeForm {
            reportedChromeForm = form
            applyChromeFormToPage()
        }
    }

    private func applyChromeFormToPage() {
        guard let form = reportedChromeForm else { return }
        let sidebar = form == .sidebar ? "true" : "false"
        let script = """
        document.documentElement.classList.toggle('kh-chrome-sidebar', \(sidebar));
        document.documentElement.classList.toggle('kh-chrome-bottom', !\(sidebar));
        """
        webView.evaluateJavaScript(script)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        showingOfflinePage = false
        // A fresh page starts with no kh-chrome-* class; stamp the shell's
        // current form even if no layout pass has intervened since load.
        reportedChromeForm = AppRouter.shared.chromeForm
        applyChromeFormToPage()
        BackgroundDownloadManager.shared.refreshCookies()
        if let url = webView.url, url.host?.lowercased() == ComicsSite.appHost {
            PushNotificationManager.shared.markWebReady()
            // Safety reset: if we navigated away from the reader, ensure screen sleep is re-enabled.
            if !url.path.hasPrefix("/read") {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
        attemptSearchKeyboardFocus()
        if appTab == .myList { beginMyListTabSelection() }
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
        // CB-131: warm launch onto the page already showing, changing only the Quick Action hash
        // (/home -> /home#search). Setting the hash fires the site's hashchange handler, which opens
        // Search, Continue Reading or Downloads, without reloading the page.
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
            webView.evaluateJavaScript("location.hash = " + literal + "[0];") { [weak self] _, _ in
                self?.attemptSearchKeyboardFocus()
            }
            return
        }
        load(target)
    }

    // MARK: CB-131 Search Quick Action keyboard

    /// Apps built with the iOS 16.4 SDK or later show the keyboard for a programmatic focus() made
    /// inside WKWebView.evaluateJavaScript (WebKit treats that evaluation as user-initiated).
    /// The page's own focus() while it loads is not, so the native side focuses #kh-q itself.
    /// No private API or runtime swizzling is used.
    private func beginSearchKeyboardFocus() {
        searchKeyboardGeneration += 1
        searchKeyboardDeadline = Date().addingTimeInterval(8)
        searchKeyboardAttempts = 0
        searchHashNudged = false
        attemptSearchKeyboardFocus()
    }

    /// If the search field is not on the page, ask the site to open Search via
    /// its hashchange handler, then run the usual keyboard focus poller.
    private func ensureSearchUIOpen() {
        let script = """
        (function () {
          if (document.getElementById('kh-q')) return 'open';
          if (location.hash !== '#search') { location.hash = 'search'; return 'nudged'; }
          return 'pending';
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self else { return }
            if (result as? String) != "open" || self.searchKeyboardDeadline == nil {
                self.beginSearchKeyboardFocus()
            }
        }
    }

    private func cancelSearchKeyboardFocus() {
        searchKeyboardGeneration += 1
        searchKeyboardDeadline = nil
    }

    private func attemptSearchKeyboardFocus() {
        guard let deadline = searchKeyboardDeadline else { return }
        let generation = searchKeyboardGeneration
        if Date() > deadline {
            searchKeyboardDeadline = nil
            return
        }
        let script = """
        (function () {
          var q = document.getElementById('kh-q');
          if (!q) return 'missing';
          if (document.activeElement === q) return 'already';
          try { q.focus({ preventScroll: true }); } catch (e) { q.focus(); }
          return document.activeElement === q ? 'focused' : 'waiting';
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self, self.searchKeyboardGeneration == generation, self.searchKeyboardDeadline != nil else { return }
            let state = result as? String
            if state == "focused" {
                self.searchKeyboardDeadline = nil
                if !self.webView.isFirstResponder { _ = self.webView.becomeFirstResponder() }
                return
            }
            if state == "already" {
                // The page focused it itself, which does not raise the keyboard. Blur and focus again
                // from this native evaluation so WebKit treats the focus as user-initiated.
                if !self.webView.isFirstResponder { _ = self.webView.becomeFirstResponder() }
                self.refocusSearchFieldFromNative(generation: generation)
                return
            }
            if state == "missing" {
                self.searchKeyboardAttempts += 1
                // The field never appeared: the load-time signal that should have
                // opened Search was lost on the way (the site's boot consumes the
                // #search fragment in several paths). Ask the site to open Search
                // through its own hashchange handler, once, and keep polling.
                if self.searchKeyboardAttempts >= 18 && !self.searchHashNudged {
                    self.searchHashNudged = true
                    self.webView.evaluateJavaScript("if (location.hash !== '#search') { location.hash = 'search'; }")
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, self.searchKeyboardGeneration == generation else { return }
                self.attemptSearchKeyboardFocus()
            }
        }
    }

    private func refocusSearchFieldFromNative(generation: Int) {
        let script = """
        (function () {
          var q = document.getElementById('kh-q');
          if (!q) return 'missing';
          if (document.activeElement === q) { try { q.blur(); } catch (e) {} }
          try { q.focus({ preventScroll: true }); } catch (e) { q.focus(); }
          return document.activeElement === q ? 'focused' : 'waiting';
        })()
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            guard let self, self.searchKeyboardGeneration == generation else { return }
            if (result as? String) == "focused" {
                self.searchKeyboardDeadline = nil
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    guard let self, self.searchKeyboardGeneration == generation else { return }
                    self.attemptSearchKeyboardFocus()
                }
            }
        }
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
