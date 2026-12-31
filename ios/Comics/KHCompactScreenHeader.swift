import SwiftUI
import UIKit

// MARK: - Compact screen header (Noah, Dec 30 2026)
//
// "The space for the header area for each of these (Library, Search,
// Explore) can be reduced. Don't need as much padding or margin above
// and below the text."
//
// Those titles are the system navigation bar's inline title. On the
// closed iPhone Duo the status items sit in the right-edge rail, but
// the window still keeps a tall top safe area, so the bar starts well
// below the top of the screen and the bar itself is taller than its
// title needs. This probe, attached to the three root screens, pulls
// that bar up toward the top and shortens it, and only while the
// screen is the closed Duo (right safe-area rail, no left inset) and
// the screen is the root of its navigation stack, so pushed pages and
// regular iPhones keep the system layout.

extension View {
    /// Compact the system navigation bar header on the closed iPhone Duo.
    func khCompactScreenHeader() -> some View {
        background(KHCompactHeaderProbe().frame(width: 0, height: 0).allowsHitTesting(false))
    }
}

private struct KHCompactHeaderProbe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> KHCompactHeaderController {
        KHCompactHeaderController()
    }

    func updateUIViewController(_ controller: KHCompactHeaderController, context: Context) {
        controller.scheduleApply()
    }

    static func dismantleUIViewController(_ controller: KHCompactHeaderController, coordinator: ()) {
        controller.restore()
    }
}

final class KHCompactHeaderController: UIViewController {
    /// Space left above the title text after compacting.
    private static let topGap: CGFloat = 12
    /// How much shorter the bar becomes (split above and below the title).
    private static let barShrink: CGFloat = 12

    private weak var observedBar: UINavigationBar?
    private var observation: NSKeyValueObservation?
    private var applying = false
    private var originalBarHeight: CGFloat?
    private var appliedInset: CGFloat = 0
    private var link: CADisplayLink?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scheduleApply()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        scheduleApply()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        restore()
    }

    func scheduleApply() {
        DispatchQueue.main.async { [weak self] in
            self?.apply()
        }
    }

    private func navigationControllerAbove() -> UINavigationController? {
        var vc: UIViewController? = self
        while let current = vc {
            if let nav = current as? UINavigationController { return nav }
            if let nav = current.navigationController { return nav }
            vc = current.parent
        }
        return nil
    }

    /// Closed Duo: the system rail reserves space on the right edge only.
    private func isClosedDuo(_ window: UIWindow) -> Bool {
        let insets = window.safeAreaInsets
        return insets.right >= 24 && insets.left < 20 && window.bounds.height > window.bounds.width
    }

    func apply() {
        guard !applying else { return }
        guard let nav = navigationControllerAbove(), let window = nav.view.window else { return }
        let bar = nav.navigationBar
        observe(bar)

        guard isClosedDuo(window), isRootScreen(nav) else {
            restore()
            return
        }

        applying = true
        defer { applying = false }

        // Natural top safe area, without the adjustment we applied.
        let naturalTop = window.safeAreaInsets.top - appliedInset
        let lift = max(0, naturalTop - Self.topGap)
        if abs(nav.additionalSafeAreaInsets.top + lift) > 0.5 {
            nav.additionalSafeAreaInsets.top = -lift
            appliedInset = -lift
        }

        // Shorten the bar itself so there is less space under the title.
        var frame = bar.frame
        let currentHeight = frame.height
        if originalBarHeight == nil || currentHeight > (originalBarHeight ?? 0) + 0.5 {
            originalBarHeight = currentHeight
        }
        if let natural = originalBarHeight {
            let target = max(32, natural - Self.barShrink)
            if abs(currentHeight - target) > 0.5 {
                frame.size.height = target
                bar.frame = frame
                bar.setNeedsLayout()
            }
        }
    }

    /// Only the root screen of the stack gets the compact header.
    private func isRootScreen(_ nav: UINavigationController) -> Bool {
        nav.viewControllers.count <= 1
    }

    private func observe(_ bar: UINavigationBar) {
        guard observedBar !== bar else { return }
        observedBar = bar
        observation = bar.observe(\.bounds, options: [.new]) { [weak self] _, _ in
            self?.scheduleApply()
        }
    }

    func restore() {
        guard let nav = navigationControllerAbove() else { return }
        if appliedInset != 0 {
            nav.additionalSafeAreaInsets.top = 0
            appliedInset = 0
        }
        if let natural = originalBarHeight, let bar = observedBar, abs(bar.frame.height - natural) > 0.5 {
            var frame = bar.frame
            frame.size.height = natural
            bar.frame = frame
        }
    }
}
