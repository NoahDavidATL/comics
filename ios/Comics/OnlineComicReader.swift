import UIKit
import Darwin

// MARK: - Unified native reader presentation (Phase 3 + Streaming, Jan 1 2027)
//
// Every native issue open lands here (AppRouter's issue presenter).
// - Downloaded issues open from the local file immediately, unchanged.
// - Cached reading issues (Caches/kh-reading keyed by rev + size) open immediately.
// - Brand-new uncached issues show the cover + title immediately, fetch /api/skeleton
//   to get the page tree, render ONLY the opening page (page 1 or saved resume page)
//   via /api/pdf byte ranges (~1–2 s), open the reader right away, and download the
//   rest in the background with 4 parallel range workers into the reading cache.
// - If /api/skeleton is unavailable (e.g. 428 needs repair), falls back cleanly to a
//   4-worker parallel chunked download into the reading cache.
//
// Progress is written to the same per-reader state the web uses:
// POST /api/progress in the web reader's shape (sid/seq stamped),
// and resume prefers the server's saved page over the device-local one.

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
    private var activeStreamingSource: KHStreamingPDFSource?
    private var loadedCoverImage: UIImage?
    private var lastSaveAt: TimeInterval = 0
    private var lastSavedFinished = false

    private let coverImageView = UIImageView()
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

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFit
        coverImageView.clipsToBounds = true
        coverImageView.layer.cornerRadius = 10
        coverImageView.backgroundColor = UIColor.white.withAlphaComponent(0.06)
        view.addSubview(coverImageView)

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
        statusLabel.numberOfLines = 2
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
        closeButton.setImage(KHActionIcon.cancel.uiImage(), for: .normal)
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

            coverImageView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: titleLabel.topAnchor, constant: -20),
            coverImageView.widthAnchor.constraint(equalToConstant: 152),
            coverImageView.heightAnchor.constraint(equalToConstant: 228),

            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32),
            titleLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 48),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 20),

            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32),
            statusLabel.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 14),

            progressView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            progressView.widthAnchor.constraint(equalToConstant: 220),
            progressView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 14),

            retryButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            retryButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 18),
        ])

        loadCoverThumbnail()
        startLoad()
    }

    private func loadCoverThumbnail() {
        let coverUrl = store.savedCoverURL(path: path)
            ?? store.coverCardURL(path: path)
            ?? store.coverURL(path: path)
        guard let url = coverUrl, !url.isEmpty else { return }
        KHImageLoader.shared.load(url, maxPixelSize: 600) { [weak self] image in
            guard let self, let image else { return }
            self.loadedCoverImage = image
            self.coverImageView.image = image
            self.coverImageView.backgroundColor = .clear
            self.activeStreamingSource?.updateCoverPlaceholder(image)
        }
    }

    @objc private func cancelTapped() {
        task?.cancel()
        activeStreamingSource?.cancel()
        activeStreamingSource = nil
        dismiss(animated: true)
    }

    @objc private func retryTapped() {
        task?.cancel()
        activeStreamingSource?.cancel()
        activeStreamingSource = nil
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

        // 1. Downloaded issue path — unchanged.
        if offline.has(path), let local = offline.entry(for: path) {
            let fileURL = offline.fileURL(path)
            let server = await Self.progressBeforeOpen(store: store, path: path)
            if Task.isCancelled { return }
            let resume = resolveResume(server: server, pageCount: 0)
            let reader = OfflineComicReaderViewController(entry: local, fileURL: fileURL)
            reader.resumePageIndex = resume
            if let server { reader.initialPanel = max(0, server.panel) }
            wireProgress(reader: reader, entry: local)
            await MainActor.run { self.present(reader, animated: true) }
            return
        }

        // 2. Online open: fetch metadata and saved progress concurrently.
        async let metaTask = store.fetchBookMeta(path: path)
        let progressTask = Task { await store.fetchProgress(path: path) }
        guard let meta = await metaTask else {
            if !Task.isCancelled {
                await MainActor.run { self.fail("Couldn't reach your library. Check your connection and try again.") }
            }
            return
        }
        let server = await Self.progressOrTimeout(progressTask)
        lastMeta = meta
        if Task.isCancelled { return }

        let entry = makeOnlineEntry(meta: meta)
        await MainActor.run { self.titleLabel.text = entry.title }

        // 3. Instant open if already cached in Caches/kh-reading for this rev + size.
        if let cachedURL = cachedCompleteURL(meta: meta) {
            let resume = resolveResume(server: server, pageCount: 0)
            let reader = OfflineComicReaderViewController(entry: entry, fileURL: cachedURL)
            reader.resumePageIndex = resume
            reader.panelsByPage = meta.panels
            reader.fixesJSON = meta.fixesJSON
            if let server { reader.initialPanel = max(0, server.panel) }
            wireProgress(reader: reader, entry: entry)
            await MainActor.run { self.present(reader, animated: true) }
            return
        }

        // 4. Fast streaming open: fetch /api/skeleton, render ONLY the initial page
        //    (page 1 or saved resume page), open reader immediately, and stream the rest
        //    in the background with 4 parallel range requests.
        let skelResult = await store.fetchSkeleton(path: path, rev: meta.rev)
        if Task.isCancelled { return }
        switch skelResult {
        case .changed:
            await MainActor.run { self.fail(khComicLoadFailureReason(KHComicLoadError(kind: .changed))) }
            return
        case .ok(let skelData):
            if let skeleton = KHSkeleton.parse(data: skelData, defaultSize: meta.size),
               let source = makeStreamingSource(meta: meta, skeleton: skeleton) {
                activeStreamingSource = source
                let resume = resolveResume(server: server, pageCount: source.pageCount)
                let openingText = resume > 0 ? "Opening page \(resume + 1)…" : "Opening…"
                await MainActor.run { self.setStatus(openingText) }

                // Open as soon as the skeleton document exists. The first
                // pages render in the background and replace placeholders
                // without changing the fitted scale.
                source.startBackgroundDownload(prioritizingPage: resume)
                let rendered = true
                if Task.isCancelled {
                    source.cancel()
                    activeStreamingSource = nil
                    return
                }
                if rendered {
                    let doc = source.makeDocument()
                    let reader = OfflineComicReaderViewController(
                        entry: entry,
                        streamingSource: source,
                        streamingDocument: doc
                    )
                    reader.resumePageIndex = resume
                    reader.panelsByPage = meta.panels
                    reader.fixesJSON = meta.fixesJSON
                    if let server { reader.initialPanel = max(0, server.panel) }
                    wireProgress(reader: reader, entry: entry)
                    await MainActor.run { self.present(reader, animated: true) }
                    return
                } else {
                    source.cancel()
                    activeStreamingSource = nil
                }
            }
        case .unavailable:
            break
        }

        // 5. Clean fallback when /api/skeleton is unavailable (e.g. 428 repair needed):
        //    download into reading cache using 4 parallel range workers with retries.
        do {
            let fileURL = try await fetchToCacheParallel(meta: meta)
            if Task.isCancelled { return }
            let resume = resolveResume(server: server, pageCount: 0)
            let reader = OfflineComicReaderViewController(entry: entry, fileURL: fileURL)
            reader.resumePageIndex = resume
            reader.panelsByPage = meta.panels
            reader.fixesJSON = meta.fixesJSON
            if let server { reader.initialPanel = max(0, server.panel) }
            wireProgress(reader: reader, entry: entry)
            await MainActor.run { self.present(reader, animated: true) }
        } catch {
            if !Task.isCancelled {
                let reason = khComicLoadFailureReason(error)
                await MainActor.run { self.fail(reason) }
            }
        }
    }

    private func makeOnlineEntry(meta: NativeSearchStore.KHBookMeta) -> OfflineComicStore.Entry {
        let dir = (path as NSString).deletingLastPathComponent
        let seriesName = store.byDir[dir]?.n ?? (dir as NSString).lastPathComponent
        let title = meta.name.isEmpty
            ? (path as NSString).lastPathComponent.replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive])
            : meta.name.replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive])
        return OfflineComicStore.Entry(
            path: path, title: title, size: meta.size,
            savedAt: Date().timeIntervalSince1970 * 1000,
            contentType: "application/octet-stream", rev: meta.rev, id: meta.id,
            series: seriesName, seriesDir: dir, issueNum: "",
            coverUrl: "", smart: false, pages: nil)
    }

    private static func progressBeforeOpen(store: NativeSearchStore, path: String) async -> (page: Int, pages: Int, finished: Bool, panel: Int, rect: KHPanelRect?)? {
        await withTaskGroup(of: (page: Int, pages: Int, finished: Bool, panel: Int, rect: KHPanelRect?)?.self) { group in
            group.addTask { await store.fetchProgress(path: path) }
            group.addTask {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func progressOrTimeout(_ task: Task<(page: Int, pages: Int, finished: Bool, panel: Int, rect: KHPanelRect?)?, Never>) async -> (page: Int, pages: Int, finished: Bool, panel: Int, rect: KHPanelRect?)? {
        await withTaskGroup(of: (page: Int, pages: Int, finished: Bool, panel: Int, rect: KHPanelRect?)?.self) { group in
            group.addTask { await task.value }
            group.addTask {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func resolveResume(
        server: (page: Int, pages: Int, finished: Bool, panel: Int, rect: KHPanelRect?)?,
        pageCount: Int
    ) -> Int {
        let key = "offlineReaderPage:" + OfflineComicStore.key(for: path)
        let local = UserDefaults.standard.integer(forKey: key)
        let cached = store.readsBooks[path]
        let serverPage = server?.page ?? cached?.page
        let serverFinished = server?.finished ?? cached?.done ?? false
        let resume = khResumeIndex(serverPage: serverPage,
                                   serverFinished: serverFinished,
                                   localIndex: local, pageCount: pageCount)
        UserDefaults.standard.set(resume, forKey: key)
        return resume
    }

    private func makeStreamingSource(
        meta: NativeSearchStore.KHBookMeta,
        skeleton: KHSkeleton
    ) -> KHStreamingPDFSource? {
        let key = OfflineComicStore.key(for: path)
        let dest = cacheDir.appendingPathComponent(key + ".pdf")
        let sidecar = cacheDir.appendingPathComponent(key + ".json")
        let part = cacheDir.appendingPathComponent(key + ".part")
        let bookPath = self.path
        let bookRev = meta.rev
        let searchStore = self.store
        return KHStreamingPDFSource(
            rev: bookRev,
            origSize: meta.size,
            skeleton: skeleton,
            cacheDest: dest,
            cacheSidecar: sidecar,
            cachePart: part,
            coverImage: loadedCoverImage,
            backgroundWorkers: 4,
            backgroundChunkSize: khComicChunkSize
        ) { start, endInclusive in
            if Task.isCancelled { return .cancelled }
            let chunk = await searchStore.fetchPDFChunkResult(
                path: bookPath, rev: bookRev, start: start, end: endInclusive
            )
            if let data = chunk.data, !data.isEmpty {
                return .ok(data)
            }
            switch chunk.kind {
            case .changed: return .changed
            case .offline: return .offline
            case .incomplete: return .incomplete
            case .server: return .server
            }
        }
    }

    private var lastMeta: NativeSearchStore.KHBookMeta?

    /// Save progress on page turns (throttled), always on a
    /// finished-state change, and once more when the reader
    /// closes — the web reader's cadence, in its wire shape.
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
            guard let self else { return }
            self.activeStreamingSource?.cancel()
            self.activeStreamingSource = nil
            self.dismiss(animated: false) {
                _ = KHOnlineReader.present(path: nextPath)
            }
        }
        reader.onReaderClose = { [weak self] in
            guard let self else { return }
            self.activeStreamingSource?.cancel()
            self.activeStreamingSource = nil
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

    private func cachedCompleteURL(meta: NativeSearchStore.KHBookMeta) -> URL? {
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
        return nil
    }

    /// Parallel 4-worker fallback download when /api/skeleton is unavailable.
    private func fetchToCacheParallel(meta: NativeSearchStore.KHBookMeta) async throws -> URL {
        if let existing = cachedCompleteURL(meta: meta) { return existing }
        let key = OfflineComicStore.key(for: path)
        let dest = cacheDir.appendingPathComponent(key + ".pdf")
        let sidecar = cacheDir.appendingPathComponent(key + ".json")
        let part = cacheDir.appendingPathComponent(key + ".part")
        let fm = FileManager.default
        try? fm.removeItem(at: part)

        let fd = Darwin.open(part.path, O_RDWR | O_CREAT | O_TRUNC, 0o644)
        guard fd >= 0 else { throw KHComicLoadError(kind: .incomplete) }
        guard Darwin.ftruncate(fd, off_t(meta.size)) == 0 else {
            Darwin.close(fd)
            try? fm.removeItem(at: part)
            throw KHComicLoadError(kind: .incomplete)
        }
        var succeeded = false
        defer {
            Darwin.close(fd)
            if !succeeded { try? fm.removeItem(at: part) }
        }

        let ranges = khChunkRanges(size: meta.size, chunkSize: khComicChunkSize)
        await MainActor.run {
            self.progressView.isHidden = false
            self.setStatus("Loading comic…")
        }

        let stateLock = NSLock()
        var nextIdx = 0
        var doneBytes: Int64 = 0
        let totalSize = meta.size
        let bookPath = self.path
        let bookRev = meta.rev
        let searchStore = self.store
        let workerCount = min(4, max(1, ranges.count))

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<workerCount {
                group.addTask { [weak self] in
                    while true {
                        try Task.checkCancellation()
                        let i = stateLock.withLock { () -> Int in
                            let cur = nextIdx
                            if cur < ranges.count { nextIdx += 1 }
                            return cur
                        }
                        if i >= ranges.count { return }

                        let range = ranges[i]
                        var cursor = range.start
                        var attempt = 0
                        while cursor <= range.end {
                            try Task.checkCancellation()
                            let chunk = await searchStore.fetchPDFChunkResult(
                                path: bookPath, rev: bookRev, start: cursor, end: range.end
                            )
                            guard let data = chunk.data, !data.isEmpty else {
                                if chunk.kind == .changed || attempt >= 2 {
                                    throw KHComicLoadError(kind: chunk.kind)
                                }
                                attempt += 1
                                try? await Task.sleep(nanoseconds: UInt64(400_000_000 * (1 << (attempt - 1))))
                                continue
                            }
                            let want = Int(range.end - cursor + 1)
                            let piece = data.count > want ? data.prefix(want) : data
                            let wrote = piece.withUnsafeBytes { raw -> Int in
                                guard let base = raw.baseAddress else { return -1 }
                                return Darwin.pwrite(fd, base, piece.count, off_t(cursor))
                            }
                            guard wrote == piece.count else {
                                throw KHComicLoadError(kind: .incomplete)
                            }
                            cursor += Int64(piece.count)
                            attempt = 0

                            let fraction = stateLock.withLock { () -> Float in
                                doneBytes += Int64(piece.count)
                                return totalSize > 0 ? Float(doneBytes) / Float(totalSize) : 0
                            }
                            await MainActor.run { self?.progressView.progress = fraction }
                        }
                    }
                }
            }
            try await group.waitForAll()
        }

        Darwin.fsync(fd)
        try? fm.removeItem(at: dest)
        try fm.moveItem(at: part, to: dest)
        succeeded = true
        let side: [String: Any] = ["rev": meta.rev, "size": meta.size]
        if let raw = try? JSONSerialization.data(withJSONObject: side) {
            try? raw.write(to: sidecar)
        }
        return dest
    }
}
