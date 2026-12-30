import Foundation

// MARK: - Smart Downloads engine (Item H #6)
//
// The web's runSmart/scheduleSmart (offline.js), which native
// never had: the settings drove only cap EVICTION
// (BackgroundDownloadManager.enforceSmartCap), so Smart
// Downloads could delete but could never download. This is
// the missing fill half.
//
// Selection is a pure function (khSmartSelectWants) porting
// offline.js's tryAnchor + tryDir over the web's
// smartContext(): activePaths (recent reads, most recent
// first) and activeDirs (their series, then the up-next
// series, then series with manual downloads). The
// order-context branch uses the native reading-order record
// (kh.ro — the one current Event/Reading Order, where the
// web's kh:smartctx is per-path; the single-record shape is
// the native machinery that exists, noted in the report).

/// The runner: assembles the context from the store and the
/// download manager, evicts first (the web runs pickEvictions
/// before filling), then enqueues the wants as smart
/// downloads. Runs when the launch load settles, when a
/// download finishes, and when the app returns to the
/// foreground — the native equivalents of the web's
/// scheduleSmart triggers (the app is open and online).
final class SmartDownloadEngine {
    static let shared = SmartDownloadEngine()
    private var running = false
    /// Session-only, like the web's smartFailed: a failed
    /// smart download is never retried in a loop.
    private var failed = Set<String>()

    func noteFailed(_ path: String) { failed.insert(path) }

    func run(store: NativeSearchStore) {
        let prefs = BackgroundDownloadManager.smartPrefs()
        guard prefs.enabled, store.isOnline,
              !BackgroundDownloadManager.smartPaused(),
              !store.readsBooks.isEmpty, !store.series.isEmpty,
              !running else { return }
        running = true
        // Evictions first (offline.js runSmart order).
        BackgroundDownloadManager.shared.enforceSmartCap()
        let manager = BackgroundDownloadManager.shared
        manager.smartSnapshot { [weak self] room, active in
            guard let self else { return }
            Task { @MainActor in
                await self.fill(store: store, prefs: prefs, room: room, active: active)
                self.running = false
            }
        }
    }

    @MainActor
    private func fill(store: NativeSearchStore, prefs: KHSmartPrefs,
                      room: Int, active: Set<String>) async {
        guard room > 0 else { return }
        // smartContext(): recent reads first (most recent
        // first), then the last-read book, then manual
        // downloads' paths; dirs in the same order, plus the
        // up-next series' dir.
        var activePaths: [String] = []
        var pseen = Set<String>()
        func addPath(_ p: String?) {
            guard let p, !p.isEmpty, !pseen.contains(p) else { return }
            pseen.insert(p); activePaths.append(p)
        }
        for item in store.lastItems { addPath(item.path) }
        if let single = store.lastSingle { addPath(single.path) }
        let entries = OfflineComicStore.shared.entries()
        for e in entries where !e.smart { addPath(e.path) }
        var activeDirs: [String] = []
        var dseen = Set<String>()
        func addDir(_ d: String?) {
            guard let d, !d.isEmpty, !dseen.contains(d),
                  store.byDir[d] != nil else { return }
            dseen.insert(d); activeDirs.append(d)
        }
        for p in activePaths { addDir((p as NSString).deletingLastPathComponent) }
        for e in entries where !e.smart {
            addDir(e.seriesDir.isEmpty
                   ? (e.path as NSString).deletingLastPathComponent : e.seriesDir)
        }
        // Books per dir: the quick index first (the web's
        // quickBooks), the books endpoint as the fallback.
        var booksByDir: [String: [String]] = [:]
        let issKeys = Array((store.iss ?? [:]).keys)
        for dir in activeDirs {
            if let q = khQuickBooks(dir: dir, issKeys: issKeys,
                                    lite: store.byDir[dir].map {
                                        khLiteOfRow($0, covers: store.covers) }) {
                booksByDir[dir] = khSortSeriesBooks(q)
            } else if let rows = await store.loadBooks(dir: dir) {
                booksByDir[dir] = khSortSeriesBooks(rows.map { $0.path })
            }
        }
        let saved = Set(entries.map { $0.path })
        var skipped = Set<String>()
        for p in saved.union(active) where BackgroundDownloadManager.smartExcluded(p) {
            skipped.insert(p)
        }
        // The exclusion set also covers paths not yet saved.
        for p in activePaths where BackgroundDownloadManager.smartExcluded(p) {
            skipped.insert(p)
        }
        let ctx = KHSmartContext(
            reads: store.readsBooks,
            activeDirs: activeDirs,
            activePaths: activePaths,
            booksByDir: booksByDir,
            order: khReadingOrder(),
            saved: saved,
            active: active,
            failed: failed,
            skipped: skipped,
            manual: Set(entries.filter { !$0.smart }.map { $0.path }))
        let wants = khSmartSelectWants(ctx: ctx, prefs: prefs, room: room)
        for path in wants {
            let dir = (path as NSString).deletingLastPathComponent
            BackgroundDownloadManager.shared.start(
                BackgroundDownloadManager.Request(
                    path: path, title: khBookTitle(path),
                    series: store.byDir[dir]?.n ?? "",
                    seriesDir: dir,
                    issueNum: khIssLabel(path),
                    coverUrl: store.coverURL(path: path) ?? "",
                    smart: true,
                    pages: store.iss?[path.hasPrefix(khComicsRoot)
                        ? String(path.dropFirst(khComicsRoot.count)) : path]?.pg))
        }
    }
}
