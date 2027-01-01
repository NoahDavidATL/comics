import Foundation

// MARK: - Library model (Phase 4, Dec 30 2026)
//
// Pure logic for the native Library, Foundation-only for the
// test bundle. Mirrors the web Library shipped Dec 29: A–Z first
// and default, then Publishers (All / Comics / Magazines toggle,
// default Comics), My List, Following, Downloads.

enum KHLibraryFormat: String, CaseIterable {
    case all = "All"
    case comics = "Comics"
    case magazines = "Magazines"

    func includes(_ s: KHSeriesLite) -> Bool {
        switch self {
        case .all: return true
        case .comics: return !s.m
        case .magazines: return s.m
        }
    }
}

/// The A–Z section key for a display name: its first letter,
/// uppercased; anything else (digits, punctuation) files under
/// "#", which sorts last — the standard iOS section-index shape.
func khAZKey(_ name: String) -> String {
    // The web's azKey: a leading "The " files under the
    // NEXT word (Item H #17 — native filed "The Avengers"
    // under T), then the first character uppercased, A–Z
    // or "#" for anything else (digits, punctuation).
    var t = name.trimmingCharacters(in: .whitespaces)
    if t.lowercased().hasPrefix("the ") { t = String(t.dropFirst(4)) }
    guard let first = t.first else { return "#" }
    let up = String(first).uppercased()
    if up.count == 1, let v = up.unicodeScalars.first,
       v.value >= 65, v.value <= 90 {
        return up
    }
    return "#"
}

struct KHAZSection: Equatable {
    var letter: String
    var rows: [KHSeriesLite]
}

private func khIsLowerASCII(_ ch: Character) -> Bool {
    guard ch.unicodeScalars.count == 1, let v = ch.unicodeScalars.first?.value else { return false }
    return v >= 97 && v <= 122
}

private let khAZMonths: [String: Int] = [
    "january": 1, "february": 2, "march": 3, "april": 4,
    "may": 5, "june": 6, "july": 7, "august": 8,
    "september": 9, "october": 10, "november": 11, "december": 12
]

/// The web's plain(): drop a trailing year and "(Omnibus)".
private func khAZPlain(_ name: String) -> String {
    name
        .replacingOccurrences(of: #"\s*\((?:19|20)\d\d[^)]*\)\s*$"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"\s*\(Omnibus\)$"#, with: "", options: .regularExpression)
        .lowercased()
}

private struct KHAZSortKey {
    let words: [String]
    let months: [Int?]
    init(_ name: String) {
        words = khAZPlain(name).components(separatedBy: " ")
        months = words.map { word in
            // Filtering only allocates when there is punctuation to remove.
            if let m = khAZMonths[word] {
                return m
            }
            if !word.contains(where: { ch in !khIsLowerASCII(ch) }) {
                return nil
            }
            let letters = String(word.filter { ch in khIsLowerASCII(ch) })
            return khAZMonths[letters]
        }
    }
}

/// True/false when two titles differ only by a month name, ordering
/// those titles January through December; nil otherwise (web monthCmp).
private func khAZMonthCompare(_ a: KHAZSortKey, _ b: KHAZSortKey) -> Bool? {
    guard a.words.count == b.words.count else { return nil }
    var d = -1
    for i in a.words.indices where a.words[i] != b.words[i] {
        if d >= 0 { return nil }
        d = i
    }
    guard d >= 0, let ma = a.months[d], let mb = b.months[d], ma != mb else { return nil }
    return ma < mb
}

func khAZSections(_ series: [KHSeriesLite]) -> [KHAZSection] {
    var byKey: [String: [KHSeriesLite]] = [:]
    for s in series { byKey[khAZKey(s.n), default: []].append(s) }
    let letters = byKey.keys.sorted { a, b in
        if a == "#" { return false }
        if b == "#" { return true }
        return a < b
    }
    return letters.map { letter in
        let keyed = byKey[letter]!.map { (row: $0, key: KHAZSortKey($0.n)) }
        let sorted = keyed.sorted { a, b in
            if let before = khAZMonthCompare(a.key, b.key) { return before }
            return a.row.n.localizedCaseInsensitiveCompare(b.row.n) == .orderedAscending
        }
        return KHAZSection(letter: letter, rows: sorted.map { $0.row })
    }
}

/// Index order follows the Library itself: A through Z, then "#"
/// (numeric and other titles), matching the system section index.
func khLibraryIndexLetters(_ present: [String]) -> [String] {
    let alphabet = (65...90).map { String(UnicodeScalar($0)!) }
    return alphabet + present.filter { !alphabet.contains($0) }
}

/// The section for a touched index letter, or the nearest existing
/// section when that letter has nothing visible. Ties go forward.
func khLibraryNearestSection(to letter: String, sections: [String]) -> Int? {
    guard !sections.isEmpty else { return nil }
    if let exact = sections.firstIndex(of: letter) { return exact }
    let order = khLibraryIndexLetters(sections)
    guard let want = order.firstIndex(of: letter) else { return nil }
    var best: Int?
    var bestPosition = 0
    var bestDistance = Int.max
    for (index, section) in sections.enumerated() {
        guard let position = order.firstIndex(of: section) else { continue }
        let distance = abs(position - want)
        if distance < bestDistance || (distance == bestDistance && position > bestPosition) {
            best = index
            bestPosition = position
            bestDistance = distance
        }
    }
    return best
}

struct KHPublisherGroup: Equatable, Hashable {
    var name: String
    var series: [KHSeriesLite]
}

/// Publishers over a format-filtered pool, biggest first (name
/// breaks ties), each with its series sorted A–Z.
func khPublisherGroups(_ series: [KHSeriesLite], format: KHLibraryFormat) -> [KHPublisherGroup] {
    var byPub: [String: [KHSeriesLite]] = [:]
    for s in series where format.includes(s) {
        byPub[s.p, default: []].append(s)
    }
    return byPub.map { (name, rows) in
        KHPublisherGroup(name: name, series: rows.sorted {
            $0.n.localizedCaseInsensitiveCompare($1.n) == .orderedAscending
        })
    }.sorted {
        if $0.series.count != $1.series.count { return $0.series.count > $1.series.count }
        return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
    }
}

// MARK: Series view mode (List / Cover toggle, Dec 30 2026)
//
// Noah: "I liked the way the a-z comics looked before. Covers
// side by side. I could see more. So I want that to be a toggle.
// List view row by row like you have now. Or cover view." The
// mode is shared by every native series listing (Library A–Z,
// Publishers' series lists, My List), persists on device, and
// defaults to COVER — the presentation he said he liked.

enum KHLibraryViewMode: String, CaseIterable {
    case list = "List"
    case cover = "Cover"

    static let defaultsKey = "kh.libraryViewMode"

    /// The persisted mode; COVER when nothing was ever stored
    /// (or the stored value is unrecognized).
    static func stored(in defaults: UserDefaults = .standard) -> KHLibraryViewMode {
        guard let raw = defaults.string(forKey: defaultsKey),
              let mode = KHLibraryViewMode(rawValue: raw) else { return .cover }
        return mode
    }

    func store(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

// MARK: Library section order (Item D, Dec 30 2026)
//
// The Library tab strip's pill order, saved per account in
// prefs.libOrder (POST /api/prefs, returned by /api/reads) so
// it survives reinstall and matches across devices and the
// web. Keys are the server's section keys; the strip's tabs
// map 1:1. Guests always get the default order and cannot
// reorder (the customization is account-saved).

/// The default section order: A–Z, Publishers, My List,
/// Following, Downloads.
let khLibOrderDefault = ["az", "pub", "saved", "following", "downloads"]

/// Keep only known keys (first occurrence wins), then append
/// any missing key in default order — the result is always a
/// full permutation of the five sections, exactly like the
/// server's cleanLibOrder.
func khLibOrderSanitized(_ raw: [String]) -> [String] {
    var out: [String] = []
    for k in raw where khLibOrderDefault.contains(k) && !out.contains(k) {
        out.append(k)
    }
    for k in khLibOrderDefault where !out.contains(k) { out.append(k) }
    return out
}

/// The section the Library lands on: the first slot of the
/// stored order that is currently visible (My List hides when
/// the saved list is empty). Nil only when nothing is visible.
func khLibLandingKey(order: [String], visible: [String]) -> String? {
    for k in khLibOrderSanitized(order) where visible.contains(k) { return k }
    return visible.first
}

// MARK: Downloaded-cover resolution
//
// A download's stored coverUrl comes from whoever queued it.
// The web layer stores the web's own cover() URL — root-relative
// ("/api/cover?k=...&v=..."), because the page's base is "" —
// which the native image loader cannot fetch (no host), so
// web-queued downloads showed blank covers on native Home and
// in Library Downloads (Noah's build 38 screenshot). Native
// downloads store absolute URLs. Resolution: absolute URLs pass
// through, relative ones resolve against the site origin, and
// an empty/unusable value falls back to the path's cover from
// the covers map (the art every other row uses).

func khDownloadCoverURL(entryCoverUrl: String, origin: String, fallback: String?) -> String? {
    let raw = entryCoverUrl.trimmingCharacters(in: .whitespaces)
    if raw.hasPrefix("http://") || raw.hasPrefix("https://") { return raw }
    if raw.hasPrefix("/") { return origin + raw }
    if raw.hasPrefix("api/") { return origin + "/" + raw }
    return fallback
}

// MARK: Following (upcoming-release follows from /api/reads prefs)

struct KHPrefFollow: Equatable {
    var id: String
    var t: String          // series title
    var y: String          // year
    var no: String         // issue label ("#1")
    var fri: String        // availability date (yyyy-MM-dd)
    var img: String
}

/// The Following row's status line, in the web's terms: owned
/// wins, then due/available dates relative to today.
func khFollowStatus(owned: Bool, fri: String, today: Date) -> String {
    if owned { return "In your library" }
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.dateFormat = "yyyy-MM-dd"
    fmt.timeZone = TimeZone(identifier: "America/New_York")
    guard let date = fmt.date(from: String(fri.prefix(10))) else { return "" }
    let cal = Calendar(identifier: .gregorian)
    let days = cal.dateComponents([.day],
                                  from: cal.startOfDay(for: today),
                                  to: cal.startOfDay(for: date)).day ?? 0
    let out = DateFormatter()
    out.locale = Locale(identifier: "en_US")
    out.dateFormat = "EEE, MMM d"
    out.timeZone = TimeZone(identifier: "America/New_York")
    if days <= 0 { return "Due \(out.string(from: date)) · Waiting for your library to pick it up" }
    // The web's inDays(): "In 1 day", never "Tomorrow"
    // (followedHtml — Item H #17).
    if days == 1 { return "Available \(out.string(from: date)) · In 1 day" }
    return "Available \(out.string(from: date)) · In \(days) days"
}

// MARK: Downloads grouping

struct KHDownloadGroup: Equatable {
    var seriesDir: String
    var series: String
    var paths: [String]
    var totalSize: Int64
}

/// Group downloaded books by series (newest series activity
/// first), with byte totals for the Manage view.
func khDownloadGroups(_ items: [(path: String, seriesDir: String, series: String, size: Int64, savedAt: Double)]) -> [KHDownloadGroup] {
    var byDir: [String: (series: String, paths: [String], size: Int64, latest: Double)] = [:]
    for it in items {
        var g = byDir[it.seriesDir] ?? (series: it.series, paths: [], size: 0, latest: 0)
        g.paths.append(it.path)
        g.size += it.size
        g.latest = max(g.latest, it.savedAt)
        if g.series.isEmpty { g.series = it.series }
        byDir[it.seriesDir] = g
    }
    return byDir.map { (dir, g) in
        KHDownloadGroup(seriesDir: dir, series: g.series, paths: g.paths.sorted(), totalSize: g.size)
    }.sorted { a, b in
        let la = items.filter { a.paths.contains($0.path) }.map { $0.savedAt }.max() ?? 0
        let lb = items.filter { b.paths.contains($0.path) }.map { $0.savedAt }.max() ?? 0
        return la > lb
    }
}

/// "1.2 GB" / "340 MB" byte formatting for the Downloads header.
func khByteText(_ bytes: Int64) -> String {
    if bytes >= 1_073_741_824 {
        return String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }
    if bytes >= 1_048_576 {
        return String(format: "%.0f MB", Double(bytes) / 1_048_576)
    }
    if bytes >= 1024 {
        return String(format: "%.0f KB", Double(bytes) / 1024)
    }
    return "\(bytes) B"
}

// MARK: - §2 Library gaps (fmtOf / publisher rows / watched / followBook)

/// home.js fmtOf(s): the A–Z format classification of a series
/// row — 'i' issues only, 'b' books only, 'bi' both. Magazines
/// are issues; a nil row is 'b' on the web.
func khFmtOf(_ s: KHSeriesLite?) -> String {
    guard let s else { return "b" }
    if s.m { return "i" }
    let ni = s.ni ?? 0
    let nb = s.nb ?? (s.c - ni)
    return ni > 0 && nb > 0 ? "bi" : (ni > 0 ? "i" : "b")
}

/// The A–Z visibility rule under the persisted format filter
/// (kh:fmt): 'books' hides issues-only series, 'issues' hides
/// books-only series, 'all' hides nothing.
func khFmtVisible(_ s: KHSeriesLite, fmt: String) -> Bool {
    let f = khFmtOf(s)
    switch fmt {
    case "books": return f != "i"
    case "issues": return f != "b"
    default: return true
    }
}

/// One Publishers row in the web's shape: either a publisher
/// (with its series, book/issue totals and fan covers) or, in
/// the All/Magazines kinds, a magazine title standing alone.
struct KHPublisherRow: Equatable {
    var name: String
    var seriesCount: Int
    var books: Int
    var issues: Int
    var fanDirs: [String]     // up to 3 series dirs for the cover fan
    var magDir: String? = nil // set for magazine-title rows
    var series: [KHSeriesLite] = []
}

/// home.js libBody's Publishers section: publisher groups over
/// the comics (books = Σ (nb ?? c − ni), issues = Σ ni), each
/// magazine title its own row when the kind includes magazines,
/// publishers sorted A–Z, and in All mode every row merged and
/// sorted by name. Default kind is Comics (PUBK).
func khPublisherRows(_ series: [KHSeriesLite],
                     format: KHLibraryFormat) -> [KHPublisherRow] {
    let comics = series.filter { !$0.m }
    let mags = series.filter { $0.m }
    var rows: [KHPublisherRow] = []
    if format != .magazines {
        var byPub: [String: [KHSeriesLite]] = [:]
        for s in comics { byPub[s.p, default: []].append(s) }
        for name in byPub.keys.sorted(by: khNatCmp) {
            let list = byPub[name]!.sorted {
                $0.n.localizedCaseInsensitiveCompare($1.n) == .orderedAscending
            }
            let books = list.reduce(0) { $0 + ($1.nb ?? ($1.c - ($1.ni ?? 0))) }
            let issues = list.reduce(0) { $0 + ($1.ni ?? 0) }
            rows.append(KHPublisherRow(
                name: name, seriesCount: list.count, books: books, issues: issues,
                fanDirs: list.prefix(3).map { $0.d }, series: list))
        }
    }
    if format != .comics {
        for s in mags.sorted(by: { khNatCmp($0.n, $1.n) }) {
            rows.append(KHPublisherRow(
                name: s.n, seriesCount: 1, books: 0, issues: s.c,
                fanDirs: [s.d], magDir: s.d, series: [s]))
        }
    }
    if format == .all {
        rows.sort { khNatCmp($0.name, $1.name) }
    }
    return rows
}

/// The counts line of a publisher row: "N series · N books ·
/// N issues", empty parts dropped (the web's nBooks/nIssues
/// phrasing: "1 series" is still "series" on the web).
func khPublisherCountsText(_ row: KHPublisherRow) -> String {
    if row.magDir != nil {
        return row.issues == 1 ? "1 issue" : "\(row.issues) issues"
    }
    var parts = ["\(row.seriesCount) series"]
    if row.books > 0 { parts.append(row.books == 1 ? "1 book" : "\(row.books) books") }
    if row.issues > 0 { parts.append(row.issues == 1 ? "1 issue" : "\(row.issues) issues") }
    return parts.joined(separator: " · ")
}

// MARK: Watched entities (the wf family: creators/chars/locs/series)

/// wfHas: case-insensitive membership.
func khWfHas(_ list: [String], _ name: String) -> Bool {
    list.contains { $0.lowercased() == name.lowercased() }
}

/// toggleWatch's list update: remove (case-insensitively) when
/// present, else append, keeping at most the last 200 entries.
func khWfToggled(_ list: [String], _ name: String) -> [String] {
    if khWfHas(list, name) {
        return list.filter { $0.lowercased() != name.lowercased() }
    }
    return Array((list + [name]).suffix(200))
}

/// followBook(f): the owned book of the followed series whose
/// # number matches the follow's issue number (title first,
/// then file name), nil when the issue is not in the library.
/// Series resolution is HomeModel's khOwnedMarvel (the exact
/// ownedMarvel port the drop cards use).
func khFollowBook(follow: KHPrefFollow, series: [KHSeriesLite],
                  books: [KHBookRow]) -> KHBookRow? {
    guard khOwnedMarvel(series, t: follow.t, y: Int(follow.y)) != nil,
          let n = khFollowIssueNumber(follow.no) else { return nil }
    return books.first { b in
        khBookIssueNumber(b.t) == n || khBookIssueNumber((b.path as NSString).lastPathComponent) == n
    }
}

/// numOf('#12') → 12 (the first integer in the label).
func khFollowIssueNumber(_ no: String) -> Int? {
    guard let m = khRegexFirst(#"(\d+)"#, in: no), let v = Int(m) else { return nil }
    return v
}

/// The # number in a book title ('# 012' tolerant), nil when
/// the title carries none.
func khBookIssueNumber(_ t: String) -> Int? {
    guard let m = khRegexFirst(#"#\s*0*(\d+)\b"#, in: t), let v = Int(m) else { return nil }
    return v
}

/// KHSeriesRow -> KHSeriesLite (hasCover from the covers map,
/// the same derivation buildSnapshot's lite() makes).
func khLiteOfRow(_ row: KHSeriesRow, covers: [String: String]) -> KHSeriesLite {
    KHSeriesLite(d: row.d, n: row.n, p: row.p, c: row.c, k: row.k, v: row.v,
                 lg: row.lg, f: row.f, m: row.m, one: row.one, ni: row.ni, nb: row.nb,
                 dup: row.dup, deep: row.deep,
                 hasCover: covers[row.k] != nil || (row.v != nil && row.v != "0"))
}

// MARK: - Downloads detail (§14, offline.js nd* helpers)
//
// The Downloads series-detail ordering and row text, ported
// from offline.js compareDownloadIssues / downloadIssueNum /
// downloadIsExtra and home.js ndStateText / ndReading /
// ndPendingState.

/// downloadIssueNum: the number from the entry's issueNum,
/// else the first #N in the title or file name, else an
/// "Annual/Special N" number, else nil.
func khDownloadIssueNum(issueNum: String, title: String, path: String) -> Double? {
    if let m = issueNum.range(of: "-?\\d+(?:\\.\\d+)?", options: .regularExpression) {
        return Double(issueNum[m])
    }
    let names = [title, (path as NSString).lastPathComponent]
    if let re = try? NSRegularExpression(pattern: "#\\s*(-?\\d+(?:\\.\\d+)?)") {
        for n in names {
            let range = NSRange(n.startIndex..., in: n)
            if let m = re.firstMatch(in: n, range: range),
               let g = Range(m.range(at: 1), in: n) {
                return Double(n[g])
            }
        }
    }
    if let re = try? NSRegularExpression(
        pattern: "\\b(?:annual|special)\\s*#?\\s*(\\d+(?:\\.\\d+)?)",
        options: [.caseInsensitive]) {
        for n in names {
            let range = NSRange(n.startIndex..., in: n)
            if let m = re.firstMatch(in: n, range: range),
               let g = Range(m.range(at: 1), in: n) {
                return Double(n[g])
            }
        }
    }
    return nil
}

/// downloadIsExtra: the title or file name mentions an annual
/// or a special.
func khDownloadIsExtra(title: String, path: String) -> Bool {
    let s = title + " " + (path as NSString).lastPathComponent
    return s.range(of: "\\b(annual|special)\\b",
                   options: [.regularExpression, .caseInsensitive]) != nil
}

/// compareDownloadIssues: numbered issues first (annuals and
/// specials after ALL regular numbered issues), by number,
/// then natural title order; unnumbered last, natural order.
func khCompareDownloadIssues(_ a: (issueNum: String, title: String, path: String),
                             _ b: (issueNum: String, title: String, path: String)) -> Bool {
    let na = khDownloadIssueNum(issueNum: a.issueNum, title: a.title, path: a.path)
    let nb = khDownloadIssueNum(issueNum: b.issueNum, title: b.title, path: b.path)
    func natural(_ x: (issueNum: String, title: String, path: String),
                 _ y: (issueNum: String, title: String, path: String)) -> Bool {
        if khNatCmp(x.title, y.title) { return true }
        if khNatCmp(y.title, x.title) { return false }
        return khNatCmp(x.path, y.path)
    }
    if let na, let nb {
        let xa = khDownloadIsExtra(title: a.title, path: a.path)
        let xb = khDownloadIsExtra(title: b.title, path: b.path)
        if xa != xb { return !xa }
        if na != nb { return na < nb }
        return natural(a, b)
    }
    if na != nil { return true }
    if nb != nil { return false }
    return natural(a, b)
}

/// ndStateText: the live-state label for a download row.
func khNdStateText(state: String, pct: Int) -> String {
    switch state {
    case "downloading": return "Downloading \u{00B7} \(pct)%"
    case "waiting": return "Waiting"
    case "failed": return "Failed"
    default: return ""
    }
}

/// ndReading: the read-state line under a downloaded issue —
/// "Read", "Page X of Y", or "Unread", with the Smart tag.
func khNdReadingText(done: Bool, page: Int, pages: Int?, smart: Bool) -> String {
    let tag = smart ? " \u{00B7} Smart" : ""
    if done { return "Read" }
    if page > 1 {
        return "Page \(page)" + (pages != nil ? " of \(pages!)" : "") + tag
    }
    return "Unread" + tag
}

/// ndPendingState: a group's headline pending state —
/// downloading beats waiting beats failed.
func khGroupPendingState(_ states: [String]) -> String? {
    for s in ["downloading", "waiting", "failed"] where states.contains(s) {
        return s
    }
    return nil
}

// MARK: - Downloads parity (web home.js nd* / offline.js)

/// ndIssueLabel: the issue's short label — the entry's issueNum
/// ("#"-prefixed unless it already starts with # or a letter),
/// else the label read from the file name, else the title.
func khNdIssueLabel(issueNum: String, title: String, path: String) -> String {
    let n = issueNum.trimmingCharacters(in: .whitespaces)
    if !n.isEmpty {
        if let f = n.first, f == "#" || f.isLetter { return n }
        return "#" + n
    }
    let l = khIssLabel(path)
    if !l.isEmpty { return l }
    return title.replacingOccurrences(of: #"\.(pdf|cbz|cbr)$"#, with: "",
                                      options: [.regularExpression, .caseInsensitive])
}

/// ndIsSingle: a one-item group shown as the book itself (with its
/// own status button) rather than a series row that opens a detail:
/// complete editions, one-shots, omnibuses, treasuries, series with
/// a single issue, and single volumes.
func khNdIsSingle(itemCount: Int, title: String, series: String,
                  seriesCount: Int?, seriesNi: Int?, seriesNb: Int?) -> Bool {
    if itemCount != 1 { return false }
    let t = title + " " + series
    func has(_ p: String) -> Bool {
        t.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil
    }
    if has("complete edition|one[- ]shot|omnibus|\\btreasury\\b") { return true }
    if let c = seriesCount {
        if (c == 1 || seriesNi == 1) && !((seriesNb ?? 0) > 1) { return true }
    }
    if has("\\bvol(?:ume)?\\.?\\s*\\d") && !has("#\\s*\\d") { return true }
    return false
}

/// The issue menu's download entry, by the issue's offline state
/// (home.js openIssueMenuFor): downloaded → "Remove Download",
/// downloading or waiting → "Cancel Download (N%)", otherwise
/// "Download".
enum KHIssueMenuDownload: Equatable {
    case download
    case remove
    case cancel(pct: Int)

    var label: String {
        switch self {
        case .download: return "Download"
        case .remove: return "Remove Download"
        case .cancel(let pct): return "Cancel Download (\(pct)%)"
        }
    }
}

func khIssueMenuDownload(downloaded: Bool, liveState: String?, pct: Int) -> KHIssueMenuDownload {
    if downloaded { return .remove }
    if liveState == "downloading" || liveState == "waiting" { return .cancel(pct: pct) }
    return .download
}

/// CB-144/CB-145: opening the app with no internet goes straight to
/// Library > Downloads, unless the launch itself targets Search or
/// Continue Reading (the web's launchExempt).
func khOfflineLaunchRoutesToDownloads(offline: Bool, launchExempt: Bool) -> Bool {
    offline && !launchExempt
}

/// Search read checks (home.js ckTag): a series row is read when
/// every owned issue is read (dirDone); an issue row when that
/// issue is read (isDone). Other result kinds never show one.
func khSearchRowIsRead(id: String, seriesDir: String?, issuePath: String?,
                      seriesCount: Int?, reads: [String: KHReadState]) -> Bool {
    if id.hasPrefix("series:"), let d = seriesDir {
        guard let c = seriesCount, c > 0 else { return false }
        return khSeriesDone(dir: d, reads: reads) >= c
    }
    if id.hasPrefix("issue:"), let p = issuePath {
        return reads[p]?.done == true
    }
    return false
}

// MARK: - Card long-press menu contents (home.js openCardMenu)

func khSeriesCardMenuLabels(bookCount: Int) -> [String] {
    ["Open", bookCount > 1 ? "Mark All as Read" : "Mark as Read",
     bookCount > 1 ? "Mark All as Unread" : "Mark as Unread", "Rate"]
}

func khBookCardMenuLabels(inContinue: Bool) -> [String] {
    ["Open", "Mark as Read", "Mark as Unread"] + (inContinue ? ["Remove"] : []) + ["Rate"]
}

func khSeriesMenuConfirmsUnread(bookCount: Int) -> Bool { bookCount > 1 }

/// A follow asks for push alerts only when it turns on.
func khFollowShouldAskPush(wasOn: Bool, isOn: Bool) -> Bool { !wasOn && isOn }

/// The body the web's nativePushPost sends.
func khPushSubBody(token: String, follows: [[String: Any]], creators: [String],
                   chars: [String], locs: [String], series: [String]) -> [String: Any] {
    ["apns": token, "follows": follows, "creators": creators,
     "chars": chars, "locs": locs, "series": series]
}
