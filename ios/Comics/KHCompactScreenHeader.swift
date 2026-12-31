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
    /// Move the whole bar up into the empty band at the top of the closed Duo.
    private static let lift: CGFloat = 26
    /// Further amount cut from the space below the title.
    private static let bottomTrim: CGFloat = 12
    /// Black space below the header band. With the pill rows' own
    /// 3–4 pt inset, Library and Explore pills sit 11–12 pt below it.
    private static let contentGap: CGFloat = 8

    private weak var observedBar: UINavigationBar?
    private var observation: NSKeyValueObservation?
    private var applying = false
    private weak var adjustedHost: UIViewController?
    private var adjustedHostOriginalInset: CGFloat = 0
    private weak var adjustedBar: UINavigationBar?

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

        // UINavigationController resets the bar's frame during its own
        // layout, but a transform stays applied. Move the bar (title and
        // buttons together) up, and move the screen content up by the
        // same amount plus a little more to trim the space under the title.
        let barShift = CGAffineTransform(translationX: 0, y: -Self.lift)
        if bar.transform != barShift {
            bar.transform = barShift
        }
        adjustedBar = bar

        // Hide the bottom strip of the bar's background so the dark band
        // ends closer to the title, leaving a black gap above the content.
        let visibleBottom = bar.bounds.height - Self.bottomTrim
        let maskFrame = CGRect(x: -100, y: -200,
                               width: bar.bounds.width + 200,
                               height: 200 + visibleBottom)
        let mask = bar.layer.mask ?? CALayer()
        if bar.layer.mask == nil || mask.frame != maskFrame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mask.backgroundColor = UIColor.black.cgColor
            mask.frame = maskFrame
            bar.layer.mask = mask
            CATransaction.commit()
        }

        if let host = nav.viewControllers.first {
            if adjustedHost !== host {
                restoreContentInset()
                adjustedHost = host
                adjustedHostOriginalInset = host.additionalSafeAreaInsets.top
            }
            let target = adjustedHostOriginalInset - (Self.lift + Self.bottomTrim) + Self.contentGap
            if abs(host.additionalSafeAreaInsets.top - target) > 0.5 {
                host.additionalSafeAreaInsets.top = target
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
            let appearance = (base ?? bar.standardAppearance).copy()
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

    private func restoreContentInset() {
        if let host = adjustedHost {
            host.additionalSafeAreaInsets.top = adjustedHostOriginalInset
        }
        adjustedHost = nil
    }

    private func restoreSpacing() {
        restoreContentInset()
        if let bar = adjustedBar {
            bar.transform = .identity
            bar.layer.mask = nil
        }
        adjustedBar = nil
    }
}
