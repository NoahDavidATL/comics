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
