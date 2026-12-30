import Foundation

// MARK: - Smart Downloads model (the web's offline.js rules)
//
// Pure logic for Smart Downloads, Foundation-only for the test
// bundle. The semantics are the web's own (public/offline.js):
// DEFAULT_SMART = { enabled: true, keepNext: 2, autoRemove: true,
// limitGb: 1.5 }, setSmartPrefs clamping (keepNext 1...3,
// limitGb 0.5...10 in 0.5 steps), and pickEvictions:
//
//   1. With autoRemove on, every SMART entry the reader has
//      finished is evicted (manifest order).
//   2. If the total size of ALL downloads (manual ones included
//      in the total) still exceeds the limit, smart entries are
//      evicted oldest-downloaded first until the total fits.
//
// Manual downloads are never evicted — only entries flagged
// smart. Eviction runs when a smart pass runs: on the web that is
// after downloads complete and when the Downloads screen settles;
// natively the download manager runs it after each completion
// and the Library runs it when the Downloads view loads.

struct KHSmartPrefs: Equatable {
    var enabled: Bool = true
    var keepNext: Int = 2
    var autoRemove: Bool = true
    var limitGb: Double = 1.5

    /// setSmartPrefs clamping, exactly as the web applies it.
    static func clamped(enabled: Bool, keepNext: Int, autoRemove: Bool, limitGb: Double) -> KHSmartPrefs {
        KHSmartPrefs(
            enabled: enabled,
            keepNext: max(1, min(3, keepNext)),
            autoRemove: autoRemove,
            limitGb: max(0.5, min(10, (limitGb * 2).rounded() / 2)))
    }

    var limitBytes: Int64 { Int64(limitGb * 1024 * 1024 * 1024) }

    /// The Downloads row subtitle (home.js smartSub): "On · Next 2
    /// Unread · 1.5 GB Limit" / "Off · Automatically Saves Next
    /// Unread Issues".
    var subtitle: String {
        if !enabled { return "Off · Automatically Saves Next Unread Issues" }
        let gb = limitGb == limitGb.rounded()
            ? String(format: "%.0f", limitGb)
            : String(format: "%.1f", limitGb)
        return "On · Next \(keepNext) Unread · \(gb) GB Limit"
    }

    /// The settings sheet's note: "Approximately N Issues ·
    /// Removes Oldest Smart Downloads When Full." (the web rounds
    /// limitGb * 22).
    var approxNote: String {
        "Approximately \(Int((limitGb * 22).rounded())) Issues · Removes Oldest Smart Downloads When Full."
    }
}

struct KHSmartEntry: Equatable {
    var path: String
    var size: Int64
    var savedAt: Double    // ms since 1970 (the manifest's downloadedAt)
    var smart: Bool
}

/// pickEvictions(reads, prefs) from offline.js, verbatim logic:
/// the paths to remove, in removal order. `finished` is the set of
/// paths whose read record is finished (the web's r[2] || r.done).
func khSmartEvictions(entries: [KHSmartEntry], finished: Set<String>,
                      prefs: KHSmartPrefs) -> [String] {
    guard prefs.enabled else { return [] }
    var total: Int64 = entries.reduce(0) { $0 + $1.size }
    var remove: [String] = []
    var removed = Set<String>()
    let smart = entries.filter { $0.smart }
    if prefs.autoRemove {
        for e in smart where finished.contains(e.path) {
            remove.append(e.path)
            removed.insert(e.path)
            total -= e.size
        }
    }
    if total > prefs.limitBytes {
        let old = smart
            .filter { !removed.contains($0.path) }
            .sorted { $0.savedAt < $1.savedAt }
        for e in old {
            if total <= prefs.limitBytes { break }
            remove.append(e.path)
            removed.insert(e.path)
            total -= e.size
        }
    }
    return remove
}

// MARK: - Smart selection (Item H #6: the web runSmart fill half)

/// One series' ordered book paths (loadBooks' output).
struct KHSmartContext {
    var reads: [String: KHReadState]
    var activeDirs: [String]
    var activePaths: [String]
    var booksByDir: [String: [String]]
    /// The current reading-order record (kh.ro), if any.
    var order: KHReadingOrderRecord?
    /// Paths already on device (manifest entries).
    var saved: Set<String>
    /// Paths with a live download job (waiting or running).
    var active: Set<String>
    /// Paths whose smart download failed this session.
    var failed: Set<String>
    /// User-excluded paths (the manager's smartSkip set is
    /// consulted by the caller into this set).
    var skipped: Set<String>
    /// Manual (non-smart) downloads on device or in flight —
    /// they anchor their series like a read does.
    var manual: Set<String>
}

/// The web's orderWants + tryDir selection, returning the
/// book paths to enqueue, in enqueue order, capped at `room`.
func khSmartSelectWants(ctx: KHSmartContext, prefs: KHSmartPrefs, room: Int) -> [String] {
    guard prefs.enabled, room > 0 else { return [] }
    var wants: [String] = []
    func isDoneRead(_ p: String) -> Bool { ctx.reads[p]?.done == true }
    func isInProgressRead(_ p: String) -> Bool {
        ctx.reads[p] != nil && !isDoneRead(p)
    }
    func notSaved(_ p: String) -> Bool {
        !ctx.saved.contains(p) && !ctx.active.contains(p)
            && !ctx.failed.contains(p) && !ctx.skipped.contains(p)
    }
    func addWant(_ p: String) {
        if wants.count >= room { return }
        if !wants.contains(p) { wants.append(p) }
    }
    func dirOf(_ p: String) -> String {
        (p as NSString).deletingLastPathComponent
    }
    // Next keepNext unread issues after `from` in an order
    // (orderWants): the in-progress anchor itself first, then
    // the following not-finished paths — every not-finished
    // path COUNTS toward keepNext, saved ones just don't push.
    func orderWants(order: KHReadingOrderRecord, from: String) {
        guard let idx = order.paths.firstIndex(of: from) else { return }
        if isInProgressRead(from) && notSaved(from) { addWant(from) }
        var picked = 0
        var j = idx + 1
        while j < order.paths.count && picked < prefs.keepNext {
            let p = order.paths[j]
            j += 1
            if isDoneRead(p) { continue }
            picked += 1
            if notSaved(p) { addWant(p) }
        }
    }

    var anchorDirs = Set(ctx.activePaths.map(dirOf))
    var orderDirs = Set<String>()

    // Anchors carrying an order context come first, most
    // recent first (tryAnchor).
    if let order = ctx.order {
        for ap in ctx.activePaths {
            if wants.count >= room { break }
            if order.paths.contains(ap) {
                orderDirs.insert(dirOf(ap))
                orderWants(order: order, from: ap)
            }
        }
    }

    // Then series by series (tryDir).
    for dir in ctx.activeDirs {
        if wants.count >= room { break }
        guard let books = ctx.booksByDir[dir], !books.isEmpty else { continue }
        // Anchor: scan from the END for the last book with a
        // read record or a manual download.
        var start = 0
        var anchor = ""
        var current: String? = nil
        var i = books.count - 1
        while i >= 0 {
            let bp = books[i]
            let br = ctx.reads[bp]
            let manDl = ctx.manual.contains(bp)
            if br != nil && br?.done != true {
                start = i + 1; anchor = bp
                if notSaved(bp) { current = bp }
                break
            }
            if br?.done == true { start = i + 1; anchor = bp; break }
            if manDl { start = i + 1; anchor = bp; break }
            i -= 1
        }
        // A finished/in-progress anchor read inside an order
        // follows the order instead of the series.
        if !anchor.isEmpty, let order = ctx.order,
           order.paths.contains(anchor), !orderDirs.contains(dir) {
            orderDirs.insert(dir)
            orderWants(order: order, from: anchor)
            continue
        }
        // This series is where an order anchor lives: don't
        // also jump ahead in the series itself.
        if orderDirs.contains(dir) && anchorDirs.contains(dir) { continue }
        if let current { addWant(current) }
        var picked = 0
        var j = start
        while j < books.count && picked < prefs.keepNext && wants.count < room {
            let b = books[j]
            j += 1
            if isDoneRead(b) { continue }
            picked += 1
            if notSaved(b) { addWant(b) }
        }
    }
    return wants
}

