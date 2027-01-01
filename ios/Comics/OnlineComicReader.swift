import UIKit

// MARK: - Unified native reader presentation (Phase 3, Dec 30 2026)
//
// Every native issue open lands here (AppRouter's issue
// presenter). Downloaded issues open from the local file exactly
// as before; any other library issue is fetched into a reading
// cache (Caches — never registered as a Download) in /api/pdf
// byte ranges, then opened in the same
// OfflineComicReaderViewController. The reader presents
// full-screen with NO shell navigation — no tab bar, sidebar or
// toolbar; only the reader's own minimal controls and its exit,
// per Noah's rule (Dec 30 2026).
//
// Progress is written to the same per-reader state the web uses:
// POST /api/progress in the web reader's shape (sid/seq stamped),
// and resume prefers the server's saved page over the
// device-local one.

enum KHOnlineReader {
    @discardableResult
    static func present(path: String) -> Bool {
        guard let top = AppRouter.shared.khTopViewController() else { return false }
        let loading = KHReaderLoadingViewController(path: path)
        loading.modalPresentationStyle = .fullScreen
        top.present(loading, animated: true)
        return true
    }
}

final class KHReaderLoadingViewController: UIViewController {
    private let path: String
    private let store = NativeSearchStore.shared
    private var task: Task<Void, Never>?
    private var lastSaveAt: TimeInterval = 0
    private var lastSavedFinished = false

    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let spinner = UIActivityIndicatorView(style: .large)
    private let closeButton = UIButton(type: .system)
    private let retryButton = UIButton(type: .system)

    init(path: String) {
        self.path = path
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 11 / 255, green: 11 / 255, blue: 15 / 255, alpha: 1)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = (path as NSString).lastPathComponent
            .replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive])
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        view.addSubview(titleLabel)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.text = "Opening…"
        statusLabel.textColor = UIColor.white.withAlphaComponent(0.7)
        statusLabel.font = .systemFont(ofSize: 14)
        statusLabel.textAlignment = .center
        view.addSubview(statusLabel)

        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.trackTintColor = UIColor.white.withAlphaComponent(0.2)
        progressView.progressTintColor = .white
        progressView.isHidden = true
        view.addSubview(progressView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = .white
        spinner.startAnimating()
        view.addSubview(spinner)

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = .white
        closeButton.accessibilityLabel = "Cancel"
        closeButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        view.addSubview(closeButton)

        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.setTitle("Retry", for: .normal)
        retryButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        retryButton.isHidden = true
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        view.addSubview(retryButton)

        NSLayoutConstraint.activate([
            closeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            closeButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),

            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32),
            titleLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -56),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 22),

            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 16),

            progressView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            progressView.widthAnchor.constraint(equalToConstant: 220),
            progressView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 14),

            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retryButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 18),
        ])

        startLoad()
    }

    @objc private func cancelTapped() {
        task?.cancel()
        dismiss(animated: true)
    }

    @objc private func retryTapped() {
        task?.cancel()
        retryButton.isHidden = true
        progressView.isHidden = true
        progressView.progress = 0
        spinner.startAnimating()
        setStatus("Opening…")
        startLoad()
    }

    private func startLoad() {
        task = Task { await load() }
    }

    private func setStatus(_ text: String) {
        statusLabel.text = text
    }

    private func fail(_ message: String) {
        spinner.stopAnimating()
        progressView.isHidden = true
        setStatus(message)
        retryButton.isHidden = false
    }

    private func load() async {
        store.start()
        let offline = OfflineComicStore.shared
        var fileURL: URL
        var entry: OfflineComicStore.Entry

        if offline.has(path), let local = offline.entry(for: path) {
            fileURL = offline.fileURL(path)
            entry = local
        } else {
            guard let meta = await store.fetchBookMeta(path: path) else {
                if !Task.isCancelled {
                    await MainActor.run { self.fail("Couldn't reach your library. Check your connection and try again.") }
                }
                return
            }
            lastMeta = meta
            if Task.isCancelled { return }
            do {
                fileURL = try await fetchToCache(meta: meta)
            } catch {
                if !Task.isCancelled {
                    let reason = khComicLoadFailureReason(error)
                    await MainActor.run { self.fail(reason) }
                }
                return
            }
            if Task.isCancelled { return }
            let dir = (path as NSString).deletingLastPathComponent
            let seriesName = store.byDir[dir]?.n ?? (dir as NSString).lastPathComponent
            let title = meta.name.isEmpty
                ? (path as NSString).lastPathComponent.replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive])
                : meta.name.replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive])
            entry = OfflineComicStore.Entry(
                path: path, title: title, size: meta.size,
                savedAt: Date().timeIntervalSince1970 * 1000,
                contentType: "application/octet-stream", rev: meta.rev, id: meta.id,
                series: seriesName, seriesDir: dir, issueNum: "",
                coverUrl: "", smart: false, pages: nil)
        }

        // Resume: the server's saved page is the cross-device
        // truth; seed the reader's own resume key with the winner.
        let server = await store.fetchProgress(path: path)
        let key = "offlineReaderPage:" + OfflineComicStore.key(for: path)
        let local = UserDefaults.standard.integer(forKey: key)
        // Continue Reading shows the reads document. When the
        // per-book progress request fails (the site was down),
        // use that same saved page so the comic opens where the
        // card says it left off.
        let cached = store.readsBooks[path]
        let serverPage = server?.page ?? cached?.page
        let serverFinished = server?.finished ?? cached?.done ?? false
        let resume = khResumeIndex(serverPage: serverPage,
                                   serverFinished: serverFinished,
                                   localIndex: local, pageCount: 0)
        UserDefaults.standard.set(resume, forKey: key)

        if Task.isCancelled { return }
        let reader = OfflineComicReaderViewController(entry: entry, fileURL: fileURL)
        reader.resumePageIndex = resume
        // Guided data: the meta this presenter already fetched for
        // online opens carries the cached panels + corrections.
        // Downloaded opens have no meta here; the reader fetches
        // it itself (it knows the entry's id).
        if offline.has(path) == false, let meta = lastMeta {
            reader.panelsByPage = meta.panels
            reader.fixesJSON = meta.fixesJSON
        }
        if let server {
            reader.initialPanel = max(0, server.panel)
        }
        wireProgress(reader: reader, entry: entry)
        await MainActor.run { self.present(reader, animated: true) }
    }

    private var lastMeta: NativeSearchStore.KHBookMeta?

    /// Save progress on page turns (throttled), always on a
    /// finished-state change, and once more when the reader
    /// closes — the web reader's cadence, in its wire shape. The
    /// step-aware callback carries the Guided fields (panel,
    /// rect, mode, guided finished rule); the page-level callback
    /// stays as the fallback for readers that never report steps.
    private func wireProgress(reader: OfflineComicReaderViewController,
                              entry: OfflineComicStore.Entry) {
        let bookId = entry.id
        let title = entry.title
        reader.onStepProgress = { [weak self] idx, total, panel, rect, mode, finished in
            guard let self, !bookId.isEmpty else { return }
            let now = Date().timeIntervalSince1970
            guard finished != self.lastSavedFinished || now - self.lastSaveAt > 4 else { return }
            self.lastSaveAt = now
            self.lastSavedFinished = finished
            Task { await self.store.saveProgress(id: bookId, path: self.path, title: title,
                                                 pageIndex: idx, pageCount: total,
                                                 panel: panel, rect: rect, mode: mode,
                                                 guidedFinished: finished) }
        }
        reader.onProgressChange = { [weak self] idx, total in
            guard let self, !bookId.isEmpty else { return }
            let finished = khReaderFinished(page: idx + 1, pages: total)
            let now = Date().timeIntervalSince1970
            guard finished != self.lastSavedFinished || now - self.lastSaveAt > 4 else { return }
            self.lastSaveAt = now
            self.lastSavedFinished = finished
            Task { await self.store.saveProgress(id: bookId, path: self.path, title: title,
                                                 pageIndex: idx, pageCount: total) }
        }
        reader.onOpenNextBook = { [weak self] nextPath in
            // leaveBook's navigation: close this book's screens,
            // then open Up Next fresh.
            guard let self else { return }
            self.dismiss(animated: false) {
                _ = KHOnlineReader.present(path: nextPath)
            }
        }
        reader.onReaderClose = { [weak self] in
            guard let self else { return }
            // The reader already fired a final onProgressChange for
            // its last page through updatePageIndicator; just close
            // the loading screen underneath.
            self.dismiss(animated: true)
        }
    }

    // MARK: Reading cache

    private var cacheDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("kh-reading", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func fetchToCache(meta: NativeSearchStore.KHBookMeta) async throws -> URL {
        let key = OfflineComicStore.key(for: path)
        let dest = cacheDir.appendingPathComponent(key + ".pdf")
        let sidecar = cacheDir.appendingPathComponent(key + ".json")
        let fm = FileManager.default
        if let raw = try? Data(contentsOf: sidecar),
           let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           (obj["rev"] as? String) == meta.rev,
           ((obj["size"] as? NSNumber)?.int64Value ?? -1) == meta.size,
           let attrs = try? fm.attributesOfItem(atPath: dest.path),
           (attrs[.size] as? NSNumber)?.int64Value == meta.size {
            return dest
        }
        let part = cacheDir.appendingPathComponent(key + ".part")
        try? fm.removeItem(at: part)
        fm.createFile(atPath: part.path, contents: nil)
        let handle = try FileHandle(forWritingTo: part)
        defer { try? handle.close() }
        let ranges = khChunkRanges(size: meta.size, chunkSize: khComicChunkSize)
        var done: Int64 = 0
        await MainActor.run {
            self.progressView.isHidden = false
            self.setStatus("Loading comic…")
        }
        for range in ranges {
            if Task.isCancelled { throw CancellationError() }
            var cursor = range.start
            while cursor <= range.end {
                if Task.isCancelled { throw CancellationError() }
                let chunk = await store.fetchPDFChunkResult(path: path, rev: meta.rev,
                                                            start: cursor, end: range.end)
                guard let data = chunk.data, !data.isEmpty else {
                    throw KHComicLoadError(kind: chunk.kind)
                }
                let want = range.end - cursor + 1
                let piece = Int64(data.count) > want ? data.prefix(Int(want)) : data
                try handle.write(contentsOf: piece)
                cursor += Int64(piece.count)
                done += Int64(piece.count)
                let fraction = meta.size > 0 ? Float(done) / Float(meta.size) : 0
                await MainActor.run { self.progressView.progress = fraction }
            }
            let fraction = meta.size > 0 ? Float(done) / Float(meta.size) : 0
            await MainActor.run { self.progressView.progress = fraction }
        }
        try? fm.removeItem(at: dest)
        try fm.moveItem(at: part, to: dest)
        let side: [String: Any] = ["rev": meta.rev, "size": meta.size]
        if let raw = try? JSONSerialization.data(withJSONObject: side) {
            try? raw.write(to: sidecar)
        }
        return dest
    }
}
