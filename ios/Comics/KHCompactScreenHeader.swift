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
    /// contentInset is the space already inside the screen above its
    /// first control. The resulting black gap to that control is 16 pt.
    func khCompactScreenHeader(contentInset: CGFloat = 3) -> some View {
        modifier(KHCompactHeaderSpacing(contentInset: contentInset))
    }
}

private struct KHCompactHeaderSpacing: ViewModifier {
    let contentInset: CGFloat
    @State private var topPadding: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.top, topPadding)
            .background {
                KHCompactHeaderProbe(contentInset: contentInset) { value in
                    if abs(topPadding - value) > 0.5 {
                        topPadding = value
                    }
                }
                .allowsHitTesting(false)
            }
    }
}

/// Title font shared by the Library, Search and Explore headers.
/// Home's "Evening Edition" is largeTitle bold (34pt); this is a bit smaller.
enum KHScreenTitle {
    static let font = UIFont.systemFont(ofSize: 28, weight: .bold)
}

private struct KHCompactHeaderProbe: UIViewControllerRepresentable {
    let contentInset: CGFloat
    let onPadding: (CGFloat) -> Void

    func makeUIViewController(context: Context) -> KHCompactHeaderController {
        let controller = KHCompactHeaderController()
        controller.contentInset = contentInset
        controller.onPadding = onPadding
        return controller
    }

    func updateUIViewController(_ controller: KHCompactHeaderController, context: Context) {
        controller.contentInset = contentInset
        controller.onPadding = onPadding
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
    /// Black space between the header band and the first control.
    private static let contentGap: CGFloat = 16
    /// Visible lower strip removed from the header band.
    private static let visibleBottomTrim: CGFloat = 8

    private weak var observedBar: UINavigationBar?
    private var observation: NSKeyValueObservation?
    private var applying = false
    private weak var adjustedHost: UIViewController?
    private var adjustedHostOriginalInset: CGFloat = 0
    private weak var adjustedBar: UINavigationBar?
    private var bottomCover: UIView?
    var contentInset: CGFloat = 3
    var onPadding: ((CGFloat) -> Void)?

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

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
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
        alignRootTitleLeading(bar)

        guard isClosedDuo(window) else {
            restoreSpacing()
            // The open Duo and other wide layouts need the same black
            // gap below the system header; only compact the bar itself
            // on the closed Duo.
            if isViewLoaded, view.window != nil, view.bounds.height > 0 {
                let contentTop = view.convert(view.bounds, to: window).minY
                let visibleBottom = bar.convert(bar.bounds, to: window).maxY
                let desiredTop = visibleBottom + Self.contentGap - contentInset
                let padding = max(0, min(80, desiredTop - contentTop))
                onPadding?((padding * window.screen.scale).rounded() / window.screen.scale)
            }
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

        // Cover the unused lower strip of the bar with the screen's
        // background, shortening the visible grey band.
        let cover = bottomCover ?? UIView()
        bottomCover = cover
        cover.isUserInteractionEnabled = false
        cover.accessibilityElementsHidden = true
        let isSearch = bar.topItem?.title == "Search"
        cover.backgroundColor = isSearch ? .black
            : UIColor(red: 11 / 255, green: 11 / 255, blue: 15 / 255, alpha: 1)
        cover.layer.zPosition = bar.layer.zPosition + 1
        if cover.superview !== nav.view {
            nav.view.addSubview(cover)
        }
        let navRect = bar.convert(bar.bounds, to: nav.view)
        let trim = min(Self.visibleBottomTrim, max(0, navRect.height - 40))
        let coverFrame = CGRect(x: navRect.minX, y: navRect.maxY - trim,
                                width: navRect.width, height: trim)
        if cover.frame != coverFrame { cover.frame = coverFrame }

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

        // Measure the actual positions: the host's additional safe area
        // alone did not move Library, Explore and Search below the bar.
        if isViewLoaded, view.window != nil, view.bounds.height > 0 {
            let contentTop = view.convert(view.bounds, to: window).minY
            let visibleBottom = bar.convert(bar.bounds, to: window).maxY - trim
            let desiredTop = visibleBottom + Self.contentGap - contentInset
            let padding = max(0, min(80, desiredTop - contentTop))
            onPadding?((padding * window.screen.scale).rounded() / window.screen.scale)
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


    /// iOS 26 keeps an inline title centered when it fits between the
    /// bar buttons, and moves it to the leading edge only when the
    /// buttons crowd it. Library has the comic count on the right, so
    /// its title sits on the far left; Explore and Search (as a tab)
    /// have no trailing buttons on the open Duo, so their titles were
    /// centered. Pin the root screen titles to the leading edge so
    /// Explore and Search match Library on every size.
    private func alignRootTitleLeading(_ bar: UINavigationBar) {
        guard let title = bar.topItem?.title,
              ["Library", "Explore", "Search"].contains(title) else { return }
        var labels: [UILabel] = []
        func walk(_ view: UIView) {
            if let label = view as? UILabel, label.text == title, !label.isHidden {
                labels.append(label)
            }
            view.subviews.forEach(walk)
        }
        walk(bar)
        guard let label = labels.first else { return }
        var target: UIView = label
        if let parent = label.superview, parent !== bar,
           parent.bounds.width <= label.bounds.width + 4 {
            target = parent
        }
        guard let container = target.superview else { return }
        let leading = max(16, bar.safeAreaInsets.left + 16)
        let current = container.convert(target.frame.origin, to: bar).x
        let dx = leading - current
        guard abs(dx) > 0.5 else { return }
        target.frame.origin.x += dx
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
        bottomCover?.removeFromSuperview()
        bottomCover = nil
        if let bar = adjustedBar {
            bar.transform = .identity
            bar.layer.mask = nil
        }
        adjustedBar = nil
    }
}
