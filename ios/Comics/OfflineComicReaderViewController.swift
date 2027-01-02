import UIKit
import PDFKit

/// Native offline comic reader backed by PDFKit.
/// Used when the device is offline and the user taps a saved comic on the
/// offline screen or opens a saved comic from Spotlight while offline.
/// Never displays "PDF" in user-facing text.
final class OfflineComicReaderViewController: UIViewController {
    private let entry: OfflineComicStore.Entry
    private var fileURL: URL?
    private var streamingSource: KHStreamingPDFSource?
    private var streamingDocument: PDFDocument?

    private let pdfView = PDFView()
    private var pdfFullTop: NSLayoutConstraint?
    private var pdfFullBottom: NSLayoutConstraint?
    private var pdfBetweenTop: NSLayoutConstraint?
    private var pdfBetweenBottom: NSLayoutConstraint?
    private var pdfLeading: NSLayoutConstraint?
    private var pdfTrailing: NSLayoutConstraint?
    /// True after the reader has fitted the page once; later streamed
    /// redraws must not flash a different scale.
    private var userZoomed = false
    private var didFitOnce = false
    private let topBar = UIView()
    private let readerNavBar = UINavigationBar()
    private var fillTrailing: NSLayoutConstraint?
    private var sliderTrailing: NSLayoutConstraint?
    private var sliderLeading: NSLayoutConstraint?
    private var modeLeading: NSLayoutConstraint?
    private var navLeading: NSLayoutConstraint?
    private var navTrailing: NSLayoutConstraint?
    private let bottomBar = UIView()
    private let titleLabel = UILabel()
    private let pageLabel = UILabel()
    private let prevButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let emptyLabel = UILabel()

    private var chromeVisible = false
    private var previousIdleTimerDisabled = false

    /// Phase 3: the unified reader reports page turns and closing
    /// so the online presenter can save progress to the server.
    /// Nil for pure offline opens — behavior there is unchanged.
    var onProgressChange: ((_ pageIndex: Int, _ pageCount: Int) -> Void)?
    var onReaderClose: (() -> Void)?
    private var closeReported = false

    // MARK: Guided (panel) mode
    //
    // The web reader's three modes, ported: Full Page (paged,
    // fit), Fill Screen (cover-scale, pannable) and Guided View
    // (panel-by-panel steps from the web's own detector, run in
    // JavaScriptCore — see PanelDetector.swift). The mode button
    // names the mode it switches TO, like the web's (Guided shows
    // "Full Page", Full Page shows "Guided View"); Fill Screen is
    // its own toggle, as on the web. Mode and fill persist per
    // book kind (comics / magazines have separate saved modes on
    // the web too) and are written to the reader's server prefs
    // with the web's POST /api/prefs bodies.
    /// Server-cached steps by 1-based page, from /api/meta.
    var panelsByPage: [Int: KHPageSteps] = [:]
    /// The book's hand corrections (JSON), from /api/meta.
    var fixesJSON: String? = nil
    /// The panel to resume at on the resume page (from the
    /// server's saved progress), applied once steps resolve.
    var initialPanel: Int = 0
    /// 0-based page the presenter resolved for this open.
    /// When set, it wins over the device-local page key, so a
    /// page-change notification during document setup cannot
    /// wipe the saved spot before the reader jumps there.
    var resumePageIndex: Int? = nil
    /// False until the resume page has been applied and the
    /// view has laid out. Progress is not written before then,
    /// so opening cannot save page 1 over the saved spot.
    private var resumeSettled = false
    private var pendingResumeIndex: Int? = nil
    /// Guided-aware progress: page index, count, panel, step
    /// rect, mode, finished — the web reader's save fields.
    var onStepProgress: ((_ pageIndex: Int, _ pageCount: Int, _ panel: Int,
                          _ rect: KHPanelRect?, _ mode: String, _ finished: Bool) -> Void)?

    /// End-of-book hand-off: the presenter replaces this
    /// reader with the Up Next book (leaveBook's navigation).
    var onOpenNextBook: ((_ path: String) -> Void)?

    // MARK: Reader §6 surfaces (strip, slider, end card, duo)
    //
    // The web reader's bottom bar carries a page slider with a
    // scrub preview and a thumbnail strip that opens with the
    // bars; its end card arms on the last page and a second
    // Next leaves to Up Next; Duo pairs pages in landscape.
    private let stripScroll = UIScrollView()
    private let stripContent = UIView()
    private var stripCells: [Int: UIView] = [:]
    private var stripThumbs: [Int: UIImage] = [:]
    private var stripBuiltFor = -1
    private var stripWidth: NSLayoutConstraint?
    private let pageSlider = UISlider()
    private let scrubView = UIView()
    private let scrubImage = UIImageView()
    private let scrubLabel = UILabel()
    private var scrubbing = false
    private let spreadButton = UIButton(type: .system)
    private var duoWanted: Bool {
        get { UserDefaults.standard.object(forKey: "kh.readerDuo") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "kh.readerDuo") }
    }
    private var lastAtEnd = false
    private let endCard = UIView()
    private let endCover = UIImageView()
    private let endTitle = UILabel()
    private let endNextButton = UIButton(type: .system)
    private var endVisible = false
    private var endArmedMs = 0
    private var endDismissed = false
    private var nextResolved: KHNextBook? = nil
    private var nextFetched = false

    private var pdfDocument: PDFDocument?
    private var mode: String = "page"
    private var fill = false
    private var panelIndex = 0
    private var pageSwipe: UIPanGestureRecognizer?
    private let dimView = KHPanelDimView()
    private var swipeStartedAt: TimeInterval = 0
    private let guidedContainer = UIView()
    private let guidedImage = UIImageView()
    private var guidedPage: PDFPage?
    private var guidedLayoutSize: CGSize = .zero
    private var fillPanStart: CGRect = .zero
    private var guidedZoom = KHGuidedPinchZoom()
    private var guidedZoomKey: String?
    private var guidedZoomViewport: CGSize = .zero
    private let guidedPinch = UIPinchGestureRecognizer()
    private let disabledGuidedGestures = NSHashTable<UIGestureRecognizer>.weakObjects()
    private var guidedPinchStart: CGRect = .zero
    private var guidedPinchAnchor: CGPoint = .zero
    private var guidedPinchBlockedSwipe = false
    private var guidedPanStartZoomed = false
    private var fillPanMoved = false
    private var stepsByPage: [Int: KHPageSteps] = [:]   // 0-based page index
    private var stepWaiters: [Int: [() -> Void]] = [:]
    private var framing = false
    private var framedPageIndex: Int = -1   // page the last step frame targeted
    private let modeButton = UIButton(type: .system)
    private let fillButton = UIButton(type: .system)

    // MARK: Page Turn (Slide / Curl) and the right side toolbar
    private var pageTurn: KHPageTurn = khStoredPageTurn()
    private var curlController: KHReaderCurlController?
    private let curlTap = UITapGestureRecognizer()
    private let sideToolbar = UIView()
    private let shareButton = UIButton(type: .system)
    private let optionsButton = UIButton(type: .system)
    private var sideTop: NSLayoutConstraint?
    private var sideTrailing: NSLayoutConstraint?
    private let optionsMenu = KHReaderOptionsMenuView()
    /// Simulator screenshot hook: keep the options menu open.
    var debugKeepsOptionsMenuOpen = false

    private var curlActive: Bool {
        khReaderCurlActive(turn: pageTurn, mode: mode, fill: fill)
    }

    private var isMagazine: Bool {
        entry.path.hasPrefix("/Documents/Fun & Games/Magazines/")
    }
    private var modeDefaultsKey: String {
        isMagazine ? "kh.readerMode.magazine" : "kh.readerMode.comic"
    }

    private var pageDefaultsKey: String {
        "offlineReaderPage:" + OfflineComicStore.key(for: entry.path)
    }

    init(entry: OfflineComicStore.Entry, fileURL: URL) {
        self.entry = entry
        self.fileURL = fileURL
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    init(entry: OfflineComicStore.Entry,
         streamingSource: KHStreamingPDFSource,
         streamingDocument: PDFDocument) {
        self.entry = entry
        self.fileURL = nil
        self.streamingSource = streamingSource
        self.streamingDocument = streamingDocument
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { !chromeVisible }
    override var prefersHomeIndicatorAutoHidden: Bool { !chromeVisible }

    override func viewDidLoad() {
        super.viewDidLoad()
        let bg = UIColor(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)
        view.backgroundColor = bg

        mode = UserDefaults.standard.string(forKey: modeDefaultsKey)
            ?? khDefaultReaderMode(isMagazine: isMagazine)
        fill = UserDefaults.standard.bool(forKey: "kh.readerFill")

        pdfView.translatesAutoresizingMaskIntoConstraints = false
        pdfView.backgroundColor = bg
        pdfView.autoScales = true
        pdfView.displayMode = .singlePage
        pdfView.displayDirection = .horizontal
        pdfView.displaysPageBreaks = false
        pdfView.usePageViewController(false, withViewOptions: nil)
        view.addSubview(pdfView)

        // Full-page reading fits pages between the top bar and the bottom
        // controls, like the web reader shows whole pages. Guided View and
        // Fill Screen keep the full-screen PDF view.
        let fullTop = pdfView.topAnchor.constraint(equalTo: view.topAnchor)
        let fullBottom = pdfView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        let betweenTop = pdfView.topAnchor.constraint(equalTo: topBar.bottomAnchor)
        let betweenBottom = pdfView.bottomAnchor.constraint(equalTo: bottomBar.topAnchor)
        pdfFullTop = fullTop
        pdfFullBottom = fullBottom
        pdfBetweenTop = betweenTop
        pdfBetweenBottom = betweenBottom
        let leading = pdfView.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        let trailing = pdfView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        pdfLeading = leading
        pdfTrailing = trailing
        NSLayoutConstraint.activate([
            fullTop,
            leading,
            trailing,
            fullBottom,
        ])

        setupChrome()
        setupSideToolbar()
        setupCurl()

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        tap.require(toFail: doubleTap)
        pdfView.addGestureRecognizer(doubleTap)
        tap.cancelsTouchesInView = false
        pdfView.addGestureRecognizer(tap)

        // Horizontal swipes turn the page (or the panel, in Guided),
        // matching the web reader: a drag of more than 40pt that is
        // mostly horizontal. PDFKit's own paging swipe does nothing
        // in Guided, where the page-view controller is off.
        let swipe = UIPanGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
        swipe.delegate = self
        swipe.cancelsTouchesInView = false
        swipe.maximumNumberOfTouches = 1
        pdfView.addGestureRecognizer(swipe)
        pageSwipe = swipe
        guidedPinch.addTarget(self, action: #selector(handleGuidedPinch(_:)))
        guidedPinch.delegate = self
        guidedPinch.cancelsTouchesInView = false
        pdfView.addGestureRecognizer(guidedPinch)

        guidedContainer.isUserInteractionEnabled = false
        guidedContainer.clipsToBounds = true
        guidedContainer.backgroundColor = bg
        guidedContainer.isHidden = true
        guidedImage.contentMode = .scaleToFill
        guidedContainer.addSubview(guidedImage)
        view.insertSubview(guidedContainer, aboveSubview: pdfView)

        dimView.isUserInteractionEnabled = false
        dimView.backgroundColor = .clear
        view.insertSubview(dimView, aboveSubview: guidedContainer)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pageDidChange),
            name: .PDFViewPageChanged,
            object: pdfView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pdfScaleChanged),
            name: .PDFViewScaleChanged,
            object: pdfView
        )

        loadComic()
        setChromeVisible(false, animated: false)

        // Offline opens arrive without /api/meta data: fetch the
        // cached panels + corrections for Guided when we can.
        if panelsByPage.isEmpty, fixesJSON == nil, !entry.id.isEmpty {
            let path = entry.path
            Task { [weak self] in
                guard let meta = await NativeSearchStore.shared.fetchBookMeta(path: path)
                else { return }
                await MainActor.run {
                    guard let self else { return }
                    self.panelsByPage = meta.panels
                    self.fixesJSON = meta.fixesJSON
                    if self.mode == "guided" {
                        self.stepsByPage.removeAll()
                        self.ensureStepsForCurrentPage { self.frameCurrentStep() }
                    }
                }
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        resetScrubPreview()
        NotificationCenter.default.removeObserver(self, name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIScene.willDeactivateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resetScrubPreview), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resetScrubPreview), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resetScrubPreview), name: UIScene.willDeactivateNotification, object: nil)
        // PDFKit finishes its own page setup as the reader
        // appears; re-apply the saved page after that settles.
        if pendingResumeIndex != nil {
            applyPendingResume()
            DispatchQueue.main.async { [weak self] in self?.finishResumeIfShowing() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                self.applyPendingResume()
                self.pendingResumeIndex = nil
                self.resumeSettled = true
                if self.mode == "guided" || self.fill { self.frameCurrentStep() }
                self.updatePageIndicator()
            }
        }
        previousIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        becomeFirstResponder()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = previousIdleTimerDisabled
        if isBeingDismissed && !closeReported {
            closeReported = true
            streamingSource?.cancel()
            // The web flushes queued panel saves on pagehide; the
            // native reader flushes its panel queue on close.
            Task { await NativeSearchStore.shared.flushPanels() }
            onReaderClose?()
        }
    }

    deinit {
        streamingSource?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    private func setupChrome() {
        let barColor = UIColor(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 0.92)

        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = barColor
        view.addSubview(topBar)

        titleLabel.isHidden = true

        // System navigation bar: iOS lays its items out inside the safe
        // area, so Share stays clear of the Duo's right-edge status/nav
        // rail in open landscape (and of the status strip in portrait).
        readerNavBar.translatesAutoresizingMaskIntoConstraints = false
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.titleTextAttributes = [.foregroundColor: UIColor.white, .font: UIFont.systemFont(ofSize: 16, weight: .semibold)]
        readerNavBar.standardAppearance = appearance
        readerNavBar.scrollEdgeAppearance = appearance
        readerNavBar.compactAppearance = appearance
        readerNavBar.tintColor = .white
        let item = UINavigationItem(title: entry.title.isEmpty ? (entry.path as NSString).lastPathComponent : entry.title)
        let backLabel = UIButton(type: .system)
        var backConfig = UIButton.Configuration.plain()
        backConfig.image = UIImage(systemName: "chevron.backward")
        backConfig.title = "Library"
        backConfig.imagePadding = 3
        backConfig.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 4)
        backConfig.baseForegroundColor = .white
        backLabel.configuration = backConfig
        backLabel.accessibilityLabel = "Back to Library"
        backLabel.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        let backItem = UIBarButtonItem(customView: backLabel)
        // Plain text + chevron: no glass capsule behind the Library exit.
        if #available(iOS 26.0, *) {
            backItem.hidesSharedBackground = true
        }
        item.leftBarButtonItem = backItem
        // Share moved to the right side toolbar (below the clock/status strip).
        readerNavBar.items = [item]
        view.addSubview(readerNavBar)

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backgroundColor = barColor
        view.addSubview(bottomBar)

        prevButton.translatesAutoresizingMaskIntoConstraints = false
        prevButton.setImage(KHActionIcon.previous.uiImage(), for: .normal)
        prevButton.tintColor = .white
        prevButton.accessibilityLabel = "Previous Page"
        prevButton.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)

        nextButton.translatesAutoresizingMaskIntoConstraints = false
        nextButton.setImage(KHActionIcon.next.uiImage(), for: .normal)
        nextButton.tintColor = .white
        nextButton.accessibilityLabel = "Next Page"
        nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)

        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        pageLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        pageLabel.textAlignment = .center
        pageLabel.text = "Loading Comic…"
        pageLabel.adjustsFontSizeToFitWidth = true
        pageLabel.minimumScaleFactor = 0.75

        modeButton.translatesAutoresizingMaskIntoConstraints = false
        modeButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        modeButton.setTitleColor(.white, for: .normal)
        modeButton.addTarget(self, action: #selector(modeTapped), for: .touchUpInside)

        fillButton.translatesAutoresizingMaskIntoConstraints = false
        fillButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        fillButton.setTitle("Fill Screen", for: .normal)
        fillButton.setTitleColor(.white, for: .normal)
        fillButton.accessibilityLabel = "Fill Screen"
        fillButton.addTarget(self, action: #selector(fillTapped), for: .touchUpInside)
        // Fill Screen and Two-Page Spread now live in the ⋮ page options menu.
        fillButton.isHidden = true
        fillButton.isAccessibilityElement = false

        bottomBar.addSubview(prevButton)
        bottomBar.addSubview(pageLabel)
        bottomBar.addSubview(nextButton)
        bottomBar.addSubview(modeButton)
        bottomBar.addSubview(fillButton)

        // Thumbnail strip (opens with the bars, like the web's
        // openStrip) + the page slider with its scrub preview.
        stripScroll.translatesAutoresizingMaskIntoConstraints = false
        stripScroll.showsHorizontalScrollIndicator = false
        stripScroll.alwaysBounceHorizontal = true
        stripScroll.delaysContentTouches = false
        stripScroll.canCancelContentTouches = true
        stripScroll.isScrollEnabled = true
        stripScroll.isDirectionalLockEnabled = true
        // Tap on the strip itself, so the scroll view's pan still wins a drag.
        let stripTap = UITapGestureRecognizer(target: self, action: #selector(stripTapped(_:)))
        stripTap.cancelsTouchesInView = false
        stripScroll.addGestureRecognizer(stripTap)
        bottomBar.addSubview(stripScroll)
        stripContent.translatesAutoresizingMaskIntoConstraints = false
        stripScroll.addSubview(stripContent)

        pageSlider.translatesAutoresizingMaskIntoConstraints = false
        pageSlider.minimumTrackTintColor = .white
        pageSlider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.25)
        pageSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        pageSlider.addTarget(self, action: #selector(sliderEnded), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let sliderRelease = UILongPressGestureRecognizer(target: self, action: #selector(sliderTouchEnded(_:)))
        sliderRelease.minimumPressDuration = 0
        sliderRelease.cancelsTouchesInView = false
        sliderRelease.delegate = self
        pageSlider.addGestureRecognizer(sliderRelease)
        bottomBar.addSubview(pageSlider)

        spreadButton.translatesAutoresizingMaskIntoConstraints = false
        spreadButton.setImage(KHActionIcon.spread.uiImage(), for: .normal)
        spreadButton.tintColor = .white
        spreadButton.accessibilityLabel = "Two-Page Spread"
        spreadButton.addTarget(self, action: #selector(spreadTapped), for: .touchUpInside)
        spreadButton.isHidden = true
        spreadButton.isAccessibilityElement = false
        bottomBar.addSubview(spreadButton)
        updateModeButtons()

        // Positioned with a frame while dragging. Leaving it under Auto
        // Layout let the next layout pass move it back to the origin.
        scrubView.translatesAutoresizingMaskIntoConstraints = true
        scrubView.backgroundColor = UIColor(red: 23/255, green: 23/255, blue: 31/255, alpha: 0.97)
        scrubView.layer.cornerRadius = 8
        scrubView.isHidden = true
        view.addSubview(scrubView)
        scrubImage.translatesAutoresizingMaskIntoConstraints = false
        scrubImage.contentMode = .scaleAspectFit
        scrubView.addSubview(scrubImage)
        scrubLabel.translatesAutoresizingMaskIntoConstraints = false
        scrubLabel.textColor = .white
        scrubLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        scrubLabel.textAlignment = .center
        scrubView.addSubview(scrubLabel)

        buildEndCard(barColor: barColor)

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        emptyLabel.font = .systemFont(ofSize: 16, weight: .medium)
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.isHidden = true
        view.addSubview(emptyLabel)

        sliderLeading = pageSlider.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16)
        sliderTrailing = pageSlider.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16)
        modeLeading = modeButton.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 10)
        fillTrailing = fillButton.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -10)
        navLeading = readerNavBar.leadingAnchor.constraint(equalTo: view.leadingAnchor)
        navTrailing = readerNavBar.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        let sliderLeadingC = sliderLeading!
        let sliderTrailingC = sliderTrailing!
        let modeLeadingC = modeLeading!
        let fillTrailingC = fillTrailing!

        NSLayoutConstraint.activate([
            readerNavBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            navLeading!,
            navTrailing!,

            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 52),


            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -160),

            stripScroll.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 2),
            stripScroll.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor),
            stripScroll.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor),
            stripScroll.heightAnchor.constraint(equalToConstant: 70),
            // Pin the strip content to the scroll view's content, and give it
            // the full width of its thumbnails. Pinning its trailing edge to the
            // scroll view itself kept it only as wide as the screen, so
            // thumbnails drawn past that edge were visible but could not be tapped.
            stripContent.topAnchor.constraint(equalTo: stripScroll.contentLayoutGuide.topAnchor),
            stripContent.bottomAnchor.constraint(equalTo: stripScroll.contentLayoutGuide.bottomAnchor),
            stripContent.leadingAnchor.constraint(equalTo: stripScroll.contentLayoutGuide.leadingAnchor),
            stripContent.trailingAnchor.constraint(equalTo: stripScroll.contentLayoutGuide.trailingAnchor),
            stripContent.heightAnchor.constraint(equalTo: stripScroll.frameLayoutGuide.heightAnchor),

            sliderLeadingC,
            sliderTrailingC,
            pageSlider.topAnchor.constraint(equalTo: stripScroll.bottomAnchor, constant: 4),
            pageSlider.heightAnchor.constraint(equalToConstant: 28),

            scrubImage.topAnchor.constraint(equalTo: scrubView.topAnchor, constant: 6),
            scrubImage.centerXAnchor.constraint(equalTo: scrubView.centerXAnchor),
            scrubImage.widthAnchor.constraint(equalToConstant: 84),
            scrubImage.heightAnchor.constraint(equalToConstant: 118),
            scrubLabel.topAnchor.constraint(equalTo: scrubImage.bottomAnchor, constant: 4),
            scrubLabel.leadingAnchor.constraint(equalTo: scrubView.leadingAnchor),
            scrubLabel.trailingAnchor.constraint(equalTo: scrubView.trailingAnchor),

            modeLeadingC,
            modeButton.centerYAnchor.constraint(equalTo: prevButton.centerYAnchor),
            modeButton.widthAnchor.constraint(equalToConstant: 84),

            prevButton.trailingAnchor.constraint(equalTo: pageLabel.leadingAnchor, constant: -2),
            prevButton.leadingAnchor.constraint(greaterThanOrEqualTo: modeButton.trailingAnchor, constant: 12),
            prevButton.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 107),
            prevButton.widthAnchor.constraint(equalToConstant: 44),
            prevButton.heightAnchor.constraint(equalToConstant: 44),

            nextButton.leadingAnchor.constraint(equalTo: pageLabel.trailingAnchor, constant: 2),
            nextButton.trailingAnchor.constraint(lessThanOrEqualTo: fillButton.leadingAnchor, constant: -12),
            nextButton.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 107),
            spreadButton.trailingAnchor.constraint(equalTo: fillButton.leadingAnchor, constant: -2),
            spreadButton.centerYAnchor.constraint(equalTo: prevButton.centerYAnchor),
            spreadButton.widthAnchor.constraint(equalToConstant: 36),
            spreadButton.heightAnchor.constraint(equalToConstant: 38),
            nextButton.widthAnchor.constraint(equalToConstant: 44),
            nextButton.heightAnchor.constraint(equalToConstant: 44),

            fillTrailingC,
            fillButton.centerYAnchor.constraint(equalTo: prevButton.centerYAnchor),
            fillButton.widthAnchor.constraint(equalToConstant: 76),

            pageLabel.centerXAnchor.constraint(equalTo: bottomBar.centerXAnchor),
            pageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 190),
            pageLabel.centerYAnchor.constraint(equalTo: prevButton.centerYAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32),
        ])
    }

    private func loadComic() {
        let resolvedDoc: PDFDocument?
        if let streamingDoc = streamingDocument, streamingDoc.pageCount > 0 {
            resolvedDoc = streamingDoc
        } else if let url = fileURL {
            resolvedDoc = PDFDocument(url: url)
        } else {
            resolvedDoc = nil
        }
        guard let doc = resolvedDoc, doc.pageCount > 0 else {
            emptyLabel.text = "Could not open this comic file on this device."
            emptyLabel.isHidden = false
            pageLabel.text = "Unavailable"
            prevButton.isEnabled = false
            nextButton.isEnabled = false
            return
        }
        pdfDocument = doc
        if let source = streamingSource {
            source.onPageReady = { [weak self] idx in
                self?.handleStreamedPageReady(idx)
            }
            source.onFileComplete = { [weak self] url in
                self?.handleStreamedFileComplete(url)
            }
        }
        // Read the saved spot BEFORE the document is attached.
        // Attaching it posts PDFViewPageChanged for page 1, and
        // that used to write 0 into the resume key, so a comic
        // saved on page 8 opened at the start.
        let savedIndex = resumePageIndex ?? UserDefaults.standard.integer(forKey: pageDefaultsKey)
        pendingResumeIndex = (savedIndex > 0 && savedIndex < doc.pageCount) ? savedIndex : nil
        resumeSettled = false
        configureReaderMode()
        applyPendingResume()
        if mode == "guided" {
            panelIndex = max(0, initialPanel)
            ensureStepsForCurrentPage { [weak self] in
                self?.frameCurrentStep()
                self?.updatePageIndicator()
            }
        }
        buildStrip()
        updatePageIndicator()
        // The web reader resolves Up Next at open (loadNextBook).
        let path = entry.path
        Task { [weak self] in
            let nb = await NativeSearchStore.shared.fetchNextBookResolved(path: path)
            await MainActor.run {
                guard let self else { return }
                self.nextResolved = nb
                self.nextFetched = true
                if self.endVisible { self.fillEndCard() }
            }
        }
    }

    /// Paged + fit for Full Page; a plain single-page view (where
    /// scale and position are ours to set) for Guided and Fill
    /// Screen. Switching the page-view-controller mode requires
    /// reassigning the document.
    private func duoActiveNow() -> Bool {
        // Panel view stays single-page. Fill Screen stays single too.
        if mode == "guided" || fill { return false }
        return khDuoActive(facingSpread: duoWanted,
                           landscape: view.bounds.width > view.bounds.height,
                           isFacingBook: khIsFacingBook(entry.path), mode: mode)
    }

    private var laidOutDuo: Bool? = nil

    /// The page always uses the full screen height. Controls overlay it, so
    /// showing or hiding them never changes the page's size or position.
    /// The closed Duo's right rail is kept clear horizontally.
    private func updatePageAreaConstraints() {
        guard let fullTop = pdfFullTop, let fullBottom = pdfFullBottom,
              let betweenTop = pdfBetweenTop, let betweenBottom = pdfBetweenBottom else { return }
        if betweenTop.isActive || betweenBottom.isActive || !fullTop.isActive || !fullBottom.isActive {
            NSLayoutConstraint.deactivate([betweenTop, betweenBottom])
            NSLayoutConstraint.activate([fullTop, fullBottom])
        }
        let rail = readerRailInsets()
        let sides = khReaderPageSideInsets(safeLeft: view.safeAreaInsets.left,
                                           safeRight: view.safeAreaInsets.right,
                                           railLeft: rail.left, railRight: rail.right)
        // The zoom/pan area is the whole screen, edge to edge. The page is
        // fitted and centered inside it; zooming can fill the bands around it.
        _ = sides
        _ = rail
        if let leading = pdfLeading, leading.constant != 0 { leading.constant = 0 }
        if let trailing = pdfTrailing, trailing.constant != 0 { trailing.constant = 0 }
        _ = khReaderFitsPagesBetweenBars(mode: mode, fill: fill)
    }

    /// Slide two-page spreads: PDFKit centers each page in its half, which
    /// leaves a gap at the spine. Shift the two page views toward the middle
    /// so they meet, without shrinking the PDF view.
    private func meetSpreadPagesAtSpine() {
        guard duoActiveNow(), !userZoomed, mode != "guided", !fill else { return }
        guard let doc = pdfDocument, let cur = pdfView.currentPage, doc.index(for: cur) > 0 else { return }
        var pages: [UIView] = []
        func walk(_ v: UIView) {
            let name = String(describing: type(of: v))
            if name.contains("PDFPageView") || name.contains("PDFPage") {
                pages.append(v)
            }
            for c in v.subviews { walk(c) }
        }
        walk(pdfView)
        let visible = pages.filter { !$0.isHidden && $0.bounds.width > 40 && $0.bounds.height > 40 }
        guard visible.count >= 2 else { return }
        let sorted = visible.sorted { $0.convert($0.bounds, to: pdfView).minX < $1.convert($1.bounds, to: pdfView).minX }
        let left = sorted[0]
        let right = sorted[sorted.count - 1]
        let lf = left.convert(left.bounds, to: pdfView)
        let rf = right.convert(right.bounds, to: pdfView)
        let gap = rf.minX - lf.maxX
        guard gap > 1 else { return }
        left.transform = CGAffineTransform(translationX: gap / 2, y: 0)
        right.transform = CGAffineTransform(translationX: -gap / 2, y: 0)
    }

    /// Fit the whole page from the first frame, and again after PDFKit
    /// reloads tiles, unless the reader has pinched in.
    private func fitWholePageIfNeeded(force: Bool = false) {
        guard mode != "guided", !fill, pdfView.bounds.width > 0, pdfView.bounds.height > 0 else { return }
        let fit = pdfView.scaleFactorForSizeToFit
        guard fit > 0, fit.isFinite else { return }
        if pdfView.minScaleFactor > fit { pdfView.minScaleFactor = fit }
        if userZoomed && !force { return }
        if abs(pdfView.scaleFactor - fit) > 0.001 {
            pdfView.autoScales = false
            pdfView.scaleFactor = fit
            pdfView.autoScales = true
        }
        didFitOnce = true
    }

    /// Keep pinch-out able to return to the fitted whole page.
    private func allowZoomOutToFit() {
        guard mode != "guided", !fill, pdfView.bounds.width > 0, pdfView.bounds.height > 0 else { return }
        let fit = pdfView.scaleFactorForSizeToFit
        guard fit > 0, fit.isFinite else { return }
        if pdfView.minScaleFactor > fit {
            pdfView.minScaleFactor = fit
        }
    }

    private func configureReaderMode() {
        restorePDFKitGesturesAfterGuided()
        updatePageAreaConstraints()
        defer { updateCurlVisibility(resync: true) }
        if mode != "guided" && !fill {
            hideGuidedPage()
        }
        if mode == "guided" || fill {
            pdfView.usePageViewController(false, withViewOptions: nil)
            pdfView.displayMode = .singlePage
            pdfView.displaysAsBook = false
            pdfView.autoScales = false
        } else if duoActiveNow() {
            // Duo: PDFKit's two-up with the cover shown alone
            // (displaysAsBook) — the web's spread pairing.
            pdfView.usePageViewController(false, withViewOptions: nil)
            pdfView.displayMode = .twoUp
            pdfView.displaysAsBook = true
            pdfView.autoScales = true
        } else {
            pdfView.usePageViewController(false, withViewOptions: nil)
            pdfView.displayMode = .singlePage
            pdfView.displaysAsBook = false
            pdfView.autoScales = true
        }
        if let pdfDocument { pdfView.document = pdfDocument }
        spreadButton.isHidden = true
        spreadButton.alpha = duoWanted ? 1.0 : 0.55
        spreadButton.accessibilityValue = duoWanted ? "On" : "Off"
    }

    private func handleStreamedPageReady(_ idx: Int) {
        guard let source = streamingSource else { return }
        if curlActive { curlController?.refreshImages(document: pdfDocument) }
        if let thumb = source.cachedThumbnail(at: idx) {
            stripThumbs[idx] = thumb
            if let cell = stripCells[idx], let img = cell.viewWithTag(1) as? UIImageView {
                img.image = thumb
            }
        }
        guard let doc = pdfDocument, let cur = pdfView.currentPage else { return }
        let curIdx = doc.index(for: cur)
        let visibleSpreadPartner = duoActiveNow() && (
            (curIdx % 2 == 1 && idx == curIdx + 1) ||
            (curIdx > 0 && curIdx % 2 == 0 && idx == curIdx - 1)
        )
        if idx == curIdx || visibleSpreadPartner {
            if source.consumePlaceholderDrawn(for: idx) {
                // Reassigning the in-memory document flushes PDFKit's cached placeholder tiles immediately.
                pdfView.document = doc
                if let page = doc.page(at: curIdx) {
                    pdfView.go(to: page)
                }
                fitWholePageIfNeeded()
        if let scroll = pdfScrollView() {
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.clipsToBounds = false
        }
        pdfView.clipsToBounds = true
        meetSpreadPagesAtSpine()
            }
            if idx == curIdx && (mode == "guided" || fill) {
                guidedPage = nil
                frameCurrentStep()
            }
        }
    }

    private func handleStreamedFileComplete(_ url: URL) {
        fileURL = url
        if scrubbing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.handleStreamedFileComplete(url)
            }
            return
        }
        guard let fullDoc = PDFDocument(url: url), fullDoc.pageCount > 0 else { return }
        let curIdx: Int
        if let doc = pdfDocument, let cur = pdfView.currentPage {
            curIdx = min(fullDoc.pageCount - 1, max(0, doc.index(for: cur)))
        } else {
            curIdx = 0
        }
        streamingDocument = nil
        pdfDocument = fullDoc
        pdfView.document = fullDoc
        if let page = fullDoc.page(at: curIdx) {
            pdfView.go(to: page)
        }
        fitWholePageIfNeeded()
        if mode == "guided" || fill {
            guidedPage = nil
            frameCurrentStep()
        }
        if curlActive { curlController?.refreshImages(document: fullDoc) }
        updatePageIndicator()
        fillMissingStripThumbnails(from: fullDoc)
    }

    private func fillMissingStripThumbnails(from doc: PDFDocument) {
        let count = doc.pageCount
        let existing = Set(stripThumbs.keys)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for i in 0..<count where !existing.contains(i) {
                guard let self, let page = doc.page(at: i) else { continue }
                let thumb = page.thumbnail(of: CGSize(width: 96, height: 144), for: .mediaBox)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.pdfDocument === doc else { return }
                    self.stripThumbs[i] = thumb
                    if let cell = self.stripCells[i],
                       let img = cell.viewWithTag(1) as? UIImageView {
                        img.image = thumb
                    }
                }
            }
        }
    }

    override func viewWillTransition(to size: CGSize,
                                     with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            // remountIfDuoChanged: re-pair (or unpair) on rotation.
            guard let self, self.pdfDocument != nil else { return }
            let idx = self.pdfView.currentPage.flatMap { self.pdfDocument?.index(for: $0) } ?? 0
            self.configureReaderMode()
            if let page = self.pdfDocument?.page(at: idx) { self.pdfView.go(to: page) }
            if self.mode == "guided" { self.frameCurrentStep() }
            self.updateCurlVisibility(resync: true)
            self.updatePageIndicator()
            self.optionsMenu.dismiss(animated: false)
        }
    }

    @objc private func spreadTapped() {
        duoWanted.toggle()
        let on = duoWanted
        Task { await NativeSearchStore.shared.setReaderDuo(on) }
        guard let cur = pdfView.currentPage else { return }
        let idx = pdfDocument?.index(for: cur) ?? 0
        configureReaderMode()
        if let page = pdfDocument?.page(at: idx) { pdfView.go(to: page) }
        updatePageIndicator()
    }

    private func updateModeButtons() {
        // The web's mode button names the mode it switches to.
        modeButton.setTitle(mode == "guided" ? "Full Page" : "Guided View", for: .normal)
        modeButton.accessibilityLabel = mode == "guided" ? "Switch to Full Page" : "Switch to Guided View"
        fillButton.alpha = fill ? 1.0 : 0.55
        fillButton.accessibilityValue = fill ? "On" : "Off"
    }

    private func updatePageIndicator() {
        syncCurlToPDF()
        guard let doc = pdfDocument, let current = pdfView.currentPage else { return }
        let idx = doc.index(for: current)
        if let source = streamingSource, !source.isFileComplete {
            source.setCurrentPage(idx)
        }
        if mode == "guided" || fill {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.mode == "guided" || self.fill,
                      let cur = self.pdfView.currentPage,
                      self.guidedPage !== cur else { return }
                self.frameCurrentStep()
            }
        }
        let total = doc.pageCount
        if mode == "guided", let steps = stepsByPage[idx], !steps.panels.isEmpty {
            pageLabel.text = "Page \(idx + 1) of \(total) · Panel \(min(panelIndex, steps.panels.count - 1) + 1) of \(steps.panels.count)"
        } else if mode == "guided" {
            pageLabel.text = "Page \(idx + 1) of \(total) · Finding Panels…"
        } else {
            pageLabel.text = "Page \(idx + 1) of \(total)"
        }
        let atStart = idx == 0 && (mode != "guided" || panelIndex == 0)
        let atEnd: Bool
        if mode == "guided", let steps = stepsByPage[idx] {
            atEnd = idx >= total - 1 && panelIndex >= steps.panels.count - 1
        } else if duoActiveNow() {
            atEnd = khSpreadStep(page: idx + 1, pageCount: total, dir: 1) == nil
        } else {
            atEnd = idx >= total - 1
        }
        prevButton.isEnabled = !atStart
        // Next is never disabled: at the end it arms (then
        // leaves through) the end card, like the web's endNext.
        nextButton.isEnabled = true
        prevButton.alpha = prevButton.isEnabled ? 1.0 : 0.35
        nextButton.alpha = 1.0
        lastAtEnd = atEnd
        if !scrubbing {
            pageSlider.minimumValue = 1
            pageSlider.maximumValue = Float(max(1, total))
            pageSlider.value = Float(idx + 1)
        }
        syncStrip()
        syncEndCard()
        if pendingResumeIndex == nil && resumeSettled {
            UserDefaults.standard.set(idx, forKey: pageDefaultsKey)
        }
        // The step-aware callback supersedes the page-level one
        // when a presenter wired it (it carries the same page
        // fields plus the Guided ones) — never save twice.
        let maySave = pendingResumeIndex == nil && resumeSettled
        if maySave, onStepProgress == nil {
            onProgressChange?(idx, total)
        }
        if maySave, let onStepProgress {
            if mode == "guided" {
                let steps = stepsByPage[idx]
                let count = steps?.panels.count ?? 0
                let rect = (steps != nil && count > 0)
                    ? steps!.panels[min(panelIndex, count - 1)] : nil
                onStepProgress(idx, total, panelIndex, rect, mode,
                               khGuidedFinished(page: idx + 1, pages: total,
                                                panel: panelIndex, stepsOnPage: count))
            } else {
                onStepProgress(idx, total, 0, nil, mode,
                               khReaderFinished(page: idx + 1, pages: total))
            }
        }
    }

    /// Jump to the saved page. PDFKit can ignore go(to:) while
    /// the view has no size, and attaching the document can
    /// land back on page 1, so this is repeated from layout
    /// until the saved page is actually showing.
    private func finishResumeIfShowing() {
        guard let want = pendingResumeIndex, let doc = pdfDocument,
              let cur = pdfView.currentPage, showsResumePage(doc.index(for: cur), want) else { return }
        pendingResumeIndex = nil
        resumeSettled = true
        if mode == "guided" || fill { frameCurrentStep() }
        updatePageIndicator()
    }

    private func showsResumePage(_ current: Int, _ wanted: Int) -> Bool {
        if current == wanted { return true }
        guard duoActiveNow() else { return false }
        func first(_ i: Int) -> Int {
            if i == 0 { return 0 }
            return i % 2 == 1 ? i : i - 1
        }
        return current >= 0 && first(current) == first(wanted)
    }

    private func applyPendingResume() {
        guard let idx = pendingResumeIndex, let doc = pdfDocument,
              idx > 0, idx < doc.pageCount, let page = doc.page(at: idx) else { return }
        let current = pdfView.currentPage.map { doc.index(for: $0) } ?? -1
        if !showsResumePage(current, idx) {
            pdfView.go(to: page)
        }
    }

    /// Hide the slider preview unless a finger is dragging the slider.
    /// The preview is placed with a frame, and Auto Layout moves a
    /// frame-positioned view back to the origin on the next layout, which
    /// is how a stale preview ended up in the top-left corner.
    @objc private func resetScrubPreview() {
        scrubbing = false
        scrubView.isHidden = true
    }


    /// Trailing space the Duo's right-edge status/nav rail takes, and the
    /// leading space a left rail takes. The safe area usually reports it;
    /// the shell's measured system bar covers poses where it does not.
    private func readerRailInsets() -> (left: CGFloat, right: CGFloat) {
        var left = view.safeAreaInsets.left
        var right = view.safeAreaInsets.right
        if let reading = AppRouter.shared.systemBarReading, reading.form == .sidebar {
            if reading.side == .trailing { right = max(right, reading.occupiedStrip) }
            if reading.side == .leading { left = max(left, reading.occupiedStrip) }
        }
        return (left, right)
    }

    private func applyReaderRailInsets() {
        let rail = readerRailInsets()
        // The navigation bar already keeps its items inside the safe area,
        // so only add whatever part of the rail the safe area misses.
        navLeading?.constant = max(0, rail.left - view.safeAreaInsets.left)
        navTrailing?.constant = -max(0, rail.right - view.safeAreaInsets.right)
        fillTrailing?.constant = -(10 + rail.right)
        sliderTrailing?.constant = -(16 + rail.right)
        sliderLeading?.constant = 16 + rail.left
        modeLeading?.constant = 10 + rail.left
        // The strip itself may run under the rail, but its last thumbnails
        // and their page numbers can be scrolled clear of it.
        if abs(stripScroll.contentInset.right - rail.right) > 0.5 {
            stripScroll.contentInset.right = rail.right
        }
        if abs(stripScroll.contentInset.left - rail.left) > 0.5 {
            stripScroll.contentInset.left = rail.left
        }
    }

    private func setChromeVisible(_ visible: Bool, animated: Bool = true) {
        chromeVisible = visible
        let apply = {
            self.topBar.alpha = visible ? 1 : 0
            self.readerNavBar.alpha = visible ? 1 : 0
            self.bottomBar.alpha = visible ? 1 : 0
            self.sideToolbar.alpha = visible ? 1 : 0
            self.setNeedsStatusBarAppearanceUpdate()
        }
        if animated {
            UIView.animate(withDuration: 0.2, animations: apply)
        } else {
            apply()
        }
        topBar.isUserInteractionEnabled = visible
        readerNavBar.isUserInteractionEnabled = visible
        bottomBar.isUserInteractionEnabled = visible
        sideToolbar.isUserInteractionEnabled = visible
        if !visible { resetScrubPreview(); optionsMenu.dismiss(animated: false) }
        updateSideToolbarPlacement()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        // Controls overlay the page; never relayout the page for chrome.
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !pageSlider.isTracking {
            scrubView.isHidden = true
        } else {
            positionScrubPreview()
        }
        // Guided View and Fill Screen draw over the whole screen even when
        // Full Page keeps the PDF view between the bars.
        dimView.frame = view.bounds
        guidedContainer.frame = view.bounds
        applyReaderRailInsets()
        updateSideToolbarPlacement()
        updatePageAreaConstraints()
        layoutCurl()
        allowZoomOutToFit()
        fitWholePageIfNeeded()
        guard pdfDocument != nil else { return }
        // The first layout is when the real size is known. A reader
        // opened already wide must switch to two-page view then,
        // because viewDidLoad can run before the size is set.
        let duo = duoActiveNow()
        let showingDuo = pdfView.displayMode == .twoUp
        if laidOutDuo != duo {
            laidOutDuo = duo
        }
        if showingDuo != duo {
            let idx = pdfView.currentPage.flatMap { pdfDocument?.index(for: $0) }
                ?? pendingResumeIndex ?? 0
            configureReaderMode()
            if let page = pdfDocument?.page(at: idx) { pdfView.go(to: page) }
            applyPendingResume()
        }
        if (mode == "guided" || fill), pendingResumeIndex == nil,
           guidedLayoutSize != pdfView.bounds.size, pdfView.bounds.width > 0 {
            guidedLayoutSize = pdfView.bounds.size
            frameCurrentStep()
        }
        if pendingResumeIndex != nil {
            // Keep holding until the delayed settle: PDFKit can
            // still snap back to page 1 after briefly showing
            // the saved page.
            applyPendingResume()
        } else if !resumeSettled, pdfView.bounds.width > 0 {
            resumeSettled = true
            if mode == "guided" || fill { frameCurrentStep() }
        }
    }

    @objc private func pdfScaleChanged() {
        guard mode != "guided", !fill else { return }
        let fit = pdfView.scaleFactorForSizeToFit
        guard fit > 0 else { return }
        let zoomed = pdfView.scaleFactor > fit * 1.02
        if zoomed != userZoomed {
            userZoomed = zoomed
            // Keep the pinch scale while the PDF view grows to the full width.
            pdfView.autoScales = !zoomed
            view.setNeedsLayout()
        }
        if !zoomed && didFitOnce && pdfView.scaleFactor < fit * 0.98 {
            fitWholePageIfNeeded()
        }
    }

    @objc private func pageDidChange() {
        if let want = pendingResumeIndex, let doc = pdfDocument, let cur = pdfView.currentPage,
           !showsResumePage(doc.index(for: cur), want) {
            // Document setup reported page 1 before the resume
            // jump stuck. Put the saved page back and do not
            // record page 1 as the new position.
            applyPendingResume()
            return
        }
        if framing { updatePageIndicator(); return }
        if mode == "guided" {
            // A page change that did not come from step framing
            // (a scroll in the plain view) restarts the new page
            // at its first step. Framing destinations can deliver
            // this notification late, so a change to the page we
            // just framed is not a restart.
            guard let doc = pdfDocument, let cur = pdfView.currentPage,
                  doc.index(for: cur) != framedPageIndex else {
                updatePageIndicator()
                return
            }
            panelIndex = 0
            ensureStepsForCurrentPage { [weak self] in
                self?.frameCurrentStep()
                self?.updatePageIndicator()
            }
        }
        updatePageIndicator()
    }

    private func releaseResumeHold() {
        pendingResumeIndex = nil
        resumeSettled = true
    }

    @objc private func prevTapped() {
        releaseResumeHold()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        hideEndCard(dismiss: false)
        if mode == "guided" {
            stepBackward()
            return
        }
        if curlActive, let curl = curlController, !curl.view.isHidden {
            curl.turn(forward: false)
            return
        }
        if duoActiveNow(), stepSpread(-1) { return }
        guard pdfView.canGoToPreviousPage else { return }
        pdfView.goToPreviousPage(nil)
        updatePageIndicator()
    }

    @objc private func nextTapped() {
        releaseResumeHold()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if lastAtEnd {
            endNext()
            return
        }
        hideEndCard(dismiss: false)
        if mode == "guided" {
            stepForward()
            return
        }
        if curlActive, let curl = curlController, !curl.view.isHidden {
            curl.turn(forward: true)
            return
        }
        if duoActiveNow(), stepSpread(1) { return }
        guard pdfView.canGoToNextPage else { return }
        pdfView.goToNextPage(nil)
        updatePageIndicator()
    }

    /// Move a whole spread. Returns false when the step leaves the book
    /// so the caller can keep the end-card behavior.
    @discardableResult
    private func stepSpread(_ dir: Int) -> Bool {
        guard let doc = pdfDocument, let cur = pdfView.currentPage else { return false }
        let page = doc.index(for: cur) + 1
        guard let dest = khSpreadStep(page: page, pageCount: doc.pageCount, dir: dir),
              let target = doc.page(at: dest - 1) else { return false }
        pdfView.go(to: target)
        updatePageIndicator()
        return true
    }

    // MARK: Guided stepping

    @objc private func handleGuidedPinch(_ gesture: UIPinchGestureRecognizer) {
        guard mode == "guided", !guidedContainer.isHidden else { return }
        let point = gesture.location(in: guidedContainer)
        switch gesture.state {
        case .began:
            disablePDFKitGesturesForGuided()
            guidedPinchBlockedSwipe = true
            let visible = guidedImage.layer.presentation()?.frame ?? guidedImage.frame
            guidedImage.layer.removeAllAnimations()
            guidedImage.frame = visible
            guidedPinchStart = visible
            guidedPinchAnchor = point
            guidedZoom.current = visible
            dimView.setHole(nil, animated: false)
        case .changed:
            guard guidedPinchStart.width > 0 else { return }
            guidedImage.frame = guidedZoom.pinch(start: guidedPinchStart, factor: gesture.scale,
                                                 from: guidedPinchAnchor, to: point,
                                                 viewport: guidedContainer.bounds.size)
        case .ended, .cancelled, .failed:
            let wasZooming = guidedPinchStart.width > 0
            guidedPinchStart = .zero
            guard wasZooming else { return }
            _ = guidedZoom.finish()
            if !guidedZoom.active {
                let base = guidedZoom.base
                UIView.animate(withDuration: 0.2) { self.guidedImage.frame = base }
                restoreGuidedDim()
            }
            // Ignore any one-finger remainder of this pinch.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.pageSwipe?.state != .began && self.pageSwipe?.state != .changed {
                    self.guidedPinchBlockedSwipe = false
                }
            }
        default:
            break
        }
    }

    /// PDFKit sits underneath the Guided image. Keep its own pinch and pan
    /// from moving the hidden view while Guided View is showing.
    private func disablePDFKitGesturesForGuided() {
        func disable(_ v: UIView, _ disabled: Bool) {
            for g in v.gestureRecognizers ?? [] {
                if g === guidedPinch || g === pageSwipe { continue }
                if g is UIPinchGestureRecognizer || v is UIScrollView && g === (v as? UIScrollView)?.panGestureRecognizer {
                    if disabled && g.isEnabled {
                        g.isEnabled = false
                        disabledGuidedGestures.add(g)
                    }
                }
            }
            for c in v.subviews { disable(c, disabled) }
        }
        disable(pdfView, true)
    }

    private func restorePDFKitGesturesAfterGuided() {
        for case let g as UIGestureRecognizer in disabledGuidedGestures.allObjects {
            g.isEnabled = true
        }
        disabledGuidedGestures.removeAllObjects()
    }

    private func restoreGuidedDim() {
        guidedZoomKey = nil
        guidedZoom.active = false
        frameCurrentStep()
    }

    private func resetGuidedZoomBeforeStep() {
        if mode == "guided", guidedZoom.active || guidedZoom.current != guidedZoom.base {
            guidedZoom.active = false
            guidedZoom.current = guidedZoom.base
        }
    }

    private func stepForward() {
        resetGuidedZoomBeforeStep()
        guard let doc = pdfDocument, let cur = pdfView.currentPage else { return }
        let idx = doc.index(for: cur)
        if let steps = stepsByPage[idx], panelIndex < steps.panels.count - 1 {
            panelIndex += 1
            frameCurrentStep()
            updatePageIndicator()
            return
        }
        if idx < doc.pageCount - 1, let next = doc.page(at: idx + 1) {
            panelIndex = 0
            pdfView.go(to: next)
            ensureStepsForCurrentPage { [weak self] in
                self?.frameCurrentStep()
                self?.updatePageIndicator()
            }
            updatePageIndicator()
        } else if lastAtEnd {
            endNext()
        }
    }

    private func stepBackward() {
        resetGuidedZoomBeforeStep()
        guard let doc = pdfDocument, let cur = pdfView.currentPage else { return }
        let idx = doc.index(for: cur)
        if panelIndex > 0 {
            panelIndex -= 1
            frameCurrentStep()
            updatePageIndicator()
            return
        }
        if idx > 0, let prev = doc.page(at: idx - 1) {
            pdfView.go(to: prev)
            ensureSteps(forPage: idx - 1) { [weak self] in
                guard let self else { return }
                if let steps = self.stepsByPage[idx - 1] {
                    self.panelIndex = max(0, steps.panels.count - 1)
                }
                self.frameCurrentStep()
                self.updatePageIndicator()
            }
            updatePageIndicator()
        }
    }

    private func ensureStepsForCurrentPage(then: @escaping () -> Void) {
        guard let doc = pdfDocument, let cur = pdfView.currentPage else { then(); return }
        ensureSteps(forPage: doc.index(for: cur), then: then)
    }

    /// Resolve one page's steps in the web reader's order
    /// (loadPage): hand correction, cover rule, server-cached
    /// panels, live detection with the web's own detector.
    private func ensureSteps(forPage idx: Int, then: @escaping () -> Void) {
        if stepsByPage[idx] != nil { then(); return }
        if stepWaiters[idx] != nil {
            stepWaiters[idx]?.append(then)
            return
        }
        stepWaiters[idx] = [then]
        let finish: (KHPageSteps) -> Void = { [weak self] steps in
            guard let self else { return }
            if let existing = self.stepsByPage[idx], existing.fallback != "page" || steps.fallback == "page" {
                return
            }
            self.stepsByPage[idx] = steps
            let waiters = self.stepWaiters.removeValue(forKey: idx) ?? []
            waiters.forEach { $0() }
            if waiters.isEmpty, self.mode == "guided",
               let cur = self.pdfView.currentPage, self.pdfDocument?.index(for: cur) == idx {
                self.frameCurrentStep()
                self.updatePageIndicator()
            }
        }
        let page = idx + 1
        let detector = KHPanelDetector.shared
        // The decision itself is the tested model function; this
        // switch only fetches what it names.
        let fixed = detector.fixedSteps(fixesJSON: fixesJSON, page: page)
        switch khStepsSource(page: page, hasFix: fixed != nil,
                             hasCached: panelsByPage[page] != nil,
                             isMagazine: isMagazine, mode: mode) {
        case .fix:
            finish(fixed!)
            return
        case .cover:
            finish(detector.coverSteps()
                ?? KHPageSteps(panels: [.wholePage], fallback: "cover", gutter: nil))
            return
        case .cached:
            finish(panelsByPage[page]!)
            return
        case .wholePage:
            finish(KHPageSteps(panels: [.wholePage], fallback: "page", gutter: nil))
            return
        case .detect:
            break
        }
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.stepsByPage[idx] == nil else { return }
            finish(KHPageSteps(panels: [.wholePage], fallback: "page", gutter: nil))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: timeout)
        guard let doc = pdfDocument, let pdfPage = doc.page(at: idx) else {
            finish(KHPageSteps(panels: [.wholePage], fallback: "page", gutter: nil))
            return
        }
        if let source = streamingSource, !source.isFileComplete, !source.hasRenderedPage(idx) {
            let title = entry.title
            let path = entry.path
            let bookId = entry.id
            let bookRev = entry.rev
            Task { [weak self] in
                guard let cg = await source.renderPageImageAsync(index: idx) else {
                    await MainActor.run {
                        finish(KHPageSteps(panels: [.wholePage], fallback: "page", gutter: nil))
                    }
                    return
                }
                detector.detect(image: cg, title: title, path: path) { steps in
                    DispatchQueue.main.async { [weak self] in
                        guard self != nil else { return }
                        let resolved = steps
                            ?? KHPageSteps(panels: [.wholePage], fallback: "page", gutter: nil)
                        if steps != nil, !bookId.isEmpty, !bookRev.isEmpty {
                            NativeSearchStore.shared.queuePanelSave(
                                id: bookId, rev: bookRev, path: path,
                                detector: KHPanelDetector.shared.detectKey(title: title, path: path),
                                page: page, steps: resolved)
                        }
                        finish(resolved)
                    }
                }
            }
            return
        }
        let bounds = pdfPage.bounds(for: .mediaBox)
        let longSide = max(bounds.width, bounds.height)
        let scale = longSide > 0 ? 800.0 / longSide : 1
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let thumb = pdfPage.thumbnail(of: size, for: .mediaBox)
        guard let cg = thumb.cgImage else {
            finish(KHPageSteps(panels: [.wholePage], fallback: "page", gutter: nil))
            return
        }
        let title = entry.title
        let path = entry.path
        let bookId = entry.id
        let bookRev = entry.rev
        detector.detect(image: cg, title: title, path: path) { steps in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let resolved = steps
                    ?? KHPageSteps(panels: [.wholePage], fallback: "page", gutter: nil)
                if steps != nil, !bookId.isEmpty, !bookRev.isEmpty {
                    NativeSearchStore.shared.queuePanelSave(
                        id: bookId, rev: bookRev, path: path,
                        detector: KHPanelDetector.shared.detectKey(title: title, path: path),
                        page: page, steps: resolved)
                }
                finish(resolved)
            }
        }
    }

    /// Render Guided View and Fill Screen as a page image whose
    /// position and size we control directly, like the web reader.
    /// PDFKit destinations alone left the Guided page at full view.
    private func frameCurrentStep() {
        guard let page = pdfView.currentPage, let doc = pdfDocument else { return }
        guard mode == "guided" || fill else {
            hideGuidedPage()
            return
        }
        let vw = Double(pdfView.bounds.width), vh = Double(pdfView.bounds.height)
        guard vw > 0, vh > 0 else { return }
        let idx = doc.index(for: page)

        var r = KHPanelRect.wholePage
        if mode == "guided" {
            // Panels still resolving: frame the whole page now. Do not cache
            // that placeholder, so the real panels can replace it.
            let steps = stepsByPage[idx]
            framedPageIndex = idx
            if let steps, !steps.panels.isEmpty {
                r = steps.panels[min(max(panelIndex, 0), steps.panels.count - 1)]
            } else {
                r = .wholePage
            }
        }
        let box = page.bounds(for: .mediaBox)
        guard box.width > 0, box.height > 0 else { return }
        let rotated = abs(page.rotation % 180) == 90
        let pw = Double(rotated ? box.height : box.width)
        let ph = Double(rotated ? box.width : box.height)
        if !r.x.isFinite || !r.y.isFinite || !r.w.isFinite || !r.h.isFinite || r.w <= 0 || r.h <= 0 {
            r = .wholePage
        }

        let full = mode != "guided" || (r.w >= 0.999 && r.h >= 0.999)
        let m = fill ? 0.0 : 6.0
        let safe = view.safeAreaInsets
        let left = (fill && full) ? m : max(m, Double(safe.left))
        let right = (fill && full) ? vw - m : vw - max(m, Double(safe.right))
        var top = m
        var bottom = vh - m
        if !(fill && full) {
            top = max(m, Double(safe.top))
            bottom = vh - max(m, Double(safe.bottom))
        }
        let rw = r.w * pw, rh = r.h * ph
        var scale = min(max(1, right - left) / rw, max(1, bottom - top) / rh)
        var tx = (left + right) / 2 - scale * (r.x * pw + rw / 2)
        var ty = (top + bottom) / 2 - scale * (r.y * ph + rh / 2)
        if fill && full {
            scale = max(vw / pw, vh / ph)
            tx = (vw - pw * scale) / 2
            ty = (vh - ph * scale) / 2
        }
        let target = CGRect(x: tx, y: ty, width: pw * scale, height: ph * scale)

        let changedPage = guidedPage !== page
        let wasHidden = guidedContainer.isHidden
        guidedContainer.frame = pdfView.frame
        guidedLayoutSize = pdfView.bounds.size
        if changedPage || guidedImage.image == nil {
            let longSide = max(pw, ph)
            let k = min(5.0, 3200.0 / longSide)
            let pixelSize = CGSize(width: max(1, (pw * k).rounded()), height: max(1, (ph * k).rounded()))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: pixelSize, format: format)
            guidedImage.image = renderer.image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: pixelSize))
                let c = context.cgContext
                c.translateBy(x: 0, y: pixelSize.height)
                c.scaleBy(x: CGFloat(k), y: -CGFloat(k))
                // PDFPage draws the selected display box at the origin.
                page.draw(with: .mediaBox, to: c)
            }
            guidedPage = page
        }
        guidedContainer.isHidden = false

        let zoomKey = "\(ObjectIdentifier(page).hashValue):\(idx):\(mode):\(panelIndex):\(fill):\(r.x):\(r.y):\(r.w):\(r.h)"
        // A layout pass on the same panel keeps the reader's pinch zoom.
        // Any other panel, page, or mode starts at that panel's fit.
        if mode == "guided", guidedZoom.active, !wasHidden,
           guidedZoomKey == zoomKey, guidedZoomViewport == guidedContainer.bounds.size {
            guidedContainer.frame = pdfView.frame
            dimView.frame = pdfView.frame
            return
        }
        guidedZoomKey = zoomKey
        guidedZoomViewport = guidedContainer.bounds.size
        guidedZoom.reset(to: target)

        let hole: CGRect? = full ? nil : CGRect(
            x: tx + r.x * pw * scale + Double(pdfView.frame.minX),
            y: ty + r.y * ph * scale + Double(pdfView.frame.minY),
            width: rw * scale, height: rh * scale)
        dimView.frame = pdfView.frame

        if wasHidden || !resumeSettled {
            guidedImage.layer.removeAllAnimations()
            guidedImage.frame = target
            dimView.setHole(hole, animated: false)
        } else if changedPage {
            UIView.transition(with: guidedContainer, duration: 0.2,
                              options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.guidedImage.frame = target
            }
            guidedImage.frame = target
            dimView.setHole(hole, animated: false)
        } else {
            UIView.animate(withDuration: 0.4, delay: 0,
                           options: [.beginFromCurrentState, .curveEaseInOut, .allowUserInteraction]) {
                self.guidedImage.frame = target
            }
            dimView.setHole(hole, animated: true)
        }
    }

    private func hideGuidedPage() {
        guidedZoom = KHGuidedPinchZoom()
        guidedZoomKey = nil
        guidedContainer.isHidden = true
        guidedPage = nil
        guidedImage.image = nil
        dimView.setHole(nil, animated: false)
    }

    @objc private func modeTapped() {
        mode = mode == "guided" ? "page" : "guided"
        UserDefaults.standard.set(mode, forKey: modeDefaultsKey)
        let magazine = isMagazine, newMode = mode
        Task { await NativeSearchStore.shared.setReaderMode(mode: newMode, isMagazine: magazine) }
        updateModeButtons()
        guard let cur = pdfView.currentPage else { return }
        let idx = pdfDocument?.index(for: cur) ?? 0
        configureReaderMode()
        if let page = pdfDocument?.page(at: idx) { pdfView.go(to: page) }
        if mode == "guided" {
            panelIndex = 0
            ensureStepsForCurrentPage { [weak self] in
                self?.frameCurrentStep()
                self?.updatePageIndicator()
            }
        } else if fill {
            frameCurrentStep()
        } else {
            hideGuidedPage()
        }
        updatePageIndicator()
    }

    @objc private func fillTapped() {
        fill.toggle()
        UserDefaults.standard.set(fill, forKey: "kh.readerFill")
        let newFill = fill
        Task { await NativeSearchStore.shared.setReaderFill(newFill) }
        updateModeButtons()
        guard let cur = pdfView.currentPage else { return }
        let idx = pdfDocument?.index(for: cur) ?? 0
        configureReaderMode()
        if let page = pdfDocument?.page(at: idx) { pdfView.go(to: page) }
        if fill {
            frameCurrentStep()
        } else if mode == "guided" {
            ensureStepsForCurrentPage { [weak self] in
                self?.frameCurrentStep()
                self?.updatePageIndicator()
            }
        }
        updatePageIndicator()
    }

    @objc private func closeTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismiss(animated: true)
    }

    @objc private func shareCurrentPage() {
        guard let page = pdfView.currentPage else { return }
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = min(2.0, 1600.0 / max(bounds.width, 1))
        let targetSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let image = page.thumbnail(of: targetSize, for: .mediaBox)
        let sheet = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = shareButton
            pop.sourceRect = shareButton.bounds
        }
        present(sheet, animated: true)
    }

    // MARK: Strip, slider, end card, keyboard (§6)

    private func buildEndCard(barColor: UIColor) {
        endCard.translatesAutoresizingMaskIntoConstraints = false
        endCard.backgroundColor = UIColor(red: 23/255, green: 23/255, blue: 31/255, alpha: 0.98)
        endCard.layer.cornerRadius = 16
        endCard.isHidden = true
        view.addSubview(endCard)
        endCover.translatesAutoresizingMaskIntoConstraints = false
        endCover.contentMode = .scaleAspectFit
        endCard.addSubview(endCover)
        endTitle.translatesAutoresizingMaskIntoConstraints = false
        endTitle.textColor = .white
        endTitle.font = .systemFont(ofSize: 16, weight: .semibold)
        endTitle.textAlignment = .center
        endTitle.numberOfLines = 3
        endCard.addSubview(endTitle)
        endNextButton.translatesAutoresizingMaskIntoConstraints = false
        endNextButton.setTitle("Read next", for: .normal)
        endNextButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        endNextButton.setTitleColor(.black, for: .normal)
        endNextButton.backgroundColor = .white
        endNextButton.layer.cornerRadius = 10
        endNextButton.addTarget(self, action: #selector(endNextTapped), for: .touchUpInside)
        endCard.addSubview(endNextButton)
        let endClose = UIButton(type: .system)
        endClose.translatesAutoresizingMaskIntoConstraints = false
        endClose.setImage(KHActionIcon.cancel.uiImage(), for: .normal)
        endClose.tintColor = .white
        endClose.accessibilityLabel = "Close"
        endClose.addTarget(self, action: #selector(endCloseTapped), for: .touchUpInside)
        endCard.addSubview(endClose)
        NSLayoutConstraint.activate([
            endCard.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            endCard.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            endCard.widthAnchor.constraint(equalToConstant: 248),
            endCover.topAnchor.constraint(equalTo: endCard.topAnchor, constant: 20),
            endCover.centerXAnchor.constraint(equalTo: endCard.centerXAnchor),
            endCover.widthAnchor.constraint(equalToConstant: 120),
            endCover.heightAnchor.constraint(equalToConstant: 180),
            endTitle.topAnchor.constraint(equalTo: endCover.bottomAnchor, constant: 12),
            endTitle.leadingAnchor.constraint(equalTo: endCard.leadingAnchor, constant: 16),
            endTitle.trailingAnchor.constraint(equalTo: endCard.trailingAnchor, constant: -16),
            endNextButton.topAnchor.constraint(equalTo: endTitle.bottomAnchor, constant: 14),
            endNextButton.leadingAnchor.constraint(equalTo: endCard.leadingAnchor, constant: 16),
            endNextButton.trailingAnchor.constraint(equalTo: endCard.trailingAnchor, constant: -16),
            endNextButton.heightAnchor.constraint(equalToConstant: 44),
            endNextButton.bottomAnchor.constraint(equalTo: endCard.bottomAnchor, constant: -16),
            endClose.topAnchor.constraint(equalTo: endCard.topAnchor, constant: 8),
            endClose.trailingAnchor.constraint(equalTo: endCard.trailingAnchor, constant: -8),
            endClose.widthAnchor.constraint(equalToConstant: 32),
            endClose.heightAnchor.constraint(equalToConstant: 32),
        ])
        _ = barColor
    }

    private func fillEndCard() {
        let nb = nextResolved
        let next = nb?.nextPath
        endTitle.text = next != nil ? (nb?.nextTitle ?? "")
            : (nb?.folderName ?? "")
        endNextButton.setTitle(next != nil ? "Read next" : "Back to library", for: .normal)
        endCover.image = nil
        if let cover = nb?.nextCover, !cover.isEmpty {
            let urlString = cover.hasPrefix("/") ? khSiteOrigin + cover : cover
            if let url = URL(string: urlString) {
                Task { [weak self] in
                    let (data, _) = (try? await URLSession.shared.data(from: url)) ?? (nil, nil)
                    let img = data.flatMap { UIImage(data: $0) }
                    await MainActor.run {
                        if self?.nextResolved?.nextCover == cover { self?.endCover.image = img }
                    }
                }
            }
        }
    }

    private func showEndCard() {
        if endArmedMs == 0 {
            endArmedMs = Int(Date().timeIntervalSince1970 * 1000)
        }
        endVisible = true
        endCard.isHidden = false
        fillEndCard()
    }

    private func hideEndCard(dismiss: Bool) {
        endCard.isHidden = true
        endVisible = false
        endArmedMs = 0
        endDismissed = dismiss
    }

    /// syncEndCard: at the end the card shows itself (unless
    /// dismissed); leaving the end hides it.
    private func syncEndCard() {
        if !lastAtEnd {
            if endVisible { hideEndCard(dismiss: false) }
        } else if !endDismissed {
            showEndCard()
        }
    }

    private func endNext() {
        let now = Int(Date().timeIntervalSince1970 * 1000)
        switch khEndNextAction(cardVisible: endVisible, nowMs: now, armedMs: endArmedMs) {
        case .showCard:
            showEndCard()
        case .wait:
            return
        case .leave:
            leaveBook()
        }
    }

    private func leaveBook() {
        let path = entry.path
        Task { [weak self] in
            guard let self else { return }
            let nb = self.nextFetched ? self.nextResolved
                : await NativeSearchStore.shared.fetchNextBookResolved(path: path)
            await MainActor.run {
                if let next = nb?.nextPath, let onOpenNextBook = self.onOpenNextBook {
                    onOpenNextBook(next)
                } else {
                    self.dismiss(animated: true)
                }
            }
        }
    }

    @objc private func endNextTapped() { leaveBook() }

    @objc private func endCloseTapped() { hideEndCard(dismiss: true) }

    // MARK: Thumbnail strip + slider

    private func buildStrip() {
        guard let doc = pdfDocument else { return }
        if stripBuiltFor == doc.pageCount { return }
        stripBuiltFor = doc.pageCount
        for v in stripCells.values { v.removeFromSuperview() }
        stripCells.removeAll()
        stripThumbs.removeAll()
        var x: CGFloat = 8
        for i in 0..<doc.pageCount {
            let cell = UIButton(type: .custom)
            cell.frame = CGRect(x: x, y: 4, width: 48, height: 62)
            cell.accessibilityLabel = "Page \(i + 1)"
            let img = UIImageView(frame: CGRect(x: 0, y: 0, width: 48, height: 48))
            img.contentMode = .scaleAspectFit
            img.tag = 1
            cell.addSubview(img)
            let num = UILabel(frame: CGRect(x: 0, y: 48, width: 48, height: 14))
            num.text = "\(i + 1)"
            num.font = .systemFont(ofSize: 10, weight: .medium)
            num.textColor = UIColor.white.withAlphaComponent(0.65)
            num.textAlignment = .center
            num.tag = 2
            cell.addSubview(num)
            cell.layer.borderColor = UIColor.white.cgColor
            cell.layer.cornerRadius = 4
            cell.tag = i + 1
            stripContent.addSubview(cell)
            stripCells[i] = cell
            x += 56
        }
        stripContent.frame = CGRect(x: 0, y: 0, width: x + 2, height: 70)
        stripScroll.contentSize = stripContent.frame.size
        if stripWidth == nil {
            stripWidth = stripContent.widthAnchor.constraint(equalToConstant: x + 2)
            stripWidth?.isActive = true
        } else {
            stripWidth?.constant = x + 2
        }
        let count = doc.pageCount
        if let source = streamingSource, !source.isFileComplete {
            // Seed any already-rendered thumbnails (and cover for page 0) without
            // triggering network fetches for every page in the strip.
            for i in 0..<count {
                let thumb = source.cachedThumbnail(at: i) ?? (i == 0 ? source.coverPlaceholder() : nil)
                if let thumb {
                    stripThumbs[i] = thumb
                    if let cell = stripCells[i], let img = cell.viewWithTag(1) as? UIImageView {
                        img.image = thumb
                    }
                }
            }
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let doc = self?.pdfDocument, doc.pageCount == count else { return }
            for i in 0..<count {
                if self?.stripThumbs[i] != nil { continue }
                guard let page = doc.page(at: i) else { continue }
                let thumb = page.thumbnail(of: CGSize(width: 96, height: 144), for: .mediaBox)
                DispatchQueue.main.async {
                    self?.stripThumbs[i] = thumb
                    if let cell = self?.stripCells[i],
                       let img = cell.viewWithTag(1) as? UIImageView {
                        img.image = thumb
                    }
                }
            }
        }
    }

    private func syncStrip() {
        guard let doc = pdfDocument, let cur = pdfView.currentPage else { return }
        let idx = doc.index(for: cur)
        for (i, cell) in stripCells {
            let isCur = i == idx
            cell.layer.borderWidth = isCur ? 2 : 0
            if let num = cell.viewWithTag(2) as? UILabel {
                num.textColor = isCur ? .white : UIColor.white.withAlphaComponent(0.65)
                num.font = .systemFont(ofSize: 10, weight: isCur ? .bold : .medium)
            }
        }
        if chromeVisible, !stripScroll.isDragging, !stripScroll.isDecelerating {
            centerStrip(on: idx, animated: true)
        }
    }

    @objc private func stripTapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: stripContent)
        guard let hit = stripCells.first(where: { $0.value.frame.insetBy(dx: -4, dy: -4).contains(point) }) else { return }
        hideEndCard(dismiss: false)
        goToPage(hit.key + 1)
        centerStrip(on: hit.key, animated: true)
    }

    private func centerStrip(on idx: Int, animated: Bool) {
        guard let cell = stripCells[idx] else { return }
        let maxX = max(0, stripScroll.contentSize.width - stripScroll.bounds.width)
        let target = min(maxX, max(0, cell.frame.midX - stripScroll.bounds.width / 2))
        stripScroll.setContentOffset(CGPoint(x: target, y: 0), animated: animated)
    }

    /// showPage(n) for the strip and the slider (1-based).
    private func goToPage(_ n: Int) {
        releaseResumeHold()
        guard let doc = pdfDocument, n >= 1, n <= doc.pageCount,
              let page = doc.page(at: n - 1) else { return }
        panelIndex = 0
        pdfView.go(to: page)
        if mode == "guided" {
            ensureSteps(forPage: n - 1) { [weak self] in
                self?.frameCurrentStep()
                self?.updatePageIndicator()
            }
        }
        updatePageIndicator()
    }

    @objc private func sliderChanged() {
        // A value change delivered after the finger lifts must not bring the preview back.
        guard pageSlider.isTracking else { return }
        scrubbing = true
        let n = Int(pageSlider.value.rounded())
        pageLabel.text = "Page \(n) of \(pdfDocument?.pageCount ?? 0)"
        scrubLabel.text = "Page \(n) / \(pdfDocument?.pageCount ?? 0)"
        if let doc = pdfDocument, let page = doc.page(at: n - 1) {
            scrubImage.image = stripThumbs[n - 1]
                ?? page.thumbnail(of: CGSize(width: 168, height: 252), for: .mediaBox)
        }
        positionScrubPreview()
        scrubView.isHidden = false
    }

    private func positionScrubPreview() {
        guard pageSlider.isTracking || scrubbing else {
            scrubView.isHidden = true
            return
        }
        let frame = pageSlider.convert(pageSlider.bounds, to: view)
        guard frame.width > 1, view.bounds.width > 1 else {
            scrubView.isHidden = true
            return
        }
        let frac = pageSlider.maximumValue > pageSlider.minimumValue
            ? CGFloat((pageSlider.value - pageSlider.minimumValue)
                      / (pageSlider.maximumValue - pageSlider.minimumValue)) : 0
        let cx = min(max(frame.minX + frac * frame.width, 56), view.bounds.width - 56)
        let y = frame.minY - 158
        guard y > 0 else {
            scrubView.isHidden = true
            return
        }
        scrubView.frame = CGRect(x: cx - 48, y: y, width: 96, height: 150)
    }

    @objc private func sliderTouchEnded(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed {
            scrubbing = false
            scrubView.isHidden = true
        }
    }

    @objc private func sliderEnded() {
        scrubbing = false
        scrubView.isHidden = true
        hideEndCard(dismiss: false)
        let n = Int(pageSlider.value.rounded())
        goToPage(n)
        centerStrip(on: n - 1, animated: true)
        // Hide again on the next turn in case a late value change re-showed it.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.pageSlider.isTracking else { return }
            self.scrubView.isHidden = true
        }
    }

    // MARK: Keyboard (the web reader's keydown map)

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        let next: [UIKeyCommand] = [
            UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [],
                         action: #selector(nextTapped)),
            UIKeyCommand(input: UIKeyCommand.inputPageDown, modifierFlags: [],
                         action: #selector(nextTapped)),
            UIKeyCommand(input: " ", modifierFlags: [], action: #selector(nextTapped)),
            UIKeyCommand(input: "j", modifierFlags: [], action: #selector(nextTapped)),
        ]
        let prev: [UIKeyCommand] = [
            UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [],
                         action: #selector(prevTapped)),
            UIKeyCommand(input: UIKeyCommand.inputPageUp, modifierFlags: [],
                         action: #selector(prevTapped)),
            UIKeyCommand(input: "k", modifierFlags: [], action: #selector(prevTapped)),
        ]
        let misc: [UIKeyCommand] = [
            UIKeyCommand(input: "f", modifierFlags: [], action: #selector(modeTapped)),
            UIKeyCommand(input: "g", modifierFlags: [], action: #selector(modeTapped)),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [],
                         action: #selector(toggleChromeCommand)),
            UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(toggleChromeCommand)),
            UIKeyCommand(input: UIKeyCommand.inputHome, modifierFlags: [],
                         action: #selector(firstPageCommand)),
            UIKeyCommand(input: UIKeyCommand.inputEnd, modifierFlags: [],
                         action: #selector(lastPageCommand)),
        ]
        return next + prev + misc
    }

    @objc private func toggleChromeCommand() {
        setChromeVisible(!chromeVisible)
    }

    @objc private func firstPageCommand() { goToPage(1) }

    @objc private func lastPageCommand() {
        if let count = pdfDocument?.pageCount { goToPage(count) }
    }

    @objc private func handleSwipe(_ gesture: UIPanGestureRecognizer) {
        let t = gesture.translation(in: view)
        let panningFill = fill && (mode != "guided") && !guidedContainer.isHidden
        // A whole-page Guided step also fills the screen when Fill Screen is on.
        let wholeGuided: Bool = {
            guard mode == "guided", let doc = pdfDocument, let cur = pdfView.currentPage,
                  let steps = stepsByPage[doc.index(for: cur)], !steps.panels.isEmpty else { return false }
            let r = steps.panels[min(max(panelIndex, 0), steps.panels.count - 1)]
            return r.w >= 0.999 && r.h >= 0.999
        }()
        let canPan = panningFill || (fill && wholeGuided && !guidedContainer.isHidden)

        switch gesture.state {
        case .began:
            swipeStartedAt = Date().timeIntervalSince1970
            fillPanStart = guidedImage.frame
            fillPanMoved = false
            guidedPanStartZoomed = mode == "guided" && (guidedZoom.active || guidedPinchBlockedSwipe)
        case .changed:
            if mode == "guided", guidedPanStartZoomed || guidedPinchBlockedSwipe || guidedZoom.active {
                guidedPanStartZoomed = true
                if guidedZoom.active && !guidedPinchBlockedSwipe {
                    guidedImage.frame = guidedZoom.pan(start: fillPanStart, translation: t,
                                                       viewport: guidedContainer.bounds.size)
                }
                return
            }
            if canPan {
                var f = fillPanStart
                f.origin.x += t.x
                f.origin.y += t.y
                let w = guidedContainer.bounds.width, h = guidedContainer.bounds.height
                f.origin.x = min(0, max(min(0, w - f.width), f.origin.x))
                f.origin.y = min(0, max(min(0, h - f.height), f.origin.y))
                guidedImage.frame = f
                fillPanMoved = true
            }
        case .ended:
            if guidedPanStartZoomed || (mode == "guided" && (guidedPinchBlockedSwipe || guidedZoom.active)) {
                guidedPanStartZoomed = false
                if guidedPinch.state != .began && guidedPinch.state != .changed {
                    guidedPinchBlockedSwipe = false
                }
                return
            }
            let dx = t.x, dy = t.y
            let dt = Date().timeIntervalSince1970 - swipeStartedAt
            guard abs(dx) > 40, abs(dx) > 1.5 * abs(dy) else { return }
            if mode != "guided", !fill,
               !khReaderSwipeTurnsPage(scale: pdfView.scaleFactor, fitScale: pdfView.scaleFactorForSizeToFit) {
                return
            }
            if canPan {
                let w = guidedContainer.bounds.width
                let minX = min(0, w - fillPanStart.width)
                let atEdge = (dx < 0 && fillPanStart.minX <= minX + 1)
                    || (dx > 0 && fillPanStart.minX >= -1)
                if fillPanMoved && (!atEdge || dt >= 0.35 || abs(dx) <= 60) { return }
            }
            releaseResumeHold()
            if dx < 0 { nextTapped() } else { prevTapped() }
        case .cancelled, .failed:
            guidedPanStartZoomed = false
            if guidedPinch.state != .began && guidedPinch.state != .changed {
                guidedPinchBlockedSwipe = false
            }
        default:
            break
        }
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard mode != "guided" else { return }
        let fit = pdfView.scaleFactorForSizeToFit
        guard fit > 0 else { return }
        if pdfView.scaleFactor > fit * 1.02 {
            userZoomed = false
            pdfView.scaleFactor = fit
            view.setNeedsLayout()
            return
        }
        userZoomed = true
        let target = min(pdfView.maxScaleFactor, fit * 2.5)
        let point = gesture.location(in: pdfView)
        pdfView.scaleFactor = target
        if let scroll = pdfScrollView() {
            let scaled = CGPoint(x: point.x * (target / fit), y: point.y * (target / fit))
            var offset = CGPoint(x: scaled.x - scroll.bounds.width / 2, y: scaled.y - scroll.bounds.height / 2)
            offset.x = max(0, min(offset.x, max(0, scroll.contentSize.width - scroll.bounds.width)))
            offset.y = max(0, min(offset.y, max(0, scroll.contentSize.height - scroll.bounds.height)))
            scroll.setContentOffset(offset, animated: false)
        }
        view.setNeedsLayout()
    }

    private func pdfScrollView() -> UIScrollView? {
        func find(_ v: UIView) -> UIScrollView? {
            if let s = v as? UIScrollView { return s }
            for c in v.subviews { if let s = find(c) { return s } }
            return nil
        }
        return find(pdfView)
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let loc = gesture.location(in: view)
        let w = view.bounds.width
        // Guided uses the web reader's tap thirds (right: next,
        // left: back, middle: bars); Full Page keeps the zones it
        // shipped with.
        let edge = mode == "guided" ? w / 3 : w * 0.22
        if loc.x < edge {
            prevTapped()
        } else if loc.x > w - edge {
            nextTapped()
        } else {
            setChromeVisible(!chromeVisible)
        }
    }
}


extension OfflineComicReaderViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        if guidedPinchGestureInvolved(gestureRecognizer, otherGestureRecognizer) { return mode != "guided" }
        if gestureRecognizer.view === pageSlider || otherGestureRecognizer.view === pageSlider { return true }
        if gestureRecognizer.view === stripScroll || otherGestureRecognizer.view === stripScroll { return true }
        return gestureRecognizer === pageSwipe || otherGestureRecognizer === pageSwipe
    }

    private func guidedPinchGestureInvolved(_ a: UIGestureRecognizer, _ b: UIGestureRecognizer) -> Bool {
        guard a === guidedPinch || b === guidedPinch else { return false }
        let other = a === guidedPinch ? b : a
        if other === pageSwipe { return false }
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === guidedPinch {
            guard mode == "guided", !guidedContainer.isHidden else { return false }
            disablePDFKitGesturesForGuided()
            return true
        }
        return true
    }
}

/// Four dim panels around the focused comic panel, matching the
/// web reader's #mask (black at 93%, 400 ms ease).
final class KHPanelDimView: UIView {
    private let pieces = (0..<4).map { _ -> UIView in
        let v = UIView()
        v.backgroundColor = UIColor.black.withAlphaComponent(0.93)
        v.isUserInteractionEnabled = false
        return v
    }
    private var hole: CGRect?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        pieces.forEach { addSubview($0) }
        alpha = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func setHole(_ rect: CGRect?, animated: Bool) {
        hole = rect
        let apply = { self.layoutPieces() ; self.alpha = rect == nil ? 0 : 1 }
        if animated {
            UIView.animate(withDuration: 0.4, delay: 0, options: [.curveEaseInOut], animations: apply)
        } else {
            apply()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutPieces()
    }

    private func layoutPieces() {
        let b = bounds
        guard let hole else {
            pieces.forEach { $0.frame = .zero }
            return
        }
        let h = hole.intersection(b)
        pieces[0].frame = CGRect(x: 0, y: 0, width: b.width, height: max(0, h.minY))
        pieces[1].frame = CGRect(x: 0, y: h.maxY, width: b.width, height: max(0, b.height - h.maxY))
        pieces[2].frame = CGRect(x: 0, y: h.minY, width: max(0, h.minX), height: h.height)
        pieces[3].frame = CGRect(x: h.maxX, y: h.minY, width: max(0, b.width - h.maxX), height: h.height)
    }
}

// MARK: - Right side toolbar (Share, ⋮ page options) and Page Turn

extension OfflineComicReaderViewController {
    private static let sideButtonSize: CGFloat = 44

    fileprivate func setupCurl() {
        let curl = KHReaderCurlController()
        curl.document = pdfDocument
        curl.onPageSettled = { [weak self] page in
            guard let self, let doc = self.pdfDocument, page >= 0, page < doc.pageCount,
                  let target = doc.page(at: page) else { return }
            self.releaseResumeHold()
            self.hideEndCard(dismiss: false)
            self.pdfView.go(to: target)
            self.updatePageIndicator()
        }
        curl.onZoomChange = { [weak curl] in curl?.updateCurlEnabled() }
        addChild(curl)
        curl.view.translatesAutoresizingMaskIntoConstraints = true
        curl.view.isHidden = true
        view.insertSubview(curl.view, aboveSubview: pdfView)
        curl.didMove(toParent: self)
        curlController = curl

        curlTap.addTarget(self, action: #selector(handleCurlTap(_:)))
        curlTap.cancelsTouchesInView = false
        curlTap.delegate = self
        curl.view.addGestureRecognizer(curlTap)
        updateCurlVisibility(resync: true)
    }

    /// The curl host covers the full screen (clear of the closed-Duo rail) so a
    /// zoomed spread can pan across the whole screen. The curl controller then
    /// sizes the page itself to the page bounds.
    private func curlHostFrame() -> CGRect {
        view.bounds
    }

    fileprivate func layoutCurl() {
        guard let curl = curlController else { return }
        let frame = curlHostFrame()
        if curl.view.frame != frame, frame.width > 0 {
            curl.view.frame = frame
            if !curl.view.isHidden { curl.invalidateLayout() }
        }
    }

    /// Show the curl when Page Turn is Curl and neither Guided View nor
    /// Fill Screen is on; otherwise fall back to the normal PDF view.
    fileprivate func updateCurlVisibility(resync: Bool) {
        guard let curl = curlController else { return }
        let active = curlActive && pdfDocument != nil
        curl.document = pdfDocument
        let wasHidden = curl.view.isHidden
        curl.view.isHidden = !active
        pdfView.alpha = active ? 0 : 1
        pdfView.isUserInteractionEnabled = !active
        guard active else { return }
        curl.view.frame = curlHostFrame()
        let duo = duoActiveNow()
        let duoChanged = curl.duo != duo
        curl.setDuo(duo)
        if resync || wasHidden || duoChanged { syncCurlToPDF(force: true) }
        disableCurlTaps()
    }

    private func currentPDFIndex() -> Int {
        guard let doc = pdfDocument else { return 0 }
        if let want = pendingResumeIndex { return want }
        return pdfView.currentPage.map { doc.index(for: $0) } ?? 0
    }

    fileprivate func syncCurlToPDF(force: Bool = false) {
        guard let curl = curlController, curlActive, !curl.view.isHidden, pdfDocument != nil else { return }
        curl.document = pdfDocument
        let idx = currentPDFIndex()
        let shown = khCurlLeaves(page: curl.currentPage, pageCount: max(curl.pageCount, 1), duo: curl.duo)
        if force || khCurlCurrentPage(shown) != khCurlCurrentPage(khCurlLeaves(page: idx, pageCount: max(curl.pageCount, 1), duo: curl.duo)) {
            curl.show(page: idx)
            disableCurlTaps()
        }
    }

    /// The page-curl controller's own tap turns pages; the reader keeps its
    /// tap zones instead (edges turn, middle toggles the bars).
    private func disableCurlTaps() {
        guard let pvc = curlController?.pageViewController else { return }
        for g in pvc.gestureRecognizers where g is UITapGestureRecognizer {
            g.isEnabled = false
        }
    }

    @objc fileprivate func handleCurlTap(_ gesture: UITapGestureRecognizer) {
        if !optionsMenu.isHidden { optionsMenu.dismiss(animated: true); return }
        handleTap(gesture)
    }

    // MARK: Side toolbar

    fileprivate func setupSideToolbar() {
        sideToolbar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(sideToolbar)

        configureCircleButton(shareButton, image: KHActionIcon.share.uiImage(size: 20))
        shareButton.accessibilityLabel = "Share Current Page"
        shareButton.accessibilityIdentifier = "reader.share"
        shareButton.addTarget(self, action: #selector(shareCurrentPage), for: .touchUpInside)

        configureCircleButton(optionsButton, image: KHActionIcon.more.uiImage(size: 20))
        optionsButton.accessibilityLabel = "Page Options"
        optionsButton.accessibilityIdentifier = "reader.pageOptions"
        optionsButton.addTarget(self, action: #selector(optionsTapped), for: .touchUpInside)

        sideToolbar.addSubview(shareButton)
        sideToolbar.addSubview(optionsButton)

        let top = sideToolbar.topAnchor.constraint(equalTo: view.topAnchor, constant: 80)
        let trailing = sideToolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10)
        sideTop = top
        sideTrailing = trailing
        NSLayoutConstraint.activate([
            top, trailing,
            sideToolbar.widthAnchor.constraint(equalToConstant: Self.sideButtonSize),
            shareButton.topAnchor.constraint(equalTo: sideToolbar.topAnchor),
            shareButton.centerXAnchor.constraint(equalTo: sideToolbar.centerXAnchor),
            shareButton.widthAnchor.constraint(equalToConstant: Self.sideButtonSize),
            shareButton.heightAnchor.constraint(equalToConstant: Self.sideButtonSize),
            optionsButton.topAnchor.constraint(equalTo: shareButton.bottomAnchor, constant: 12),
            optionsButton.centerXAnchor.constraint(equalTo: sideToolbar.centerXAnchor),
            optionsButton.widthAnchor.constraint(equalToConstant: Self.sideButtonSize),
            optionsButton.heightAnchor.constraint(equalToConstant: Self.sideButtonSize),
            optionsButton.bottomAnchor.constraint(equalTo: sideToolbar.bottomAnchor),
        ])

        optionsMenu.isHidden = true
        optionsMenu.onDismiss = { [weak self] in self?.optionsButton.accessibilityValue = "Closed" }
        view.addSubview(optionsMenu)
    }

    private func configureCircleButton(_ button: UIButton, image: UIImage?) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setImage(image?.withRenderingMode(.alwaysTemplate), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor(white: 0.22, alpha: 0.72)
        button.layer.cornerRadius = Self.sideButtonSize / 2
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        button.clipsToBounds = true
    }

    /// Closed Duo: portrait with the system status rail on the right edge only.
    fileprivate func readerIsClosedDuo() -> Bool {
        let portrait = view.bounds.height > view.bounds.width
        guard portrait else { return false }
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        if name.localizedCaseInsensitiveContains("duo") { return true }
        let insets = view.safeAreaInsets
        return insets.right >= 24 && insets.left < 20
    }

    fileprivate func updateSideToolbarPlacement() {
        guard let sideTop, let sideTrailing, sideToolbar.superview != nil else { return }
        let rail = readerRailInsets()
        let size = Self.sideButtonSize
        let trailing: CGFloat
        var top: CGFloat
        if rail.right >= 60 {
            // Sit inside the right rail, centered, below the clock/status strip.
            trailing = max(4, (rail.right - size) / 2)
            top = readerIsClosedDuo() ? 168 : 206
            if !chromeVisible {
                // Bars hidden: the status strip hides too, so start higher.
                top = readerIsClosedDuo() ? 150 : 120
            }
        } else {
            trailing = max(10, rail.right + 10)
            top = topBar.frame.maxY + 10
        }
        if abs(sideTop.constant - top) > 0.5 { sideTop.constant = top }
        if abs(sideTrailing.constant + trailing) > 0.5 { sideTrailing.constant = -trailing }
        view.bringSubviewToFront(sideToolbar)
        view.bringSubviewToFront(optionsMenu)
        if debugKeepsOptionsMenuOpen, optionsMenu.isHidden, view.bounds.width > 0 {
            showOptionsMenu()
        }
    }

    // MARK: Options menu

    /// The page options, in order. Add future page settings here.
    fileprivate func pageOptionRows() -> [KHReaderOptionRow] {
        var rows: [KHReaderOptionRow] = [
            .header("Page Turn"),
            .choice(id: "slide", title: "Slide", selected: pageTurn == .slide) { [weak self] in
                self?.setPageTurn(.slide)
            },
            .choice(id: "curl", title: "Curl", selected: pageTurn == .curl) { [weak self] in
                self?.setPageTurn(.curl)
            },
            .separator,
            .toggle(id: "fill", title: "Fill Screen", isOn: fill) { [weak self] in
                self?.fillTapped()
            },
        ]
        // Two-Page Spread only matters on wide landscape layouts; it is
        // hidden on the closed Duo (Noah, Jan 1 2027).
        if !readerIsClosedDuo() {
            rows.append(.toggle(id: "spread", title: "Two-Page Spread", isOn: duoWanted) { [weak self] in
                self?.spreadTapped()
            })
        }
        return rows
    }

    /// Screenshot hook: animate a forward curl and slow Core Animation so a
    /// screenshot can catch the page mid-curl.
    func debugCurlTurnSlowly() {
        guard let curl = curlController, !curl.view.isHidden else { return }
        curl.turn(forward: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            curl.view.layer.speed = 0.02
        }
    }

    fileprivate func setPageTurn(_ turn: KHPageTurn) {
        pageTurn = turn
        khSavePageTurn(turn)
        updateCurlVisibility(resync: true)
    }

    @objc fileprivate func optionsTapped() {
        if optionsMenu.isHidden {
            showOptionsMenu()
        } else {
            optionsMenu.dismiss(animated: true)
        }
    }

    fileprivate func showOptionsMenu() {
        view.layoutIfNeeded()
        optionsMenu.present(rows: pageOptionRows(), in: view.bounds,
                            anchor: optionsButton.convert(optionsButton.bounds, to: view),
                            railRight: readerRailInsets().right)
        optionsButton.accessibilityValue = "Open"
        view.bringSubviewToFront(sideToolbar)
        view.bringSubviewToFront(optionsMenu)
    }
}

/// Vertical three-dot icon (fa-ellipsis-vertical), the same glyph the
/// app's other ⋮ menus use.
func khEllipsisVerticalImage(height: CGFloat) -> UIImage {
    let def = KHFA.ellipsisVertical
    let width = height * CGFloat(def.viewW / def.viewH)
    let format = UIGraphicsImageRendererFormat.default()
    format.opaque = false
    return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
        let path = UIBezierPath()
        let sx = width / CGFloat(def.viewW)
        let sy = height / CGFloat(def.viewH)
        for cmd in KHPathParser.parse(def.path) {
            switch cmd {
            case .move(let x, let y):
                path.move(to: CGPoint(x: CGFloat(x) * sx, y: CGFloat(y) * sy))
            case .line(let x, let y):
                path.addLine(to: CGPoint(x: CGFloat(x) * sx, y: CGFloat(y) * sy))
            case .cubic(let a, let b, let c, let d, let x, let y):
                path.addCurve(to: CGPoint(x: CGFloat(x) * sx, y: CGFloat(y) * sy),
                              controlPoint1: CGPoint(x: CGFloat(a) * sx, y: CGFloat(b) * sy),
                              controlPoint2: CGPoint(x: CGFloat(c) * sx, y: CGFloat(d) * sy))
            case .quad(let a, let b, let x, let y):
                path.addQuadCurve(to: CGPoint(x: CGFloat(x) * sx, y: CGFloat(y) * sy),
                                  controlPoint: CGPoint(x: CGFloat(a) * sx, y: CGFloat(b) * sy))
            case .arc(let cx, let cy, let rx, _, let start, let delta):
                path.addArc(withCenter: CGPoint(x: CGFloat(cx) * sx, y: CGFloat(cy) * sy),
                            radius: CGFloat(rx * sx), startAngle: CGFloat(start) * .pi / 180,
                            endAngle: CGFloat(start + delta) * .pi / 180, clockwise: delta > 0)
            case .close:
                path.close()
            }
        }
        UIColor.white.setFill()
        path.fill()
    }.withRenderingMode(.alwaysTemplate)
}

// MARK: - Options pop-up (long-press menu style)

enum KHReaderOptionRow {
    case header(String)
    case choice(id: String, title: String, selected: Bool, action: () -> Void)
    case toggle(id: String, title: String, isOn: Bool, action: () -> Void)
    case separator
}

/// Small pop-up styled like the app's long-press context menu: dark
/// translucent rounded panel, rows with a leading check column, and
/// switches for on/off settings.
final class KHReaderOptionsMenuView: UIView {
    var onDismiss: (() -> Void)?
    private let panel = UIView()
    private var rows: [KHReaderOptionRow] = []
    private let panelWidth: CGFloat = 290
    private let rowHeight: CGFloat = 46

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        panel.backgroundColor = UIColor(red: 40/255, green: 40/255, blue: 43/255, alpha: 0.94)
        panel.layer.cornerRadius = 26
        panel.layer.cornerCurve = .continuous
        panel.layer.shadowColor = UIColor.black.cgColor
        panel.layer.shadowOpacity = 0.45
        panel.layer.shadowRadius = 18
        panel.layer.shadowOffset = CGSize(width: 0, height: 6)
        panel.accessibilityIdentifier = "reader.pageOptionsMenu"
        addSubview(panel)
        let outside = UITapGestureRecognizer(target: self, action: #selector(outsideTapped(_:)))
        outside.cancelsTouchesInView = false
        addGestureRecognizer(outside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Let taps outside the panel reach the button that toggles it,
        // while still closing the menu.
        let hit = super.hitTest(point, with: event)
        if hit === self {
            dismiss(animated: true)
            return nil
        }
        return hit
    }

    @objc private func outsideTapped(_ gesture: UITapGestureRecognizer) {
        let p = gesture.location(in: self)
        if !panel.frame.contains(p) { dismiss(animated: true) }
    }

    func present(rows: [KHReaderOptionRow], in bounds: CGRect, anchor: CGRect, railRight: CGFloat) {
        self.rows = rows
        frame = bounds
        panel.subviews.forEach { $0.removeFromSuperview() }
        var y: CGFloat = 8
        for (index, row) in rows.enumerated() {
            switch row {
            case .separator:
                let line = UIView(frame: CGRect(x: 0, y: y + 5, width: panelWidth, height: 1))
                line.backgroundColor = UIColor.white.withAlphaComponent(0.12)
                panel.addSubview(line)
                y += 11
            case .header(let title):
                let label = UILabel(frame: CGRect(x: 20, y: y, width: panelWidth - 40, height: 30))
                label.text = title.uppercased()
                label.font = .systemFont(ofSize: 13, weight: .semibold)
                label.textColor = UIColor.white.withAlphaComponent(0.55)
                panel.addSubview(label)
                y += 30
            case .choice(let id, let title, let selected, _):
                let button = rowButton(index: index, y: y, height: rowHeight)
                let actionIcon: KHActionIcon = id == "curl" ? .read : .next
                let icon = UIImageView(image: actionIcon.uiImage(size: 20))
                icon.tintColor = .white
                icon.frame = CGRect(x: 48, y: (rowHeight - 20) / 2, width: 20, height: 20)
                icon.contentMode = .scaleAspectFit
                button.addSubview(icon)
                if selected {
                    let check = UIImageView(image: KHActionIcon.markRead.uiImage(size: 18))
                    check.tintColor = .white
                    check.frame = CGRect(x: 20, y: (rowHeight - 20) / 2, width: 20, height: 20)
                    check.contentMode = .scaleAspectFit
                    button.addSubview(check)
                }
                let label = UILabel(frame: CGRect(x: 80, y: 0, width: panelWidth - 96, height: rowHeight))
                label.text = title
                label.font = .systemFont(ofSize: 19)
                label.textColor = .white
                button.addSubview(label)
                button.accessibilityLabel = title
                button.accessibilityValue = selected ? "Selected" : ""
                button.accessibilityIdentifier = "reader.option." + title
                y += rowHeight
            case .toggle(let id, let title, let isOn, _):
                let button = rowButton(index: index, y: y, height: rowHeight)
                let actionIcon: KHActionIcon = id == "spread" ? .spread : .fill
                let icon = UIImageView(image: actionIcon.uiImage(size: 20))
                icon.tintColor = .white
                icon.frame = CGRect(x: 20, y: (rowHeight - 20) / 2, width: 20, height: 20)
                icon.contentMode = .scaleAspectFit
                button.addSubview(icon)
                let label = UILabel(frame: CGRect(x: 48, y: 0, width: panelWidth - 120, height: rowHeight))
                label.adjustsFontSizeToFitWidth = true
                label.minimumScaleFactor = 0.75
                label.text = title
                label.font = .systemFont(ofSize: 19)
                label.textColor = .white
                button.addSubview(label)
                let toggle = UISwitch()
                toggle.isOn = isOn
                toggle.onTintColor = UIColor(red: 52/255, green: 199/255, blue: 89/255, alpha: 1)
                toggle.isUserInteractionEnabled = false
                let size = toggle.bounds.size
                toggle.frame = CGRect(x: panelWidth - 18 - size.width, y: (rowHeight - size.height) / 2,
                                      width: size.width, height: size.height)
                button.addSubview(toggle)
                button.accessibilityLabel = title
                button.accessibilityValue = isOn ? "On" : "Off"
                button.accessibilityIdentifier = "reader.option." + title
                y += rowHeight
            }
        }
        let height = y + 8
        let width = min(panelWidth, bounds.width - railRight - 24)
        var x = anchor.minX - 10 - width
        x = max(12, x)
        var top = anchor.minY - 4
        if top + height > bounds.height - 12 { top = max(12, bounds.height - 12 - height) }
        panel.frame = CGRect(x: x, y: top, width: width, height: height)
        if width < panelWidth {
            // Narrow screens: scale the rows to the panel.
            let k = width / panelWidth
            panel.subviews.forEach { $0.transform = CGAffineTransform(scaleX: k, y: 1) }
        }
        isHidden = false
        alpha = 0
        panel.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        UIView.animate(withDuration: 0.18) {
            self.alpha = 1
            self.panel.transform = .identity
        }
    }

    private func rowButton(index: Int, y: CGFloat, height: CGFloat) -> UIButton {
        let button = UIButton(type: .custom)
        button.frame = CGRect(x: 0, y: y, width: panelWidth, height: height)
        button.tag = index
        button.addTarget(self, action: #selector(rowTapped(_:)), for: .touchUpInside)
        panel.addSubview(button)
        return button
    }

    @objc private func rowTapped(_ sender: UIButton) {
        guard sender.tag < rows.count else { return }
        switch rows[sender.tag] {
        case .choice(_, _, _, let action), .toggle(_, _, _, let action):
            dismiss(animated: true)
            action()
        default:
            break
        }
    }

    func dismiss(animated: Bool) {
        guard !isHidden else { return }
        let finish = {
            self.isHidden = true
            self.alpha = 1
        }
        if animated {
            UIView.animate(withDuration: 0.15, animations: { self.alpha = 0 }) { _ in finish() }
        } else {
            finish()
        }
        onDismiss?()
    }
}
