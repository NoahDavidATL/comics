import SwiftUI
import UIKit

extension Notification.Name {
    static let khAdminReloaded = Notification.Name("khAdminReloaded")
}

/// A small version line pinned above the bottom edge of every page,
/// so it stays reachable even when a list scrolls for a long time.
/// It lives in its own window so pushed pages and full-screen pages
/// (series, creator, character, event, publisher, Search) show it too.
/// Hidden while the reader is open.
@MainActor
enum KHAdminFooterOverlay {
    private static var overlay: KHFooterWindow?
    private static var timer: Timer?

    static func install() {
        guard overlay == nil else { return }
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { install() }
            return
        }
        let window = KHFooterWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: KHAdminVersionFooter())
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        overlay = window
        window.reposition()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
            Task { @MainActor in overlay?.reposition() }
        }
    }
}

final class KHFooterWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        // Let touches outside the version line reach the app underneath.
        if hit === self || hit === rootViewController?.view { return nil }
        return hit
    }

    func reposition() {
        guard let scene = windowScene else { return }
        let main = scene.windows.first { $0 !== self && !$0.isHidden && $0.windowLevel == .normal }
        let bounds = main?.bounds ?? scene.coordinateSpace.bounds
        if frame != bounds { frame = bounds }

        let readerOpen = AppRouter.shared.activeOnReader || Self.readerIsPresented(in: scene)
        isHidden = readerOpen
        guard !readerOpen, let host = rootViewController?.view else { return }

        let safe = main?.safeAreaInsets ?? safeAreaInsets
        var bottomLimit = bounds.height - safe.bottom
        var rightReserve = safe.right
        if let main, let bar = ComicsWebViewController.renderedTabBarFrame(in: main) {
            let bottomBar = bar.minY > bounds.height * 0.6 && bar.width > bar.height
            if bottomBar {
                bottomLimit = min(bottomLimit, bar.minY)
            } else if bar.minX > bounds.width * 0.5 {
                rightReserve = max(rightReserve, bounds.width - bar.minX)
            }
        }
        let height: CGFloat = 26
        let width = max(0, bounds.width - rightReserve)
        let target = CGRect(x: 0, y: bottomLimit - height, width: width, height: height)
        if host.frame != target { host.frame = target }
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
