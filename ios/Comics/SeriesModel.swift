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

// MARK: - §4/§5 Collects + LGY + ongoing (home.js bookCollects family, CB-103/107, CB-134)

/// home.js pathFmt: 'i' when the file name carries a # number,
/// else 'b'.
func khPathFmt(_ p: String) -> String {
    let f = (p as NSString).lastPathComponent
    return f.range(of: #"#\s*\d"#, options: .regularExpression) != nil ? "i" : "b"
}

/// home.js isBookFile: collected-book files only (never
/// magazine files).
func khIsBookFile(_ p: String) -> Bool {
    if p.contains("/Magazines/") { return false }
    return khPathFmt(p) == "b"
}

/// bookCollects' normSeriesName (distinct from khNormTitle):
/// '&' becomes ' and ', [_/:.'’-—,] become spaces.
func khNormSeriesName(_ s: String) -> String {
    s.lowercased()
        .replacingOccurrences(of: "&", with: " and ")
        .components(separatedBy: CharacterSet(charactersIn: "_/:.'\u{2019}-—–,"))
        .filter { !$0.isEmpty }
        .joined(separator: " ")
}

/// bookCollects' seriesNamesOf(p): the folder name and the
/// file stem (volume suffix and parens stripped), normalized,
/// each with its leading-'the' variant, longest first.
func khSeriesNamesOf(_ p: String) -> [String] {
    let parts = p.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    let folder = parts.count >= 2
        ? parts[parts.count - 2].replacingOccurrences(
            of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
        : ""
    var file = parts.last ?? ""
    file = file.replacingOccurrences(of: #"\.(pdf|cbz|cbr)$"#, with: "",
                                     options: [.regularExpression, .caseInsensitive])
    var stem = file.replacingOccurrences(
        of: #"\s*[-:]?\s*\b(?:Vol(?:ume)?\.?|Book)\s*(?:\d+(?:\.\d+)?|One|Two|Three|Four|Five|Six|Seven|Eight|Nine|Ten)\b.*$"#,
        with: "", options: [.regularExpression, .caseInsensitive])
    stem = stem.replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "",
                                     options: .regularExpression)
    var out: [String] = []
    for raw in [folder, stem] {
        let n = khNormSeriesName(raw)
        if !n.isEmpty && !out.contains(n) { out.append(n) }
        let t = n.hasPrefix("the ") ? String(n.dropFirst(4)) : n
        if !t.isEmpty && t != n && !out.contains(t) { out.append(t) }
    }
    return out.sorted { $0.count > $1.count }
}

struct KHStripResult {
    var rest: String
    var stripped: Bool
    var colon: Bool
    var sub: String = ""
}

/// bookCollects' stripSeriesName: peel a leading series name
/// off a collects segment, reporting the remainder.
func khStripSeriesName(_ part: String, names: [String], bookPath: String) -> KHStripResult {
    let np = khNormSeriesName(part)
    for n in names {
        if np != n && !np.hasPrefix(n + " ") { continue }
        var j = part.startIndex
        var consumed = ""
        while j < part.endIndex && khNormSeriesName(consumed) != n {
            consumed.append(part[j])
            j = part.index(after: j)
        }
        if khNormSeriesName(consumed) != n { continue }
        let tail = String(part[j...])
        let colon = tail.range(of: #"^\s*:"#, options: .regularExpression) != nil
        var sub = ""
        if consumed.contains(":") {
            let parts = bookPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            let folder = parts.count >= 2 ? parts[parts.count - 2] : ""
            if folder.range(of: #"\s-\s"#, options: .regularExpression) != nil,
               let ci = consumed.firstIndex(of: ":") {
                sub = String(consumed[consumed.index(after: ci)...])
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        let rest = tail.replacingOccurrences(of: #"^[\s:]+"#, with: "",
                                             options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return KHStripResult(rest: rest, stripped: true, colon: colon, sub: sub)
    }
    return KHStripResult(rest: part.trimmingCharacters(in: .whitespaces),
                         stripped: false, colon: false)
}

/// The result of a bookCollects evaluation: the display text
/// plus the CB-107 main/extra split.
struct KHCollects: Equatable {
    var full: String = ""
    var main: [String] = []
    var extra: [String] = []
}

/// bookCollects' formatCollects: split a catalog collects
/// string into main-series ranges and side entries.
func khFormatCollects(_ c0: String, bookPath: String) -> KHCollects {
    let c = c0.trimmingCharacters(in: .whitespaces)
    let startsDigit = c.first.map { $0.isNumber } ?? false
    if c.isEmpty || startsDigit || !c.contains(";") {
        return KHCollects(full: c, main: c.isEmpty ? [] : [c], extra: [])
    }
    let names = khSeriesNamesOf(bookPath)
    let numList = #"^\d+(?:\.\d+)?(?:\s*[\u{2013}\u{2014}-]\s*\d+(?:\.\d+)?)?(?:\s*,\s*\d+(?:\.\d+)?(?:\s*[\u{2013}\u{2014}-]\s*\d+(?:\.\d+)?)?)*$"#
    var main: [String] = []
    var extra: [String] = []
    let segs = c.split(separator: ";").map {
        $0.trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }
    for seg in segs {
        let r = khStripSeriesName(seg, names: names, bookPath: bookPath)
        if r.stripped && r.rest.range(of: numList, options: .regularExpression) != nil
            && r.rest.range(of: numList, options: .regularExpression)?.lowerBound == r.rest.startIndex {
            main.append(r.sub.isEmpty ? r.rest : r.sub + " " + r.rest)
        } else if r.stripped && (r.colon || r.rest.range(
            of: #"^(?:\d{4}\s+)?(?:annual|special|secret files|one[- ]shot)\b"#,
            options: [.regularExpression, .caseInsensitive]) != nil) {
            extra.append(r.rest)
        } else {
            extra.append(seg)
        }
    }
    if main.isEmpty {
        return KHCollects(full: c, main: [], extra: segs)
    }
    return KHCollects(full: (main + extra).joined(separator: ", "), main: main, extra: extra)
}

/// home.js bookCollects(p, siblings): what a collected Book
/// contains — the catalog's col text when present, else the
/// single-book inference (a lone book file named like its
/// folder over a complete 1...N run of issues).
func khBookCollects(_ p: String, siblings: [String],
                    iss: [String: KHIssueMeta]) -> KHCollects {
    if !khIsBookFile(p) { return KHCollects() }
    let rel = p.hasPrefix(khComicsRoot) ? String(p.dropFirst(khComicsRoot.count)) : p
    if let e = iss[rel] ?? iss[p], let col = e.col, !col.isEmpty {
        return khFormatCollects(col, bookPath: p)
    }
    if siblings.isEmpty { return KHCollects() }
    let books = siblings.filter { khPathFmt($0) == "b" }
    if books.count != 1 || books[0] != p { return KHCollects() }
    let dir = khDirOf(p)
    let folder = (dir as NSString).lastPathComponent.replacingOccurrences(
        of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
    let stem = ((p as NSString).lastPathComponent).replacingOccurrences(
        of: #"\.(pdf|cbz|cbr)$"#, with: "", options: [.regularExpression, .caseInsensitive])
    if stem != folder { return KHCollects() }
    var nums = Set<Int>()
    for q in siblings {
        if let m = khRegexFirst(#"#\s*(\d+)(?!\.\d)"#, in: (q as NSString).lastPathComponent),
           let v = Int(m) {
            nums.insert(v)
        }
    }
    let max = nums.max() ?? 0
    if max < 2 || nums.count != max { return KHCollects() }
    for i in 1...max where !nums.contains(i) { return KHCollects() }
    let text = "1\u{2013}\(max)"
    return KHCollects(full: text, main: [text], extra: [])
}

/// home.js bookLabel: the collapsed pill under a Book's title.
func khBookLabel(_ p: String, siblings: [String], iss: [String: KHIssueMeta]) -> String {
    if !khIsBookFile(p) { return "" }
    let sp = khBookCollects(p, siblings: siblings, iss: iss)
    if sp.full.isEmpty { return "Book" }
    let n = sp.extra.count
    if !sp.main.isEmpty {
        return "Book \u{00B7} Collects Issues " + sp.main.joined(separator: ", ")
            + (n > 0 ? " (+\(n) more)" : "")
    }
    if n > 0 {
        return "Book \u{00B7} Collects " + sp.extra[0] + (n > 1 ? " (+\(n - 1) more)" : "")
    }
    return "Book \u{00B7} Collects Issues " + sp.full
}

/// home.js bookAlsoCollects: the expanded panel's side-entries
/// line.
func khBookAlsoCollects(_ p: String, siblings: [String], iss: [String: KHIssueMeta]) -> String {
    if !khIsBookFile(p) { return "" }
    let sp = khBookCollects(p, siblings: siblings, iss: iss)
    if sp.full.isEmpty || sp.extra.isEmpty { return "" }
    if !sp.main.isEmpty { return "Also collects: " + sp.extra.joined(separator: ", ") }
    return sp.extra.count > 1 ? "Collects: " + sp.extra.joined(separator: "; ") : ""
}

/// home.js collectedStart: the first main-series issue number
/// a Book collects (its sort position among the issues).
func khCollectedStart(_ p: String, siblings: [String], iss: [String: KHIssueMeta]) -> Double? {
    if !khIsBookFile(p) { return nil }
    let c = khBookCollects(p, siblings: siblings, iss: iss).full
    if let m = khRegexFirst(#"^\s*(\d+(?:\.\d+)?)"#, in: c), let v = Double(m) {
        return v
    }
    if !c.isEmpty && !c.contains(";") {
        if let m = khRegexFirst(#"^[^,;]*?(\d+(?:\.\d+)?)"#, in: c), let v = Double(m) {
            return v
        }
    }
    return nil
}

/// placeCollectedBooks' volumeNumOf.
func khVolumeNumOf(_ p: String) -> Double? {
    var f = (p as NSString).lastPathComponent
    f = f.replacingOccurrences(of: #"\.(pdf|cbz|cbr)$"#, with: "",
                               options: [.regularExpression, .caseInsensitive])
    if let m = khRegexFirst(#"\bVol(?:ume)?\.?\s*(\d+(?:\.\d+)?)\b"#, in: f,
                            options: [.caseInsensitive]), let v = Double(m) {
        return v
    }
    guard let m = khRegexFirst(#"\bBook\s+(One|Two|Three|Four|Five|Six|Seven|Eight|Nine|Ten|\d+)\b"#,
                               in: f, options: [.caseInsensitive]) else { return nil }
    let words: [String: Double] = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                                   "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]
    return words[m.lowercased()] ?? Double(m)
}

/// home.js placeCollectedBooks(books): Books with a collected
/// start move before the first issue at or past that number;
/// a books-only list orders by collected start, then volume
/// number. Input/output are book paths.
func khPlaceCollectedBooks(_ books: [String], iss: [String: KHIssueMeta]) -> [String] {
    if books.count < 2 { return books }
    if !books.contains(where: { khPathFmt($0) == "i" }) {
        let keyed = books.enumerated().map { (b: $0.element, i: $0.offset,
                                              k: khCollectedStart($0.element, siblings: books, iss: iss)
                                                ?? (khIsBookFile($0.element) ? khVolumeNumOf($0.element) : nil)) }
        if !keyed.contains(where: { $0.k != nil }) { return books }
        return keyed.sorted { a, b in
            if a.k == nil && b.k == nil { return a.i < b.i }
            if a.k == nil { return false }
            if b.k == nil { return true }
            return a.k! != b.k! ? a.k! < b.k! : a.i < b.i
        }.map { $0.b }
    }
    var placed: [(b: String, i: Int, s: Double)] = []
    var rest: [String] = []
    for (i, b) in books.enumerated() {
        if let st = khCollectedStart(b, siblings: books, iss: iss) {
            placed.append((b, i, st))
        } else {
            rest.append(b)
        }
    }
    if placed.isEmpty { return books }
    placed.sort { a, b in a.s != b.s ? a.s < b.s : a.i < b.i }
    var out = rest
    for bk in placed {
        var at = -1
        for (i, q) in out.enumerated() {
            if khPathFmt(q) != "i" { continue }
            if let n = khIssueNumOf(q), n >= bk.s { at = i; break }
        }
        if at < 0 { out.append(bk.b) } else { out.insert(bk.b, at: at) }
    }
    return out
}

/// home.js lgyTag: ' (LGY #N)' for issues inside a legacy
/// numbering rule (the khLGY table), '' otherwise. The web
/// renders it as a small suffix after the title.
func khLgyTag(_ p: String) -> String {
    if !p.hasPrefix(khComicsRoot) { return "" }
    let rel = String(p.dropFirst(khComicsRoot.count))
    let dirRel = khDirOf(rel)
    guard let rule = khLGY[dirRel] else { return "" }
    let file = (rel as NSString).lastPathComponent
    guard let m = khRegexFirst(#"#\s*(\d+)(?:\s*\([^)]*\))?\.(pdf|cbz|cbr)$"#, in: file,
                               options: [.caseInsensitive]),
          let n = Int(m), n >= 1, n <= rule.max else { return "" }
    return "(LGY #\(n + rule.off))"
}

// MARK: CB-134 ongoing / one-shot

/// seriesDropMatch over a drops week list: any issue whose
/// normalized "Title (Year)" equals the series' name (Marvel
/// only), optionally requiring an issue number ≥ 2
/// (seriesHasLaterDrop).
func khSeriesHasDrop(_ s: KHSeriesLite, weeks: [KHDropWeek], minNumber: Int? = nil) -> Bool {
    guard s.p == "Marvel" else { return false }
    for w in weeks {
        for i in w.issues {
            if let minNumber {
                guard let m = khRegexFirst(#"(\d+)"#, in: i.no),
                      let n = Int(m), n >= minNumber else { continue }
            }
            let want = khNormTitle(i.t + (i.y.map { " (\($0))" } ?? ""))
            if want == khNormTitle(s.n) { return true }
        }
    }
    return false
}

/// seriesLatestDate: the newest issue date known for a series
/// (years index last dates, then issue-index dates).
func khSeriesLatestDate(_ s: KHSeriesLite,
                        yrs: [String: [String: (a: String, z: String)]]?,
                        iss: [String: KHIssueMeta]) -> String {
    var best = ""
    if let y = yrs?[s.d] {
        for v in y.values where v.z > best { best = v.z }
    }
    let rel = s.d.hasPrefix(khComicsRoot) ? String(s.d.dropFirst(khComicsRoot.count)) : s.d
    for (k, e) in iss where k.hasPrefix(rel + "/") {
        if let d = e.date, d > best { best = d }
    }
    return best
}

/// home.js isSeriesOngoing (CB-134): the notify bell shows
/// only for series still publishing. The payload's
/// status/ongoing/endYear fields are absent from the discover
/// data on both platforms (inert branches on the web), so the
/// operative signals are: not a magazine, not a one-shot, a
/// 'soon' drop, a latest issue within 6 months (6–12 months
/// only with a this-week drop), a this-week drop, or a series
/// started this year or last.
func khSeriesIsOngoing(_ s: KHSeriesLite, pitch: KHPitch?,
                       soon: [KHDropWeek], latest: [KHDropWeek],
                       yrs: [String: [String: (a: String, z: String)]]?,
                       iss: [String: KHIssueMeta], today: Date) -> Bool {
    if s.m { return false }
    if khSeriesIsOneShotFull(s, pitch: pitch, soon: soon, latest: latest) { return false }
    if khSeriesHasDrop(s, weeks: soon) { return true }
    let cal = Calendar(identifier: .gregorian)
    let cy = cal.component(.year, from: today)
    func back(_ months: Int) -> String {
        let d = cal.date(byAdding: .month, value: -months, to: today) ?? today
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "America/New_York")
        return f.string(from: d)
    }
    let latestDate = khSeriesLatestDate(s, yrs: yrs, iss: iss)
    if !latestDate.isEmpty {
        if latestDate >= back(6) { return true }
        return latestDate >= back(12) && khSeriesHasDrop(s, weeks: latest)
    }
    if khSeriesHasDrop(s, weeks: latest) { return true }
    if let m = khRegexFirst(#"\(((?:19|20)\d\d)"#, in: s.n),
       let sy = Int(m) {
        return sy >= cy - 1
    }
    return false
}

/// The full seriesIsOneShot (kept separate so the ongoing
/// port reads cleanly): pitch oneShot flag, else the
/// single-issue folder rule.
func khSeriesIsOneShotFull(_ s: KHSeriesLite, pitch: KHPitch?,
                           soon: [KHDropWeek], latest: [KHDropWeek]) -> Bool {
    if pitch?.oneShot == true { return true }
    let ni = s.ni ?? s.c
    let nb = s.nb ?? 0
    if s.c <= 1 && ni <= 1 && nb == 0
        && !khSeriesHasDrop(s, weeks: soon + latest, minNumber: 2) {
        return true
    }
    return false
}

// MARK: - credLinks (home.js credLinks / creatorLinks)

/// One segment of a credit line: plain text, a creator name
/// that links to the creator's page, or (build 101, Item 18)
/// a release year that links to that year in Explore Years.
struct KHCredSegment: Equatable {
    var text: String
    var name: String? = nil
    var yearLink: Int? = nil
    /// Build 105, Item 25: the hero credit labels
    /// ("Written By:", "Released:", …) render in small
    /// caps. Only khHeroCreditSegments sets this, and
    /// only on plain segments — the series Details sheet
    /// (khCredSegments / KHCredText) never sees it.
    var smallCaps: Bool = false
}

/// home.js credLinks: link every known creator name appearing
/// in the text — longest names first, word-boundary matched
/// (neighbors not [\w-]), non-overlapping, in text order.
func khCredSegments(_ text: String, names: [String]) -> [KHCredSegment] {
    let sorted = names.filter { $0.count >= 4 }
        .sorted { $0.count > $1.count }
    let low = text.lowercased()
    var hits: [(start: Int, end: Int, name: String)] = []
    let chars = Array(text)
    let lowChars = Array(low)
    func isWordChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "_" || c == "-"
    }
    for n in sorted {
        let nl = Array(n.lowercased())
        if nl.isEmpty || nl.count > lowChars.count { continue }
        var i = 0
        while i + nl.count <= lowChars.count {
            if Array(lowChars[i..<(i + nl.count)]) == nl {
                let e = i + nl.count
                let okBefore = i == 0 || !isWordChar(lowChars[i - 1])
                let okAfter = e >= lowChars.count || !isWordChar(lowChars[e])
                if okBefore && okAfter
                    && !hits.contains(where: { i < $0.end && e > $0.start }) {
                    hits.append((i, e, n))
                }
                i = e
            } else {
                i += 1
            }
        }
    }
    hits.sort { $0.start < $1.start }
    var out: [KHCredSegment] = []
    var at = 0
    for h in hits {
        if h.start > at {
            out.append(KHCredSegment(text: String(chars[at..<h.start])))
        }
        out.append(KHCredSegment(text: String(chars[h.start..<h.end]), name: h.name))
        at = h.end
    }
    if at < chars.count {
        out.append(KHCredSegment(text: String(chars[at...])))
    }
    if out.isEmpty { out.append(KHCredSegment(text: text)) }
    return out
}

/// offline.js formatBytes (the web's offFmt): GB with one
/// decimal (none from 10 GB), whole MB, whole KB (min 1).
func khFormatBytes(_ bytes: Int64) -> String {
    let n = Double(bytes)
    if bytes <= 0 { return "0 MB" }
    if n >= 1024 * 1024 * 1024 {
        let gb = n / (1024 * 1024 * 1024)
        return gb >= 10 ? String(format: "%.0f GB", gb) : String(format: "%.1f GB", gb)
    }
    if n >= 1024 * 1024 {
        return "\(Int((n / (1024 * 1024)).rounded())) MB"
    }
    return "\(max(1, Int((n / 1024).rounded()))) KB"
}

/// issPunct (web): the punctuation-insensitive key form —
/// lowercase, "…" → "...", "&" → " and ", then everything
/// that isn't [a-z0-9#./] removed.
func khIssPunct(_ k: String) -> String {
    var s = k.lowercased()
        .replacingOccurrences(of: "\u{2026}", with: "...")
        .replacingOccurrences(of: "&", with: " and ")
    s = s.unicodeScalars.filter { sc in
        (sc.value >= 97 && sc.value <= 122) || (sc.value >= 48 && sc.value <= 57)
            || sc == "#" || sc == "." || sc == "/"
    }.map { String($0) }.joined()
    return s
}

/// seriesDesc (web, Item H #10): the fallback description
/// for a series with NO pitch — the blurb of the series'
/// own issues.json entry, else the blurb of the naturally
/// first issue under the series dir (with the
/// punctuation-insensitive prefix as a second pass). The
/// native series page showed nothing at all for pitch-less
/// series; the web always has this text when any issue in
/// the series carries a blurb.
func khSeriesDesc(iss: [String: KHIssueMeta], dir: String, firstPath: String?) -> String {
    func rel(_ p: String) -> String {
        p.hasPrefix(khComicsRoot) ? String(p.dropFirst(khComicsRoot.count)) : p
    }
    if let f = firstPath {
        if let b = iss[rel(f)]?.blurb ?? iss[f]?.blurb, !b.isEmpty { return b }
    }
    let pre = rel(dir) + "/"
    var best: String? = nil
    for k in iss.keys where k.hasPrefix(pre) {
        guard let b = iss[k]?.blurb, !b.isEmpty else { continue }
        if best == nil || khNatCmp(k, best!) { best = k }
    }
    if let best { return iss[best]?.blurb ?? "" }
    let ppre = khIssPunct(rel(dir)) + "/"
    var pbest: String? = nil
    for k in iss.keys where khIssPunct(k).hasPrefix(ppre) {
        guard let b = iss[k]?.blurb, !b.isEmpty else { continue }
        if pbest == nil || khNatCmp(k, pbest!) { pbest = k }
    }
    if let pbest { return iss[pbest]?.blurb ?? "" }
    return ""
}

/// Item N (format, Noah's exact spec): the shared
/// release label. One book (or a single-month run):
/// "Dec 2026". A run across years: "2025-26". A run
/// inside one year: "2026". Returns the start year too —
/// the label links to that year in Explore Years.
/// Ongoing series: the span runs to the latest ISSUE's
/// year (there is no "present" marker in Noah's format —
/// flagged in the batch report).
func khReleaseLabel(iss: [String: KHIssueMeta],
                    paths: [String]) -> (label: String, year: Int)? {
    var dates: [String] = []
    for p in paths {
        let rel = p.hasPrefix(khComicsRoot)
            ? String(p.dropFirst(khComicsRoot.count)) : p
        if let d = iss[rel]?.date, d.count >= 7 { dates.append(d) }
    }
    guard let first = dates.min(), let last = dates.max(),
          let fy = Int(first.prefix(4)), let ly = Int(last.prefix(4))
    else { return nil }
    if String(first.prefix(7)) == String(last.prefix(7)) {
        return (khFmtMonthShort(first), fy)
    }
    if fy == ly { return ("\(fy)", fy) }
    return ("\(fy)-\(String(format: "%02d", ly % 100))", fy)
}

/// Build 99, Item 3 (Noah, Dec 30): "Only the year links."
/// The release line renders as plain text + linked year
/// digits + plain text — in "Released: Dec 2026" only
/// "2026" is the link; in the span form "Released:
/// 2025-26" only the start-year digits "2025" link (to
/// the start year in Explore Years, per the earlier
/// ruling) and "-26" stays plain. Splits the label around
/// the FIRST occurrence of the start year's digits; a
/// label that doesn't contain them comes back all-prefix
/// (no link rendered).
func khReleaseLinkParts(label: String, year: Int)
    -> (prefix: String, link: String, suffix: String) {
    let ys = "\(year)"
    guard let r = label.range(of: ys) else { return (label, "", "") }
    return (String(label[..<r.lowerBound]), ys,
            String(label[r.upperBound...]))
}

/// "Dec 2026" from a yyyy-MM-dd date (khFmtMonth with the
/// abbreviated month Noah's label format uses).
func khFmtMonthShort(_ iso: String) -> String {
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.dateFormat = "yyyy-MM-dd"
    fmt.timeZone = TimeZone(secondsFromGMT: 0)
    guard let d = fmt.date(from: String(iso.prefix(10))) else { return iso }
    let out = DateFormatter()
    out.locale = Locale(identifier: "en_US")
    out.dateFormat = "MMM yyyy"
    out.timeZone = TimeZone(secondsFromGMT: 0)
    return out.string(from: d)
}

/// Item N (format, Noah's exact spec): pitch credits in
/// labeled form — "Written By: A and B. Drawn By: C." —
/// replacing the flowing sentence ("Written by A and B,
/// drawn by C."). Segments keep their names verbatim so
/// KHCredText still links them. Unrecognized shapes pass
/// through unchanged rather than being mangled.
func khCreditText(_ cr: String) -> String {
    let trimmed = cr.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return "" }
    let markers: [(pattern: String, label: String)] = [
        ("written by", "Written By"), ("writer", "Written By"),
        ("drawn by", "Drawn By"), ("art by", "Drawn By"),
        ("artist", "Drawn By"),
        ("cover by", "Cover By"), ("cover:", "Cover By"),
        ("created by", "Created By"),
    ]
    let low = trimmed.lowercased()
    let lowChars = Array(low)
    var hits: [(start: Int, len: Int, label: String)] = []
    for m in markers {
        var from = low.startIndex
        while let r = low.range(of: m.pattern, range: from..<low.endIndex) {
            let start = low.distance(from: low.startIndex, to: r.lowerBound)
            // Word boundary before the marker, so "art by"
            // does not match inside "Stuart by".
            if start == 0 || !lowChars[start - 1].isLetter {
                hits.append((start, m.pattern.count, m.label))
            }
            from = r.upperBound
        }
    }
    hits.sort { $0.start < $1.start }
    var clean: [(start: Int, len: Int, label: String)] = []
    for h in hits {
        if let last = clean.last, h.start < last.start + last.len { continue }
        clean.append(h)
    }
    if clean.isEmpty { return trimmed }
    var out: [String] = []
    for (i, h) in clean.enumerated() {
        let from = trimmed.index(trimmed.startIndex, offsetBy: h.start + h.len)
        let to = i + 1 < clean.count
            ? trimmed.index(trimmed.startIndex, offsetBy: clean[i + 1].start)
            : trimmed.endIndex
        let names = String(trimmed[from..<to])
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t,;."))
        if !names.isEmpty { out.append("\(h.label): \(names)") }
    }
    if out.isEmpty { return trimmed }
    return out.joined(separator: ". ") + "."
}

/// Build 101, Item 18 (Noah, Dec 30): "Released can go
/// right after the credits. Not on a new line. Just a
/// continuation of the sentence." The hero credit block is
/// ONE flow: the labeled credits (khCreditText, names
/// linked via khCredSegments) with the release segment
/// appended inline — "Written By: A. Drawn By: B.
/// Released: Dec 2026" — wrapping as a single paragraph.
/// Inside the release segment only the year digits link
/// (khReleaseLinkParts, build 99 Item 3): the segment
/// carrying them is marked yearLink, "Released: Dec " and
/// any span suffix stay plain. With no credits the release
/// stands alone (no leading separator); with no release
/// the credits stand alone. Joining the segment texts
/// always reproduces the full sentence.
func khHeroCreditSegments(cr: String, names: [String],
                          release: (label: String, year: Int)?)
    -> [KHCredSegment] {
    let credit = khCreditText(cr)
    var out: [KHCredSegment] = credit.isEmpty
        ? [] : khCredSegments(credit, names: names)
    guard let release else { return khSmallCapCreditLabels(out) }
    let parts = khReleaseLinkParts(label: release.label, year: release.year)
    // The credits end their sentence with "." (khCreditText
    // guarantees it for the labeled form); a pass-through
    // credit without one gets the period as part of the
    // join, so the release reads as the next sentence
    // either way.
    let lead = out.isEmpty ? "Released: "
        : (credit.hasSuffix(".") ? " Released: " : ". Released: ")
    if parts.link.isEmpty {
        out.append(KHCredSegment(text: lead + parts.prefix + parts.suffix))
    } else {
        out.append(KHCredSegment(text: lead + parts.prefix))
        out.append(KHCredSegment(text: parts.link, yearLink: release.year))
        if !parts.suffix.isEmpty {
            out.append(KHCredSegment(text: parts.suffix))
        }
    }
    return khSmallCapCreditLabels(out)
}

/// Build 105, Item 25 (Noah: "make written by drawn by
/// and released use small caps"): split the credit
/// labels out of the plain segments so the hero credit
/// view renders just the labels in small caps. Only
/// plain segments are split — a creator name or the
/// release-year link is never re-segmented — the label
/// match is case-insensitive but preserves the original
/// text, and joining the result always reproduces the
/// input texts.
private let khHeroCreditLabels = ["Written By:", "Drawn By:",
                                  "Cover By:", "Created By:",
                                  "Released:"]
func khSmallCapCreditLabels(_ segments: [KHCredSegment]) -> [KHCredSegment] {
    var out: [KHCredSegment] = []
    for seg in segments {
        guard seg.name == nil, seg.yearLink == nil else {
            out.append(seg)
            continue
        }
        var rest = seg.text
        while !rest.isEmpty {
            var hit: Range<String.Index>? = nil
            for label in khHeroCreditLabels {
                if let r = rest.range(of: label, options: [.caseInsensitive]),
                   hit == nil || r.lowerBound < hit!.lowerBound {
                    hit = r
                }
            }
            guard let r = hit else {
                out.append(KHCredSegment(text: rest))
                break
            }
            if r.lowerBound > rest.startIndex {
                out.append(KHCredSegment(text: String(rest[..<r.lowerBound])))
            }
            out.append(KHCredSegment(text: String(rest[r]), smallCaps: true))
            rest = String(rest[r.upperBound...])
        }
    }
    return out
}


/// Creators whose native creator page has real content in the
/// library. Uses the same tokens as NativeCreatorView's
/// khCreditMatch lookup, with full paths for relative issue keys.
func khHeroCreatorPageIndex(iss: [String: KHIssueMeta],
                            validDirs: Set<String>) -> [String: String] {
    var result: [String: String] = [:]
    var seen = Set<String>()
    let separators = CharacterSet(charactersIn: ",&.;")
    let roles = ["written by", "drawn by", "art by", "cover by", "story by",
                 "script by", "pencils by", "inks by", "colors by", "letters by", "by"]
    for (path, meta) in iss {
        let dir = khDirOf(khFullPath(path))
        guard validDirs.contains(dir) else { continue }
        for field in [meta.w, meta.a, meta.cover] {
            guard let field, seen.insert(field).inserted else { continue }
            for raw in field.components(separatedBy: separators) {
                var name = raw.trimmingCharacters(in: .whitespaces)
                for role in roles where name.lowercased().hasPrefix(role) {
                    name = String(name.lowercased().dropFirst(role.count))
                        .trimmingCharacters(in: .whitespaces)
                    break
                }
                guard name.count >= 4 else { continue }
                let key = name.lowercased()
                if result[key] == nil { result[key] = name }
            }
        }
    }
    return result
}

/// Only names from the existing creator data become links.
func khHeroLinkedCreatorNames(cr: String, pages: [String: String]) -> [String] {
    let credit = khCreditText(cr)
    var text = credit
    for label in ["Written By:", "Drawn By:", "Cover By:", "Created By:", "Released:"] {
        text = text.replacingOccurrences(of: label, with: "\n", options: .caseInsensitive)
    }
    text = text.replacingOccurrences(of: " and ", with: ",", options: .caseInsensitive)
    var found = Set<String>()
    for raw in text.components(separatedBy: CharacterSet(charactersIn: ",;&\n.")) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let canonical = pages[name.lowercased()] { found.insert(canonical) }
    }
    let labeled = ["Written By:", "Drawn By:", "Cover By:", "Created By:"]
        .contains { credit.range(of: $0, options: .caseInsensitive) != nil }
    if !labeled {
        let low = credit.lowercased()
        for (key, name) in pages where low.contains(key) {
            found.insert(name)
        }
    }
    return Array(found)
}

// MARK: - Home hero credits fallback (CB-151)

/// Join person names the way the pitch credits do:
/// "A", "A and B", "A, B and C".
func khJoinCreditNames(_ names: [String]) -> String {
    if names.isEmpty { return "" }
    if names.count == 1 { return names[0] }
    if names.count == 2 { return names[0] + " and " + names[1] }
    return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
}

/// When the showcase pitch has no credit sentence, build one
/// from the real issues.json writer/artist fields of the
/// books involved. Never invents names: books with no credit
/// are skipped, and an empty result stays empty.
func khHeroCreditsFromIssues(paths: [String], iss: [String: KHIssueMeta]) -> String {
    var writers: [String] = []
    var artists: [String] = []
    var seenW = Set<String>()
    var seenA = Set<String>()
    for p in paths {
        let rel = p.hasPrefix(khComicsRoot) ? String(p.dropFirst(khComicsRoot.count)) : p
        guard let meta = iss[rel] ?? iss[p] else { continue }
        for n in khSplitCreditNames(meta.w) {
            let key = n.lowercased()
            if seenW.insert(key).inserted { writers.append(n) }
        }
        for n in khSplitCreditNames(meta.a) {
            let key = n.lowercased()
            if seenA.insert(key).inserted { artists.append(n) }
        }
    }
    var parts: [String] = []
    if !writers.isEmpty { parts.append("Written by " + khJoinCreditNames(writers)) }
    if !artists.isEmpty { parts.append("drawn by " + khJoinCreditNames(artists)) }
    if parts.isEmpty { return "" }
    return parts.joined(separator: ", ") + "."
}

/// Pitch credit if present; otherwise the issues.json credits
/// of the showcase books.
func khHeroCreditSource(cr: String, paths: [String], iss: [String: KHIssueMeta]) -> String {
    let trimmed = cr.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty { return trimmed }
    return khHeroCreditsFromIssues(paths: paths, iss: iss)
}

/// Books of one series directory, from issues.json keys.
func khSeriesIssuePaths(dir: String, iss: [String: KHIssueMeta]) -> [String] {
    let relDir = dir.hasPrefix(khComicsRoot) ? String(dir.dropFirst(khComicsRoot.count)) : dir
    let prefix = relDir.hasSuffix("/") ? relDir : relDir + "/"
    return iss.keys.filter { $0.hasPrefix(prefix) && !$0.dropFirst(prefix.count).contains("/") }.sorted()
}

/// Multi-year hero releases abbreviate only the ending year.
/// Single years and other release labels keep their existing text.
func khHeroShortReleaseRange(_ label: String) -> String {
    let text = label.replacingOccurrences(of: "-", with: "–")
    let parts = text.split(separator: "–", omittingEmptySubsequences: false)
        .map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count == 2 else { return text }
    let start = parts[0], end = parts[1]
    guard start.count == 4, start.allSatisfy({ $0.isASCII && $0.isNumber }),
          (end.count == 2 || end.count == 4),
          end.allSatisfy({ $0.isASCII && $0.isNumber }) else { return text }
    if start == end || (end.count == 2 && start.hasSuffix(end)) {
        return start
    }
    return start + "–" + String(end.suffix(2))
}

/// Release label for the showcase credit.
/// An issue / one-shot: month and year ("Sep 2023").
/// A series or event: the years it ran ("2023–24"),
/// preferring the pitch's own years when present.
func khHeroShowcaseRelease(
    isEvent: Bool,
    oneShot: Bool,
    years: String,
    paths: [String],
    iss: [String: KHIssueMeta]
) -> (label: String, year: Int)? {
    let span = years.trimmingCharacters(in: .whitespacesAndNewlines)
    let isRun = isEvent || (!oneShot && paths.count > 1)
    if isRun && !span.isEmpty {
        let digits = span.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        if let first = digits.first {
            let label = khHeroShortReleaseRange(span)
            return (label, first)
        }
    }
    guard let computed = khReleaseLabel(iss: iss, paths: paths) else {
        if isRun, let y = paths.compactMap({ p -> Int? in
            let rel = p.hasPrefix(khComicsRoot) ? String(p.dropFirst(khComicsRoot.count)) : p
            guard let d = iss[rel]?.date, d.count >= 4 else { return nil }
            return Int(d.prefix(4))
        }).min() {
            return ("\(y)", y)
        }
        return nil
    }
    if isRun {
        return (khHeroShortReleaseRange(computed.label), computed.year)
    }
    return computed
}

/// Trailing inset, inside the hero text area, that keeps text
/// clear of a trailing rail. `outerTrailing` is padding already
/// applied outside the column (the text block's 12pt inset).
/// `cardTrailingGap` is the distance from the card's trailing
/// edge to the window's trailing edge.
func khHeroRailTrailingInset(
    strip: Double,
    outerTrailing: Double,
    cardTrailingGap: Double,
    gap: Double = 8
) -> Double {
    max(0, strip + gap - outerTrailing - cardTrailingGap)
}

/// Paths whose issues.json records supply the showcase
/// credits and release dates.
func khHeroShowcasePaths(
    pitch: KHPitch,
    events: [KHEvent],
    iss: [String: KHIssueMeta],
    seriesBooks: [String]?
) -> [String] {
    if pitch.ev {
        if !pitch.evparts.isEmpty {
            return pitch.evparts.map(khFullPath)
        }
        let eid = pitch.evid ?? pitch.id
        if let ev = events.first(where: { $0.id == eid || $0.id == pitch.id }) {
            let paths = ev.o.compactMap { part -> String? in
                guard let rel = part.explicit, !rel.isEmpty else { return nil }
                return khFullPath(rel)
            }
            if !paths.isEmpty { return paths }
        }
        if !pitch.path.isEmpty { return [khFullPath(pitch.path)] }
        return []
    }
    if let seriesBooks, !seriesBooks.isEmpty { return seriesBooks }
    let series = khSeriesIssuePaths(dir: pitch.dir, iss: iss)
    if !series.isEmpty { return series }
    return pitch.path.isEmpty ? [] : [khFullPath(pitch.path)]
}
