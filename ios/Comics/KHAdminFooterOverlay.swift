import SwiftUI
import UIKit
import WebKit
import ObjectiveC

extension Notification.Name {
    static let khAdminReloaded = Notification.Name("khAdminReloaded")
}

/// The version line lives at the end of each page's scrolling content.
/// It scrolls with the page and is never pinned over the content.
/// Hidden while the reader is open.
@MainActor
enum KHAdminFooterOverlay {
    static func install() {
        KHScrollFooterInstaller.shared.start()
    }
}

@MainActor
final class KHScrollFooterInstaller {
    static let shared = KHScrollFooterInstaller()
    private var timer: Timer?
    private var links: [ObjectIdentifier: KHScrollFooterLink] = [:]

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { _ in
            Task { @MainActor in self.scan() }
        }
        scan()
    }

    private func scan() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let readerOpen = scenes.contains { Self.readerIsPresented(in: $0) } || AppRouter.shared.activeOnReader
        var seen = Set<ObjectIdentifier>()
        if !readerOpen {
            for scene in scenes {
                for window in scene.windows where !window.isHidden && window.windowLevel == .normal {
                    var scrolls: [UIScrollView] = []
                    Self.collect(window, into: &scrolls)
                    let outer = scrolls.filter { sv in
                        !scrolls.contains { other in other !== sv && sv.isDescendant(of: other) }
                    }
                    for sv in outer {
                        let id = ObjectIdentifier(sv)
                        seen.insert(id)
                        let link = links[id] ?? KHScrollFooterLink(scroll: sv)
                        links[id] = link
                        link.layout()
                    }
                }
            }
        }
        for (id, link) in links where !seen.contains(id) {
            link.remove()
            links[id] = nil
        }
    }

    private static func collect(_ view: UIView, into out: inout [UIScrollView]) {
        if view.isHidden || view.alpha < 0.05 { return }
        if let web = view as? WKWebView {
            // Web pages carry their own in-content version line.
            _ = web
            return
        }
        if let scroll = view as? UIScrollView, isPageScroll(scroll) {
            out.append(scroll)
        }
        for sub in view.subviews { collect(sub, into: &out) }
    }

    private static func isPageScroll(_ scroll: UIScrollView) -> Bool {
        guard scroll.bounds.height >= 180, scroll.bounds.width >= 180 else { return false }
        if scroll is UITextView { return false }
        let horizontal = scroll.contentSize.width > scroll.bounds.width + 8 && scroll.contentSize.height <= scroll.bounds.height + 8
        if horizontal { return false }
        if scroll.superview is WKWebView { return false }
        return true
    }

    private static func readerIsPresented(in scene: UIWindowScene) -> Bool {
        for window in scene.windows where window.windowLevel == .normal {
            var vc = window.rootViewController
            while let current = vc {
                if current is OfflineComicReaderViewController || current is KHReaderLoadingViewController {
                    return true
                }
                vc = current.presentedViewController
            }
        }
        return false
    }
}

@MainActor
final class KHScrollFooterLink {
    private weak var scroll: UIScrollView?
    private let host: UIHostingController<KHAdminVersionFooter>
    private let footerHeight: CGFloat = 44
    private var addedInset: CGFloat = 0
    private var appliedBottom: CGFloat = 0
    private var observations: [NSKeyValueObservation] = []

    init(scroll: UIScrollView) {
        self.scroll = scroll
        host = UIHostingController(rootView: KHAdminVersionFooter())
        host.view.backgroundColor = .clear
        host.view.isOpaque = false
        observations = [
            scroll.observe(\.contentSize, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layout() }
            },
            scroll.observe(\.bounds, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.layout() }
            },
        ]
    }

    func layout() {
        guard let scroll, scroll.window != nil else { return }
        if host.view.superview !== scroll {
            scroll.addSubview(host.view)
        }
        // The admin menu is a confirmation dialog, which needs a view controller.
        if host.parent == nil, let vc = scroll.khOwningViewController {
            vc.addChild(host)
            host.didMove(toParent: vc)
        }
        let width = scroll.bounds.width
        let y = scroll.contentSize.height
        let frame = CGRect(x: 0, y: y, width: width, height: footerHeight)
        if host.view.frame != frame { host.view.frame = frame }
        scroll.bringSubviewToFront(host.view)

        // Leave room after the content so the line can scroll fully into view.
        // If the scroll view resets its inset, add the room again once.
        if addedInset == 0 || abs(scroll.contentInset.bottom - appliedBottom) > 0.5 {
            scroll.contentInset.bottom += footerHeight
            addedInset = footerHeight
            appliedBottom = scroll.contentInset.bottom
        }
    }

    func remove() {
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        if let scroll, addedInset > 0 {
            scroll.contentInset.bottom = max(0, scroll.contentInset.bottom - addedInset)
        }
        host.view.removeFromSuperview()
        if host.parent != nil {
            host.willMove(toParent: nil)
            host.removeFromParent()
        }
    }
}

private extension UIView {
    var khOwningViewController: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let vc = current as? UIViewController { return vc }
            responder = current.next
        }
        return nil
    }
}
