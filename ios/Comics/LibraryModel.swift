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
    for ch in name {
        if ch.isLetter {
            let up = String(ch).uppercased()
            return up.count == 1 ? up : String(up.prefix(1))
        }
        if !ch.isWhitespace { return "#" }
    }
    return "#"
}

struct KHAZSection: Equatable {
    var letter: String
    var rows: [KHSeriesLite]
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
        KHAZSection(letter: letter,
                    rows: byKey[letter]!.sorted {
                        $0.n.localizedCaseInsensitiveCompare($1.n) == .orderedAscending
                    })
    }
}

struct KHPublisherGroup: Equatable {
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
    if days == 1 { return "Available \(out.string(from: date)) · Tomorrow" }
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
