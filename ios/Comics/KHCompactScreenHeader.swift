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
    /// Shared screen-title header for Library, Search and Explore:
    /// larger bold title (Noah, Dec 30 2026: "noticeably larger and
    /// bold, similar in weight to Evening Edition on Home but a bit
    /// smaller"), and a more compact header area on the closed Duo.
    func khCompactScreenHeader() -> some View {
        background(KHCompactHeaderProbe().frame(width: 0, height: 0).allowsHitTesting(false))
    }
}

/// Title font shared by the Library, Search and Explore headers.
/// Home's "Evening Edition" is largeTitle bold (34pt); this is a bit smaller.
enum KHScreenTitle {
    static let font = UIFont.systemFont(ofSize: 28, weight: .bold)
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
    private static let lift: CGFloat = 24
    /// Points trimmed from the bottom of the header band.
    private static let bottomTrim: CGFloat = 10

    private weak var observedBar: UINavigationBar?
    private var observation: NSKeyValueObservation?
    private var applying = false
    private var appliedInset: CGFloat = 0
    /// Top safe area before any adjustment, captured once.
    private var naturalBarY: CGFloat?
    private var naturalBarHeight: CGFloat?
    private var styledBar: UINavigationBar?
    private var savedStandard: UINavigationBarAppearance?
    private var savedScrollEdge: UINavigationBarAppearance?
    private var savedCompact: UINavigationBarAppearance?
    private var savedCompactScrollEdge: UINavigationBarAppearance?
    private var savedTitleAttributes: [NSAttributedString.Key: Any]?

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
        let portrait = window.bounds.height > window.bounds.width
        let simulatorName = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        if simulatorName.localizedCaseInsensitiveContains("duo") {
            return portrait
        }
        let insets = window.safeAreaInsets
        return portrait && insets.right >= 24 && insets.left < 20
    }

    func apply() {
        guard !applying else { return }
        guard let nav = navigationControllerAbove(), let window = nav.view.window else { return }
        let bar = nav.navigationBar
        observe(bar)

        guard isRootScreen(nav) else {
            restore()
            return
        }
        applyTitleStyle(bar)

        guard isClosedDuo(window) else {
            restoreSpacing()
            return
        }

        applying = true
        defer { applying = false }

        // The closed Duo keeps a tall empty band above the inline title,
        // and the bar extends well below it. Pull the bar up and shorten
        // it, then lift the screen content by the same amount so it stays
        // just under the bar.
        if naturalBarY == nil {
            naturalBarY = bar.frame.minY
            naturalBarHeight = bar.frame.height
        }
        let naturalBottom = (naturalBarY ?? 0) + (naturalBarHeight ?? bar.frame.height)
        // The bar starts at the top of the screen; the empty band is
        // inside it. Slide the whole bar up so the title sits near the
        // top, and shorten it so less space remains under the title.
        let targetY = (naturalBarY ?? 0) - Self.lift
        let targetHeight = max(44, (naturalBarHeight ?? bar.frame.height) - Self.bottomTrim)
        var frame = bar.frame
        if abs(frame.minY - targetY) > 0.5 || abs(frame.height - targetHeight) > 0.5 {
            frame.origin.y = targetY
            frame.size.height = targetHeight
            bar.frame = frame
        }
        let lift = max(0, naturalBottom - (targetY + targetHeight))
        if let host = nav.topViewController, abs(host.additionalSafeAreaInsets.top + lift) > 0.5 {
            host.additionalSafeAreaInsets.top = -lift
            appliedInset = -lift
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

    private func applyTitleStyle(_ bar: UINavigationBar) {
        guard styledBar !== bar else { return }
        restoreTitleStyle()
        styledBar = bar
        savedStandard = bar.standardAppearance
        savedScrollEdge = bar.scrollEdgeAppearance
        savedCompact = bar.compactAppearance
        savedCompactScrollEdge = bar.compactScrollEdgeAppearance
        savedTitleAttributes = bar.titleTextAttributes

        func styled(_ base: UINavigationBarAppearance?) -> UINavigationBarAppearance {
            let appearance = ((base ?? bar.standardAppearance).copy() as! UINavigationBarAppearance)
            var attrs = appearance.titleTextAttributes
            attrs[.font] = KHScreenTitle.font
            attrs[.foregroundColor] = UIColor.white
            appearance.titleTextAttributes = attrs
            return appearance
        }
        bar.standardAppearance = styled(bar.standardAppearance)
        bar.scrollEdgeAppearance = styled(bar.scrollEdgeAppearance ?? bar.standardAppearance)
        if let compact = bar.compactAppearance { bar.compactAppearance = styled(compact) }
        var attrs = bar.titleTextAttributes ?? [:]
        attrs[.font] = KHScreenTitle.font
        attrs[.foregroundColor] = UIColor.white
        bar.titleTextAttributes = attrs
    }

    private func restoreTitleStyle() {
        guard let bar = styledBar else { return }
        if let savedStandard { bar.standardAppearance = savedStandard }
        bar.scrollEdgeAppearance = savedScrollEdge
        bar.compactAppearance = savedCompact
        bar.compactScrollEdgeAppearance = savedCompactScrollEdge
        bar.titleTextAttributes = savedTitleAttributes
        styledBar = nil
    }

    func restore() {
        restoreTitleStyle()
        restoreSpacing()
    }

    private func restoreSpacing() {
        guard let nav = navigationControllerAbove() else { return }
        if appliedInset != 0 {
            nav.topViewController?.additionalSafeAreaInsets.top = 0
            appliedInset = 0
        }
        if let y = naturalBarY, let h = naturalBarHeight, let bar = observedBar {
            var frame = bar.frame
            if abs(frame.minY - y) > 0.5 || abs(frame.height - h) > 0.5 {
                frame.origin.y = y
                frame.size.height = h
                bar.frame = frame
            }
        }
    }
}
