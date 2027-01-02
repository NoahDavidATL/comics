import SwiftUI
import UIKit

// Approved (Noah, Jan 2 2027): only on the open Duo in landscape,
// event and series pages have no top-bar title and their content starts
// directly below the safe area. The navigation bar itself stays so its
// Back, Search and Back to Top buttons remain in the right-hand rail.
extension View {
    func khLandscapeDetailHeader() -> some View {
        background {
            KHLandscapeDetailProbe()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct KHLandscapeDetailProbe: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> KHLandscapeDetailController {
        KHLandscapeDetailController()
    }
    func updateUIViewController(_ controller: KHLandscapeDetailController, context: Context) {
        controller.schedule()
    }
    static func dismantleUIViewController(_ controller: KHLandscapeDetailController, coordinator: ()) {
        controller.stop()
        controller.restore()
    }
}

final class KHLandscapeDetailController: UIViewController {
    private var timer: Timer?
    private var active = false
    private weak var adjustedHost: UIViewController?
    private weak var adjustedItem: UINavigationItem?
    private var originalInset: CGFloat = 0
    private var appliedDelta: CGFloat = 0
    private var baselineTop: CGFloat?
    private var baselineSize: CGSize = .zero
    private var originalTitleView: UIView?
    private var originalStandard: UINavigationBarAppearance?
    private var originalScrollEdge: UINavigationBarAppearance?
    private var originalCompact: UINavigationBarAppearance?
    private var originalCompactScrollEdge: UINavigationBarAppearance?
    private var savedItemAppearance = false

    private lazy var emptyTitle: UIView = {
        let v = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 0))
        v.isUserInteractionEnabled = false
        v.accessibilityElementsHidden = true
        return v
    }()

    private lazy var transparent: UINavigationBarAppearance = {
        let a = UINavigationBarAppearance()
        a.configureWithTransparentBackground()
        a.titleTextAttributes = [.foregroundColor: UIColor.clear]
        a.largeTitleTextAttributes = [.foregroundColor: UIColor.clear]
        a.shadowColor = .clear
        return a
    }()

    override func loadView() {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        view = v
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        schedule()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        schedule()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        active = true
        schedule()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        active = true
        apply()
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.apply() }
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        active = false
        stop()
        restore()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func schedule() {
        DispatchQueue.main.async { [weak self] in self?.apply() }
    }

    private func owningHost() -> (UIViewController, UINavigationController)? {
        var vc: UIViewController? = self
        while let current = vc {
            if let nav = current.parent as? UINavigationController {
                return (current, nav)
            }
            vc = current.parent
        }
        return nil
    }

    func apply() {
        guard active, isViewLoaded, view.window != nil,
              let (host, nav) = owningHost(), let window = nav.view.window else { return }
        guard nav.topViewController === host else { return }

        let size = window.bounds.size
        var openLandscape = size.width > size.height && min(size.width, size.height) > 600
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotEventLandscape") {
            openLandscape = true
        }
        #endif
        guard openLandscape else {
            restore()
            return
        }

        let item = host.navigationItem
        if let previous = adjustedHost, previous !== host { restore() }
        if adjustedHost == nil {
            adjustedHost = host
            adjustedItem = item
            originalInset = host.additionalSafeAreaInsets.top
            appliedDelta = 0
        }
        if !savedItemAppearance {
            originalTitleView = item.titleView
            originalStandard = item.standardAppearance
            originalScrollEdge = item.scrollEdgeAppearance
            originalCompact = item.compactAppearance
            originalCompactScrollEdge = item.compactScrollEdgeAppearance
            savedItemAppearance = true
        }
        if item.titleView !== emptyTitle {
            originalTitleView = item.titleView
            item.titleView = emptyTitle
        }
        if item.standardAppearance !== transparent { item.standardAppearance = transparent }
        if item.scrollEdgeAppearance !== transparent { item.scrollEdgeAppearance = transparent }
        if item.compactAppearance !== transparent { item.compactAppearance = transparent }
        if item.compactScrollEdgeAppearance !== transparent { item.compactScrollEdgeAppearance = transparent }

        // Measure the original top before changing any insets. Reusing that
        // measurement prevents a feedback loop when UIKit clamps or delays
        // the resulting safe-area change.
        let hostTop = host.view.convert(CGPoint.zero, to: nav.view).y
        let currentSize = nav.view.bounds.size
        if baselineTop != nil && baselineSize != currentSize {
            host.additionalSafeAreaInsets.top = originalInset
            appliedDelta = 0
            baselineTop = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.apply()
            }
            return
        }
        if baselineTop == nil {
            let measured = hostTop + host.view.safeAreaInsets.top
            let bar = nav.navigationBar
            let barFrame = bar.convert(bar.bounds, to: nav.view)
            // The horizontal navigation bar determines the original top even
            // before the first SwiftUI layout pass has settled.
            if !bar.isHidden && !barFrame.isEmpty && barFrame.width >= nav.view.bounds.width - 1
                && barFrame.height < currentSize.height / 3 {
                baselineTop = max(measured, barFrame.maxY)
            } else {
                baselineTop = measured
            }
            baselineSize = currentSize
        }
        let unadjustedTop = baselineTop ?? hostTop
        var desiredTop = max(nav.view.convert(CGPoint(x: 0, y: window.safeAreaInsets.top), from: window).y, hostTop)
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotEventLandscape") {
            desiredTop = hostTop
        }
        #endif
        let delta = -max(0, unadjustedTop - desiredTop)
        if abs(delta - appliedDelta) > 0.5 {
            appliedDelta = delta
            host.additionalSafeAreaInsets.top = originalInset + delta
        }
    }

    func restore() {
        if let host = adjustedHost {
            host.additionalSafeAreaInsets.top = originalInset
        }
        if savedItemAppearance, let item = adjustedItem {
            if item.titleView === emptyTitle { item.titleView = originalTitleView }
            if item.standardAppearance === transparent { item.standardAppearance = originalStandard }
            if item.scrollEdgeAppearance === transparent { item.scrollEdgeAppearance = originalScrollEdge }
            if item.compactAppearance === transparent { item.compactAppearance = originalCompact }
            if item.compactScrollEdgeAppearance === transparent { item.compactScrollEdgeAppearance = originalCompactScrollEdge }
        }
        adjustedHost = nil
        adjustedItem = nil
        appliedDelta = 0
        baselineTop = nil
        baselineSize = .zero
        savedItemAppearance = false
        originalTitleView = nil
    }
}
