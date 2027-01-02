import Foundation

// MARK: - JS-faithful text matching (port of public/home.js)
//
// The web search sheet's matcher, ported function for function so the
// native Search tab returns the same rows in the same order as the web
// sheet (Noah, Dec 29 2026: native Search backed by the SAME data and
// matching as web search). All matching runs on UTF-16 code units,
// exactly like JS String operations (charAt / indexOf / length).

typealias KHUnits = [UInt16]

enum KHU {
    static func units(_ s: String) -> KHUnits { Array(s.utf16) }
    static func string(_ u: KHUnits) -> String { String(utf16CodeUnits: u, count: u.count) }

    /// JS indexOf on code units: is `needle` a substring of `hay`?
    static func contains(_ hay: KHUnits, _ needle: KHUnits) -> Bool {
        if needle.isEmpty { return true }
        guard hay.count >= needle.count else { return false }
        let n = needle.count
        let last = hay.count - n
        var i = 0
        while i <= last {
            if hay[i] == needle[0] {
                var ok = true
                var j = 1
                while j < n {
                    if hay[i + j] != needle[j] { ok = false; break }
                    j += 1
                }
                if ok { return true }
            }
            i += 1
        }
        return false
    }

    static func hasPrefix(_ s: KHUnits, _ p: KHUnits) -> Bool {
        guard s.count >= p.count else { return false }
        for i in 0..<p.count where s[i] != p[i] { return false }
        return true
    }

    /// split(' ') with empty pieces dropped (JS split + filter(Boolean)
    /// on already-normalized text, where runs were collapsed).
    static func splitWords(_ u: KHUnits) -> [KHUnits] {
        var out: [KHUnits] = []
        var cur: KHUnits = []
        for c in u {
            if c == 32 {
                if !cur.isEmpty { out.append(cur); cur = [] }
            } else {
                cur.append(c)
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }
}

/// normQ(x): lowercase, & -> " and ", every run of non-[a-z0-9] -> one
/// space, trimmed.
func khNormQ(_ x: String) -> KHUnits {
    let lowered = x.lowercased().replacingOccurrences(of: "&", with: " and ")
    var out: KHUnits = []
    out.reserveCapacity(lowered.utf16.count)
    var pendingSpace = false
    var started = false
    for u in lowered.utf16 {
        if (u >= 97 && u <= 122) || (u >= 48 && u <= 57) {
            if pendingSpace && started { out.append(32) }
            pendingSpace = false
            started = true
            out.append(u)
        } else {
            pendingSpace = true
        }
    }
    return out
}

func khNormQString(_ x: String) -> String { KHU.string(khNormQ(x)) }

/// spellKey(w): the phonetic fold (CB-137). Sequential global replaces in
/// the web's exact order: ph->f, ck->k, c->k, q->k, x->ks, z->s, collapse
/// doubled letters, ie->i, ei->i, y->i.
func khSpellKey(_ w: KHUnits) -> KHUnits {
    func replaceAll(_ s: KHUnits, _ pat: KHUnits, _ rep: KHUnits) -> KHUnits {
        guard s.count >= pat.count else { return s }
        var out: KHUnits = []
        var i = 0
        while i < s.count {
            if i + pat.count <= s.count {
                var match = true
                for j in 0..<pat.count where s[i + j] != pat[j] { match = false; break }
                if match {
                    out.append(contentsOf: rep)
                    i += pat.count
                    continue
                }
            }
            out.append(s[i])
            i += 1
        }
        return out
    }
    var w = replaceAll(w, [112, 104], [102])        // ph -> f
    w = replaceAll(w, [99, 107], [107])             // ck -> k
    w = w.map { ($0 == 99 || $0 == 113) ? 107 : $0 } // c -> k, q -> k
    var expanded: KHUnits = []
    expanded.reserveCapacity(w.count + 4)
    for u in w {
        if u == 120 { expanded.append(107); expanded.append(115) } // x -> ks
        else if u == 122 { expanded.append(115) }                  // z -> s
        else { expanded.append(u) }
    }
    w = expanded
    var collapsed: KHUnits = []
    for u in w where collapsed.last != u { collapsed.append(u) }
    w = collapsed
    w = replaceAll(w, [105, 101], [105])            // ie -> i
    w = replaceAll(w, [101, 105], [105])            // ei -> i
    w = w.map { $0 == 121 ? 105 : $0 }              // y -> i
    return w
}

/// editDist(a, b, max): Damerau-Levenshtein with transposition and the
/// web's early exits (returns max+1 when the distance provably exceeds).
func khEditDist(_ a: KHUnits, _ b: KHUnits, _ maxD: Int) -> Int {
    if a == b { return 0 }
    if abs(a.count - b.count) > maxD { return maxD + 1 }
    var prev2: [Int]? = nil
    var prev: [Int] = Array(0...b.count)
    var i = 1
    while i <= a.count {
        var cur: [Int] = [i]
        var rowMin = i
        var j = 1
        while j <= b.count {
            let cost = a[i - 1] == b[j - 1] ? 0 : 1
            var v = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
            if let p2 = prev2, i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                v = min(v, p2[j - 2] + 1)
            }
            cur.append(v)
            if v < rowMin { rowMin = v }
            j += 1
        }
        if rowMin > maxD { return maxD + 1 }
        prev2 = prev
        prev = cur
        i += 1
    }
    return prev[b.count]
}

// MARK: - Per-name memoization (CB-155's nameInfo / nameWords)

final class KHNameInfo {
    /// ' ' + normQ(name) + ' '
    let n: KHUnits
    /// n with the spaces stripped.
    let sq: KHUnits
    var wk: [(w: KHUnits, k: KHUnits)]?
    init(name: String) {
        let q = khNormQ(name)
        var n: KHUnits = [32]
        n.append(contentsOf: q)
        n.append(32)
        self.n = n
        self.sq = n.filter { $0 != 32 }
    }
}

final class KHMatcher {
    private var nameCache: [String: KHNameInfo] = [:]
    private var nameCount = 0
    private var fuzzyCache: [String: Int] = [:]
    private var fuzzyCount = 0

    func nameInfo(_ name: String) -> KHNameInfo {
        if let hit = nameCache[name] { return hit }
        let inf = KHNameInfo(name: name)
        if nameCount > 40000 { nameCache.removeAll(); nameCount = 0 }
        nameCache[name] = inf
        nameCount += 1
        return inf
    }

    func nameWords(_ inf: KHNameInfo) -> [(w: KHUnits, k: KHUnits)] {
        if let wk = inf.wk { return wk }
        let wk = KHU.splitWords(inf.n).map { (w: $0, k: khSpellKey($0)) }
        inf.wk = wk
        return wk
    }

    /// fuzzyTermLevel: 0 = exact substring (incl. space-stripped),
    /// 1 = phonetic / edit variant of a whole word, -1 = no match.
    /// Digit terms never fuzz; terms under 4 chars never fuzz.
    func fuzzyTermLevel(_ name: String, _ term: KHUnits) -> Int {
        let inf = nameInfo(name)
        let n = inf.n
        if KHU.contains(n, term) || KHU.contains(inf.sq, term) { return 0 }
        if term.count < 4 || term.contains(where: { $0 >= 48 && $0 <= 57 }) { return -1 }
        let ck = KHU.string(term) + "|" + KHU.string(n)
        if let hit = fuzzyCache[ck] { return hit }
        let maxD = term.count >= 7 ? 2 : term.count >= 5 ? 1 : 0
        let tk = khSpellKey(term)
        let words = nameWords(inf)
        var lvl = -1
        var i = 0
        while i < words.count && lvl < 0 {
            let w = words[i].w
            let wk = words[i].k
            let skip = w.count < 3 || abs(w.count - term.count) > maxD + 1
            if !skip {
                if wk == tk { lvl = 1; break }
                if tk.count >= 4 && wk.count > tk.count && KHU.hasPrefix(wk, tk) { lvl = 1; break }
                if maxD > 0 && khEditDist(w, term, maxD) <= maxD { lvl = 1; break }
                if maxD > 0 && khEditDist(wk, tk, maxD) <= maxD { lvl = 1; break }
                if i + 1 < words.count {
                    let j2 = w + words[i + 1].w
                    if khSpellKey(j2) == tk
                        || (maxD > 0 && abs(j2.count - term.count) <= maxD && khEditDist(j2, term, maxD) <= maxD) {
                        lvl = 1
                        break
                    }
                }
            }
            i += 1
        }
        if fuzzyCount > 20000 { fuzzyCache.removeAll(); fuzzyCount = 0 }
        fuzzyCache[ck] = lvl
        fuzzyCount += 1
        return lvl
    }

    /// searchHit: every term appears in the name (verbatim, space-stripped,
    /// or fuzzy).
    func searchHit(_ name: String, _ terms: [KHUnits]) -> Bool {
        let inf = nameInfo(name)
        for t in terms {
            if !KHU.contains(inf.n, t) && !KHU.contains(inf.sq, t) && fuzzyTermLevel(name, t) < 0 { return false }
        }
        return true
    }

    /// searchExact: every term appears verbatim (or space-stripped).
    func searchExact(_ name: String, _ terms: [KHUnits]) -> Bool {
        let inf = nameInfo(name)
        for t in terms {
            if !KHU.contains(inf.n, t) && !KHU.contains(inf.sq, t) { return false }
        }
        return true
    }

    /// qHit: like searchHit but the space-stripped form does NOT count.
    func qHit(_ name: String, _ terms: [KHUnits]) -> Bool {
        let n = nameInfo(name).n
        for t in terms {
            if !KHU.contains(n, t) && fuzzyTermLevel(name, t) < 0 { return false }
        }
        return true
    }

    /// qExact: every term appears in ' ' + normQ(name) + ' '.
    func qExact(_ name: String, _ terms: [KHUnits]) -> Bool {
        var n: KHUnits = [32]
        n.append(contentsOf: khNormQ(name))
        n.append(32)
        for t in terms {
            if !KHU.contains(n, t) { return false }
        }
        return true
    }

    /// qTier: 0 exact / 1 fuzzy / 2 indirect.
    func qTier(_ name: String, _ terms: [KHUnits]) -> Int {
        qExact(name, terms) ? 0 : qHit(name, terms) ? 1 : 2
    }
}

// MARK: - searchParse

struct KHParsedQuery {
    var textTerms: [KHUnits] = []
    var num: String? = nil
}

private let khNumericTermRegex = try? NSRegularExpression(pattern: #"^\d+(?:\.\d+)?$"#)

/// searchParse: the first purely-numeric token becomes `num`; the alias
/// asm expands to "amazing spider man"; later numeric tokens stay terms.
func khSearchParse(_ text: String) -> KHParsedQuery {
    var out = KHParsedQuery()
    let terms = KHU.splitWords(khNormQ(text))
    for t in terms {
        let ts = KHU.string(t)
        let range = NSRange(ts.startIndex..., in: ts)
        if let re = khNumericTermRegex, re.firstMatch(in: ts, range: range) != nil {
            if out.num == nil { out.num = ts } else { out.textTerms.append(t) }
        } else if ts == "asm" {
            for w in ["amazing", "spider", "man"] { out.textTerms.append(KHU.units(w)) }
        } else {
            out.textTerms.append(t)
        }
    }
    return out
}


// MARK: - Name / path helpers ported from home.js

/// natCmp: localeCompare('en', { numeric: true, sensitivity: 'base' }).
func khNatCmp(_ a: String, _ b: String) -> Int {
    let r = a.compare(b, options: [.numeric, .caseInsensitive, .diacriticInsensitive],
                      range: nil, locale: Locale(identifier: "en_US"))
    switch r {
    case .orderedAscending: return -1
    case .orderedDescending: return 1
    default: return 0
    }
}

func khNatLess(_ a: String, _ b: String) -> Bool { khNatCmp(a, b) < 0 }

/// plain(n): strip a trailing (year...) group and a trailing (Omnibus).
func khPlain(_ n: String) -> String {
    var s = KHRegexes.shared.replace(n, #"\s*\((?:19|20)\d\d[^)]*\)\s*$"#) { _, _ in "" }
    s = KHRegexes.shared.replace(s, #"\s*\(Omnibus\)$"#) { _, _ in "" }
    return s
}


private let khSmallWords: Set<String> = ["a", "an", "and", "as", "at", "but", "by", "for", "from", "in",
                                         "nor", "of", "on", "or", "the", "to", "up", "vs", "via", "with"]

func khCapWord(_ x: String) -> String {
    x.split(separator: "-", omittingEmptySubsequences: false).map { part -> String in
        var p = String(part)
        if let r = p.range(of: #"[A-Za-z]"#, options: .regularExpression) {
            p.replaceSubrange(r, with: p[r].uppercased())
        }
        return p
    }.joined(separator: "-")
}

/// tc(str): the site's title-case helper.
func khTc(_ str: String) -> String {
    let rx = KHRegexes.shared
    let w = str.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    return w.enumerated().map { (i, x) -> String in
        if x.isEmpty { return x }
        let core = rx.replace(x, #"^[^A-Za-z0-9#]+"#, caseInsensitive: false) { _, _ in "" }
        if core.isEmpty { return x }
        if rx.test(#"^(?:[A-Za-z]\.){2,}"#, core, caseInsensitive: false) { return x.uppercased() }
        let tail = String(core.dropFirst())
        if rx.test(#"[A-Z]"#, tail, caseInsensitive: false) || rx.test(#"^[0-9#]"#, core, caseInsensitive: false) { return x }
        let prev = i > 0 ? w[i - 1] : ""
        let prevEnds = rx.test("[:\u{2013}\u{2014}\u{00B7}]$", prev, caseInsensitive: false)
        let smallKey = rx.replace(core.lowercased(), #"[^a-z]+$"#, caseInsensitive: false) { _, _ in "" }
        let lowOk = i > 0 && i < w.count - 1 && !prevEnds && khSmallWords.contains(smallKey)
        return lowOk ? x : khCapWord(x)
    }.joined(separator: " ")
}

/// shortHash(str): the site's two-lane imul hash, base36 — cover URLs key
/// on it, so it must match the JS exactly.
func khShortHash(_ str: String) -> String {
    var h1: UInt32 = 0xdeadbeef
    var h2: UInt32 = 0x41c6ce57
    for ch in str.utf16 {
        let c = UInt32(ch)
        h1 = (h1 ^ c) &* 2654435761
        h2 = (h2 ^ c) &* 1597334677
    }
    h1 = ((h1 ^ (h1 >> 16)) &* 2246822507) ^ ((h2 ^ (h2 >> 13)) &* 3266489909)
    h2 = ((h2 ^ (h2 >> 16)) &* 2246822507) ^ ((h1 ^ (h1 >> 13)) &* 3266489909)
    let value = (UInt64(2097151 & h2) << 32) | UInt64(h1)
    if value == 0 { return "0" }
    let digits: [Character] = Array("0123456789abcdefghijklmnopqrstuvwxyz")
    var v = value
    var out: [Character] = []
    while v > 0 {
        out.append(digits[Int(v % 36)])
        v /= 36
    }
    return String(out.reversed())
}


/// yearOf(s): the first (19xx/20xx year in the series name, else 9999.
func khYearOf(_ name: String) -> Int {
    guard let g = KHRegexes.shared.groups(#"\(((?:19|20)\d\d)"#, name), let y = g[1] else { return 9999 }
    return Int(y) ?? 9999
}

/// nk(n): lowercase, strip a leading "the", & -> and, drop non-[a-z0-9].
func khNk(_ n: String) -> String {
    let rx = KHRegexes.shared
    var s = n.lowercased()
    s = rx.replace(s, #"^the\s+"#, caseInsensitive: false) { _, _ in "" }
    s = s.replacingOccurrences(of: "&", with: "and")
    s = rx.replace(s, #"[^a-z0-9]"#, caseInsensitive: false) { _, _ in "" }
    return s
}

/// issNum(n): strip leading zeros that precede a digit.
func khIssNum(_ n: String) -> String {
    KHRegexes.shared.replace(n, #"^0+(?=\d)"#, caseInsensitive: false) { _, _ in "" }
}

/// fmtDate(iso): "Jan 5, 2026" (en-US, UTC), or nil when unparseable.
private let khISODateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM-dd"
    return f
}()
private let khDisplayDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "MMM d, yyyy"
    return f
}()

func khFmtDate(_ iso: String) -> String? {
    guard let d = khISODateFormatter.date(from: iso) else { return nil }
    return khDisplayDateFormatter.string(from: d)
}

// MARK: - Search filters / rows / sections

struct KHSearchFilters: Equatable {
    var type: String = "all"   // all | comics | mags
    var pub: String = ""
    var one: Bool = false
    // Build 27: Noah asked for the web's "Not Started" facet in the
    // native filter sheet after all — searchSeriesOk has the clause
    // now, fed by the store's /api/reads set (see startedDirs()).
    var unread: Bool = false
    var isDefault: Bool { type == "all" && pub.isEmpty && !one && !unread }
}

struct KHSearchRow: Identifiable {
    var id: String
    var spec: [String: Any]     // the __khNativeOpen spec for this result
    var title: String
    var subtitle: String
    var covers: [String]        // up to 3 cover URLs (the web's fan art)
    var issuePath: String?      // issue rows only (offline-reader check)
}

struct KHSearchSection {
    var title: String
    var count: Int
    var rows: [KHSearchRow]
}

struct KHSearchOutput {
    var sections: [KHSearchSection] = []
    var seriesCountHeader: String? = nil   // fallback layout's "N series"
    var isEmpty: Bool { sections.allSatisfy { $0.rows.isEmpty } }
}

struct KHCreatorInfo {
    var dirs: [String] = []        // distinct series dirs, first-seen order
    var dirSet: Set<String> = []
    var cv: [String] = []          // cover-art file paths
    var cs: Set<String> = []
    var wr = 0
    var ar = 0
    var wd: Set<String> = []
    var ad: Set<String> = []
    var n: Int { dirs.count }
}

struct KHEventState {
    var paths: [String?]
    var own: [String]
}

struct KHRoleGroups {
    var w: [KHSearchRow] = []
    var a: [KHSearchRow] = []
    var o: [KHSearchRow] = []
    var names: Set<String> = []
    var qw = 9
    var qa = 9
    var qo = 9
}

struct KHGroups {
    var ex: [KHSearchRow] = []
    var ord: [KHSearchRow] = []
    var ch: [KHSearchRow] = []
    var cr: [KHSearchRow] = []
    var lo: [KHSearchRow] = []
    var qEx = 9
    var qOrd = 9
    var qCh = 9
    var qCr = 9
    var qLo = 9
}

// MARK: - The engine (run() and its builders, ported from home.js)

final class KHSearchEngine {
    let store: NativeSearchStore
    let matcher = KHMatcher()

    private var creatorCache: [String: KHCreatorInfo]? = nil
    private var creatorCacheGen = -1
    private var canonMapCache: [String: String]? = nil
    private var rxPubMap: [String: String]? = nil
    private var rxPubGen = -1
    private var iixCache: [String: [KHIIXEntry]]? = nil
    private var iixCacheGen = -1
    private var issLC: [String: KHIssueMeta]? = nil
    private var issPN: [String: KHIssueMeta]? = nil
    private var issMapsGen = -1
    private var eventStateCache: [String: KHEventState] = [:]
    private var eventStateGen = -1

    init(store: NativeSearchStore) { self.store = store }

    private static let dcNames: Set<String> = ["Batman", "Superman", "Wonder Woman", "Green Lantern", "Supergirl",
                                               "Robin", "Batgirl", "Blackest Night", "Final Crisis", "Infinite Crisis",
                                               "Flashpoint", "Dark Nights: Metal", "Knightfall", "No Man's Land",
                                               "Death of Superman", "Absolute Universe", "gotham", "metropolis",
                                               "themyscira", "arkham"]
    private static let anyNames: Set<String> = ["Star Trek", "Archie", "Scrooge McDuck", "Donald Duck", "Mickey Mouse",
                                                "James Bond", "Hellboy & Dark Horse Horror", "Teenage Mutant Ninja Turtles",
                                                "atlantis", "space", "past", "future", "alternate", "multiverse", "mystic",
                                                "smalltown", "war", "postapoc", "southgoth", "riverdale", "greendale", "vought"]
    private static let creatorAlias: [String: String] = [
        "philip j. noto": "Phil Noto",
        "michael mckone": "Mike McKone",
        "mike mckone": "Mike McKone",
        "gabriele dell'otto": "Gabriele Dell'Otto",
        "mike deodato": "Mike Deodato Jr."
    ]
    private static let canonNames: [String] = ["Jed MacKay", "Andrea Di Vito", "Mike McKone", "Kelly Sue DeConnick",
                                               "J. Michael Straczynski", "Brian Michael Bendis", "Jonathan Hickman",
                                               "Ryan Stegman", "G. Willow Wilson", "Greg Land", "Dan Slott", "Gerry Duggan",
                                               "Al Ewing", "Ed McGuinness", "Skottie Young", "Mark Bagley", "Humberto Ramos",
                                               "Ron Lim", "Esad Ribic", "Salvador Larroca", "Marco Checchetto", "Steve McNiven",
                                               "Mike Mignola", "Mike Deodato Jr.", "Alex Maleev", "Terry Dodson", "Rachel Dodson",
                                               "R.B. Silva", "Pepe Larraz", "Kev Walker", "Jim Cheung", "John Romita Jr.",
                                               "John Romita", "Todd McFarlane", "Peter David", "Chris Claremont", "Walt Simonson",
                                               "Jason Aaron", "Donny Cates", "Ta-Nehisi Coates"]
    private static let nameParticles: [String: String] = ["di": "Di", "de": "de", "da": "da", "del": "del",
                                                          "van": "van", "von": "von", "der": "der", "la": "La", "le": "Le"]

    private var rx: KHRegexes { KHRegexes.shared }

    // MARK: Filters

    func searchSeriesOk(_ s: KHSeriesRow, _ f: KHSearchFilters) -> Bool {
        if f.type == "comics" && s.m { return false }
        if f.type == "mags" && !s.m { return false }
        if !f.pub.isEmpty && s.p != f.pub { return false }
        if f.one && !s.one { return false }
        if f.unread && startedDirs().contains(s.d) { return false }
        return true
    }

    private var startedDirsCache: Set<String>? = nil
    private var startedDirsGen = -1

    /// The series directories with at least one finished book, from
    /// the store's /api/reads set — the Not Started filter's data.
    /// (Issue files live directly in their series directory, so a
    /// read book's directory is its series' directory.) Cached per
    /// data generation like the engine's other indexes.
    func startedDirs() -> Set<String> {
        if let c = startedDirsCache, startedDirsGen == store.generation { return c }
        let dirs = Set(store.readsDone.map { khDirOf($0) })
        startedDirsCache = dirs
        startedDirsGen = store.generation
        return dirs
    }

    /// The filter sheet's publisher list: counts over S.series with the
    /// Magazines pseudo-publisher excluded, top 10 by count.
    func topPublishers() -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for s in store.series where s.p != "Magazines" {
            if counts[s.p] == nil { order.append(s.p) }
            counts[s.p, default: 0] += 1
        }
        let sorted = order.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }
        return sorted.prefix(10).map { (name: $0, count: counts[$0] ?? 0) }
    }

    // MARK: Cover fans

    private func plainCover(_ k: String, _ v: String?) -> String? {
        guard let v else { return nil }
        return khSiteOrigin + "/api/cover?k=" + k + "&v=" + v
    }

    /// fan(list): the first 3 series with a cover, plain /api/cover URLs.
    func fan(_ list: [KHSeriesRow]) -> [String] {
        var out: [String] = []
        for s in list {
            if out.count >= 3 { break }
            if store.covers[s.k] != nil || s.v != nil {
                if let u = plainCover(s.k, store.covers[s.k] ?? s.v) { out.append(u) }
            }
        }
        return out
    }

    /// pathFan(paths): covers for up to 3 distinct directories.
    func pathFan(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for p in paths {
            if out.count >= 3 { break }
            let d = khDirOf(p)
            if seen.contains(d) { continue }
            if let c = store.coverURL(path: p) {
                seen.insert(d)
                out.append(c)
            }
        }
        return out
    }

    // MARK: Row builders

    func countText(_ s: KHSeriesRow) -> String {
        if s.m { return "\(s.c) \(s.c == 1 ? "issue" : "issues")" }
        var parts: [String] = []
        if let nb = s.nb { parts.append("\(nb) \(nb == 1 ? "book" : "books")") }
        if let ni = s.ni { parts.append("\(ni) \(ni == 1 ? "issue" : "issues")") }
        return parts.isEmpty ? "\(s.c) \(s.c == 1 ? "issue" : "issues")" : parts.joined(separator: " · ")
    }

    func nIssues(_ n: Int) -> String { "\(n) \(n == 1 ? "issue" : "issues")" }
    func nBooks(_ n: Int) -> String { "\(n) \(n == 1 ? "book" : "books")" }

    func seriesRow(_ s: KHSeriesRow) -> KHSearchRow {
        let cover = store.cardCoverURL(k: s.k, v: store.covers[s.k] ?? s.v)
        return KHSearchRow(id: "series:" + s.d,
                           spec: ["kind": "series", "dir": s.d],
                           title: s.n,
                           subtitle: s.p + " · " + countText(s),
                           covers: cover.map { [$0] } ?? [],
                           issuePath: nil)
    }

    func issueRow(_ path: String) -> KHSearchRow {
        let dir = khDirOf(path)
        let s = store.byDir[dir]
        let rel = path.hasPrefix(khComicsRoot) ? String(path.dropFirst(khComicsRoot.count)) : path
        var sub = s?.p ?? ""
        if let d = issEntry(rel, path)?.date, let f = khFmtDate(d) { sub += " · " + f }
        let cover = store.savedCoverURL(path: path) ?? store.coverURL(path: path)
        return KHSearchRow(id: "issue:" + path,
                           spec: ["kind": "issue", "path": path],
                           title: khBookName(path),
                           subtitle: sub,
                           covers: cover.map { [$0] } ?? [],
                           issuePath: path)
    }

    // MARK: issEntry (issues.json lookup with the web's fallbacks)

    private func mergeMeta(_ base: KHIssueMeta, _ over: KHIssueMeta) -> KHIssueMeta {
        KHIssueMeta(date: over.date ?? base.date, w: over.w ?? base.w, a: over.a ?? base.a,
                    cover: over.cover ?? base.cover, fieldCount: over.fieldCount)
    }

    private func issPunct(_ k: String) -> String {
        var s = k.lowercased()
        s = s.replacingOccurrences(of: "\u{2026}", with: "...")
        s = s.replacingOccurrences(of: "&", with: " and ")
        s = rx.replace(s, #"[^a-z0-9#./]+"#, caseInsensitive: false) { _, _ in "" }
        return s
    }

    private func buildIssMapsIfNeeded() {
        guard let iss = store.iss else { return }
        if issMapsGen == store.generation && issLC != nil { return }
        var lc: [String: KHIssueMeta] = [:]
        for (k, e) in iss {
            let l = k.lowercased()
            if let prev = lc[l] { lc[l] = mergeMeta(e, prev) } else { lc[l] = e }
        }
        var pn: [String: KHIssueMeta] = [:]
        for (k, e) in iss {
            let n = issPunct(k)
            if let prev = pn[n] {
                let a = e.fieldCount >= prev.fieldCount ? e : prev
                let b = e.fieldCount >= prev.fieldCount ? prev : e
                pn[n] = mergeMeta(b, a)
            } else {
                pn[n] = e
            }
        }
        issLC = lc
        issPN = pn
        issMapsGen = store.generation
    }

    func issEntry(_ rel: String, _ path: String?) -> KHIssueMeta? {
        guard let iss = store.iss else { return nil }
        buildIssMapsIfNeeded()
        let e = iss[rel] ?? (path != nil ? iss[path!] : nil)
        let c = issLC?[rel.lowercased()] ?? (path != nil ? issLC?[path!.lowercased()] : nil)
        if let e, let c { return mergeMeta(c, e) }
        if let hit = e ?? c { return hit }
        return issPN?[issPunct(rel)] ?? (path != nil ? issPN?[issPunct(path!)] : nil)
    }

    // MARK: Events (buildIIX / evPartPath / evState / evLead)

    private static let evAlias: [String: [String]] = [
        "amazingspidermanvenomdeathspiralbodycount": ["amazingspidermanvenomdeathspiralaftermath"]
    ]

    private func buildIIX() -> [String: [KHIIXEntry]] {
        if let c = iixCache, iixCacheGen == store.generation { return c }
        var map: [String: [KHIIXEntry]] = [:]
        if let raw = store.iixRaw {
            for (rel, files) in raw where rel.hasPrefix("Marvel/") {
                let name = rel.split(separator: "/").last.map(String.init) ?? rel
                var year = 0
                if let g = rx.groups(#"\((\d{4})"#, name), let ys = g[1] { year = Int(ys) ?? 0 }
                var entry = KHIIXEntry(d: khComicsRoot + rel, y: year, n: [:])
                for f in files {
                    if let g = rx.groups(#"#\s*([0-9]+(?:\.[0-9A-Za-z]+)?[A-Za-z]?)\b[^/]*\.(pdf|cbz|cbr)$"#, f),
                       let numRaw = g[1] {
                        let key = khIssNum(numRaw)
                        if entry.n[key] == nil { entry.n[key] = f }
                    }
                }
                let plainName = khPlain(name)
                map[khNk(plainName), default: []].append(entry)
                let wordsKey = "~" + khNormQString(plainName).split(separator: " ").map(String.init).sorted().joined(separator: " ")
                map[wordsKey, default: []].append(entry)
            }
        }
        iixCache = map
        iixCacheGen = store.generation
        return map
    }

    func evPartPath(_ it: KHEventPart) -> String? {
        if let rel = it.explicit {
            let dir = khDirOf(rel)
            let file = rel.split(separator: "/").last.map(String.init) ?? ""
            if let files = store.iixRaw?[dir], files.contains(file) {
                return khComicsRoot + rel
            }
            return nil
        }
        let iix = buildIIX()
        let n = khIssNum(it.issue)
        var keys = [it.key] + (Self.evAlias[it.key] ?? [])
        let cleaned = rx.replace(it.label, #"#[^#]*$"#, caseInsensitive: false) { _, _ in "" }
        keys.append("~" + khNormQString(cleaned).split(separator: " ").map(String.init).sorted().joined(separator: " "))
        for key in keys {
            var c = iix[key] ?? []
            if it.volYear != 0 {
                c = c.filter { $0.y == it.volYear }
            } else {
                c = c.filter { $0.y == 0 || it.year == 0 || $0.y <= it.year }.sorted { $0.y > $1.y }
            }
            for e in c {
                if let f = e.n[n] { return e.d + "/" + f }
            }
        }
        return nil
    }

    func evState(_ ev: KHEvent) -> KHEventState {
        if eventStateGen != store.generation {
            eventStateCache = [:]
            eventStateGen = store.generation
        }
        if let hit = eventStateCache[ev.id] { return hit }
        let paths = ev.o.map { evPartPath($0) }
        let st = KHEventState(paths: paths, own: paths.compactMap { $0 })
        eventStateCache[ev.id] = st
        return st
    }

    func evVisible(_ ev: KHEvent) -> Bool {
        // !IIX || !IIXOK on the web: events show until the issues index
        // has loaded and proven them empty.
        if store.iixRaw == nil { return true }
        return !evState(ev).own.isEmpty
    }

    func evName(_ ev: KHEvent) -> String { ev.sn ?? ev.n }

    func evYears(_ ev: KHEvent) -> String {
        guard let y0 = ev.y.first else { return "" }
        let y1 = ev.y.count > 1 ? ev.y[1] : y0
        return y0 == y1 ? "\(y0)" : "\(y0)\u{2013}\(y1)"
    }

    func evCount(_ ev: KHEvent) -> String {
        let n = evState(ev).own.count
        return "\(n) \(n == 1 ? "Issue" : "Issues")"
    }

    func evLead(_ ev: KHEvent) -> [String] {
        let st = evState(ev)
        let k = khNk(ev.n)
        var best = -1
        for (i, it) in ev.o.enumerated() {
            if best >= 0 { break }
            guard st.paths[i] != nil, it.kind == "c", khIssNum(it.issue) == "1" else { continue }
            if it.key == k || k.hasPrefix(it.key) || it.key.hasPrefix(k) { best = i }
        }
        if best < 0 {
            for (i, it) in ev.o.enumerated() {
                if best >= 0 { break }
                if st.paths[i] != nil, it.kind == "c", khIssNum(it.issue) == "1" { best = i }
            }
        }
        if best < 0 {
            for (i, it) in ev.o.enumerated() {
                if best >= 0 { break }
                if st.paths[i] != nil, it.kind == "c" { best = i }
            }
        }
        if best < 0 { return st.own }
        let lead = st.paths[best]!
        let leadDir = khDirOf(lead)
        return [lead]
            + st.own.filter { $0 != lead && khDirOf($0) != leadDir }
            + st.own.filter { $0 != lead && khDirOf($0) == leadDir }
    }

    /// Keep the lead issue when it has art; otherwise choose the first
    /// owned issue that has a cover.
    func evCoverPath(_ ev: KHEvent) -> String? {
        func hasArt(_ p: String) -> Bool {
            store.coverCardURL(path: p) != nil || store.coverURL(path: p) != nil
        }
        let lead = evLead(ev).first
        if let lead, hasArt(lead) { return lead }
        return evState(ev).own.first(where: hasArt) ?? lead
    }
}

extension KHSearchEngine {
    // MARK: Publisher-bound pattern matching (matchAll / rxPub / strictRe)


    func rxPub(_ pattern: String) -> String {
        if rxPubMap == nil || rxPubGen != store.generation {
            var map: [String: String] = [:]
            for e in store.kdChars + store.kdEvents + store.r9New where map[e.rx] == nil {
                map[e.rx] = Self.anyNames.contains(e.name) ? "" : Self.dcNames.contains(e.name) ? "DC" : "Marvel"
            }
            for l in store.r9Locations where map[l.rx] == nil {
                map[l.rx] = Self.anyNames.contains(l.id) ? "" : Self.dcNames.contains(l.id) ? "DC" : "Marvel"
            }
            rxPubMap = map
            rxPubGen = store.generation
        }
        return rxPubMap?[pattern] ?? ""
    }

    private func rxName(_ pattern: String) -> String {
        for e in store.kdChars + store.kdEvents where e.rx == pattern { return e.name }
        return ""
    }

    private func pubOk(_ s: KHSeriesRow, _ pub: String, _ sw: Bool) -> Bool {
        if pub.isEmpty || sw { return true }
        let cross = rx.test(#"marvel\s*[-&\/]\s*dc|dc\s*[-&\/]\s*marvel|dc versus marvel|marvel versus dc|amalgam"#, s.n)
        return (s.p == pub || (cross && (pub == "DC" || pub == "Marvel")))
            && (pub != "Marvel" || sw || !rx.test(#"^star wars\b"#, s.n))
    }

    private func strictPredicate(_ pattern: String) -> (KHSeriesRow) -> Bool {
        let pub = rxPub(pattern)
        guard let re = rx.re(pattern) else { return { _ in false } }
        let storm = #"eye of the storm|rising storm|perfect storm|storm ?breakers"#
        let name = rxName(pattern)
        let ex = (name == "Storm" || name == "X-Men") ? rx.re(storm) : nil
        let sw = rx.test(#"star wars"#, pattern)
        return { s in
            if re.firstMatch(in: s.n, range: NSRange(s.n.startIndex..., in: s.n)) == nil { return false }
            if let ex, ex.firstMatch(in: s.n, range: NSRange(s.n.startIndex..., in: s.n)) != nil { return false }
            return self.pubOk(s, pub, sw)
        }
    }

    func matchAll(_ pattern: String) -> [KHSeriesRow] {
        if rxPub(pattern).isEmpty {
            guard let re = rx.re(pattern) else { return [] }
            return store.series.filter {
                !$0.m && re.firstMatch(in: $0.n, range: NSRange($0.n.startIndex..., in: $0.n)) != nil
            }
        }
        let pred = strictPredicate(pattern)
        return store.series.filter { !$0.m && pred($0) }
    }

    func locSeries(_ l: KHLocation) -> [KHSeriesRow] {
        if !rxPub(l.rx).isEmpty { return matchAll(l.rx) }
        guard let re = rx.re(l.rx) else { return [] }
        return store.series.filter { s in
            if s.m { return false }
            let p = khPlain(s.n)
            return re.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)) != nil
        }
    }

    // MARK: Creators (splitNames / fixName / creatorIndex)


    /// canon(): the web's canonical-name map — the hardcoded
    /// list, KD creators, and the notes.json creator names
    /// (KN.cr), folded in exactly as home.js canon() does. The
    /// store loads notes.json with the rest of the Explore data,
    /// so the v1 compromise noted in the Dec 30 audit is closed.
    func canonMap() -> [String: String] {
        if let c = canonMapCache { return c }
        var m: [String: String] = [:]
        for n in Self.canonNames { m[n.lowercased()] = n }
        for c in store.kdCreators { m[c.name.lowercased()] = c.name }
        for n in store.notesCr.keys { m[n.lowercased()] = n }
        canonMapCache = m
        return m
    }

    func fixName(_ input: String) -> String {
        let n = input.trimmingCharacters(in: .whitespaces)
        let k = rx.replace(n.lowercased(), #"\s+"#, caseInsensitive: false) { _, _ in " " }
        if let a = Self.creatorAlias[k] { return a }
        if let c = canonMap()[k] { return c }
        let ws = n.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        let allCaps = ws.count > 1 && n == n.uppercased() && rx.test(#"[A-Z]"#, n, caseInsensitive: false)
        return ws.enumerated().map { (i, w) -> String in
            let lw = w.lowercased()
            if let pv = Self.nameParticles[lw], w == w.uppercased(), ws.count > 1 { return pv }
            if rx.test(#"^[A-Za-z]{1,2}'[A-Za-z]{2,}$"#, w, caseInsensitive: false),
               w == w.uppercased() || w == (w.first.map { String($0).uppercased() } ?? "") + w.dropFirst().lowercased() {
                return w.split(separator: "'", omittingEmptySubsequences: false)
                    .map { part -> String in
                        if part.isEmpty { return "" }
                        return part.prefix(1).uppercased() + part.dropFirst().lowercased()
                    }
                    .joined(separator: "'")
            }
            if rx.test(#"^[A-Z]{2,}$"#, w, caseInsensitive: false),
               allCaps || (i == ws.count - 1 && ws.count > 1 && i > 0) {
                return (w.first.map(String.init) ?? "") + w.dropFirst().lowercased()
            }
            if let g = rx.groups(#"^Mc([a-z])([a-z]+)"#, w, caseInsensitive: false), let a = g[1], let b = g[2] {
                return "Mc" + a.uppercased() + b
            }
            if let g = rx.groups(#"^O'([a-z])([a-z]+)"#, w, caseInsensitive: false), let a = g[1], let b = g[2] {
                return "O'" + a.uppercased() + b
            }
            return w
        }.joined(separator: " ")
    }

    func splitNames(_ t: String?) -> [String] {
        guard let t else { return [] }
        return rx.split(t, #"\s*(?:,|&|\band\b)\s*"#)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.utf16.count > 2 }
            .map { fixName($0) }
    }

    func creatorIndex() -> [String: KHCreatorInfo] {
        if let c = creatorCache, creatorCacheGen == store.generation { return c }
        canonMapCache = nil
        var m: [String: KHCreatorInfo] = [:]
        if let iss = store.iss {
            for (k, e) in iss {
                let full = khFullPath(k)
                let d = khDirOf(full)
                if store.byDir[d] == nil { continue }
                for n in splitNames(e.w) + splitNames(e.a) {
                    var x = m[n] ?? KHCreatorInfo()
                    if !x.dirSet.contains(d) { x.dirSet.insert(d); x.dirs.append(d) }
                    m[n] = x
                }
                for n in splitNames(e.w) {
                    if var x = m[n] { x.wr += 1; x.wd.insert(d); m[n] = x }
                }
                for n in splitNames(e.a) {
                    if var x = m[n] { x.ar += 1; x.ad.insert(d); m[n] = x }
                }
                for n in splitNames(e.cover) {
                    var x = m[n] ?? KHCreatorInfo()
                    if !x.dirSet.contains(d) { x.dirSet.insert(d); x.dirs.append(d) }
                    x.cv.append(full)
                    x.cs.insert(d)
                    m[n] = x
                }
            }
        }
        m = m.filter { $0.value.n >= 2 }
        creatorCache = m
        creatorCacheGen = store.generation
        return m
    }

    func artistName(_ n: String) -> String {
        if rx.test(#"[A-Z]"#, n, caseInsensitive: false) && n == n.uppercased() {
            return khTc(n.lowercased())
        }
        return n
    }

    /// creatorRoleGroups: Writers / Artists / Other Creators from the
    /// issues.json credits index, capped at 24 per group like the web.
    func creatorRoleGroups(_ text: String) -> KHRoleGroups {
        var out = KHRoleGroups()
        let terms = KHU.splitWords(khNormQ(text))
        if terms.isEmpty || store.iss == nil { return out }
        let cx = creatorIndex()
        let keys = cx.keys.filter { matcher.qHit($0, terms) }.sorted { (a, b) in
            let xa = cx[a]!, xb = cx[b]!
            if xa.cv.count != xb.cv.count { return xa.cv.count > xb.cv.count }
            if xa.n != xb.n { return xa.n > xb.n }
            return a < b
        }
        for n in keys {
            let x = cx[n]!
            let nm = artistName(n)
            let ps = x.cv.sorted { khNatLess($0, $1) }
            let list = x.dirs.compactMap { store.byDir[$0] }
            let wrote = x.wr > 0
            let drew = x.ar > 0 || !ps.isEmpty
            var row: KHSearchRow? = nil
            if !ps.isEmpty && !wrote {
                row = KHSearchRow(id: "creatorAny:" + n,
                                  spec: ["kind": "creatorAny", "name": n],
                                  title: nm,
                                  subtitle: "\(ps.count) \(ps.count == 1 ? "Cover" : "Covers") · \(x.cs.count) Series",
                                  covers: pathFan(Array(ps.prefix(3))),
                                  issuePath: nil)
            } else if !list.isEmpty {
                row = KHSearchRow(id: "creatorAny:" + n,
                                  spec: ["kind": "creatorAny", "name": n],
                                  title: nm,
                                  subtitle: "\(list.count) Series",
                                  covers: fan(list),
                                  issuePath: nil)
            }
            guard let row else { continue }
            out.names.insert(n.lowercased())
            let tier = matcher.qTier(n, terms)
            if wrote { out.w.append(row); out.qw = min(out.qw, tier) }
            if drew { out.a.append(row); out.qa = min(out.qa, tier) }
            if !wrote && !drew { out.o.append(row); out.qo = min(out.qo, tier) }
        }
        out.w = Array(out.w.prefix(24))
        out.a = Array(out.a.prefix(24))
        out.o = Array(out.o.prefix(24))
        return out
    }

    // MARK: Reading orders

    func isDone(_ path: String) -> Bool { store.readsDone.contains(path) }

    func pathFmt(_ p: String) -> String {
        let last = p.split(separator: "/").last.map(String.init) ?? p
        return rx.test(#"#\s*\d"#, last, caseInsensitive: false) ? "i" : "b"
    }

    func nBooksOrIssues(_ paths: [String]) -> String {
        let i = paths.filter { pathFmt($0) == "i" }.count
        let b = paths.count - i
        if i > 0 && b > 0 { return nBooks(b) + " · " + nIssues(i) }
        return i > 0 ? nIssues(i) : nBooks(b)
    }

    func ordCount(_ g: KHOrderGroup, _ own: [String]) -> String {
        let rd = own.filter { isDone(khFullPath($0)) }.count
        if rd > 0 { return "\(rd) of \(own.count) read" }
        if let of = g.of, of > own.count {
            let x = nBooksOrIssues(own)
            let word = (rx.test(#"^1 book$"#, x, caseInsensitive: false)
                || (rx.test(#"books$"#, x, caseInsensitive: false) && !rx.test(#"issue"#, x))) ? "Books" : "Issues"
            return "\(own.count) of \(of) \(word)"
        }
        return nBooksOrIssues(own)
    }

    func ordOwned(_ g: KHOrderGroup) -> [String] {
        g.p.filter { store.byDir[khDirOf(khFullPath($0))] != nil }
    }

    // MARK: searchGroups (events / orders / characters / creators / locations)

    func charCovers(_ name: String, _ m: [KHSeriesRow]) -> [String] {
        if let img = store.charImages[name] { return [img] }
        for s in m.sorted(by: { khNatLess($0.n, $1.n) }) {
            if let f = s.f, let u = store.coverCardURL(path: f) { return [u] }
        }
        return []
    }

    func searchGroups(_ text: String) -> KHGroups? {
        let terms = KHU.splitWords(khNormQ(text))
        if terms.isEmpty { return nil }
        var out = KHGroups()
        let qn = khNormQ(text)

        // Event-owned path sets, for reading-order superset suppression.
        struct EvDup { var n: String; var set: Set<String>; var total: Int }
        var evDup: [EvDup] = []
        for ev in store.events {
            if !evVisible(ev) { continue }
            let st = evState(ev)
            let nm = evName(ev)
            if matcher.qHit(ev.n + " " + nm + " " + ev.b.joined(separator: " ") + " " + (ev.app ?? ""), terms) {
                evDup.append(EvDup(n: khNormQString(ev.n),
                                   set: Set(st.own.map { khNormQString($0) }),
                                   total: ev.o.count))
            }
        }

        var seen: [String: Bool] = [:]
        // Reading orders (skip "Everything Else", owned only, event
        // supersets suppressed, ordKey dedupe keeps the larger tile).
        var ordTiles: [(idx: Int, key: String, own: Int, tier: Int)] = []
        var ordRows: [Int: KHSearchRow] = [:]
        for (i, g) in store.orders.enumerated() {
            if rx.test(#"^everything else"#, g.n) { continue }
            let own = ordOwned(g)
            if own.isEmpty || !matcher.qHit(g.n, terms) { continue }
            let gn = khNormQString(g.n)
            var sup = false
            for d in evDup {
                if d.set.count >= 3 && d.set.count < d.total && d.n.contains(gn)
                    && own.allSatisfy({ d.set.contains(khNormQString(khFullPath($0))) }) {
                    sup = true
                    break
                }
            }
            if sup { continue }
            seen[gn] = true
            let tier = matcher.qTier(g.n, terms)
            out.qOrd = min(out.qOrd, tier)
            let key = rx.replace(g.n.lowercased().replacingOccurrences(of: "\u{2026}", with: "..."),
                                 #"[^a-z0-9]"#, caseInsensitive: false) { _, _ in "" }
            ordTiles.append((idx: i, key: key, own: own.count, tier: tier))
            ordRows[i] = KHSearchRow(id: "order:\(i)",
                                     spec: ["kind": "order", "index": i],
                                     title: g.n,
                                     subtitle: ordCount(g, own),
                                     covers: pathFan(own.map { khFullPath($0) }),
                                     issuePath: nil)
        }
        var bestByKey: [String: Int] = [:]
        var finalOrd: [(idx: Int, own: Int)] = []
        for t in ordTiles {
            if let pos = bestByKey[t.key] {
                // The bigger tile takes the slot; the slot's tier (used
                // only via qOrd, already min'd above) stays the first's.
                if t.own > finalOrd[pos].own {
                    finalOrd[pos] = (idx: t.idx, own: t.own)
                }
            } else {
                bestByKey[t.key] = finalOrd.count
                finalOrd.append((idx: t.idx, own: t.own))
            }
        }
        for f in finalOrd {
            if let row = ordRows[f.idx] { out.ord.append(row) }
        }

        // KD topic shelves, then EVD events (exact-name matches first).
        var ex: [(row: KHSearchRow, tier: Int)] = []
        var ordg: [(row: KHSearchRow, tier: Int)] = []
        for e in store.kdEvents {
            let gn = khNormQString(e.name)
            if seen[gn] != nil || !matcher.qHit(e.name, terms) { continue }
            let m = matchAll(e.rx)
            if m.isEmpty { continue }
            let row = KHSearchRow(id: "topic:" + e.name,
                                  spec: ["kind": "topic", "name": e.name, "rx": e.rx],
                                  title: e.name,
                                  subtitle: "\(m.count) series",
                                  covers: fan(m),
                                  issuePath: nil)
            let tier = matcher.qTier(e.name, terms)
            if khNormQ(e.name) == qn { ex.append((row, tier)) } else { ordg.append((row, tier)) }
        }
        for ev in store.events {
            if !evVisible(ev) { continue }
            let nm = evName(ev)
            if seen[khNormQString(nm)] != nil { continue }
            if !matcher.qHit(ev.n, terms) && !matcher.qHit(nm, terms) { continue }
            let tier = min(matcher.qTier(ev.n, terms), matcher.qTier(nm, terms))
            let row = KHSearchRow(id: "event:" + ev.id,
                                  spec: ["kind": "event", "id": ev.id],
                                  title: nm,
                                  subtitle: evYears(ev) + " · " + evCount(ev),
                                  covers: pathFan(evLead(ev)),
                                  issuePath: nil)
            if khNormQ(nm) == qn || khNormQ(ev.app ?? "") == qn {
                ex.insert((row, tier), at: 0)
            } else {
                ordg.append((row, tier))
            }
        }
        for (row, tier) in ex + ordg {
            out.ex.append(row)
            out.qEx = min(out.qEx, tier)
        }

        // Characters.
        for c in store.kdChars {
            if !matcher.qHit(c.name, terms) { continue }
            let m = matchAll(c.rx)
            if m.isEmpty { continue }
            out.ch.append(KHSearchRow(id: "char:" + c.name,
                                      spec: ["kind": "char", "name": c.name, "rx": c.rx],
                                      title: c.name,
                                      subtitle: "\(m.count) series",
                                      covers: charCovers(c.name, m),
                                      issuePath: nil))
            out.qCh = min(out.qCh, matcher.qTier(c.name, terms))
        }

        // KD creators (suppressed later when a role group covers them).
        let pitchById: [String: KHPitchRef] = Dictionary(store.kdPitches.map { ($0.id, $0) },
                                                         uniquingKeysWith: { a, _ in a })
        for c in store.kdCreators {
            if !matcher.qHit(c.name, terms) { continue }
            var ss: [KHSeriesRow] = []
            var seenDirs = Set<String>()
            for id in c.ids {
                if let p = pitchById[id], let dir = p.dir, let s = store.byDir[dir], !seenDirs.contains(dir) {
                    seenDirs.insert(dir)
                    ss.append(s)
                }
            }
            if ss.isEmpty { continue }
            out.cr.append(KHSearchRow(id: "creator:" + c.name,
                                      spec: ["kind": "creator", "name": c.name],
                                      title: c.name,
                                      subtitle: "\(ss.count) series",
                                      covers: fan(ss),
                                      issuePath: nil))
            out.qCr = min(out.qCr, matcher.qTier(c.name, terms))
        }

        // Locations.
        for l in store.r9Locations {
            if !matcher.qHit(l.n + " " + l.g, terms) { continue }
            let m = locSeries(l)
            if m.isEmpty { continue }
            out.lo.append(KHSearchRow(id: "loc:" + l.id,
                                      spec: ["kind": "loc", "id": l.id],
                                      title: l.n,
                                      subtitle: "\(m.count) series",
                                      covers: fan(m),
                                      issuePath: nil))
            out.qLo = min(out.qLo, matcher.qTier(l.n + " " + l.g, terms))
        }
        return out
    }
}

extension KHSearchEngine {
    // MARK: Issues (issueSearch / bookTitleSearch)

    private func relPath(_ abs: String) -> String {
        abs.hasPrefix(khComicsRoot) ? String(abs.dropFirst(khComicsRoot.count)) : abs
    }

    func issueSearch(_ text: String, _ parsed: KHParsedQuery, _ f: KHSearchFilters) -> [KHSearchRow] {
        if f.type == "mags" || store.iixRaw == nil { return [] }
        let t = parsed.textTerms
        guard let numStr = parsed.num, let want = Double(numStr) else {
            return bookTitleSearch(t, f)
        }
        var hits: [(s: KHSeriesRow, path: String, rank: Int, letter: Bool)] = []
        for s in store.series {
            if !searchSeriesOk(s, f) { continue }
            if !matcher.searchHit(s.n + " " + s.p, t) { continue }
            guard let files = store.iixRaw?[relPath(s.d)] else { continue }
            for file in files {
                guard let g = rx.groups(#"#\s*0*(\d+(?:\.\d+)?)([A-Za-z]?)"#, file),
                      let numPart = g[1], let n = Double(numPart), n == want else { continue }
                let letter = !(g[2] ?? "").isEmpty
                hits.append((s: s, path: s.d + "/" + file, rank: phraseRank(s, t), letter: letter))
            }
        }
        hits.sort { (a, b) in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.letter != b.letter { return !a.letter && b.letter }
            let ya = khYearOf(a.s.n), yb = khYearOf(b.s.n)
            if ya != yb { return ya > yb }
            if a.s.c != b.s.c { return a.s.c > b.s.c }
            return khNatLess(a.path, b.path)
        }
        return Array(hits.prefix(30)).map { issueRow($0.path) }
    }

    /// The web's inline phrase rank: how well the query's non-series-name
    /// words match the series' plain name (0 exact / 1 prefix / 2 contains
    /// / 3 rest).
    private func phraseRank(_ s: KHSeriesRow, _ t: [KHUnits]) -> Int {
        let stripped = rx.replace(khPlain(s.n), #"\s*\((?:19|20)\d\d[^)]*\)\s*$"#) { _, _ in "" }
        let np = khNormQString(stripped)
        let phrase = t.map { KHU.string($0) }.joined(separator: " ")
        let words = Set(np.split(separator: " ").map(String.init))
        let rest = phrase.split(separator: " ").map(String.init)
            .filter { $0 != "and" && $0 != "the" && !words.contains($0) }
        let r = rest.joined(separator: " ")
        if r.isEmpty || np == r { return 0 }
        if np.hasPrefix(r) { return 1 }
        if np.contains(r) { return 2 }
        return 3
    }

    /// bookTitleSearch: text-only queries match individual book titles
    /// (omnibus / collection names) the series name doesn't already cover.
    func bookTitleSearch(_ t: [KHUnits], _ f: KHSearchFilters) -> [KHSearchRow] {
        let terms = t.map { KHU.string($0) }
        func has(_ hay: String, _ term: String) -> Bool {
            let n = " " + hay + " "
            return n.contains(term) || n.replacingOccurrences(of: " ", with: "").contains(term)
        }
        guard let spec = terms.first(where: { $0.count >= 3 && $0 != "and" && $0 != "the" }) else { return [] }
        let phrase = terms.joined(separator: " ")
        var hits: [(path: String, rank: Int)] = []
        for s in store.series {
            if !searchSeriesOk(s, f) { continue }
            guard let files = store.iixRaw?[relPath(s.d)] else { continue }
            let sn = khNormQString(s.n + " " + s.p)
            for file in files {
                let title = rx.replace(file, #"\.(pdf|cbz|cbr)$"#) { _, _ in "" }
                let tn = khNormQString(title)
                if !terms.allSatisfy({ has(tn, $0) }) { continue }
                if !(has(tn, spec) && !has(sn, spec)) { continue }
                let rank: Int
                if tn == phrase {
                    rank = 0
                } else if tn.contains(phrase) {
                    rank = 1
                } else {
                    let noYear = rx.replace(tn, #"\b(19|20)\d\d\b"#, caseInsensitive: false) { _, _ in "" }
                        .trimmingCharacters(in: .whitespaces)
                    rank = (noYear == phrase || noYear.contains(phrase)) ? 1 : 2
                }
                hits.append((path: s.d + "/" + file, rank: rank))
            }
        }
        hits.sort { (a, b) in
            if a.rank != b.rank { return a.rank < b.rank }
            return khNatLess(a.path, b.path)
        }
        return Array(hits.prefix(30)).map { issueRow($0.path) }
    }

    // MARK: Years

    func yearsIndex() -> [String: [KHSeriesRow]] {
        var by: [String: [KHSeriesRow]] = [:]
        for s in store.series where !s.m {
            var ys: [String] = []
            if let yrs = store.yrs, let yd = yrs[s.d] {
                ys = Array(yd.keys)
            }
            if ys.isEmpty {
                if let g = rx.groups("\\((\\d{4})(?:\\s*[-\u{2013}]\\s*(\\d{4})?)?\\)", s.n),
                   let y0s = g[1], let y0 = Int(y0s) {
                    let y1 = g[2].flatMap { Int($0) } ?? y0
                    var y = y0
                    while y <= min(y1, 2026) {
                        ys.append("\(y)")
                        y += 1
                    }
                }
            }
            for y in ys { by[y, default: []].append(s) }
        }
        return by
    }

    /// yearSearchHtml: only for 4-digit (prefix) year queries, ≤ 2026.
    func yearRows(_ text: String) -> [KHSearchRow] {
        guard let num = khSearchParse(text).num,
              rx.test(#"^\d{4}$"#, num, caseInsensitive: false),
              store.yrs != nil else { return [] }
        let by = yearsIndex()
        let years = by.keys.filter { $0.hasPrefix(num) && (Int($0) ?? 9999) <= 2026 }.sorted { $0 > $1 }
        var rows: [KHSearchRow] = []
        for y in years {
            guard let list = by[y], !list.isEmpty else { continue }
            rows.append(KHSearchRow(id: "year:" + y,
                                    spec: ["kind": "year", "y": Int(y) ?? 0],
                                    title: y,
                                    subtitle: "\(list.count) series",
                                    covers: fan(list),
                                    issuePath: nil))
        }
        return rows
    }

    // MARK: run()

    /// The full search: same sections, same order, same caps as the web
    /// sheet. Section order after the stable tier sort (orderSections):
    /// Issues, Events, Reading Orders, Writers, Artists, Other Creators,
    /// Series, Characters, Creators, Locations, Years. Group sections
    /// display at most 24 rows (the web's groupHtml slice) under a header
    /// with the full count; Series shows 90.
    func run(query rawQuery: String, filters f: KHSearchFilters) -> KHSearchOutput {
        let q = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = khSearchParse(q)
        let t = parsed.textTerms
        let num = parsed.num

        var res: [KHSeriesRow]
        if !t.isEmpty {
            res = store.series.filter { searchSeriesOk($0, f) && matcher.searchHit($0.n + " " + $0.p, t) }
        } else if num == nil {
            res = store.series.filter { searchSeriesOk($0, f) }
        } else {
            res = []
        }
        res.sort { (a, b) in
            if !t.isEmpty {
                let ea = matcher.searchExact(a.n + " " + a.p, t)
                let eb = matcher.searchExact(b.n + " " + b.p, t)
                if ea != eb { return ea && !eb }
            }
            if let num {
                let an = KHU.splitWords(khNormQ(a.n)).contains { KHU.string($0) == num }
                let bn = KHU.splitWords(khNormQ(b.n)).contains { KHU.string($0) == num }
                if an != bn { return an && !bn }
            }
            return a.c > b.c
        }

        let issues = issueSearch(q, parsed, f)
        let gq = !t.isEmpty ? t.map { KHU.string($0) }.joined(separator: " ") : q
        let gr = f.type == "mags" ? nil : searchGroups(gq)
        let pg = f.type == "mags" ? KHRoleGroups() : creatorRoleGroups(gq)
        var cro: [KHSearchRow]? = nil
        var croTier = 9
        if let gr {
            let filtered = gr.cr.filter { !pg.names.contains($0.title.lowercased()) }
            cro = filtered
            croTier = filtered.isEmpty ? 9 : gr.qCr
        }
        let yrh = f.type == "mags" ? [KHSearchRow]() : yearRows(q)
        let sTier = res.isEmpty ? 9 : (res.contains { matcher.searchExact($0.n + " " + $0.p, t) } ? 0 : 1)
        var iTier = 9
        if t.isEmpty {
            iTier = 0
        } else if !issues.isEmpty {
            iTier = issues.map { matcher.qTier(khBookName($0.issuePath ?? ""), t) }.min() ?? 9
        }

        var out = KHSearchOutput()
        if let gr {
            var sections: [(title: String, count: Int, rows: [KHSearchRow], tier: Int)] = []
            sections.append(("Issues", issues.count, Array(issues.prefix(24)), iTier))
            sections.append(("Events", gr.ex.count, Array(gr.ex.prefix(24)), gr.qEx))
            sections.append(("Reading Orders", gr.ord.count, Array(gr.ord.prefix(24)), gr.qOrd))
            sections.append(("Writers", pg.w.count, pg.w, pg.qw))
            sections.append(("Artists", pg.a.count, pg.a, pg.qa))
            sections.append(("Other Creators", pg.o.count, pg.o, pg.qo))
            sections.append(("Series", res.count, Array(res.prefix(90)).map { seriesRow($0) }, sTier))
            sections.append(("Characters", gr.ch.count, Array(gr.ch.prefix(24)), gr.qCh))
            if let cro {
                sections.append(("Creators", cro.count, Array(cro.prefix(24)), croTier))
            }
            sections.append(("Locations", gr.lo.count, Array(gr.lo.prefix(24)), gr.qLo))
            sections.append(("Years", yrh.count, yrh, 0))
            let ordered = sections.enumerated().sorted { (a, b) in
                if a.element.tier != b.element.tier { return a.element.tier < b.element.tier }
                return a.offset < b.offset
            }.map { $0.element }
            out.sections = ordered.filter { !$0.rows.isEmpty }
                .map { KHSearchSection(title: $0.title, count: $0.count, rows: $0.rows) }
        } else {
            // Mags (or a term-less query): the web's fallback layout.
            out.seriesCountHeader = "\(res.count) series"
            if !issues.isEmpty {
                out.sections.append(KHSearchSection(title: "Issues", count: issues.count,
                                                    rows: Array(issues.prefix(24))))
            }
            if !res.isEmpty {
                out.sections.append(KHSearchSection(title: "Series", count: res.count,
                                                    rows: Array(res.prefix(90)).map { seriesRow($0) }))
            }
        }
        return out
    }

    // MARK: Explore global search (KH_GS.query, home.js)

    /// One KH_GS group result set, in web group order.
    func gsQuery(_ text: String) -> [String: [KHGsRow]] {
        var out: [String: [KHGsRow]] = [
            "chars": [], "teams": [], "events": [], "series": [],
            "orders": [], "creators": [], "locs": [], "pubs": [], "years": [],
        ]
        let parsed = khSearchParse(text)
        let terms = parsed.textTerms
        let qn = terms.map { KHU.string($0) }.joined(separator: " ")
        if terms.isEmpty && parsed.num == nil { return out }
        let sterms = terms
        // Series: searchHit over non-dup rows; the numeric-only
        // query falls back to hitting on the number itself.
        var res: [KHSeriesRow] = []
        if !sterms.isEmpty {
            res = store.series.filter { !$0.dup && matcher.searchHit($0.n, sterms) }
        } else if let num = parsed.num {
            let nt = [KHU.units(num)]
            res = store.series.filter { !$0.dup && matcher.searchHit($0.n, nt) }
        }
        res.sort { a, b in
            let xa = !sterms.isEmpty && !matcher.searchExact(a.n, sterms) ? 1 : 0
            let xb = !sterms.isEmpty && !matcher.searchExact(b.n, sterms) ? 1 : 0
            if xa != xb { return xa < xb }
            let ra = khGsRank(khPlain(a.n), qn) == 0 ? 0 : 1
            let rb = khGsRank(khPlain(b.n), qn) == 0 ? 0 : 1
            if ra != rb { return ra < rb }
            return a.c > b.c
        }
        out["series"] = res.map { s in
            KHGsRow(title: s.n, sub: s.p + " \u{00B7} " + khGsTitle(countText(s)),
                    imgPath: s.f, seriesDir: s.d)
        }
        // Years: a 4-digit numeric query prefix-matches year keys.
        if let num = parsed.num, num.count == 4, Int(num) != nil, let yrs = store.yrs {
            var byYear: [Int: [KHSeriesRow]] = [:]
            for (dir, ymap) in yrs {
                guard let row = store.byDir[dir] else { continue }
                for yk in ymap.keys {
                    if let y = Int(yk) { byYear[y, default: []].append(row) }
                }
            }
            let years = byYear.keys.filter { $0 <= 2026 && String($0).hasPrefix(num) }
                .sorted(by: >)
            out["years"] = years.compactMap { y in
                guard let list = byYear[y], !list.isEmpty else { return nil }
                let fanS = list.filter { store.covers[$0.k] != nil || ($0.v != nil && $0.v != "0") }
                return KHGsRow(title: String(y), sub: "\(list.count) Series",
                               imgPath: fanS.first?.f ?? list.first?.f, year: y)
            }
        }
        if terms.isEmpty { return out }
        // Characters (+ Teams split by R9.TEAMS membership).
        var charRows: [KHGsRow] = []
        for c in store.kdChars where matcher.qHit(c.name, terms) {
            let m = matchAll(c.rx)
            if m.isEmpty { continue }
            charRows.append(KHGsRow(
                title: c.name, sub: "\(m.count) Series",
                imgPath: m.first?.f,
                imgURL: store.charArtURL(name: c.name),
                charName: c.name, charRx: c.rx,
                rank: khGsRank(c.name, qn), count: m.count))
        }
        charRows.sort { ($0.rank, -$0.count) < ($1.rank, -$1.count) }
        out["teams"] = charRows.filter { store.r9Teams[$0.title] != nil }
        out["chars"] = charRows.filter { store.r9Teams[$0.title] == nil }
        // Events: r10 events first, then KD topic events with no
        // r10 namesake.
        var evs: [KHGsRow] = []
        var seen = Set<String>()
        for ev in store.events {
            if !evVisible(ev) { continue }
            let key = khGsNorm(ev.n)
            if seen.contains(key) { continue }
            let hay = ev.n + " " + evName(ev) + " " + ev.b.joined(separator: " ")
                + " " + (ev.app ?? "")
            if !matcher.qHit(hay, terms) { continue }
            seen.insert(key)
            let lead = khGsFanPaths(evLead(ev)) { p in
                store.coverURL(path: p) != nil ? p : nil
            }
            evs.append(KHGsRow(
                title: evName(ev),
                sub: ev.pub + " \u{00B7} " + evYears(ev) + " \u{00B7} " + evCount(ev),
                imgPath: lead.first, eventId: ev.id,
                tag: ev.b.first ?? "",
                rank: min(khGsRank(evName(ev), qn), khGsRank(ev.n, qn)),
                count: ev.y.count > 1 ? ev.y[1] : (ev.y.first ?? 0)))
        }
        for e in store.kdEvents {
            let key = khGsNorm(e.name)
            if seen.contains(key) { continue }
            if store.events.contains(where: {
                ($0.app ?? "").split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }.contains(e.name)
            }) { continue }
            if !matcher.qHit(e.name, terms) { continue }
            let m = matchAll(e.rx)
            if m.isEmpty { continue }
            seen.insert(key)
            let fanS = m.filter { store.covers[$0.k] != nil || ($0.v != nil && $0.v != "0") }
            evs.append(KHGsRow(
                title: e.name, sub: "\(m.count) Series",
                imgPath: fanS.first?.f ?? m.first?.f,
                topicName: e.name, topicRx: e.rx,
                rank: khGsRank(e.name, qn), count: 0))
        }
        evs.sort { ($0.rank, -$0.count) < ($1.rank, -$1.count) }
        out["events"] = evs
        // Reading Orders: owned, deduped by normalized name,
        // "Everything Else" excluded.
        var ords: [KHGsRow] = []
        var ordSeen = Set<String>()
        for (i, g) in store.orders.enumerated() {
            if g.n.range(of: "^everything else", options: [.regularExpression, .caseInsensitive]) != nil { continue }
            if !matcher.qHit(g.n, terms) { continue }
            let own = ordOwned(g)
            if own.isEmpty { continue }
            let key = khGsNorm(g.n)
            if ordSeen.contains(key) { continue }
            ordSeen.insert(key)
            let full = own.map { khFullPath($0) }
            let fanP = khGsFanPaths(full) { p in
                store.coverURL(path: p) != nil ? p : nil
            }
            ords.append(KHGsRow(
                title: g.n, sub: khGsTitle(khNBooksOrIssues(full)),
                imgPath: fanP.first, ordIndex: i,
                rank: khGsRank(g.n, qn)))
        }
        ords.sort { $0.rank < $1.rank }
        out["orders"] = ords
        // Creators: the credit index first, then KD creators
        // whose showcase pitches are not already covered.
        var crs: [KHGsRow] = []
        var cseen = Set<String>()
        if store.iss != nil {
            let cx = creatorIndex()
            for n in cx.keys.filter({ matcher.qHit($0, terms) }) {
                guard let x = cx[n] else { continue }
                let list = x.dirs.compactMap { store.byDir[$0] }
                let ps = x.cv.sorted { khNatLess($0, $1) }
                var imgs: [String] = []
                if !ps.isEmpty && x.wr == 0 {
                    imgs = khGsFanPaths(ps) { p in store.coverURL(path: p) != nil ? p : nil }
                } else {
                    imgs = list.filter { store.covers[$0.k] != nil || ($0.v != nil && $0.v != "0") }
                        .prefix(3).map { $0.f ?? "" }.filter { !$0.isEmpty }
                }
                if imgs.isEmpty {
                    let extra = khGsFanPaths(ps) { p in store.coverURL(path: p) != nil ? p : nil }
                    imgs = (list.filter { store.covers[$0.k] != nil || ($0.v != nil && $0.v != "0") }
                        .prefix(3).map { $0.f ?? "" }.filter { !$0.isEmpty } + extra).prefix(3).map { $0 }
                }
                if list.isEmpty && ps.isEmpty { continue }
                let role = x.wr > 0 && (x.ar > 0 || !ps.isEmpty) ? "Writer & Artist"
                    : x.wr > 0 ? "Writer"
                    : (x.ar > 0 || !ps.isEmpty) ? "Artist" : "Creator"
                cseen.insert(khCrNameKey(n))
                crs.append(KHGsRow(
                    title: n, sub: role + " \u{00B7} \(list.count) Series",
                    fanPaths: imgs, creatorName: n,
                    rank: khGsRank(n, qn), count: max(list.count, x.n)))
            }
        }
        for c in store.kdCreators {
            if cseen.contains(khCrNameKey(c.name)) { continue }
            if !matcher.qHit(c.name, terms) { continue }
            let ss = store.kdPitches.filter { c.ids.contains($0.id) }
                .compactMap { $0.dir.flatMap { store.byDir[$0] } }
            if ss.isEmpty { continue }
            cseen.insert(khCrNameKey(c.name))
            let fanS = ss.filter { store.covers[$0.k] != nil || ($0.v != nil && $0.v != "0") }
            crs.append(KHGsRow(
                title: c.name, sub: "Creator \u{00B7} \(ss.count) Series",
                fanPaths: fanS.prefix(3).map { $0.f ?? "" }.filter { !$0.isEmpty },
                creatorName: c.name,
                rank: khGsRank(c.name, qn), count: ss.count))
        }
        crs.sort { a, b in
            let xa = matcher.qExact(a.title, terms) ? 0 : 1
            let xb = matcher.qExact(b.title, terms) ? 0 : 1
            if xa != xb { return xa < xb }
            if a.rank != b.rank { return a.rank < b.rank }
            return a.count > b.count
        }
        out["creators"] = crs
        // Locations.
        var locs: [KHGsRow] = []
        for l in store.r9Locations where matcher.qHit(l.n + " " + l.g, terms) {
            let m = matchAll(l.rx).filter { !$0.m }
            if m.isEmpty { continue }
            let pick = m.sorted { $0.c > $1.c }
                .first { store.covers[$0.k] != nil || ($0.v != nil && $0.v != "0") } ?? m.first
            locs.append(KHGsRow(
                title: l.n,
                sub: (l.g.isEmpty ? "" : l.g + " \u{00B7} ") + "\(m.count) Series",
                imgPath: pick?.f, imgURL: store.locArtURL(id: l.id),
                locId: l.id, rank: khGsRank(l.n, qn), count: m.count))
        }
        locs.sort { ($0.rank, -$0.count) < ($1.rank, -$1.count) }
        out["locs"] = locs
        // Publishers.
        var byPub: [String: [KHSeriesRow]] = [:]
        for s in store.series where !s.p.isEmpty {
            byPub[s.p, default: []].append(s)
        }
        var pubs: [KHGsRow] = []
        for (n, list) in byPub where matcher.qHit(n, terms) {
            let sorted = list.sorted { $0.c > $1.c }
            let fanS = sorted.filter { store.covers[$0.k] != nil || ($0.v != nil && $0.v != "0") }
            pubs.append(KHGsRow(
                title: n, sub: "\(list.count) Series",
                fanPaths: fanS.prefix(3).map { $0.f ?? "" }.filter { !$0.isEmpty },
                pubName: n, rank: khGsRank(n, qn), count: list.count))
        }
        pubs.sort { ($0.rank, -$0.count) < ($1.rank, -$1.count) }
        out["pubs"] = pubs
        return out
    }
}

/// One Explore global-search result row (KH_GS.query's row
/// shapes): a title/sub line, a cover path or direct art URL,
/// an optional 3-cover fan, and the navigation payload.
struct KHGsRow {
    var title: String
    var sub: String
    var imgPath: String? = nil
    var imgURL: String? = nil
    var fanPaths: [String] = []
    var seriesDir: String? = nil
    var eventId: String? = nil
    var topicName: String? = nil
    var topicRx: String? = nil
    var ordIndex: Int? = nil
    var locId: String? = nil
    var pubName: String? = nil
    var year: Int? = nil
    var creatorName: String? = nil
    var charName: String? = nil
    var charRx: String? = nil
    var tag: String = ""
    var rank: Int = 3
    var count: Int = 0
}
