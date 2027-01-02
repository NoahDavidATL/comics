import UIKit
import PDFKit

// MARK: - Page Turn setting (Slide / Curl)
//
// The native reader's Page Turn option lives in the reader's ⋮ page
// options menu. Slide is the reader as it shipped; Curl uses the real
// UIKit page-curl transition (UIPageViewController, .pageCurl), which
// follows the finger and completes or falls back by drag distance.

enum KHPageTurn: String, CaseIterable {
    case slide
    case curl

    var title: String {
        switch self {
        case .slide: return "Slide"
        case .curl: return "Curl"
        }
    }
}

let khReaderPageTurnKey = "kh.readerPageTurn"

func khStoredPageTurn(_ defaults: UserDefaults = .standard) -> KHPageTurn {
    KHPageTurn(rawValue: defaults.string(forKey: khReaderPageTurnKey) ?? "") ?? .slide
}

func khSavePageTurn(_ turn: KHPageTurn, _ defaults: UserDefaults = .standard) {
    defaults.set(turn.rawValue, forKey: khReaderPageTurnKey)
}

/// Curl runs only when chosen, in Full Page, with Guided View and Fill
/// Screen off. Guided View turns the curl off automatically; turning
/// Guided View off brings it back because the saved choice is kept.
func khReaderCurlActive(turn: KHPageTurn, mode: String, fill: Bool) -> Bool {
    turn == .curl && mode != "guided" && !fill
}

/// One curl "leaf". `page` is a 0-based comic page, or nil for the blank
/// sheet facing the cover (or the blank after an unpaired last page).
enum KHCurlLeaf: Equatable {
    case page(Int)
    case leadingBlank
    case trailingBlank

    var page: Int? {
        if case .page(let p) = self { return p }
        return nil
    }
}

/// The leaves shown at rest for the spread that contains `page`.
/// Single page: just that page. Two-page spine: the cover alone on the
/// right with a blank on the left, then 2-3, 4-5, … like PDFKit's
/// displaysAsBook pairing used by Slide.
func khCurlLeaves(page: Int, pageCount: Int, duo: Bool) -> [KHCurlLeaf] {
    let count = max(pageCount, 1)
    let p = min(max(page, 0), count - 1)
    if !duo { return [.page(p)] }
    if p == 0 { return [.leadingBlank, .page(0)] }
    let left = p % 2 == 1 ? p : p - 1
    if left + 1 < count { return [.page(left), .page(left + 1)] }
    return [.page(left), .trailingBlank]
}

/// The comic page a set of visible leaves reports as current: the first
/// real page (the left page of a spread, or the cover).
func khCurlCurrentPage(_ leaves: [KHCurlLeaf]) -> Int? {
    leaves.compactMap { $0.page }.min()
}

/// Where the reader's right-side toolbar (Share, then ⋮) starts.
/// It sits below the top bar, and on the closed Duo also below the
/// clock/status strip in the right rail. `rail` is the trailing rail inset.
func khReaderSideToolbarTop(topBarBottom: CGFloat, safeTop: CGFloat, railRight: CGFloat,
                            closedDuo: Bool) -> CGFloat {
    var top = max(topBarBottom, safeTop) + 10
    if closedDuo {
        // The closed Duo's rail carries the clock and status icons near
        // the top; keep the buttons clear of them.
        top = max(top, 64)
    }
    _ = railRight
    return top
}

// MARK: - Curl page content

/// One comic page (or blank) inside the curl controller, in a scroll
/// view so pinch zoom works. Reports zoom changes so the curl can be
/// switched off while a page is zoomed in.
final class KHCurlPageViewController: UIViewController, UIScrollViewDelegate {
    let leaf: KHCurlLeaf
    let scrollView = UIScrollView()
    let imageView = UIImageView()
    var onZoomChange: (() -> Void)?
    var alignment: KHCurlLeafAlignment = .center
    private var laidOutSize: CGSize = .zero

    init(leaf: KHCurlLeaf, image: UIImage?) {
        self.leaf = leaf
        super.init(nibName: nil, bundle: nil)
        imageView.image = image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    var isZoomed: Bool { scrollView.zoomScale > scrollView.minimumZoomScale + 0.01 }

    override func viewDidLoad() {
        super.viewDidLoad()
        let bg = UIColor(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)
        view.backgroundColor = bg
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 1
        scrollView.bouncesZoom = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = bg
        view.addSubview(scrollView)
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = leaf.page == nil ? bg : .white
        scrollView.addSubview(imageView)
        if leaf.page == nil {
            imageView.isHidden = true
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard scrollView.bounds.size != laidOutSize, scrollView.bounds.width > 0 else { return }
        laidOutSize = scrollView.bounds.size
        scrollView.zoomScale = 1
        layoutImage()
    }

    private func layoutImage() {
        let bounds = scrollView.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        var size = bounds.size
        if let image = imageView.image, image.size.width > 0, image.size.height > 0 {
            let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
            size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        }
        imageView.frame = CGRect(origin: .zero, size: size)
        scrollView.contentSize = size
        centerImage()
    }

    private func centerImage() {
        let bounds = scrollView.bounds
        let content = scrollView.contentSize
        var dx = max(0, (bounds.width - content.width) / 2)
        let dy = max(0, (bounds.height - content.height) / 2)
        if scrollView.zoomScale <= scrollView.minimumZoomScale + 0.01 {
            switch alignment {
            case .center: break
            case .spineRight: dx = max(0, bounds.width - content.width)
            case .spineLeft: dx = 0
            }
        }
        imageView.center = CGPoint(x: content.width / 2 + dx, y: content.height / 2 + dy)
    }

    func setImage(_ image: UIImage?) {
        imageView.image = image
        if !isZoomed { layoutImage() }
    }

    func resetZoom() {
        scrollView.setZoomScale(1, animated: false)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        leaf.page == nil ? nil : imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImage()
        onZoomChange?()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        onZoomChange?()
    }
}

/// Renders comic pages for the curl. Streaming pages that have not
/// arrived draw their placeholder (the streaming PDFPage subclass never
/// blocks), and a missing page becomes a plain placeholder, never a crash.
enum KHCurlPageRenderer {
    static func image(for page: PDFPage?, fitting size: CGSize, scale: CGFloat) -> UIImage {
        let box = CGSize(width: max(size.width, 1), height: max(size.height, 1))
        guard let page else { return placeholder(size: box) }
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return placeholder(size: box) }
        let fit = min(box.width / bounds.width, box.height / bounds.height)
        // Render at up to 2x the fitted size so a moderate pinch stays sharp.
        let target = CGSize(width: bounds.width * fit * min(scale, 2) * 1.5,
                            height: bounds.height * fit * min(scale, 2) * 1.5)
        let image = page.thumbnail(of: target, for: .mediaBox)
        if image.size.width < 1 || image.size.height < 1 { return placeholder(size: box) }
        return image
    }

    static func placeholder(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 32.0 / 255.0, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }
}

/// Hosts the UIPageViewController that performs the page curl.
final class KHReaderCurlController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    private(set) var pageViewController: UIPageViewController!
    let zoomScroll = UIScrollView()
    private let zoomContent = UIView()
    private var laidOutCurlSize: CGSize = .zero
    weak var document: PDFDocument?
    var duo = false
    /// Called with the new current page (0-based) after a curl settles.
    var onPageSettled: ((Int) -> Void)?
    var onZoomChange: (() -> Void)?
    private(set) var currentPage = 0
    private var builtDuo: Bool? = nil
    private var cache: [Int: UIImage] = [:]
    private var cacheSize: CGSize = .zero

    var pageCount: Int { document?.pageCount ?? 0 }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)
        zoomScroll.frame = view.bounds
        zoomScroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        zoomScroll.minimumZoomScale = 1
        zoomScroll.maximumZoomScale = 5
        zoomScroll.delegate = self
        zoomScroll.showsVerticalScrollIndicator = false
        zoomScroll.showsHorizontalScrollIndicator = false
        zoomScroll.contentInsetAdjustmentBehavior = .never
        zoomScroll.backgroundColor = .clear
        zoomScroll.panGestureRecognizer.isEnabled = false
        view.addSubview(zoomScroll)
        zoomContent.frame = view.bounds
        zoomScroll.addSubview(zoomContent)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleSpreadDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        zoomScroll.addGestureRecognizer(doubleTap)
        buildPageViewController()
    }

    private func buildPageViewController() {
        if let old = pageViewController {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        let spine: UIPageViewController.SpineLocation = duo ? .mid : .min
        let pvc = UIPageViewController(transitionStyle: .pageCurl,
                                       navigationOrientation: .horizontal,
                                       options: [.spineLocation: NSNumber(value: spine.rawValue)])
        pvc.dataSource = self
        pvc.delegate = self
        pvc.isDoubleSided = duo
        addChild(pvc)
        pvc.view.frame = zoomContent.bounds
        pvc.view.autoresizingMask = []
        pvc.view.backgroundColor = .clear
        zoomContent.addSubview(pvc.view)
        pvc.didMove(toParent: self)
        pageViewController = pvc
        builtDuo = duo
        show(page: currentPage)
    }

    /// Switch between single-page and two-page spine layouts.
    func setDuo(_ on: Bool) {
        duo = on
        if isViewLoaded, builtDuo != on {
            cache.removeAll()
            buildPageViewController()
        }
    }

    private func leafSize() -> CGSize {
        let b = view.bounds.size
        if duo { return CGSize(width: b.width / 2, height: b.height) }
        return b
    }

    func image(for page: Int?) -> UIImage? {
        guard let page else { return nil }
        let size = leafSize()
        if size != cacheSize {
            cache.removeAll()
            cacheSize = size
        }
        if let hit = cache[page] { return hit }
        let pdfPage = (page >= 0 && page < pageCount) ? document?.page(at: page) : nil
        let img = KHCurlPageRenderer.image(for: pdfPage, fitting: size, scale: traitCollection.displayScale)
        if cache.count > 12 { cache.removeAll() }
        cache[page] = img
        return img
    }

    private func makeController(_ leaf: KHCurlLeaf) -> KHCurlPageViewController {
        let vc = KHCurlPageViewController(leaf: leaf, image: image(for: leaf.page))
        if duo {
            let leaves = khCurlLeaves(page: currentPage, pageCount: max(pageCount, 1), duo: true)
            if let i = leaves.firstIndex(of: leaf) {
                vc.alignment = khCurlLeafAlignment(leafIndex: i, leafCount: leaves.count)
            } else if case .leadingBlank = leaf {
                vc.alignment = .spineRight
            } else {
                // Left pages are odd indices (1, 3, …); right pages are even (2, 4, …).
                if let p = leaf.page {
                    vc.alignment = (p % 2 == 1) ? .spineRight : .spineLeft
                } else {
                    vc.alignment = .spineLeft
                }
            }
        }
        vc.onZoomChange = { [weak self] in self?.onZoomChange?() }
        return vc
    }

    private func controllers(for page: Int) -> [UIViewController] {
        khCurlLeaves(page: page, pageCount: pageCount, duo: duo).map { makeController($0) }
    }

    /// Jump to the spread containing `page` without animation.
    func show(page: Int) {
        guard isViewLoaded, pageCount > 0 else { currentPage = max(0, page); return }
        let leaves = khCurlLeaves(page: page, pageCount: pageCount, duo: duo)
        currentPage = khCurlCurrentPage(leaves) ?? 0
        pageViewController.setViewControllers(leaves.map { makeController($0) },
                                              direction: .forward, animated: false)
        layoutCurlPageView()
        updateCurlEnabled()
    }

    /// Animated curl forward or back (arrows, edge taps, keys).
    func turn(forward: Bool) {
        guard isViewLoaded, pageCount > 0, let visible = pageViewController.viewControllers,
              let anchor = (forward ? visible.last : visible.first) as? KHCurlPageViewController else { return }
        if duo {
            // Two leaves per turn on the spine.
            let first = forward
                ? pageViewController(pageViewController, viewControllerAfter: anchor)
                : pageViewController(pageViewController, viewControllerBefore: anchor)
            guard let firstLeaf = first as? KHCurlPageViewController else { return }
            let second = forward
                ? pageViewController(pageViewController, viewControllerAfter: firstLeaf)
                : pageViewController(pageViewController, viewControllerBefore: firstLeaf)
            guard let secondLeaf = second else { return }
            let pair = forward ? [firstLeaf, secondLeaf] : [secondLeaf, firstLeaf]
            pageViewController.setViewControllers(pair, direction: forward ? .forward : .reverse, animated: true) { [weak self] done in
                if done { self?.settled() }
            }
            return
        }
        let next = forward
            ? pageViewController(pageViewController, viewControllerAfter: anchor)
            : pageViewController(pageViewController, viewControllerBefore: anchor)
        guard let target = next else { return }
        pageViewController.setViewControllers([target], direction: forward ? .forward : .reverse, animated: true) { [weak self] done in
            if done { self?.settled() }
        }
    }

    private func visibleLeaves() -> [KHCurlLeaf] {
        (pageViewController?.viewControllers ?? []).compactMap { ($0 as? KHCurlPageViewController)?.leaf }
    }

    private func settled() {
        if let page = khCurlCurrentPage(visibleLeaves()) {
            currentPage = page
            onPageSettled?(page)
        }
        updateCurlEnabled()
    }

    var anyPageZoomed: Bool {
        zoomScroll.zoomScale > 1.02
    }

    /// The curl does not fire while a page is zoomed in.
    func updateCurlEnabled() {
        let enabled = !anyPageZoomed
        for g in pageViewController?.gestureRecognizers ?? [] {
            if g is UIPanGestureRecognizer || g is UITapGestureRecognizer {
                g.isEnabled = enabled
            }
        }
        for vc in pageViewController?.viewControllers ?? [] {
            guard let page = vc as? KHCurlPageViewController else { continue }
            // While zoomed, one finger pans the zoomed page.
            page.scrollView.panGestureRecognizer.isEnabled = page.isZoomed
        }
    }

    /// Re-render pages after streaming delivers them or the file completes.
    func refreshImages(document: PDFDocument?) {
        self.document = document
        cache.removeAll()
        for vc in pageViewController?.viewControllers ?? [] {
            guard let page = vc as? KHCurlPageViewController else { continue }
            page.setImage(image(for: page.leaf.page))
        }
    }

    func invalidateLayout() {
        cache.removeAll()
        show(page: currentPage)
    }

    // Neighbour leaves. Single: 0, 1, 2, …
    // Duo spine: leadingBlank, 0, 1, 2, … and a trailing blank when the
    // last page has no partner (pageCount even).
    private func neighbour(of leaf: KHCurlLeaf, offset: Int) -> KHCurlLeaf? {
        let count = pageCount
        guard count > 0 else { return nil }
        switch leaf {
        case .leadingBlank:
            return offset > 0 ? .page(0) : nil
        case .trailingBlank:
            return offset < 0 && count >= 2 ? .page(count - 1) : nil
        case .page(let p):
            let n = p + offset
            if !duo {
                return (n >= 0 && n < count) ? .page(n) : nil
            }
            if n == -1 { return .leadingBlank }
            if n >= 0 && n < count { return .page(n) }
            if n == count && count % 2 == 0 { return .trailingBlank }
            return nil
        }
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerBefore viewController: UIViewController) -> UIViewController? {
        guard let vc = viewController as? KHCurlPageViewController,
              let leaf = neighbour(of: vc.leaf, offset: -1) else { return nil }
        return makeController(leaf)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            viewControllerAfter viewController: UIViewController) -> UIViewController? {
        guard let vc = viewController as? KHCurlPageViewController,
              let leaf = neighbour(of: vc.leaf, offset: 1) else { return nil }
        return makeController(leaf)
    }

    func pageViewController(_ pageViewController: UIPageViewController,
                            didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController],
                            transitionCompleted completed: Bool) {
        if completed { settled() }
    }
}


extension KHReaderCurlController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        scrollView === zoomScroll ? zoomContent : nil
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard scrollView === zoomScroll else { return }
        centerZoomContent()
        let zoomed = scrollView.zoomScale > 1.02
        scrollView.panGestureRecognizer.isEnabled = zoomed
        updateCurlEnabled()
        onZoomChange?()
    }

    @objc func handleSpreadDoubleTap(_ gesture: UITapGestureRecognizer) {
        if zoomScroll.zoomScale > 1.02 {
            zoomScroll.setZoomScale(1, animated: true)
            return
        }
        let point = gesture.location(in: zoomContent)
        let scale: CGFloat = 2.5
        let size = CGSize(width: zoomScroll.bounds.width / scale, height: zoomScroll.bounds.height / scale)
        let rect = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        zoomScroll.zoom(to: rect, animated: true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.size != laidOutCurlSize, view.bounds.width > 0 else { return }
        laidOutCurlSize = view.bounds.size
        zoomScroll.zoomScale = 1
        zoomContent.frame = view.bounds
        zoomScroll.contentSize = view.bounds.size
        layoutCurlPageView()
        centerZoomContent()
    }

    /// Size the curl controller to the visible page bounds so the curl
    /// starts at the page edge, not the screen edge. Two-page spreads are
    /// sized to the pair, which meets at the spine.
    func layoutCurlPageView() {
        guard let pvc = pageViewController, view.bounds.width > 0 else { return }
        let pageSize: CGSize
        if let page = document?.page(at: max(0, currentPage)) {
            let box = page.bounds(for: .mediaBox)
            pageSize = abs(page.rotation % 180) == 90 ? CGSize(width: box.height, height: box.width) : box.size
        } else {
            pageSize = CGSize(width: 2, height: 3)
        }
        let across = duo ? 2 : 1
        let rect = khReaderFittedPageRect(container: view.bounds.size, pageSize: pageSize, pagesAcross: across)
        if pvc.view.frame != rect {
            pvc.view.frame = rect
        }
    }
}

extension KHReaderCurlController {
    /// Center the fitted spread, and drop the centering inset to 0 once the
    /// zoomed content is larger than the screen so it can pan edge to edge.
    func centerZoomContent() {
        let bounds = zoomScroll.bounds.size
        let content = CGSize(width: zoomContent.frame.width, height: zoomContent.frame.height)
        let dx = max(0, (bounds.width - content.width) / 2)
        let dy = max(0, (bounds.height - content.height) / 2)
        let inset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        if zoomScroll.contentInset != inset {
            zoomScroll.contentInset = inset
        }
    }
}
