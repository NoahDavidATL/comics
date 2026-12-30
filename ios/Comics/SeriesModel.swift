import Foundation

// MARK: - Series / issue page model (Phase 2, Dec 30 2026)
//
// Pure logic for the native series and issue pages, kept
// Foundation-only so the test bundle can compile it directly (the
// ChromeGeometry / HomeModel pattern). The read-state transforms
// mirror the web's own setReads (home.js) exactly, so a mark made
// natively lands in the same shape the web writes:
//   mark read   -> [page = pages || page || 1, pages, finished]
//   mark unread -> the entry is deleted.

struct KHBookRow: Equatable {
    var path: String
    var t: String          // display title (/api/discover/books)
    var k: String          // cover hash key
    var v: String?         // cover version
}

/// Decode a /api/discover/books payload ({books: [{path, t, k,
/// v}, ...]}) into rows, in the server's order. Rows without a
/// path are dropped; a payload without a books array decodes to
/// an empty list (a series with no books is a valid answer — a
/// FAILED fetch is the store's nil, never this empty list).
func khDecodeBooks(_ obj: [String: Any]) -> [KHBookRow] {
    (obj["books"] as? [Any] ?? []).compactMap { raw in
        guard let b = raw as? [String: Any],
              let path = b["path"] as? String else { return nil }
        return KHBookRow(path: path, t: b["t"] as? String ?? "",
                         k: b["k"] as? String ?? "", v: b["v"] as? String)
    }
}

/// The /api/discover/books URL for one series directory. The dir
/// goes through URLComponents so its query value is properly
/// percent-encoded: every series dir contains "Fun & Games",
/// and the looser .urlQueryAllowed set leaves "&" raw, which
/// split the value at the first "&" and made the server answer
/// {"books":[]} for EVERY series (build 38's "Couldn't load
/// this series" on every series page — verified live 2026-12-30:
/// app-style encoding returned 0 books, proper encoding
/// returned the series' books).
func khBooksURLString(origin: String, dir: String) -> String? {
    var comps = URLComponents(string: origin + "/api/discover/books")
    comps?.queryItems = [URLQueryItem(name: "d", value: dir)]
    return comps?.url?.absoluteString
}

/// The local reads transform for a mark (home.js setReads).
func khApplyReads(_ reads: [String: KHReadState], paths: [String], read: Bool) -> [String: KHReadState] {
    var next = reads
    for p in paths {
        if read {
            let o = next[p]
            let pages = o?.pages ?? 0
            let page = pages != 0 ? pages : ((o?.page ?? 0) != 0 ? o!.page : 1)
            next[p] = KHReadState(page: page, pages: pages, done: true)
        } else {
            next[p] = nil
        }
    }
    return next
}

/// Read progress over one series' book list.
struct KHSeriesProgress: Equatable {
    var total: Int
    var finished: Int
    /// First book (in list order) not marked finished — the
    /// Continue / Start target. Nil when everything is finished
    /// (or the list is empty).
    var nextUnreadPath: String?
    var allDone: Bool { total > 0 && finished == total }
}

func khSeriesProgress(books: [KHBookRow], reads: [String: KHReadState]) -> KHSeriesProgress {
    var finished = 0
    var next: String? = nil
    for b in books {
        if reads[b.path]?.done == true {
            finished += 1
        } else if next == nil {
            next = b.path
        }
    }
    return KHSeriesProgress(total: books.count, finished: finished, nextUnreadPath: next)
}

/// My List toggle (home.js toggleSave over kh:saved): newest
/// first, capped at 200 entries. Returns the new list and whether
/// the dir is saved after the toggle.
func khToggleSaved(_ saved: [String], dir: String) -> (list: [String], isSaved: Bool) {
    var s = saved
    if let i = s.firstIndex(of: dir) {
        s.remove(at: i)
        return (s, false)
    }
    s.insert(dir, at: 0)
    return (Array(s.prefix(200)), true)
}

// MARK: My List server sync (kh:saved in prefs.saved)
//
// The shared list holds three entry kinds (home.js): plain series
// folder keys, "bk:<path>" single books and "up:<id>" upcoming
// saves. Native renders the plain dirs; the bk:/up: entries ride
// along untouched so a native sync never drops a web save.

/// The plain series-dir entries of a kh:saved list, order kept.
func khSavedDirs(_ list: [String]) -> [String] {
    list.filter { !$0.hasPrefix("bk:") && !$0.hasPrefix("up:") }
}

/// Toggle ANY entry kind in the full list — the web's toggleSave
/// applied to the entry string itself (series dirs and "bk:<path>"
/// alike): present removes, absent unshifts, cap is the first 200.
func khToggleSavedEntry(_ list: [String], entry: String) -> (list: [String], isSaved: Bool) {
    khToggleSaved(list, dir: entry)
}

/// Whether a full library path is on My List as a book entry
/// (the web's isOnList: a "bk:<path>" entry).
func khIsOnList(_ list: [String], path: String) -> Bool {
    list.contains("bk:" + path)
}

/// The issue label for a book row: the part of the display title
/// after the series name when it carries one ("Series (2015) #4"
/// -> "#4"), else the whole title.
func khIssueLabel(title: String, seriesName: String) -> String {
    var t = title
    if !seriesName.isEmpty, t.hasPrefix(seriesName) {
        t = String(t.dropFirst(seriesName.count)).trimmingCharacters(in: .whitespaces)
    }
    return t.isEmpty ? title : t
}

/// A short progress caption for one book's read state, in the
/// web's terms: "Finished", "Page 12 of 48", or "" when untouched.
func khBookStateText(_ state: KHReadState?) -> String {
    guard let state else { return "" }
    if state.done { return "Finished" }
    if state.page > 0 {
        return state.pages > 0 ? "Page \(state.page) of \(state.pages)" : "Page \(state.page)"
    }
    return ""
}

/// The series page's cover flow: the book list in order, as
/// (path, title) pairs the flow view renders large and
/// swipeable, tapping through to the issue.
func khSeriesCoverFlow(_ books: [KHBookRow]) -> [(path: String, title: String)] {
    books.map { (path: $0.path, title: $0.t) }
}
