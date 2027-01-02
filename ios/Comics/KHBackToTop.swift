import UIKit
import WebKit

enum KHBackToTopLayout {
    static func isOpenLandscape(_ size: CGSize) -> Bool {
        size.width > size.height && min(size.width, size.height) > 600
    }

    static func threshold(height: CGFloat) -> CGFloat {
        min(300, max(120, height * 0.5))
    }

    static func shouldShow(window: CGSize, offset: CGFloat, insetTop: CGFloat, height: CGFloat) -> Bool {
        guard isOpenLandscape(window), height > 0 else { return false }
        return offset + insetTop > threshold(height: height)
    }
}

/// Shared Back to Top control for every native scrolling page in open Duo
/// landscape. Web pages retain their own Back to Top control.
@MainActor
final class KHBackToTop {
    static let shared = KHBackToTop()

    private var timer: Timer?
    private var observations: [ObjectIdentifier: (scroll: WeakScroll, observation: NSKeyValueObservation)] = [:]
    private weak var active: UIScrollView?
    private weak var activeWindow: UIWindow?
    private weak var attachedItem: UINavigationItem?

    private final class WeakScroll {
        weak var value: UIScrollView?
        init(_ value: UIScrollView) { self.value = value }
    }

    private lazy var barButton: UIBarButtonItem = {
        let item = UIBarButtonItem(image: UIImage(systemName: "chevron.up"), primaryAction: UIAction { [weak self] _ in
            self?.goToTop()
        })
        item.accessibilityLabel = "Back to Top"
        item.accessibilityIdentifier = "kh-back-to-top"
        item.tintColor = .white
        return item
    }()

    private lazy var fallback: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "chevron.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor(red: 28 / 255, green: 28 / 255, blue: 30 / 255, alpha: 0.9)
        button.layer.cornerRadius = 26
        button.accessibilityLabel = "Back to Top"
        button.accessibilityIdentifier = "kh-back-to-top"
        button.addAction(UIAction { [weak self] _ in self?.goToTop() }, for: .touchUpInside)
        return button
    }()

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
        timer = t
        RunLoop.main.add(t, forMode: .common)
        scan()
    }

    static func isPageScroll(_ scroll: UIScrollView) -> Bool {
        guard scroll.bounds.width >= 180, scroll.bounds.height >= 180,
              !(scroll is UITextView) else { return false }
        let horizontal = scroll.contentSize.width > scroll.bounds.width + 8 &&
            scroll.contentSize.height <= scroll.bounds.height + 8
        return !horizontal
    }

    /// Returns the vertical page containing a hit view. A web view means the
    /// foreground page supplies its own control, so no native control is needed.
    static func page(at hit: UIView) -> (scroll: UIScrollView?, web: Bool) {
        var chain: [UIScrollView] = []
        var view: UIView? = hit
        while let current = view {
            if current is WKWebView { return (nil, true) }
            if let scroll = current as? UIScrollView, isPageScroll(scroll) {
                chain.append(scroll)
            }
            view = current.superview
        }
        // Prefer the outer page unless only an inner vertical list scrolls.
        let page = chain.reversed().first { scroll in
            scroll.contentSize.height + scroll.adjustedContentInset.top +
                scroll.adjustedContentInset.bottom > scroll.bounds.height + 8
        } ?? chain.last
        return (page, false)
    }

    private func frontmost(in window: UIWindow) -> UIViewController? {
        var vc = window.rootViewController
        while let current = vc, let presented = current.presentedViewController,
              !presented.isBeingDismissed {
            if presented is UIAlertController { break }
            vc = presented
        }
        return vc
    }

    private func excluded(_ vc: UIViewController) -> Bool {
        let name = NSStringFromClass(type(of: vc))
        return name.contains("OfflineComicReaderViewController") ||
            name.contains("KHReaderLoadingViewController") ||
            name.contains("KHCoverFlowView") ||
            name.contains("KHIssueCoverViewer")
    }

    func scan() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }.filter { !$0.isHidden && $0.windowLevel == .normal }
        guard let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first,
              KHBackToTopLayout.isOpenLandscape(window.bounds.size),
              let front = frontmost(in: window), front.isViewLoaded,
              !excluded(front) else {
            active = nil
            clearControl()
            return
        }

        // Keep the control while an alert is displayed over the page.
        if front.presentedViewController is UIAlertController { return }

        var scrolls: [UIScrollView] = []
        collect(front.view, into: &scrolls)
        var seen = Set<ObjectIdentifier>()
        for scroll in scrolls {
            let id = ObjectIdentifier(scroll)
            seen.insert(id)
            if observations[id]?.scroll.value !== scroll {
                observations[id]?.observation.invalidate()
                let observation = scroll.observe(\UIScrollView.contentOffset, options: [.new]) { [weak self] sv, _ in
                    guard Thread.isMainThread else {
                        Task { @MainActor in self?.scan() }
                        return
                    }
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if self.active === sv {
                            self.updateVisibility()
                        } else if sv.isDragging || sv.isTracking {
                            self.active = sv
                            self.activeWindow = sv.window
                            self.updateVisibility()
                        }
                    }
                }
                observations[id] = (WeakScroll(scroll), observation)
            }
        }
        for id in Array(observations.keys) where !seen.contains(id) {
            observations[id]?.observation.invalidate()
            observations[id] = nil
        }

        if let nav = active.flatMap({ navigationController(for: $0) }),
           nav.transitionCoordinator != nil {
            // Re-evaluate after the navigation transition finishes.
            clearControl()
            active = nil
            return
        }

        let bounds = window.bounds
        let safe = window.safeAreaInsets
        let left = max(12, safe.left)
        let right = bounds.width - max(12, safe.right)
        let top = max(12, safe.top)
        let bottom = bounds.height - max(12, safe.bottom)
        let samples: [(CGFloat, CGFloat)] = [
            (0.50, 0.50), (0.35, 0.65), (0.65, 0.35),
            (0.20, 0.80), (0.80, 0.70), (0.50, 0.25), (0.50, 0.85)
        ]
        var votes: [ObjectIdentifier: Int] = [:]
        var pages: [ObjectIdentifier: UIScrollView] = [:]
        var webVotes = 0
        for sample in samples {
            let point = CGPoint(x: left + (right - left) * sample.0,
                                y: top + (bottom - top) * sample.1)
            guard let hit = window.hitTest(point, with: nil) else { continue }
            guard hit === front.view || hit.isDescendant(of: front.view) else { continue }
            let result = Self.page(at: hit)
            if result.web {
                webVotes += 1
            } else if let scroll = result.scroll {
                let id = ObjectIdentifier(scroll)
                votes[id, default: 0] += 1
                pages[id] = scroll
            }
        }
        let winner = votes.max { a, b in a.value < b.value }
        if let winner, winner.value > webVotes, let page = pages[winner.key] {
            active = page
        } else if webVotes > 0 {
            active = nil
        } else if let current = active, current.window === window,
                  current.isDescendant(of: front.view), Self.visible(current) {
            // A sticky header or other overlay may occupy the sample points.
        } else {
            // Fallback for pages whose content does not receive hit tests.
            active = scrolls.filter { scroll in
                Self.visible(scroll) && !scrolls.contains { other in
                    other !== scroll && scroll.isDescendant(of: other)
                }
            }.max { a, b in
                let ar = a.convert(a.bounds, to: window).intersection(window.bounds)
                let br = b.convert(b.bounds, to: window).intersection(window.bounds)
                return (ar.isNull ? 0 : ar.width * ar.height) < (br.isNull ? 0 : br.width * br.height)
            }
        }
        activeWindow = window
        updateVisibility()
    }

    private func collect(_ view: UIView, into out: inout [UIScrollView]) {
        if view.isHidden || view.alpha < 0.05 || view is WKWebView { return }
        if let scroll = view as? UIScrollView, Self.isPageScroll(scroll) {
            out.append(scroll)
        }
        for child in view.subviews { collect(child, into: &out) }
    }

    private static func visible(_ view: UIView) -> Bool {
        guard let window = view.window,
              view.convert(view.bounds, to: window).intersects(window.bounds) else { return false }
        var current: UIView? = view
        while let v = current {
            if v.isHidden || v.alpha < 0.05 { return false }
            current = v.superview
        }
        return true
    }

    private func navigationController(for view: UIView) -> UINavigationController? {
        var responder: UIResponder? = view
        while let current = responder {
            if let nav = current as? UINavigationController { return nav }
            if let vc = current as? UIViewController, let nav = vc.navigationController {
                return nav
            }
            responder = current.next
        }
        guard let window = view.window, let front = frontmost(in: window) else { return nil }
        var found: UINavigationController?
        func walk(_ vc: UIViewController) {
            if let nav = vc as? UINavigationController,
               let top = nav.topViewController, top.isViewLoaded,
               view === top.view || view.isDescendant(of: top.view) {
                found = nav
            }
            vc.children.forEach(walk)
        }
        walk(front)
        return found
    }

    private func updateVisibility() {
        guard let scroll = active, let window = activeWindow,
              scroll.window === window, Self.visible(scroll),
              KHBackToTopLayout.shouldShow(window: window.bounds.size,
                                           offset: scroll.contentOffset.y,
                                           insetTop: scroll.adjustedContentInset.top,
                                           height: scroll.bounds.height) else {
            clearControl()
            return
        }

        if let nav = navigationController(for: scroll), !nav.isNavigationBarHidden,
           let top = nav.topViewController {
            let item = top.navigationItem
            if attachedItem !== item { clearControl() }
            var items = item.rightBarButtonItems ?? []
            if !items.contains(where: { $0 === barButton }) {
                items.append(barButton)
                item.rightBarButtonItems = items
            }
            attachedItem = item
            fallback.removeFromSuperview()
        } else {
            if attachedItem != nil { clearControl() }
            let size: CGFloat = 52
            let right = window.safeAreaInsets.right
            let x = right >= 56
                ? window.bounds.width - right / 2 - size / 2
                : window.bounds.width - right - size - 16
            fallback.frame = CGRect(x: x, y: window.bounds.height * 0.36, width: size, height: size)
            if fallback.superview !== window { window.addSubview(fallback) }
            window.bringSubviewToFront(fallback)
        }
    }

    private func clearControl() {
        if let item = attachedItem {
            let remaining = (item.rightBarButtonItems ?? []).filter { $0 !== barButton }
            if remaining.count != (item.rightBarButtonItems ?? []).count {
                item.rightBarButtonItems = remaining
            }
        }
        attachedItem = nil
        fallback.removeFromSuperview()
    }

    func goToTop() {
        guard let scroll = active, scroll.window != nil else { return }
        Self.scrollToTop(scroll, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    static func scrollToTop(_ scroll: UIScrollView, animated: Bool) {
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        let top = CGPoint(x: scroll.contentOffset.x, y: -scroll.adjustedContentInset.top)
        scroll.setContentOffset(top, animated: animated)
        if !animated { scroll.layoutIfNeeded() }
    }
}
