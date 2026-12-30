import UIKit
import PDFKit

/// Native offline comic reader backed by PDFKit.
/// Used when the device is offline and the user taps a saved comic on the
/// offline screen or opens a saved comic from Spotlight while offline.
/// Never displays "PDF" in user-facing text.
final class OfflineComicReaderViewController: UIViewController {
    private let entry: OfflineComicStore.Entry
    private let fileURL: URL

    private let pdfView = PDFView()
    private let topBar = UIView()
    private let bottomBar = UIView()
    private let titleLabel = UILabel()
    private let pageLabel = UILabel()
    private let prevButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let emptyLabel = UILabel()

    private var chromeVisible = true
    private var previousIdleTimerDisabled = false

    /// Phase 3: the unified reader reports page turns and closing
    /// so the online presenter can save progress to the server.
    /// Nil for pure offline opens — behavior there is unchanged.
    var onProgressChange: ((_ pageIndex: Int, _ pageCount: Int) -> Void)?
    var onReaderClose: (() -> Void)?
    private var closeReported = false

    private var pageDefaultsKey: String {
        "offlineReaderPage:" + OfflineComicStore.key(for: entry.path)
    }

    init(entry: OfflineComicStore.Entry, fileURL: URL) {
        self.entry = entry
        self.fileURL = fileURL
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { !chromeVisible }

    override func viewDidLoad() {
        super.viewDidLoad()
        let bg = UIColor(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)
        view.backgroundColor = bg

        pdfView.translatesAutoresizingMaskIntoConstraints = false
        pdfView.backgroundColor = bg
        pdfView.autoScales = true
        pdfView.displayMode = .singlePage
        pdfView.displayDirection = .horizontal
        pdfView.displaysPageBreaks = false
        pdfView.usePageViewController(true, withViewOptions: nil)
        view.addSubview(pdfView)

        NSLayoutConstraint.activate([
            pdfView.topAnchor.constraint(equalTo: view.topAnchor),
            pdfView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pdfView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        setupChrome()

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        pdfView.addGestureRecognizer(tap)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pageDidChange),
            name: .PDFViewPageChanged,
            object: pdfView
        )

        loadComic()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        previousIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = previousIdleTimerDisabled
        if isBeingDismissed && !closeReported {
            closeReported = true
            onReaderClose?()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupChrome() {
        let barColor = UIColor(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0, alpha: 0.92)

        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = barColor
        view.addSubview(topBar)

        let closeButton = UIButton(type: .system)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = .white
        closeButton.accessibilityLabel = "Close Comic Reader"
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = entry.title.isEmpty ? (entry.path as NSString).lastPathComponent : entry.title
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.textAlignment = .center

        let shareButton = UIButton(type: .system)
        shareButton.translatesAutoresizingMaskIntoConstraints = false
        shareButton.setImage(UIImage(systemName: "square.and.arrow.up"), for: .normal)
        shareButton.tintColor = .white
        shareButton.accessibilityLabel = "Share Current Page"
        shareButton.addTarget(self, action: #selector(shareCurrentPage), for: .touchUpInside)

        topBar.addSubview(closeButton)
        topBar.addSubview(titleLabel)
        topBar.addSubview(shareButton)

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backgroundColor = barColor
        view.addSubview(bottomBar)

        prevButton.translatesAutoresizingMaskIntoConstraints = false
        prevButton.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        prevButton.tintColor = .white
        prevButton.accessibilityLabel = "Previous Page"
        prevButton.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)

        nextButton.translatesAutoresizingMaskIntoConstraints = false
        nextButton.setImage(UIImage(systemName: "chevron.right"), for: .normal)
        nextButton.tintColor = .white
        nextButton.accessibilityLabel = "Next Page"
        nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)

        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        pageLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        pageLabel.textAlignment = .center
        pageLabel.text = "Loading Comic…"

        bottomBar.addSubview(prevButton)
        bottomBar.addSubview(pageLabel)
        bottomBar.addSubview(nextButton)

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        emptyLabel.font = .systemFont(ofSize: 16, weight: .medium)
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.isHidden = true
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 52),

            closeButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 16),
            closeButton.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -8),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),

            shareButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -16),
            shareButton.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -8),
            shareButton.widthAnchor.constraint(equalToConstant: 36),
            shareButton.heightAnchor.constraint(equalToConstant: 36),

            titleLabel.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: shareButton.leadingAnchor, constant: -10),
            titleLabel.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -54),

            prevButton.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 20),
            prevButton.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 8),
            prevButton.widthAnchor.constraint(equalToConstant: 44),
            prevButton.heightAnchor.constraint(equalToConstant: 38),

            nextButton.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -20),
            nextButton.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 8),
            nextButton.widthAnchor.constraint(equalToConstant: 44),
            nextButton.heightAnchor.constraint(equalToConstant: 38),

            pageLabel.centerXAnchor.constraint(equalTo: bottomBar.centerXAnchor),
            pageLabel.centerYAnchor.constraint(equalTo: prevButton.centerYAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32),
        ])
    }

    private func loadComic() {
        guard let doc = PDFDocument(url: fileURL), doc.pageCount > 0 else {
            emptyLabel.text = "Could not open this comic file on this device."
            emptyLabel.isHidden = false
            pageLabel.text = "Unavailable"
            prevButton.isEnabled = false
            nextButton.isEnabled = false
            return
        }
        pdfView.document = doc
        let savedIndex = UserDefaults.standard.integer(forKey: pageDefaultsKey)
        if savedIndex > 0, savedIndex < doc.pageCount, let page = doc.page(at: savedIndex) {
            pdfView.go(to: page)
        }
        updatePageIndicator()
    }

    private func updatePageIndicator() {
        guard let doc = pdfView.document, let current = pdfView.currentPage else { return }
        let idx = doc.index(for: current)
        let total = doc.pageCount
        pageLabel.text = "Page \(idx + 1) of \(total)"
        prevButton.isEnabled = idx > 0
        nextButton.isEnabled = idx < total - 1
        prevButton.alpha = prevButton.isEnabled ? 1.0 : 0.35
        nextButton.alpha = nextButton.isEnabled ? 1.0 : 0.35
        UserDefaults.standard.set(idx, forKey: pageDefaultsKey)
        onProgressChange?(idx, total)
    }

    @objc private func pageDidChange() {
        updatePageIndicator()
    }

    @objc private func prevTapped() {
        guard pdfView.canGoToPreviousPage else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        pdfView.goToPreviousPage(nil)
        updatePageIndicator()
    }

    @objc private func nextTapped() {
        guard pdfView.canGoToNextPage else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        pdfView.goToNextPage(nil)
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
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: 80, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let loc = gesture.location(in: view)
        let w = view.bounds.width
        if loc.x < w * 0.22 {
            prevTapped()
        } else if loc.x > w * 0.78 {
            nextTapped()
        } else {
            chromeVisible.toggle()
            UIView.animate(withDuration: 0.2) {
                self.topBar.alpha = self.chromeVisible ? 1 : 0
                self.bottomBar.alpha = self.chromeVisible ? 1 : 0
                self.setNeedsStatusBarAppearanceUpdate()
            }
        }
    }
}
