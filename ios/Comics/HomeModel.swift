import Foundation

// MARK: - HomeModel: the web Home's composition logic, ported 1:1
//
// Phase 1 of the native conversion (Dec 30, 2026). Everything in this
// file is a faithful port of public/home.js's pure logic — the seeded
// RNG, the edition clock, the ratings affinity engine, the hero pick
// walk, Three Picks, and the rotating-row generators — so the native
// Home deals the same hero, picks and rows the web Home deals from
// the same data. Foundation only: this file is compiled into the
// ComicsTests bundle (see project.yml) and covered by HomeModelTests.
//
// Documented approximations (heuristics, not identity):
// - fixName(): the web canonicalises creator names through its
//   ALIAS/canon tables; the port trims and title-normalises only.
//   This can shift ratings weights slightly when Noah has ratings,
//   which can shift a weighted pick. Everything else is exact.

// MARK: Seeded RNG (home.js `rng`)

/// mulberry-style generator seeded by a string hash — byte-exact
/// port of home.js rng(seed): the hash walks UTF-16 code units with
/// imul(2654435761); each draw advances with 0x6d2b79f5 and mixes
/// with unsigned shifts. All arithmetic is Int32/UInt32 wrapping,
/// matching JS `| 0`, Math.imul and `>>>`.
struct KHRNG {
    private var a: Int32

    init(seed: String) {
        var h: Int32 = 0
        var i: Int32 = 0
        for unit in seed.utf16 {
            h = (KHRNG.imul(h ^ Int32(unit), Int32(bitPattern: 2654435761)) &+ i)
            i &+= 1
        }
        a = h
    }

    static func imul(_ x: Int32, _ y: Int32) -> Int32 {
        // Math.imul: low 32 bits of the signed product.
        Int32(bitPattern: UInt32(bitPattern: x) &* UInt32(bitPattern: y))
    }

    private static func ushr(_ x: Int32, _ n: UInt32) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: x) >> n)
    }

    mutating func next() -> Double {
        a = a &+ 0x6d2b79f5
        var t = KHRNG.imul(a ^ KHRNG.ushr(a, 15), 1 | a)
        t = (t &+ KHRNG.imul(t ^ KHRNG.ushr(t, 7), 61 | t)) ^ t
        return Double(UInt32(bitPattern: t ^ KHRNG.ushr(t, 14))) / 4294967296.0
    }
}

/// Fisher-Yates with the seeded generator (home.js `shuffle`).
func khShuffle<T>(_ arr: [T], using r: inout KHRNG) -> [T] {
    var a = arr
    if a.count < 2 { return a }
    for i in stride(from: a.count - 1, through: 1, by: -1) {
        let j = Int(r.next() * Double(i + 1))
        a.swapAt(i, j)
    }
    return a
}

/// home.js `wshuf`: without ratings affinity it is a plain shuffle;
/// with affinity each item draws pow(r(), 1/factor) and sorts desc —
/// the Efraimidis-Spirakis weighted shuffle the web uses.
func khWeightedShuffle<T>(_ list: [T], using r: inout KHRNG, hasAffinity: Bool, factor: (T) -> Double) -> [T] {
    if !hasAffinity { return khShuffle(list, using: &r) }
    let keyed = list.map { x -> (x: T, k: Double) in
        (x, pow(r.next(), 1.0 / max(0.05, factor(x))))
    }
    return keyed.sorted { $0.k > $1.k }.map { $0.x }
}

/// home.js `cyc`: a shuffled cycle over a list, rotated by the
/// edition index (day*2 + slot) so consecutive editions deal
/// different members first.
func khCyc<T>(_ list: [T], key: String, step: Int = 1, dayNumber: Int, slot: String) -> [T] {
    if list.isEmpty { return [] }
    var r = KHRNG(seed: "kh-cycle-" + key)
    let sorted = khShuffle(list, using: &r)
    let start = ((dayNumber * 2 + (slot == "pm" ? 1 : 0)) * step) % sorted.count
    return (0..<sorted.count).map { sorted[(start + $0) % sorted.count] }
}

// MARK: Edition clock (home.js `slotNow`)

struct KHEdition: Equatable {
    /// "YYYY-MM-DD" in America/New_York edition terms.
    var day: String
    /// "am" (Morning Edition, 04:00–16:59 ET) or "pm" (Evening
    /// Edition, 17:00–03:59 ET; the hours before 04:00 belong to the
    /// previous day's evening).
    var slot: String
    /// Days since 1970-01-01 of `day` (home.js DAYN).
    var dayNumber: Int
    var label: String { slot == "am" ? "Morning Edition" : "Evening Edition" }
    var key: String { day + ":" + slot }
}

/// Days since the Unix epoch for a YYYY-MM-DD day (UTC noon math,
/// exactly home.js's Date.parse(day + 'T12:00:00Z') / 864e5).
func khDayNumber(_ day: String) -> Int {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return 0 }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    var comps = DateComponents()
    comps.year = parts[0]; comps.month = parts[1]; comps.day = parts[2]
    comps.hour = 12
    guard let date = cal.date(from: comps) else { return 0 }
    return Int(floor(date.timeIntervalSince1970 / 86400.0))
}

func khEdition(at date: Date) -> KHEdition {
    let tz = TimeZone(identifier: "America/New_York")!
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let comps = cal.dateComponents([.year, .month, .day, .hour], from: date)
    var y = comps.year ?? 1970, mo = comps.month ?? 1, da = comps.day ?? 1
    let hour = comps.hour ?? 0
    let slot = (hour >= 4 && hour < 17) ? "am" : "pm"
    if hour < 4 {
        // Yesterday's evening edition: step one day back (UTC date
        // math, as slotNow does with Date.UTC).
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        var dc = DateComponents()
        dc.year = y; dc.month = mo; dc.day = da - 1; dc.hour = 12
        if let prev = utc.date(from: dc) {
            let pc = utc.dateComponents([.year, .month, .day], from: prev)
            y = pc.year ?? y; mo = pc.month ?? mo; da = pc.day ?? da
        }
    }
    let day = String(format: "%04d-%02d-%02d", y, mo, da)
    return KHEdition(day: day, slot: slot, dayNumber: khDayNumber(day))
}

// MARK: Data shapes (mirrors of the store's payloads)

struct KHSeriesLite: Equatable, Hashable {
    var d: String
    var n: String
    var p: String
    var c: Int
    var k: String
    var v: String?
    var lg: Bool
    var f: String?
    var m: Bool
    var one: Bool
    var ni: Int?
    var nb: Int?
    var dup: Bool
    var deep: Bool
    var hasCover: Bool   // (S.covers[s.k] || s.v) in the web's terms
}

struct KHPitch: Equatable {
    var id: String
    var pub: String
    var ev: Bool
    var name: String
    var kicker: String
    var head: String
    var hook: String
    var cr: String
    var cta: String
    var path: String
    var dir: String
    var n: Int
    var years: String
    var k: String
    var tag: String?
    var evid: String?
    var evparts: [String]
    var oneShot: Bool
    var sheetOnly: Bool
    var new: String?
    /// The pitch's source URLs (KD "src"), shown as the
    /// numbered Sources links on the series page.
    var src: [String] = []
    var focalY: Double? = nil
    /// Published showcase kind (SERIES, ISSUE, BOOK, EVENT).
    /// The existing tag field is the pitch's separate tagline.
    var showcaseTag: String? = nil
    var seriesCount: Int? = nil
    /// Full published pill, including the franchise label.
    var showcasePill: String? = nil
}

struct KHReadState: Equatable {
    var page: Int
    var pages: Int
    var done: Bool
}

struct KHIssueCredits: Equatable {
    var w: String?
    var a: String?
    var c: String?
}

// MARK: Reads math (home.js bookState / seriesDone / dirDone)

/// Count of finished books that are DIRECT children of `dir`
/// (home.js seriesDone: prefix dir + '/', no further '/' after it).
func khSeriesDone(dir: String, reads: [String: KHReadState]) -> Int {
    var n = 0
    let prefix = dir + "/"
    for (path, state) in reads {
        guard state.done, path.hasPrefix(prefix) else { continue }
        let rest = path.dropFirst(prefix.count)
        if !rest.contains("/") { n += 1 }
    }
    return n
}

func khDirDone(_ s: KHSeriesLite, reads: [String: KHReadState]) -> Bool {
    s.c > 0 && khSeriesDone(dir: s.d, reads: reads) >= s.c
}

func khUnreadSeries(_ s: KHSeriesLite, reads: [String: KHReadState]) -> Bool {
    !s.m && khSeriesDone(dir: s.d, reads: reads) == 0
}

/// countText(s): "3 books · 12 issues" / "12 issues" / "3 books".
func khCountText(_ s: KHSeriesLite) -> String {
    func nIssues(_ n: Int) -> String { "\(n) issue\(n == 1 ? "" : "s")" }
    func nBooks(_ n: Int) -> String { "\(n) book\(n == 1 ? "" : "s")" }
    if s.m { return nIssues(s.c) }
    let ni = s.ni ?? 0
    let nb = s.nb ?? (s.c - ni)
    if ni > 0 && nb > 0 { return nBooks(nb) + " · " + nIssues(ni) }
    return ni > 0 ? nIssues(ni) : nBooks(nb)
}

// MARK: Name matching (home.js rxPub / strictRe / matchAll)
//
// Publisher-bound matching: a character/event regex only matches
// series from its own publisher (plus Marvel/DC crossovers), Marvel
// regexes never match Star Wars titles unless the entry IS Star
// Wars, and the Storm/X-Men exclusion regex drops the known title
// clashes. Ports Round 11's rules exactly.

enum KHNameMatch {
    static let dcNames: Set<String> = ["Batman", "Superman", "Wonder Woman", "Green Lantern", "Supergirl",
        "Robin", "Batgirl", "Blackest Night", "Final Crisis", "Infinite Crisis", "Flashpoint",
        "Dark Nights: Metal", "Knightfall", "No Man's Land", "Death of Superman", "Absolute Universe",
        "gotham", "metropolis", "themyscira", "arkham"]
    static let anyNames: Set<String> = ["Star Trek", "Archie", "Scrooge McDuck", "Donald Duck", "Mickey Mouse",
        "James Bond", "Hellboy & Dark Horse Horror", "Teenage Mutant Ninja Turtles", "atlantis", "space",
        "past", "future", "alternate", "multiverse", "mystic", "smalltown", "war", "postapoc",
        "southgoth", "riverdale", "greendale", "vought"]
    static let stormExclusion = "eye of the storm|rising storm|perfect storm|storm ?breakers"
    static let exclusions: [String: String] = ["Storm": stormExclusion, "X-Men": stormExclusion]
    static let crossPattern = #"marvel\s*[-&\/]\s*dc|dc\s*[-&\/]\s*marvel|dc versus marvel|marvel versus dc|amalgam"#

    /// rxPub(rx): the publisher a regex is bound to ("" = any).
    static func publisher(forRegex rx: String, nameByRegex: [String: String]) -> String {
        guard let name = nameByRegex[rx] else { return "" }
        if anyNames.contains(name) { return "" }
        if dcNames.contains(name) { return "DC" }
        return "Marvel"
    }

    static func regexTest(_ pattern: String, _ s: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return false }
        return re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// matchAll(rx) over the series list (comics only, never
    /// magazines, dup rows included exactly as the web's S.series
    /// is — the caller passes the same list the web would).
    static func matchAll(rx: String, nameByRegex: [String: String], series: [KHSeriesLite]) -> [KHSeriesLite] {
        let pub = publisher(forRegex: rx, nameByRegex: nameByRegex)
        if pub.isEmpty {
            return series.filter { !$0.m && regexTest(rx, $0.n) }
        }
        let name = nameByRegex[rx] ?? ""
        let ex = exclusions[name]
        let sw = regexTest("star wars", rx)
        return series.filter { s in
            guard !s.m else { return false }
            guard regexTest(rx, s.n) else { return false }
            if let ex, regexTest(ex, s.n) { return false }
            // pubOk
            if sw { return true }
            let pubMatches = s.p == pub || (regexTest(crossPattern, s.n) && (pub == "DC" || pub == "Marvel"))
            guard pubMatches else { return false }
            if pub == "Marvel" && regexTest(#"^star wars\b"#, s.n) { return false }
            return true
        }
    }
}

// MARK: Ratings affinity (home.js Round 13)
//
// Ratings are keyed i|<pub>/<series folder>/<file, no ext> and
// s|<pub>/<series folder>, lower-cased, values -1/1/2 with weights
// -1.2/1/2, decaying with a 90-day half-life floored at 25%.

func khCkey(_ p: String) -> String {
    // The part after "/Comics/", leading slashes stripped.
    if let range = p.range(of: "/Comics/") {
        return String(p[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
    return p.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
}

func khNrm(_ s: String) -> String {
    s.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}

func khRkIssue(_ path: String) -> String {
    let base = khCkey(path).replacingOccurrences(of: #"\.(pdf|cbz|cbr)$"#, with: "",
                                                 options: [.regularExpression, .caseInsensitive])
    return "i|" + khNrm(base)
}

func khRkSeries(_ dir: String) -> String { "s|" + khNrm(khCkey(dir)) }

/// splitNames: credits split on commas, & and "and"; short tokens
/// dropped. (fixName's alias/canon tables are the documented
/// approximation — see the file header.)
func khSplitNames(_ t: String?) -> [String] {
    guard let t else { return [] }
    guard let re = try? NSRegularExpression(pattern: #"\s*(?:,|&|\band\b)\s*"#, options: [.caseInsensitive]) else { return [] }
    let ns = t as NSString
    var parts: [String] = []
    var last = 0
    for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
        parts.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
        last = m.range.location + m.range.length
    }
    parts.append(ns.substring(with: NSRange(location: last, length: ns.length - last)))
    return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count > 2 }
}

func khPeople(_ e: KHIssueCredits) -> [String] {
    var out: [String] = []
    var seen = Set<String>()
    for n in khSplitNames(e.w) + khSplitNames(e.a) + khSplitNames(e.c) {
        if seen.insert(n).inserted { out.append(n) }
    }
    return out
}

/// mu(x): a group's multiplier from its affinity sum.
func khMu(_ x: Double) -> Double {
    if x == 0 { return 1 }
    if x > 0 { return 1 + 0.25 * min(x, 4) }
    if x > -1.2 { return 1 + 0.15 * x }
    return max(0.08, 0.82 * exp(0.7 * (x + 1.2)))
}

final class KHRatingsEngine {
    /// ratings: key -> (value, savedAtMs). Values -1, 1, 2.
    let ratings: [String: (value: Int, atMs: Double)]
    private let series: [KHSeriesLite]
    private let nameByRegex: [String: String]
    private var chm: [String: [String]] = [:]   // series key -> character names
    private var evm: [String: [String]] = [:]   // series key -> event names
    private var scr: [String: (n: Int, c: [String: Int])] = [:]
    private var issl: [String: KHIssueCredits] = [:]
    private var mapsBuilt = false
    private var affCache: (n: Int, e: [String: Double], sf: [String: Double])?
    /// Injectable "now" (ms) for tests; defaults to the real clock.
    var nowMs: () -> Double = { Date().timeIntervalSince1970 * 1000 }

    init(ratings: [String: (value: Int, atMs: Double)],
         series: [KHSeriesLite],
         chars: [(name: String, rx: String)],
         events: [(name: String, rx: String)],
         issues: [String: KHIssueCredits]) {
        self.ratings = ratings
        self.series = series
        var nbr: [String: String] = [:]
        for e in chars + events where nbr[e.rx] == nil { nbr[e.rx] = e.name }
        self.nameByRegex = nbr
        self.charsList = chars
        self.eventsList = events
        self.issues = issues
    }

    private let charsList: [(name: String, rx: String)]
    private let eventsList: [(name: String, rx: String)]
    private let issues: [String: KHIssueCredits]

    private func buildRMaps() {
        if mapsBuilt { return }
        mapsBuilt = true
        for c in charsList {
            for s in KHNameMatch.matchAll(rx: c.rx, nameByRegex: nameByRegex, series: series) {
                chm[khRkSeries(s.d), default: []].append(c.name)
            }
        }
        for c in eventsList {
            for s in KHNameMatch.matchAll(rx: c.rx, nameByRegex: nameByRegex, series: series) {
                evm[khRkSeries(s.d), default: []].append(c.name)
            }
        }
        for (k, e) in issues {
            let nk = khNrm(k.replacingOccurrences(of: #"\.(pdf|cbz|cbr)$"#, with: "",
                                                   options: [.regularExpression, .caseInsensitive]))
            issl[nk] = e
            guard let slash = k.lastIndex(of: "/") else { continue }
            let sk = "s|" + khNrm(String(k[..<slash]))
            var m = scr[sk] ?? (n: 0, c: [:])
            m.n += 1
            for n in khPeople(e) { m.c[n, default: 0] += 1 }
            scr[sk] = m
        }
    }

    func seriesPeople(_ sk: String) -> [String] {
        buildRMaps()
        guard let m = scr[sk] else { return [] }
        let threshold = max(2, Int(ceil(Double(m.n) * 0.4)))
        return m.c.filter { $0.value >= threshold }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(4).map { $0.key }
    }

    /// affinity(): the decayed weight sums per entity key.
    func affinity() -> (n: Int, e: [String: Double]) {
        if let affCache { return (affCache.n, affCache.e) }
        var e: [String: Double] = [:]
        var n = 0
        if !ratings.isEmpty {
            buildRMaps()
            let rval: [Int: Double] = [-1: -1.2, 1: 1, 2: 2]
            let now = nowMs()
            for (k, en) in ratings {
                guard let v = rval[en.value] else { continue }
                let age = max(0, (now - en.atMs) / 86400000.0)
                let w = v * max(0.25, pow(0.5, age / 90.0))
                let isIssue = k.hasPrefix("i")
                let sk: String
                if isIssue {
                    // 's|' + k[2..<lastSlash]
                    let body = String(k.dropFirst(2))
                    if let slash = body.lastIndex(of: "/") {
                        sk = "s|" + String(body[..<slash])
                    } else { sk = k }
                } else { sk = k }
                n += 1
                func add(_ key: String, _ weight: Double) { e[key, default: 0] += weight }
                add(sk, w * (isIssue ? 0.6 : 1))
                for c in chm[sk] ?? [] { add("c|" + c, w * (isIssue ? 0.5 : 0.6)) }
                for c in evm[sk] ?? [] { add("e|" + c, w * (isIssue ? 0.4 : 0.5)) }
                let ppl: [String]
                if isIssue {
                    let key = String(k.dropFirst(2))
                    ppl = issl[key].map { khPeople($0) } ?? []
                } else {
                    ppl = seriesPeople(sk)
                }
                for person in ppl { add("w|" + person, w * (isIssue ? 0.6 : 0.5)) }
            }
        }
        affCache = (n, e, [:])
        return (n, e)
    }

    var hasAffinity: Bool { affinity().n > 0 }

    private func grp(_ e: [String: Double], _ pre: String, _ names: [String]) -> Double {
        var lo = 1.0, hi = 1.0
        for n in names {
            let m = khMu(e[pre + n] ?? 0)
            if m < lo { lo = m }
            if m > hi { hi = m }
        }
        return lo < 1 ? lo : hi
    }

    func seriesFactor(_ s: KHSeriesLite?) -> Double {
        guard let s else { return 1 }
        let a = affinity()
        if a.n == 0 { return 1 }
        if let cached = affCache?.sf[khRkSeries(s.d)] { return cached }
        buildRMaps()
        let sk = khRkSeries(s.d)
        let f = khMu(a.e[sk] ?? 0)
            * grp(a.e, "c|", chm[sk] ?? [])
            * grp(a.e, "w|", seriesPeople(sk))
            * grp(a.e, "e|", evm[sk] ?? [])
        let clamped = min(3, max(0.05, f))
        affCache?.sf[sk] = clamped
        return clamped
    }

    func pitchFactor(_ p: KHPitch, byDir: [String: KHSeriesLite]) -> Double {
        seriesFactor(byDir[p.dir])
    }

    func charFactor(_ n: String) -> Double {
        let a = affinity()
        return a.n > 0 ? khMu(a.e["c|" + n] ?? 0) : 1
    }

    func creatorFactor(_ n: String) -> Double {
        let a = affinity()
        return a.n > 0 ? khMu(a.e["w|" + n] ?? 0) : 1
    }

    func eventFactor(_ n: String) -> Double {
        let a = affinity()
        return a.n > 0 ? khMu(a.e["e|" + n] ?? 0) : 1
    }
}

// MARK: - Hero picking (home.js heroPool / pubWeights / pickFrom / heroes)

enum KHHero {
    /// 2026-09-01, the day the web's hero rotation epoch starts.
    static var epochDay: Int { khDayNumber("2026-09-01") }

    /// heroPool(): pitches that may headline — not sheet-only, the
    /// series is in the library and not a magazine, its start book
    /// isn't finished, the series is less than half read, and its
    /// ratings factor clears 0.3 (or there are no ratings at all).
    static func pool(pitches: [KHPitch], byDir: [String: KHSeriesLite],
                     reads: [String: KHReadState], ratings: KHRatingsEngine) -> [KHPitch] {
        pitches.filter { p in
            if p.sheetOnly { return false }
            guard let s = byDir[p.dir], !s.m else { return false }
            if reads[p.path]?.done == true { return false }
            let done = khSeriesDone(dir: p.dir, reads: reads)
            if done >= max(1, Int(ceil(Double(s.c) / 2.0))) { return false }
            return ratings.pitchFactor(p, byDir: byDir) >= 0.3 || !ratings.hasAffinity
        }
    }

    /// pubWeights(): each publisher's share of the non-magazine
    /// library, compressed with ^0.35 so big publishers don't
    /// swallow the rotation.
    static func pubWeights(pool: [KHPitch], series: [KHSeriesLite]) -> [String: Double] {
        var share: [String: Int] = [:]
        var tot = 0
        for s in series where !s.m {
            share[s.p, default: 0] += 1
            tot += 1
        }
        var w: [String: Double] = [:]
        for p in pool where w[p.pub] == nil {
            w[p.pub] = pow(Double(share[p.pub] ?? 1) / Double(max(1, tot)), 0.35)
        }
        return w
    }

    /// pickFrom(): one pick from the pool — 60-day rest enforced
    /// when possible, a different publisher than avoidPub, weighted
    /// by publisher weight first and ratings factor inside the
    /// chosen publisher.
    static func pickFrom(pool: [KHPitch], weights w: [String: Double], rng r: inout KHRNG,
                         avoidPub: String?, used: [String: Int], dayn: Int, avoidId: String?,
                         ratings: KHRatingsEngine, byDir: [String: KHSeriesLite]) -> KHPitch? {
        var ok = pool.filter { p in
            p.pub != avoidPub && p.id != avoidId && !((used[p.id] ?? Int.min) > dayn - 60)
        }
        if ok.isEmpty { ok = pool.filter { $0.pub != avoidPub && $0.id != avoidId } }
        if ok.isEmpty { ok = pool.filter { $0.id != avoidId } }
        if ok.isEmpty { ok = pool }
        guard !ok.isEmpty else { return nil }
        var pubs = Set<String>()
        for p in ok { pubs.insert(p.pub) }
        let names = pubs.sorted()
        let sum = names.reduce(0.0) { $0 + (w[$1] ?? 0) }
        var x = r.next() * sum
        var pub = names[names.count - 1]
        for n in names {
            x -= w[n] ?? 0
            if x <= 0 { pub = n; break }
        }
        let inPub = ok.filter { $0.pub == pub }.sorted { $0.id < $1.id }
        if ratings.hasAffinity {
            let ws = inPub.map { ratings.pitchFactor($0, byDir: byDir) }
            let tot2 = ws.reduce(0, +)
            var y = r.next() * tot2
            for j in inPub.indices {
                y -= ws[j]
                if y <= 0 { return inPub[j] }
            }
            return inPub[inPub.count - 1]
        }
        return inPub[Int(r.next() * Double(inPub.count))]
    }

    /// heroes(): the deterministic day-by-day walk from the epoch
    /// to today — AM and PM picks per day, PM from a different
    /// publisher than AM, each pick resting 60 days.
    static func heroes(pool: [KHPitch], series: [KHSeriesLite], dayNumber: Int,
                       ratings: KHRatingsEngine, byDir: [String: KHSeriesLite]) -> (am: KHPitch?, pm: KHPitch?) {
        if pool.isEmpty { return (nil, nil) }
        let w = pubWeights(pool: pool, series: series)
        var used: [String: Int] = [:]
        var prev: String? = nil
        var out: (am: KHPitch?, pm: KHPitch?) = (nil, nil)
        var d = min(epochDay, dayNumber)
        while d <= dayNumber {
            var rAm = KHRNG(seed: "kh-am-\(d)")
            guard let am = pickFrom(pool: pool, weights: w, rng: &rAm, avoidPub: nil,
                                    used: used, dayn: d, avoidId: prev, ratings: ratings, byDir: byDir) else { break }
            used[am.id] = d
            var rPm = KHRNG(seed: "kh-pm-\(d)")
            let pm = pickFrom(pool: pool, weights: w, rng: &rPm, avoidPub: am.pub,
                              used: used, dayn: d, avoidId: am.id, ratings: ratings, byDir: byDir)
            if let pm { used[pm.id] = d }
            prev = pm?.id
            if d == dayNumber { out = (am, pm) }
            d += 1
        }
        return out
    }

    /// newActive(): pitches flagged new within the last 28 days
    /// (the AM hero slot and the New Series row draw from these).
    static func newActive(pitches: [KHPitch], edition: KHEdition) -> [KHPitch] {
        let t = khDayNumber(edition.day)
        return pitches.filter { p in
            guard let new = p.new, !p.sheetOnly else { return false }
            let d = khDayNumber(new)
            return t >= d && (t - d) < 28
        }
    }

    /// heroPick2(skip): the second showcase — a shuffled hero-pool
    /// pitch from a deep series, locked per edition by the caller.
    static func pick2(pool: [KHPitch], skipId: String?, byDir: [String: KHSeriesLite],
                      edition: KHEdition) -> KHPitch? {
        var r = KHRNG(seed: "kh-hero2-" + edition.day + edition.slot)
        let candidates = pool.filter { p in
            guard p.id != skipId, let s = byDir[p.dir] else { return false }
            return s.deep && !s.dup
        }
        return khShuffle(candidates, using: &r).first
    }
}

// MARK: - Three Picks (home.js computeThree)

enum KHThreePicks {
    static func compute(n: Int, heroId: String?, avoid: [String]?,
                        pool: [KHPitch], byDir: [String: KHSeriesLite],
                        ratings: KHRatingsEngine, edition: KHEdition) -> [KHPitch] {
        var r = KHRNG(seed: "kh-three-" + edition.key + "-\(n)")
        let base0 = pool.filter { p in
            guard p.id != heroId, let s = byDir[p.dir] else { return false }
            return s.c <= 8
        }
        var candidates = base0
        if let avoid {
            let filtered = base0.filter { !avoid.contains($0.id) }
            if filtered.count >= 3 { candidates = filtered }
        }
        if candidates.count < 3 { candidates = base0 }
        let sh = khWeightedShuffle(candidates, using: &r, hasAffinity: ratings.hasAffinity) {
            ratings.pitchFactor($0, byDir: byDir)
        }
        var pubs = Set<String>()
        var out: [KHPitch] = []
        for p in sh where out.count < 3 && !pubs.contains(p.pub) {
            pubs.insert(p.pub)
            out.append(p)
        }
        for p in sh where out.count < 3 && !out.contains(p) {
            out.append(p)
        }
        return out
    }
}

// MARK: - Continue Reading (home.js continueRow)

struct KHContinueItem: Equatable {
    var path: String
    var title: String
    var page: Int
    var pages: Int
    /// Progress percent: page/pages, capped at 100 (0 when the page
    /// count is unknown).
    var pct: Int {
        pages > 0 ? min(100, Int((Double(page) / Double(pages) * 100).rounded())) : 0
    }
    var pageText: String {
        pages > 0 ? "Page \(page) of \(pages)" : "Page \(page)"
    }
}

enum KHContinue {
    /// recent (max 12) wins; the single last book is the fallback.
    static func items(recent: [KHContinueItem], last: KHContinueItem?) -> [KHContinueItem] {
        if !recent.isEmpty { return Array(recent.prefix(12)) }
        if let last { return [last] }
        return []
    }
}

// MARK: - Rotating rows (home.js rotating + the deal generators)
//
// The web deals rows from a generator pool with one seeded RNG
// (kh-rows-<day><slot>); generators run in a fixed order and each
// consumes the shared stream. This port covers the principal
// generators in the web's order. enforceHome's rule is applied at
// the end: a series appears in at most one row (first row wins),
// empty rows drop, and the section count caps at HOMECAP.

struct KHHomeCard: Equatable {
    var seriesDir: String
    var title: String
    var subtitle: String
    var badge: String?
    var coverKey: String
    var coverVersion: String?
    var hasLargeCover: Bool
    var done: Bool
    /// Issue-level cards (storyline rows, milestones, drops,
    /// theme issue tiles): the book's full path. When set, the
    /// card opens the issue, not the series.
    var issuePath: String? = nil
    /// Direct art URL when the card's art is not a library cover
    /// (connecting-variant images, drop art). Wins over the
    /// path/series cover lookups.
    var imageURL: String? = nil
    /// Event cards (franchise rows): the r10 event id the card
    /// opens. When set, the card opens the event page.
    var eventId: String? = nil
    /// Milestone cards dedupe by full path in the web's
    /// enforceHome (cardKey's 'ms' branch); every other card
    /// dedupes by series dir.
    var dedupeByPath: Bool = false
    /// Marvel-drops cards: the drop issue id, so the view can
    /// wire the follow/save buttons the web's upCard carries.
    var dropId: Int? = nil
    /// The follow record this card's bell toggles (Coming Soon
    /// and Followed Issues cards), built from the drop issue
    /// and its week, exactly the shape the web's upCard writes
    /// into the shared follows doc.
    var follow: KHPrefFollow? = nil
    /// Coming Soon cards for issues that are NOT in the library
    /// yet (the web's .card.up): the cover renders dimmed with
    /// the "In N days" label centered over it and the card does
    /// not open anything. An upcoming issue that IS already in
    /// the library renders as a normal card instead (Noah,
    /// item 15, Dec 30 2026).
    var dropUpcoming: Bool = false
    /// Cover Artist Spotlight cards open the cover flow over
    /// the row's covers (the web's fillCas gallery), not the
    /// issue directly.
    var opensCoverFlow: Bool = false
}

struct KHHomeRow: Equatable {
    var title: String
    var subtitle: String
    var cards: [KHHomeCard]
    /// Theme sections show their total next to the title in
    /// the web ("N issues"); nil for ordinary rows.
    var countLabel: String? = nil
    /// The web row kind ('cont', 'saved', 'drops', 'cas',
    /// 'milestones'), set where the row is assembled; the
    /// ratingsHome post-pass skips those kinds. Empty for the
    /// ordinary generator/theme rows.
    var rowKind: String = ""
    /// Pitch cards (Pitches We Think You'll Like, Three Picks, New
    /// Series) carry a pitch instead of a plain series card.
    var pitchIds: [String] = []
}

struct KHHomeComposer {
    var series: [KHSeriesLite]        // S.series (dup rows dropped, as the store keeps them out)
    var byDir: [String: KHSeriesLite]
    var reads: [String: KHReadState]
    var pitches: [KHPitch]
    var chars: [(name: String, rx: String)]
    var creators: [(name: String, ids: [String])]
    var eventsNamed: [(name: String, rx: String)]
    var ratings: KHRatingsEngine
    var edition: KHEdition
    var heroDir: String?
    var nameByRegex: [String: String]
    /// Parity inputs (Dec 30): the issue-credit index, the set
    /// of indexed issue paths, the set of issue paths that have
    /// a cover, the per-series year map, the r10 events with
    /// their resolved owned-part paths, and the r9 locations.
    /// Defaulted so older constructions keep working.
    var iss: [String: KHIssueCredits] = [:]
    var eisner: [KHEisnerEntry] = []
    var r9CharNames: Set<String> = []
    var charIntros: [String: String] = [:]
    var creatorIndex: [String: KHCreatorCredit] = [:]
    var issuePaths: Set<String> = []
    var coverPaths: Set<String> = []
    var yrs: [String: [String: (a: String, z: String)]] = [:]
    var events: [KHEvent] = []
    var eventOwned: [String: [String]] = [:]
    var locations: [KHLocation] = []

    static let homeCap = 12

    private func card(_ s: KHSeriesLite, badge: String? = nil, subtitle: String? = nil) -> KHHomeCard {
        KHHomeCard(seriesDir: s.d, title: s.n,
                   subtitle: subtitle ?? (s.p + " · " + khCountText(s)),
                   badge: badge, coverKey: s.k, coverVersion: s.v,
                   hasLargeCover: s.lg, done: khDirDone(s, reads: reads))
    }

    private func pitchCard(_ p: KHPitch) -> KHHomeCard? {
        guard let s = byDir[p.dir] else { return nil }
        return KHHomeCard(seriesDir: s.d, title: p.name,
                          subtitle: p.head, badge: nil,
                          coverKey: s.k, coverVersion: s.v, hasLargeCover: s.lg,
                          done: khDirDone(s, reads: reads))
    }

    /// The comics pool every generator draws from: not magazines,
    /// has a cover, not the hero's series.
    private var comics: [KHSeriesLite] {
        series.filter { !$0.m && $0.hasCover && $0.d != heroDir }
    }

    /// A book card for issue-level rows (the web's bookCardHtml):
    /// art from the path's own cover, tap opens the issue.
    private func bookCard(_ path: String, badge: String? = nil, subtitle: String = "") -> KHHomeCard {
        KHHomeCard(seriesDir: (path as NSString).deletingLastPathComponent,
                   title: khBookTitle(path), subtitle: subtitle, badge: badge,
                   coverKey: "", coverVersion: nil, hasLargeCover: false,
                   done: reads[path]?.done == true, issuePath: path)
    }

    /// An event card (the web's evCard): lead cover + name, tap
    /// opens the event page.
    private func eventCard(_ ev: KHEvent, leadPath: String?) -> KHHomeCard {
        KHHomeCard(seriesDir: "", title: ev.sn ?? ev.n, subtitle: "",
                   badge: nil, coverKey: "", coverVersion: nil, hasLargeCover: false,
                   done: false, issuePath: leadPath, eventId: ev.id)
    }

    /// rotating(): the web deals its row generators from a
    /// SHUFFLED generator list fed by one seeded RNG stream
    /// (kh-rows-<day><slot>) — seasonal rows first, then Because
    /// (inserted by the caller at the seasonal boundary), then
    /// the shuffled generators until the cap. Each generator
    /// yields 0, 1 or 2 rows, as the web's generator HTML does.
    func rotatingRows() -> [KHHomeRow] {
        var r = KHRNG(seed: "kh-rows-" + edition.day + edition.slot)
        var rows: [KHHomeRow] = []
        let pool = comics
        let hasAff = ratings.hasAffinity
        func wshuf(_ list: [KHSeriesLite]) -> [KHSeriesLite] {
            khWeightedShuffle(list, using: &r, hasAffinity: hasAff) { ratings.seriesFactor($0) }
        }
        func row(_ title: String, _ subtitle: String, _ cards: [KHHomeCard],
                 pitchIds: [String] = []) -> [KHHomeRow] {
            cards.isEmpty ? [] : [KHHomeRow(title: title, subtitle: subtitle, cards: cards, pitchIds: pitchIds)]
        }

        // Seasonal rows deal first, in SEASONAL order, drawing
        // from the same stream (home.js seasonalRows(r)).
        rows.append(contentsOf: seasonalRows(using: &r))

        var gens: [() -> [KHHomeRow]] = []

        // Try a #1 — first issues of series never opened.
        gens.append {
            let picks = wshuf(pool.filter { $0.one && khUnreadSeries($0, reads: self.reads) }).prefix(14)
            return row("Try a #1", "First issues you haven't opened",
                       picks.map { self.card($0, badge: "#1") })
        }

        // More from <publisher> — a non-Marvel/DC publisher with 5+.
        gens.append {
            var cnt: [String: Int] = [:]
            for s in pool where s.p != "Marvel" && s.p != "DC" { cnt[s.p, default: 0] += 1 }
            let pubs = cnt.filter { $0.value >= 5 }.map { $0.key }.sorted()
            if pubs.isEmpty { return [] }
            let pub = pubs[Int(r.next() * Double(pubs.count))]
            let picks = wshuf(pool.filter { $0.p == pub }).prefix(14)
            return row("More from " + pub, "\(cnt[pub] ?? 0) series in your library",
                       picks.map { self.card($0) })
        }

        // Long runs — 40+ issues, unopened.
        gens.append {
            let picks = wshuf(pool.filter { $0.c >= 40 && khUnreadSeries($0, reads: self.reads) }).prefix(14)
            return row("Long runs", "40+ issues, settle in",
                       picks.map { self.card($0, badge: "\($0.c)") })
        }

        // Character shelves — one shuffled pick + one cycle pick.
        gens.append {
            var used = Set<String>()
            func shelf(_ c: (name: String, rx: String)) -> KHHomeRow? {
                if used.contains(c.name) { return nil }
                let m = KHNameMatch.matchAll(rx: c.rx, nameByRegex: self.nameByRegex, series: self.series)
                    .filter { pool.contains($0) }
                if m.count < 8 { return nil }
                used.insert(c.name)
                let picks = khWeightedShuffle(m, using: &r, hasAffinity: hasAff) {
                    self.ratings.seriesFactor($0)
                }.prefix(14)
                return KHHomeRow(title: c.name == "Star Trek" ? "Star Trek: Boldly Going…" : c.name + " shelf",
                                 subtitle: "\(m.count) series", cards: picks.map { self.card($0) })
            }
            var made: [KHHomeRow] = []
            for c in khShuffle(self.chars, using: &r) {
                if self.ratings.charFactor(c.name) < 0.45 { continue }
                if let rw = shelf(c) { made.append(rw); break }
            }
            for c in khCyc(self.chars, key: "shelf", dayNumber: self.edition.dayNumber, slot: self.edition.slot) {
                if let rw = shelf(c) { made.append(rw); break }
            }
            return made
        }

        // Pitches We Think You'll Like.
        gens.append {
            let heroPool = KHHero.pool(pitches: self.pitches, byDir: self.byDir,
                                       reads: self.reads, ratings: self.ratings)
            let picks = khWeightedShuffle(heroPool, using: &r, hasAffinity: hasAff) {
                self.ratings.pitchFactor($0, byDir: self.byDir)
            }.prefix(10)
            let cards = picks.compactMap { self.pitchCard($0) }
            return row("Pitches We Think You'll Like", "Hand-written, no spoilers",
                       cards, pitchIds: picks.map { $0.id })
        }

        // Creator spotlight — one shuffled + one cycle pick.
        gens.append {
            var used = Set<String>()
            func deal(_ c: (name: String, ids: [String])) -> KHHomeRow? {
                if used.contains(c.name) { return nil }
                let ps = self.pitches.filter { c.ids.contains($0.id) && self.byDir[$0.dir] != nil }
                if ps.count < 3 { return nil }
                used.insert(c.name)
                return KHHomeRow(title: khSpotlightTitle(
                                    name: c.name,
                                    credit: khCreatorLookup(self.creatorIndex, c.name)),
                                 subtitle: "\(ps.count) series in your library",
                                 cards: ps.compactMap { self.pitchCard($0) },
                                 pitchIds: ps.map { $0.id })
            }
            var made: [KHHomeRow] = []
            let gated = self.creators.filter { $0.ids.count >= 3 && self.ratings.creatorFactor($0.name) >= 0.45 }
            for c in khShuffle(gated, using: &r) {
                if let rw = deal(c) { made.append(rw); break }
            }
            let open = self.creators.filter { $0.ids.count >= 3 }
            for c in khCyc(open, key: "creator", dayNumber: self.edition.dayNumber, slot: self.edition.slot) {
                if let rw = deal(c) { made.append(rw); break }
            }
            return made
        }

        // Magazines.
        gens.append {
            let mags = self.series.filter { $0.m && $0.hasCover }
            let picks = khShuffle(mags, using: &r).prefix(14)
            return row("Magazines", "From your magazine rack",
                       picks.map { self.card($0, subtitle: "\($0.c) issue\($0.c == 1 ? "" : "s")") })
        }

        // Event rows — one shuffled + one cycle pick.
        gens.append {
            var used = Set<String>()
            func deal(_ e: (name: String, rx: String)) -> KHHomeRow? {
                if used.contains(e.name) { return nil }
                let m = KHNameMatch.matchAll(rx: e.rx, nameByRegex: self.nameByRegex, series: self.series)
                    .filter { pool.contains($0) }
                if m.count < 3 { return nil }
                used.insert(e.name)
                return KHHomeRow(title: "Event: " + e.name,
                                 subtitle: "\(m.count) series and tie-ins",
                                 cards: m.prefix(14).map { self.card($0) })
            }
            var made: [KHHomeRow] = []
            for e in khShuffle(self.eventsNamed, using: &r) {
                if self.ratings.eventFactor(e.name) < 0.45 { continue }
                if let rw = deal(e) { made.append(rw); break }
            }
            for e in khCyc(self.eventsNamed, key: "event", dayNumber: self.edition.dayNumber, slot: self.edition.slot) {
                if let rw = deal(e) { made.append(rw); break }
            }
            return made
        }

        // Connecting Variants — one cycle pick over the
        // non-theme sets; the row is the set's owned issues in
        // order, art from the variant images.
        gens.append {
            var all: [(artist: String, set: KHCXSet)] = []
            for entry in khCXSets() {
                for set in entry.sets where !set.theme {
                    all.append((artist: entry.artist, set: set))
                }
            }
            for c in khCyc(all, key: "cx", dayNumber: self.edition.dayNumber, slot: self.edition.slot) {
                let owned = c.set.items.compactMap { item -> (item: KHCXItem, path: String)? in
                    guard let full = khCXOwnedPath(rel: item.relPath, byDir: self.byDir,
                                                   issuePaths: self.issuePaths) else { return nil }
                    return (item, full)
                }
                if owned.count < 3 { continue }
                let cards = owned.map { o in
                    KHHomeCard(seriesDir: (o.path as NSString).deletingLastPathComponent,
                               title: o.item.label, subtitle: "", badge: nil,
                               coverKey: "", coverVersion: nil, hasLargeCover: false,
                               done: self.reads[o.path]?.done == true,
                               issuePath: o.path, imageURL: o.item.imageURL)
                }
                return row("Connecting Variants: " + c.set.name,
                           "\(c.set.items.count)-part connecting \(c.set.suffix != nil ? "covers" : "variants") by \(c.artist) — read them in order",
                           cards)
            }
            return []
        }

        // Complete in an Evening — 2–6 books, unopened preferred.
        gens.append {
            let pool2 = pool.filter { $0.c >= 2 && $0.c <= 6 }
            let un = pool2.filter { khUnreadSeries($0, reads: self.reads) }
            let picks = wshuf(un.count >= 3 ? un : pool2).prefix(14)
            if picks.count < 3 { return [] }
            return row("Complete in an Evening", "Short runs you can finish tonight",
                       picks.map { self.card($0, badge: "\($0.c)") })
        }

        // One-Shots & Single Stories.
        gens.append {
            let picks = wshuf(pool.filter { $0.one || $0.c == 1 }).prefix(14)
            if picks.count < 3 { return [] }
            return row("One-Shots & Single Stories", "One and done — a complete story in a single issue",
                       picks.map { self.card($0) })
        }

        // Deep Dive: The <decade>s.
        gens.append {
            var byDec: [Int: [KHSeriesLite]] = [:]
            for s in pool {
                let y = khSeriesYear(s.n)
                if y == 9999 { continue }
                byDec[(y / 10) * 10, default: []].append(s)
            }
            let decs = byDec.filter { $0.value.count >= 3 }.map { $0.key }.sorted()
            if decs.isEmpty { return [] }
            let d = decs[Int(r.next() * Double(decs.count))]
            let picks = wshuf(byDec[d] ?? []).prefix(14)
            if picks.count < 3 { return [] }
            return row("Deep Dive: The \(d)s",
                       "\(byDec[d]?.count ?? 0) series that started in the \(d)s",
                       picks.map { self.card($0) })
        }

        // Start a Storyline (pitch evparts) — up to two rows.
        gens.append {
            let ps = khShuffle(self.pitches.filter {
                $0.ev && $0.evparts.count >= 3 && $0.dir != self.heroDir
            }, using: &r)
            var made: [KHHomeRow] = []
            for p in ps {
                if made.count >= 2 { break }
                let paths = p.evparts.map { khComicsRoot + $0 }
                    .filter { self.byDir[($0 as NSString).deletingLastPathComponent] != nil }
                if paths.count < 3 { continue }
                let nm = p.head.isEmpty ? p.name : p.head
                made.append(KHHomeRow(
                    title: "Start a Storyline: " + nm,
                    subtitle: "\(nm) — the first \(min(10, paths.count)) parts, in reading order",
                    cards: paths.prefix(10).map { self.bookCard($0) }))
            }
            return made
        }

        // Writer Spotlight — up to two rows.
        gens.append {
            self.writerSpotlights(using: &r)
        }

        // Artist Spotlight — interior artists, tier-ordered.
        gens.append {
            let cand = self.creatorIndex.filter { $0.value.artistDirs.count >= 3 }.map { $0.key }
            let pick = khTierOrder(cand, key: "artist", tailEvery: 4,
                                   dayNumber: self.edition.dayNumber, slot: self.edition.slot) { $0 }
            for name in pick {
                guard let x = khCreatorLookup(self.creatorIndex, name) else { continue }
                let list = x.artistDirs.compactMap { self.byDir[$0] }
                    .filter { s in !s.m && pool.contains(s) }
                if list.count < 3 { continue }
                let sorted = list.sorted { a, b in
                    if a.one != b.one { return a.one }
                    return khSeriesYear(a.n) < khSeriesYear(b.n)
                }
                let top = list.sorted { $0.c > $1.c }.prefix(2).map { $0.n }
                return row("Artist Spotlight: " + name,
                           "Interior art on " + top.joined(separator: " and ")
                               + " — \(list.count) series in your library",
                           sorted.prefix(14).map { self.card($0, badge: $0.one ? "#1" : nil) })
            }
            return []
        }

        // Cover Artist Spotlight — the tier-first cover artist;
        // the row is their covers (tap opens the cover flow).
        gens.append {
            let artists = khCoverArtists(self.creatorIndex)
                .filter { x in x.paths.contains { self.coverPaths.contains($0) } }
            let cand = khTierOrder(artists, key: "coverartist", tailEvery: 4,
                                   dayNumber: self.edition.dayNumber, slot: self.edition.slot) { $0.name }
            guard let pick = cand.first else { return [] }
            let cards = pick.paths.map { path in
                KHHomeCard(seriesDir: (path as NSString).deletingLastPathComponent,
                           title: khBookTitle(path), subtitle: "", badge: nil,
                           coverKey: "", coverVersion: nil, hasLargeCover: false,
                           done: self.reads[path]?.done == true, issuePath: path,
                           opensCoverFlow: true)
            }
            return row("Cover Artist Spotlight: " + pick.name,
                       "\(pick.paths.count) Covers", cards)
        }

        // Franchise Events — r10 events grouped by badge, one
        // cycle pick, event cards.
        gens.append {
            var byB: [String: [KHEvent]] = [:]
            for ev in self.events where self.eventOwned[ev.id]?.isEmpty == false {
                for b in ev.b where !["DC", "Marvel", "Archie", "Disney", "Marvel UK"].contains(b) {
                    byB[b, default: []].append(ev)
                }
            }
            let names = byB.filter { $0.value.count >= 3 }.map { $0.key }
            for name in khCyc(names, key: "franchise", dayNumber: self.edition.dayNumber, slot: self.edition.slot) {
                let evs = (byB[name] ?? []).sorted { a, b in (a.y.last ?? 0) > (b.y.last ?? 0) }
                if evs.count < 3 { continue }
                return row(name + " Events",
                           "\(evs.count) storylines and events — tap one to open its reading order",
                           evs.prefix(14).map { self.eventCard($0, leadPath: self.eventOwned[$0.id]?.first) })
            }
            return []
        }

        // Start a Storyline (r10 event version).
        gens.append {
            let visible = self.events.filter { self.eventOwned[$0.id]?.isEmpty == false }
            for ev in khCyc(visible, key: "storyline", dayNumber: self.edition.dayNumber, slot: self.edition.slot) {
                let own = self.eventOwned[ev.id] ?? []
                if own.count < 3 { continue }
                let nm = ev.sn ?? ev.n
                return row("Start a Storyline: " + nm,
                           "\(nm) — the first \(min(10, own.count)) parts, in reading order",
                           own.prefix(10).map { self.bookCard($0) })
            }
            return []
        }

        // This Year in Comics: <year>.
        gens.append {
            let by = khYearsIndex(series: self.series, yrs: self.yrs)
            let ys = by.filter { $0.key <= 2026 && $0.value.count >= 8 }.map { $0.key }.sorted()
            if ys.isEmpty { return [] }
            guard let y = khCyc(ys, key: "year", dayNumber: self.edition.dayNumber,
                                slot: self.edition.slot).first else { return [] }
            var seen = Set<String>()
            var list: [KHSeriesLite] = []
            for e in by[y] ?? [] {
                if seen.contains(e.series.d) { continue }
                seen.insert(e.series.d)
                if pool.contains(e.series) { list.append(e.series) }
            }
            if list.count < 3 { return [] }
            let picks = wshuf(list).prefix(14)
            return row("This Year in Comics: \(y)",
                       "\(list.count) series from \(y) in your library",
                       picks.map { self.card($0) })
        }

        // Location shelf.
        gens.append {
            for loc in khCyc(self.locations, key: "loc", dayNumber: self.edition.dayNumber, slot: self.edition.slot) {
                let m = KHNameMatch.matchAll(rx: loc.rx, nameByRegex: self.nameByRegex, series: self.series)
                    .filter { pool.contains($0) }
                if m.count < 3 { continue }
                let picks = wshuf(m).prefix(14)
                return row(loc.n + " shelf",
                           "\(m.count) series set in and around " + loc.n,
                           picks.map { self.card($0) })
            }
            return []
        }

        // Hidden Gems (50% edition gate).
        gens.append {
            var gate = KHRNG(seed: "kh-gems-" + self.edition.day + self.edition.slot)
            if gate.next() >= 0.5 { return [] }
            var rg = KHRNG(seed: "kh-gems-mix-" + self.edition.day + self.edition.slot)
            var gems: [KHSeriesLite] = []
            var seen = Set<String>()
            func add(_ s: KHSeriesLite) {
                if !seen.contains(s.d) { seen.insert(s.d); gems.append(s) }
            }
            pool.filter { $0.p != "Marvel" && $0.p != "DC" }.forEach(add)
            let marq: Set<String> = ["Spider-Man", "Batman", "X-Men", "Wolverine", "Superman",
                                     "Avengers", "Iron Man", "Captain America", "Thor", "Hulk",
                                     "Deadpool", "Wonder Woman", "Justice League", "Fantastic Four",
                                     "Daredevil", "Punisher", "Green Lantern", "The Flash", "Aquaman",
                                     "Star Wars"]
            for c in khShuffle(self.chars.filter { !marq.contains($0.name) }, using: &rg) {
                let m = KHNameMatch.matchAll(rx: c.rx, nameByRegex: self.nameByRegex, series: self.series)
                    .filter { pool.contains($0) }
                if m.count >= 3 && m.count <= 10 { m.forEach(add); break }
            }
            pool.filter { $0.p != "Marvel" && $0.p != "DC" && $0.c >= 4 && $0.c <= 12 }.forEach(add)
            let picks = khShuffle(gems, using: &rg).prefix(14)
            if picks.count < 3 { return [] }
            return row("Hidden Gems",
                       "Lesser-known series and characters from your library — complete stories worth your time",
                       picks.map { self.card($0) })
        }

        // A Year of Marvels (50% edition gate).
        gens.append {
            var gate = KHRNG(seed: "kh-yom-" + self.edition.day + self.edition.slot)
            if gate.next() >= 0.5 { return [] }
            let list = pool.filter {
                $0.n.range(of: "a year of marvels", options: .caseInsensitive) != nil
            }
            if list.count < 3 { return [] }
            let sorted = list.sorted { $0.n.localizedCaseInsensitiveCompare($1.n) == .orderedAscending }
            return row("A Year of Marvels",
                       "A year of monthly one-shot Infinite Comics — one for each month of 2016, each a standalone story spotlighting different heroes",
                       sorted.map { self.card($0) })
        }

        // Historical & Alternate Eras.
        gens.append {
            let rx = #"\b1602\b|\b1776\b|\bnoir\b|invaders|kid colt|marvel westerns"#
            let list = pool.filter {
                $0.n.range(of: "facsimile", options: .caseInsensitive) == nil
                    && $0.n.range(of: rx, options: [.regularExpression, .caseInsensitive]) != nil
            }
            if list.count < 3 { return [] }
            let picks = wshuf(list).prefix(14)
            return row("Historical & Alternate Eras",
                       "Set in other centuries — 1602, 1776, the Noir line, WWII Invaders and the Old West",
                       picks.map { self.card($0) })
        }

        // Time Travel Adventures.
        gens.append {
            let rx = #"avengers forever|\btimeless\b|kang the conqueror|^cable\b|bishop: the last x-man|days of future past"#
            var dirs = Set<String>()
            for s in pool where s.n.range(of: rx, options: [.regularExpression, .caseInsensitive]) != nil {
                dirs.insert(s.d)
            }
            for p in self.pitches {
                let text = p.name + " " + p.head + " " + p.hook
                if text.range(of: #"time[- ]travel|through time|kang the conqueror"#,
                              options: [.regularExpression, .caseInsensitive]) != nil {
                    dirs.insert(p.dir)
                }
            }
            let list = dirs.compactMap { self.byDir[$0] }.filter { pool.contains($0) }
            if list.count < 3 { return [] }
            let picks = wshuf(list).prefix(14)
            return row("Time Travel Adventures",
                       "Time-hopping heroes, Kang, Cable and futures that must not happen",
                       picks.map { self.card($0) })
        }

        // Multiverse Adventures.
        gens.append {
            let rx = #"exiles|spider-verse|spider-geddon|earth x|paradise x|universe x|battleworld"#
            var dirs = Set<String>()
            for s in pool {
                if s.n.range(of: #"official guide|handbook|role-playing"#,
                             options: [.regularExpression, .caseInsensitive]) != nil { continue }
                if s.n.range(of: rx, options: [.regularExpression, .caseInsensitive]) != nil
                    || s.n.range(of: #"^ultimate\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
                    dirs.insert(s.d)
                }
            }
            for p in self.pitches {
                let text = p.name + " " + p.head + " " + p.hook
                if text.range(of: #"multiverse|alternate reality|parallel (earth|world|universe)"#,
                              options: [.regularExpression, .caseInsensitive]) != nil {
                    dirs.insert(p.dir)
                }
            }
            let list = dirs.compactMap { self.byDir[$0] }.filter { pool.contains($0) }
            if list.count < 3 { return [] }
            let picks = wshuf(list).prefix(14)
            return row("Multiverse Adventures",
                       "Alternate realities, parallel worlds and the Exiles who hop between them",
                       picks.map { self.card($0) })
        }

        // Villain Spotlight.
        gens.append {
            self.villainSpotlight().map { [$0] } ?? []
        }

        // The web shuffles the generator list with the shared
        // stream, then deals until the row cap.
        let shuffled = khShuffle(gens, using: &r)
        for g in shuffled {
            if rows.count >= Self.homeCap { break }
            rows.append(contentsOf: g())
        }
        // Item K: the wide-row spacing rule runs over the
        // dealt rotation before enforceHome's dedupe/cap.
        return enforceHome(khSpaceWideRows(rows))
    }

    /// seasonalRows(r): the in-month seasonal rows, in SEASONAL
    /// order, sharing the caller's RNG stream.
    func seasonalRows(using r: inout KHRNG) -> [KHHomeRow] {
        let month = Int(edition.day.dropFirst(5).prefix(2)) ?? 0
        var out: [KHHomeRow] = []
        for sd in khSeasonals where sd.months.contains(month) {
            let list = series.filter { s in
                !s.m && s.hasCover
                    && s.n.range(of: sd.pattern, options: [.regularExpression, .caseInsensitive]) != nil
            }
            if list.count < 3 { continue }
            let picks = khWeightedShuffle(list, using: &r, hasAffinity: ratings.hasAffinity) {
                self.ratings.seriesFactor($0)
            }.prefix(14)
            out.append(KHHomeRow(title: sd.title, subtitle: sd.subtitle,
                                 cards: picks.map { card($0) }))
        }
        return out
    }

    /// How many seasonal rows this edition deals (the Because
    /// row's insertion point in the web's order: seasonal rows
    /// first, then Because, then the shuffled generators).
    var seasonalRowCount: Int {
        let month = Int(edition.day.dropFirst(5).prefix(2)) ?? 0
        return khSeasonals.filter { sd in
            sd.months.contains(month) && series.filter { s in
                !s.m && s.hasCover
                    && s.n.range(of: sd.pattern, options: [.regularExpression, .caseInsensitive]) != nil
            }.count >= 3
        }.count
    }

    /// Writer Spotlights (home.js's writer generator): the
    /// WRITERS table plus dynamic writers (3+ written series in
    /// the creator index), star-weighted cycles (writer-star
    /// step 2, writer-tail step 1); up to two rows.
    private func writerSpotlights(using r: inout KHRNG) -> [KHHomeRow] {
        var allW = khWriters
        var seenW = Set(allW.map { $0.name.lowercased() })
        for (name, credit) in creatorIndex where credit.writerDirs.count >= 3 {
            if !seenW.contains(name.lowercased()) {
                seenW.insert(name.lowercased())
                allW.append((name: name, blurb: ""))
            }
        }
        var wStars: [(name: String, blurb: String)] = []
        var wTail: [(name: String, blurb: String)] = []
        for w in allW {
            let wt = khStarWeight(w.name)
            if wt == 2 { wStars.append(w); wStars.append(w) }
            else if wt == 1 { wStars.append(w) }
            else { wTail.append(w) }
        }
        let wsc = khCyc(wStars, key: "writer-star", step: 2,
                        dayNumber: edition.dayNumber, slot: edition.slot)
        let wtc = khCyc(wTail, key: "writer-tail",
                        dayNumber: edition.dayNumber, slot: edition.slot)
        let edIxW = edition.dayNumber * 2 + (edition.slot == "pm" ? 1 : 0)
        let cand: [(name: String, blurb: String)] = wtc.isEmpty ? wsc
            : (edIxW % 2 == 0 ? wsc + wtc : (wsc.first.map { [$0] } ?? []) + wtc + Array(wsc.dropFirst()))
        var dealt = Set<String>()
        var made: [KHHomeRow] = []
        for c in cand {
            if made.count >= 2 { break }
            if dealt.contains(c.name) { continue }
            var dirs = Set<String>()
            for cr in creators where cr.name.lowercased() == c.name.lowercased() {
                for id in cr.ids {
                    if let p = pitches.first(where: { $0.id == id }), byDir[p.dir] != nil {
                        dirs.insert(p.dir)
                    }
                }
            }
            if let credit = khCreatorLookup(creatorIndex, c.name), credit.writerCount >= 2 {
                dirs.formUnion(credit.writerDirs)
            }
            let list = dirs.compactMap { byDir[$0] }.filter { s in
                !s.m && comics.contains(s)
            }
            if list.count < 3 { continue }
            dealt.insert(c.name)
            let sorted = list.sorted { a, b in
                if a.one != b.one { return a.one }
                return khSeriesYear(a.n) < khSeriesYear(b.n)
            }
            var sub = c.blurb
            if sub.isEmpty {
                let topW = list.sorted { $0.c > $1.c }.prefix(3).map { $0.n }
                sub = "Writer of " + (topW.count > 1
                    ? topW.dropLast().joined(separator: ", ") + " and " + (topW.last ?? "")
                    : (topW.first ?? ""))
            }
            made.append(KHHomeRow(title: "Writer Spotlight: " + c.name, subtitle: sub,
                                  cards: sorted.prefix(14).map { card($0, badge: $0.one ? "#1" : nil) }))
        }
        return made
    }

    /// Villain Spotlight (home.js's villain generator): one
    /// cycle pick over VILLAINS; cards are headline series
    /// (count desc), up to 3 event cards, then pitch cards,
    /// dealing only at 4+ cards total.
    func villainSpotlight() -> KHHomeRow? {
        for v in khCyc(khVillains, key: "villain", dayNumber: edition.dayNumber, slot: edition.slot) {
            var seenDir = Set<String>()
            var head: [KHSeriesLite] = []
            for s in comics {
                if s.n.range(of: v.seriesPattern, options: [.regularExpression, .caseInsensitive]) == nil { continue }
                if let ex = v.excludePattern,
                   (s.n + " " + s.p).range(of: ex, options: [.regularExpression, .caseInsensitive]) != nil { continue }
                head.append(s)
                seenDir.insert(s.d)
            }
            var evs: [KHEvent] = []
            if let ep = v.eventPattern {
                for ev in events where eventOwned[ev.id]?.isEmpty == false {
                    let nm = ev.sn ?? ev.n
                    if nm.range(of: ep, options: [.regularExpression, .caseInsensitive]) != nil {
                        evs.append(ev)
                    }
                }
            }
            var ps: [KHPitch] = []
            for p in pitches {
                if p.dir.isEmpty || seenDir.contains(p.dir) { continue }
                guard let s = byDir[p.dir], comics.contains(s) else { continue }
                if let pub = v.pitchPublisher, p.pub != pub { continue }
                let text = p.name + " " + p.head + " " + p.hook
                if text.range(of: v.pitchPattern, options: [.regularExpression, .caseInsensitive]) != nil {
                    seenDir.insert(p.dir)
                    ps.append(p)
                }
            }
            if head.count + evs.count + ps.count < 4 { continue }
            head.sort { a, b in
                if a.c != b.c { return a.c > b.c }
                return khSeriesYear(a.n) < khSeriesYear(b.n)
            }
            var cards = head.prefix(8).map { card($0) }
            for ev in evs.prefix(3) {
                cards.append(eventCard(ev, leadPath: eventOwned[ev.id]?.first))
            }
            for p in ps where cards.count < 14 {
                if let c = pitchCard(p) { cards.append(c) }
            }
            return KHHomeRow(title: "Villain Spotlight: " + v.name, subtitle: v.subtitle, cards: cards)
        }
        return nil
    }

    /// Because You Liked/Loved — from the newest positive rating.
    func becauseRow() -> KHHomeRow? {
        let a = ratings.affinity()
        if a.n == 0 { return nil }
        var best: (key: String, value: Int, atMs: Double)? = nil
        for (k, e) in ratings.ratings where e.value > 0 {
            if best == nil || e.atMs > best!.atMs { best = (k, e.value, e.atMs) }
        }
        guard let best else { return nil }
        let sk: String
        if best.key.hasPrefix("i") {
            let body = String(best.key.dropFirst(2))
            guard let slash = body.lastIndex(of: "/") else { return nil }
            sk = "s|" + String(body[..<slash])
        } else { sk = best.key }
        guard let src = series.first(where: { khRkSeries($0.d) == sk }) else { return nil }
        let cand = comics.filter { $0.d != src.d && khSeriesDone(dir: $0.d, reads: reads) == 0 }
            .map { (s: $0, f: ratings.seriesFactor($0)) }
            .filter { $0.f > 1.1 }
            .sorted { $0.f > $1.f }
        if cand.count < 3 { return nil }
        var r = KHRNG(seed: "kh-rows-" + edition.day + edition.slot)
        let top = Array(cand.prefix(24))
        let picks = khWeightedShuffle(top, using: &r, hasAffinity: true) { $0.f }.prefix(14)
        return KHHomeRow(title: "Because You " + (best.value == 2 ? "Loved " : "Liked ") + src.n,
                         subtitle: "Similar writers, artists, characters and series",
                         cards: picks.map { card($0.s) })
    }

    /// enforceHome: the web's DOM pass — dedupe cards across
    /// rows by cardKey (milestone cards by full path, other
    /// cards by series dir, event cards keyless and never
    /// deduped), drop rows left with fewer than 2 cards, cap
    /// the row count. Continue/Saved/Downloads never pass
    /// through here, as in the web.
    func enforceHome(_ rows: [KHHomeRow], seedSeen: Set<String> = []) -> [KHHomeRow] {
        var seen = seedSeen
        if let heroDir { seen.insert(heroDir) }
        var out: [KHHomeRow] = []
        for row in rows {
            if out.count >= Self.homeCap { break }
            var kept: [KHHomeCard] = []
            var keptPitches: [String] = []
            for (i, c) in row.cards.enumerated() {
                if c.eventId != nil {
                    kept.append(c)
                    if i < row.pitchIds.count { keptPitches.append(row.pitchIds[i]) }
                    continue
                }
                let key = c.dedupeByPath ? (c.issuePath ?? c.seriesDir) : c.seriesDir
                if seen.contains(key) { continue }
                kept.append(c)
                if i < row.pitchIds.count { keptPitches.append(row.pitchIds[i]) }
            }
            for c in kept where c.eventId == nil {
                seen.insert(c.dedupeByPath ? (c.issuePath ?? c.seriesDir) : c.seriesDir)
            }
            if kept.count < 2 { continue }
            var r2 = row
            r2.cards = kept
            r2.pitchIds = keptPitches
            out.append(r2)
        }
        return out
    }

}

// MARK: - Full-parity data + helpers (Dec 30 2026)
//
// The rest of home.js's Home catalog, ported for the full-parity
// build Noah asked for ("Don't see the three new ones. Lots is
// missing."): drops, milestones, seasonal rows, the remaining
// rotating generators (connecting variants, one-shots, decades,
// storylines, writer/artist/cover-artist spotlights, franchise
// events, This Year, locations, hidden gems, historical / time
// travel / multiverse, villain spotlights), the More tail
// (Followed Issues, Eisner, Character Spotlights, themes incl.
// the Frank Miller tribute). Data tables below are verbatim
// from home.js (origin/main, 2026-12-30).

// MARK: Drops (/api/marvel-drops, home.js splitDrops/dropCard/upCard)

/// One EIS row of r9-data.js: [relDir, award, winnerText, srcURL].
struct KHEisnerEntry: Equatable {
    var relDir: String
    var award: String
    var text: String
    var src: String?
}

/// The web's bookName(path): the file's base name without its
/// extension — an issue card's title.
func khBookTitle(_ path: String) -> String {
    ((path as NSString).lastPathComponent as NSString).deletingPathExtension
}


struct KHDropIssue: Equatable {
    var id: Int
    var t: String
    var y: Int?
    var no: String
    var print: String
    var avail: String
    var img: String
    var readable: Bool?
    var available: Bool?
    var inLibrary: Bool?
    var hasPathKey: Bool
    var pathEmpty: Bool

    /// dropUnreadable(): explicitly flagged unreadable issues
    /// are dropped from Latest (they still show in Coming Soon).
    var unreadable: Bool {
        readable == false || available == false || inLibrary == false
            || (hasPathKey && pathEmpty)
    }
}

struct KHDropWeek: Equatable {
    var fri: String
    var issues: [KHDropIssue]
}

/// nyDay(): today's date in America/New_York, YYYY-MM-DD.
func khNYDay(_ date: Date = Date()) -> String {
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.dateFormat = "yyyy-MM-dd"
    fmt.timeZone = TimeZone(identifier: "America/New_York")
    return fmt.string(from: date)
}

/// fmtFri(): "Fri, Dec 25" from a YYYY-MM-DD day.
func khFmtFri(_ day: String, stripWeekday: Bool = false) -> String {
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.dateFormat = "yyyy-MM-dd"
    fmt.timeZone = TimeZone(secondsFromGMT: 0)
    guard let d = fmt.date(from: String(day.prefix(10))) else { return day }
    let out = DateFormatter()
    out.locale = Locale(identifier: "en_US")
    out.dateFormat = "EEE, MMM d"
    out.timeZone = TimeZone(secondsFromGMT: 0)
    let s = out.string(from: d)
    if stripWeekday, let r = s.range(of: ", ") { return String(s[r.upperBound...]) }
    return s
}

/// fmtMonth(): "June 2020" from an ISO date (long month + year,
/// UTC — the web's toLocaleDateString options).
func khFmtMonth(_ iso: String) -> String {
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.dateFormat = "yyyy-MM-dd"
    fmt.timeZone = TimeZone(secondsFromGMT: 0)
    guard let d = fmt.date(from: String(iso.prefix(10))) else { return iso }
    let out = DateFormatter()
    out.locale = Locale(identifier: "en_US")
    out.dateFormat = "MMMM yyyy"
    out.timeZone = TimeZone(secondsFromGMT: 0)
    return out.string(from: d)
}

/// splitDrops(): re-bucket every drop issue by its own avail
/// day (falling back to the week's Friday): released days
/// (<= today, NY) become Latest (newest day first), the rest
/// Coming Soon (soonest first); weeks and issues dedupe, each
/// day's issues sort by title then natural issue number, and
/// unreadable issues drop out of Latest only.
func khSplitDrops(latest: [KHDropWeek], soon: [KHDropWeek], today: String)
    -> (latest: [KHDropWeek], soon: [KHDropWeek]) {
    var seenW = Set<String>()
    var seenI = Set<String>()
    var lat: [String: [KHDropIssue]] = [:]
    var soonB: [String: [KHDropIssue]] = [:]
    var latDays: [String] = []
    var soonDays: [String] = []
    for w in latest + soon {
        if w.fri.isEmpty || seenW.contains(w.fri) { continue }
        seenW.insert(w.fri)
        for i in w.issues {
            let key = "id:\(i.id)"
            if seenI.contains(key) { continue }
            seenI.insert(key)
            let day = i.avail.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
                ? i.avail : w.fri
            let released = day <= today
            if released && i.unreadable { continue }
            if released {
                if lat[day] == nil { latDays.append(day) }
                lat[day, default: []].append(i)
            } else {
                if soonB[day] == nil { soonDays.append(day) }
                soonB[day, default: []].append(i)
            }
        }
    }
    func byTitle(_ a: KHDropIssue, _ b: KHDropIssue) -> Bool {
        let t = a.t.localizedCompare(b.t)
        if t != .orderedSame { return t == .orderedAscending }
        return a.no.localizedStandardCompare(b.no) == .orderedAscending
    }
    return (
        latest: latDays.sorted(by: >).map { KHDropWeek(fri: $0, issues: lat[$0]!.sorted(by: byTitle)) },
        soon: soonDays.sorted().map { KHDropWeek(fri: $0, issues: soonB[$0]!.sorted(by: byTitle)) }
    )
}

/// normTitle() for drop matching: lowercase, non-alphanumerics
/// become single spaces, trimmed.
func khNormTitle(_ n: String) -> String {
    n.lowercased()
        .components(separatedBy: CharacterSet.alphanumerics.inverted)
        .filter { !$0.isEmpty }
        .joined(separator: " ")
}

/// ownedMarvel(): the library series a drop issue belongs to
/// (Marvel only, normalized "Title (Year)" equality).

/// Match an edition drops card to a Marvel drop by cover URL, then by title.
func khMatchDropCard(title: String, subtitle: String?, image: String?,
                     weeks: [KHDropWeek]) -> (issue: KHDropIssue, fri: String)? {
    var all: [(KHDropIssue, String)] = []
    for w in weeks {
        for i in w.issues { all.append((i, w.fri)) }
    }
    if let image, !image.isEmpty, let hit = all.first(where: { $0.0.img == image }) {
        return (hit.0, hit.1)
    }
    let want = khNormTitle(title + " " + (subtitle ?? ""))
    for (issue, fri) in all {
        let named = khNormTitle(issue.t + (issue.y.map { " (\($0))" } ?? "") + " " + issue.no)
        let plain = khNormTitle(issue.t + " " + issue.no)
        if named == want || plain == want || khNormTitle(title) == named {
            return (issue, fri)
        }
    }
    return nil
}

/// The library path of one drop issue, if that issue is in the series folder.
func khDropIssuePath(seriesDir: String, issueNo: String, paths: [String]) -> String? {
    guard let n = khFollowIssueNumber(issueNo) else { return nil }
    let hit = paths.first { p in
        khBookIssueNumber((p as NSString).lastPathComponent) == n
    }
    guard let hit else { return nil }
    return khFullPath(hit)
}

func khOwnedMarvel(_ series: [KHSeriesLite], t: String, y: Int?) -> KHSeriesLite? {
    let want = khNormTitle(t + (y.map { " (\($0))" } ?? ""))
    return series.first { $0.p == "Marvel" && khNormTitle($0.n) == want }
}

/// fixCase() for Coming Soon titles (the CASEFIX table).
func khFixCase(_ t: String) -> String {
    let fixes = ["dnx": "DNX", "x-men": "X-Men", "tva": "TVA", "shield": "S.H.I.E.L.D.",
                 "g.o.d.s.": "G.O.D.S."]
    return t.split(separator: " ").map { w in
        fixes[w.lowercased()] ?? String(w)
    }.joined(separator: " ")
}

/// inDays(): "In 1 day" / "In N days" (never below 1).
func khInDays(fri: String, today: Date = Date()) -> String {
    let parts = fri.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return "" }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    var dc = DateComponents()
    dc.year = parts[0]; dc.month = parts[1]; dc.day = parts[2]
    guard let target = cal.date(from: dc) else { return "" }
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: today),
                                  to: cal.startOfDay(for: target)).day ?? 0
    let n = max(1, days)
    return n == 1 ? "In 1 day" : "In \(n) days"
}

// MARK: Name / year helpers

/// yearOf(): the (YYYY) year in a series name, 9999 when absent.
func khSeriesYear(_ name: String) -> Int {
    guard let m = khRegexFirst(#"\((\d{4})(?:\s*-\s*(\d{4})?)?\)"#, name),
          let y = Int(m) else { return 9999 }
    return y
}

/// The first capture group of the first regex match, or nil.
func khRegexFirst(_ pattern: String, _ s: String) -> String? {
    guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
    let range = NSRange(s.startIndex..., in: s)
    guard let m = re.firstMatch(in: s, range: range), m.numberOfRanges > 1,
          let r = Range(m.range(at: 1), in: s) else { return nil }
    return String(s[r])
}

/// nk(): the web's series-key normalization — lowercase, a
/// leading "the" dropped, "&" becomes "and", non-alphanumerics
/// stripped.
func khNkKey(_ n: String) -> String {
    var s = n.lowercased()
    if s.hasPrefix("the ") { s = String(s.dropFirst(4)) }
    s = s.replacingOccurrences(of: "&", with: "and")
    return s.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
}

/// splitNames(): split a credits string into person names —
/// the web splits on commas / "and" / "&" and strips role words.
/// Used to build the creator index from issue credits.
func khSplitCreditNames(_ credits: String?) -> [String] {
    guard let credits, !credits.isEmpty else { return [] }
    let roles = ["written by", "drawn by", "art by", "cover by", "story by",
                 "script by", "pencils by", "inks by", "colors by", "colours by",
                 "letters by", "writer", "artist", "cover", "by"]
    var out: [String] = []
    let parts = credits
        .replacingOccurrences(of: " and ", with: ", ", options: .caseInsensitive)
        .components(separatedBy: CharacterSet(charactersIn: ",&;"))
    for raw in parts {
        var t = raw.trimmingCharacters(in: .whitespaces)
        var stripped = true
        while stripped {
            stripped = false
            for role in roles where t.lowercased().hasPrefix(role + " ") || t.lowercased() == role {
                t = String(t.dropFirst(role.count)).trimmingCharacters(in: .whitespaces)
                stripped = true
                break
            }
        }
        if t.count >= 2 { out.append(t) }
    }
    return out
}

// MARK: Creator index (home.js creatorIndex)
//
// Built from the issue credits (issues.json): per person, the
// series dirs they are credited on at all (d), as writer (wd),
// as interior artist (ad), and their cover-art book paths (cv).
// People on fewer than 2 series are dropped, as the web drops
// them. Keys are the credit names as written; the web keys its
// index through crKey (a canonical-name map) — native credits
// are matched with khCreditMatch semantics elsewhere, and the
// spotlight families below look names up case-insensitively.

struct KHCreatorCredit: Equatable {
    var dirs: Set<String> = []
    var writerDirs: Set<String> = []
    var artistDirs: Set<String> = []
    var coverPaths: [String] = []
    var writerCount: Int = 0
}

func khCreatorIndex(issues: [String: KHIssueCredits],
                    validDirs: Set<String>) -> [String: KHCreatorCredit] {
    var m: [String: KHCreatorCredit] = [:]
    for (path, e) in issues {
        let dir = (path as NSString).deletingLastPathComponent
        if !validDirs.contains(dir) { continue }
        let writers = khSplitCreditNames(e.w)
        let artists = khSplitCreditNames(e.a)
        for n in writers + artists {
            m[n, default: KHCreatorCredit()].dirs.insert(dir)
        }
        for n in writers {
            m[n, default: KHCreatorCredit()].writerDirs.insert(dir)
            m[n, default: KHCreatorCredit()].writerCount += 1
        }
        for n in artists {
            m[n, default: KHCreatorCredit()].artistDirs.insert(dir)
        }
        for n in khSplitCreditNames(e.c) {
            m[n, default: KHCreatorCredit()].dirs.insert(dir)
            m[n, default: KHCreatorCredit()].coverPaths.append(path)
        }
    }
    return m.filter { $0.value.dirs.count >= 2 }
}

/// Case-insensitive lookup into the creator index.
func khCreatorLookup(_ index: [String: KHCreatorCredit], _ name: String) -> KHCreatorCredit? {
    if let hit = index[name] { return hit }
    let want = name.lowercased()
    for (k, v) in index where k.lowercased() == want { return v }
    return nil
}

/// coverArtists(): creators with 8+ cover-art books across 2+
/// series, name-sorted (the Cover Artist Spotlight pool).
func khCoverArtists(_ index: [String: KHCreatorCredit]) -> [(name: String, paths: [String])] {
    index.filter { $0.value.coverPaths.count >= 8 && Set($0.value.coverPaths.map {
        ($0 as NSString).deletingLastPathComponent
    }).count >= 2 }
        .map { (name: $0.key, paths: $0.value.coverPaths.sorted { khNatCmp($0, $1) }) }
        .sorted { $0.name < $1.name }
}

/// natCmp: natural (numeric-aware) string compare, the web's
/// localeCompare(..., {numeric: true}) approximation.
func khNatCmp(_ a: String, _ b: String) -> Bool {
    a.localizedStandardCompare(b) == .orderedAscending
}

// MARK: Milestones (home.js milestoneOf / LGY, CB-132)

/// Legacy-numbering rules by series rel dir ("Publisher/Series
/// (Year)"): an issue numbered n (1...max) is really legacy
/// number n + off.
let khLGY: [String: (max: Int, off: Int)] = [
    "Marvel/Fantastic Four (1998)": (70, 429),
    "Marvel/Amazing Spider-Man (1999)": (58, 441),
    "Marvel/Amazing Spider-Man (2015)": (32, 756),
    "Marvel/Amazing Spider-Man (2025)": (35, 964),
    "Marvel/Avengers (2016)": (11, 660),
    "Marvel/Captain America (2005)": (50, 549),
    "Marvel/Doctor Strange (2015)": (26, 354),
    "Marvel/Spider-Man (2016)": (21, 212),
    "Marvel/X-Factor (2005)": (50, 149),
    "Marvel/Captain America (2023)": (16, 750),
    "Marvel/Doctor Strange (2025)": (10, 450),
]

struct KHMilestone: Equatable {
    var path: String
    var n: Int
    var label: String
    var legacy: Bool
}

/// milestoneOf(rel): the milestone for one library-relative
/// issue path, or nil. Century numbers (#100...#1000) match
/// directly or through the legacy rule; #750 matches too.
/// Annuals/specials (by folder name) and point issues never do.
func khMilestoneOf(rel: String) -> KHMilestone? {
    let parts = rel.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count >= 2 else { return nil }
    let file = String(parts[parts.count - 1])
    let dirRel = parts.dropLast().joined(separator: "/")
    if dirRel.range(of: #"(annual|special)"#, options: [.regularExpression, .caseInsensitive]) != nil {
        return nil
    }
    guard let numStr = khRegexFirst(#"#\s*(\d+)(?:\s*\([^)]*\))?\.(pdf|cbz|cbr)$"#, file),
          let n = Int(numStr) else { return nil }
    func century(_ x: Int?) -> Bool { x != nil && x! >= 100 && x! % 100 == 0 }
    var legacy: Int? = nil
    if let rule = khLGY[dirRel], n >= 1, n <= rule.max { legacy = n + rule.off }
    let full = "/Documents/Fun & Games/Comics/" + rel
    if century(n) { return KHMilestone(path: full, n: n, label: "#\(n)", legacy: false) }
    if century(legacy) { return KHMilestone(path: full, n: legacy!, label: "LGY #\(legacy!)", legacy: true) }
    if n == 750 { return KHMilestone(path: full, n: 750, label: "#750", legacy: false) }
    if legacy == 750 { return KHMilestone(path: full, n: 750, label: "LGY #750", legacy: true) }
    return nil
}

/// All milestone issues in the library (issues.json keys are
/// full paths in the native store; the web's are relative —
/// strip the comics root to get the rel form milestoneOf
/// wants), sorted by milestone number desc, series, path.
/// Series must exist and not be magazines, and the book needs
/// a cover (the web requires coverCard).
func khMilestones(issuePaths: [String], byDir: [String: KHSeriesLite],
                  hasCover: (String) -> Bool) -> [KHMilestone] {
    let root = "/Documents/Fun & Games/Comics/"
    var out: [KHMilestone] = []
    for path in issuePaths {
        guard path.hasPrefix(root) else { continue }
        let rel = String(path.dropFirst(root.count))
        guard let ms = khMilestoneOf(rel: rel) else { continue }
        let dir = (path as NSString).deletingLastPathComponent
        guard let s = byDir[dir], !s.m else { continue }
        if !hasCover(path) { continue }
        out.append(ms)
    }
    return out.sorted { a, b in
        if a.n != b.n { return a.n > b.n }
        let sa = byDir[(a.path as NSString).deletingLastPathComponent]?.n ?? ""
        let sb = byDir[(b.path as NSString).deletingLastPathComponent]?.n ?? ""
        if sa != sb { return sa.localizedCompare(sb) == .orderedAscending }
        return a.path < b.path
    }
}

// MARK: Spec resolution (home.js resolveSpec / issRe)
//
// A "spec" names a series by normalized key + year window and
// an issue number; resolving finds the book in the library.
// Used by the tribute / theme sections (Daredevil #158, ...).

struct KHSpec: Equatable {
    var keys: [String]
    var n: Int
    var y: Int
    var y0: Int
}

/// issRe(n, exact): "#0*n" not followed by another digit or
/// (for the loose form) a decimal point.
func khIssReMatch(_ text: String, n: Int, exact: Bool) -> Bool {
    let pattern = exact ? "#0*\(n)(?![0-9.\\-])" : "#0*\(n)(?![0-9.])"
    return text.range(of: pattern, options: .regularExpression) != nil
}

/// specSeries(): Marvel series whose normalized name key is in
/// the spec's keys and whose year fits (y <= spec.y when a year
/// is known, y >= spec.y0), newest year first.
func khSpecSeries(_ sp: KHSpec, series: [KHSeriesLite]) -> [KHSeriesLite] {
    series.filter { s in
        if s.p != "Marvel" { return false }
        let y = khSeriesYear(s.n)
        let yy = y == 9999 ? 0 : y
        if !sp.keys.contains(khNkKey(s.n)) { return false }
        if sp.y != 0 && yy != 0 && yy > sp.y { return false }
        if sp.y0 != 0 && yy < sp.y0 { return false }
        return true
    }.sorted { a, b in
        let ya = khSeriesYear(a.n), yb = khSeriesYear(b.n)
        return (ya == 9999 ? 0 : ya) > (yb == 9999 ? 0 : yb)
    }
}

/// resolveSpec over the issue-path set: the first candidate
/// series (newest first) holding an exact #n book; loose match
/// on the display title as the web's fallback. Returns the
/// book's full path.
func khResolveSpec(_ sp: KHSpec, series: [KHSeriesLite], issuePaths: [String]) -> String? {
    for s in khSpecSeries(sp, series: series) {
        let books = issuePaths.filter { ($0 as NSString).deletingLastPathComponent == s.d }
        if let hit = books.first(where: { khIssReMatch(($0 as NSString).lastPathComponent, n: sp.n, exact: true) }) {
            return hit
        }
        if let hit = books.first(where: { khIssReMatch(($0 as NSString).lastPathComponent, n: sp.n, exact: false) }) {
            return hit
        }
    }
    return nil
}

/// rng2(a, b, y, k): specs for issues a...b.
func khSpecRange(_ a: Int, _ b: Int, y: Int, keys: [String], y0: Int = 0) -> [KHSpec] {
    (a...b).map { KHSpec(keys: keys, n: $0, y: y, y0: y0) }
}

// MARK: Years index (home.js yearsIndex)
//
// Per year, the series active that year: from years.json when
// the dir has year data (with its a/z bounds), else from the
// (YYYY) or (YYYY-YYYY) span in the series name. Magazines are
// excluded. Values carry the year's a/z strings for sorting.

struct KHYearEntry: Equatable {
    var series: KHSeriesLite
    var a: String
    var z: String
}

func khYearsIndex(series: [KHSeriesLite],
                  yrs: [String: [String: (a: String, z: String)]]) -> [Int: [KHYearEntry]] {
    var by: [Int: [KHYearEntry]] = [:]
    for s in series where !s.m {
        if let ymap = yrs[s.d] {
            for (year, v) in ymap {
                if let y = Int(year) { by[y, default: []].append(KHYearEntry(series: s, a: v.a, z: v.z)) }
            }
            continue
        }
        // Name-span fallback: (YYYY), (YYYY-YYYY), (YYYY-).
        guard let open = s.n.range(of: "(", options: .backwards),
              let close = s.n.range(of: ")", options: [], range: open.upperBound..<s.n.endIndex) else { continue }
        let inner = String(s.n[open.upperBound..<close.lowerBound])
        let nums = inner.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = nums.first, let a = Int(first), (1900...2099).contains(a) else { continue }
        var z = a
        if inner.contains("-") {
            if nums.count > 1, let zend = Int(nums[1]) { z = zend }
            else { z = min(2026, a) }
        }
        for y in a...z { by[y, default: []].append(KHYearEntry(series: s, a: "", z: "")) }
    }
    return by
}

// MARK: Connecting variants (home.js cxOwned / cxVariantList)

/// The comics root every library path hangs under.
let khComicsRoot = "/Documents/Fun & Games/Comics/"

/// cxOwned(rel): the full library path for a CX item's
/// relative path when the book is in the library (its series
/// dir is known and, when issue data is loaded, the issue
/// itself is indexed); nil when not owned.
func khCXOwnedPath(rel: String, byDir: [String: KHSeriesLite],
                   issuePaths: Set<String>?) -> String? {
    let full = khComicsRoot + rel
    let dir = (full as NSString).deletingLastPathComponent
    if byDir[dir] == nil { return nil }
    if let issuePaths, !issuePaths.contains(full) { return nil }
    return full
}

/// cxVariantList(artist): the artist's owned connecting
/// variant covers across all their sets, in set order,
/// deduped — the cover-flow list for the artist's sets.
func khCXVariantList(artist: String, byDir: [String: KHSeriesLite],
                     issuePaths: Set<String>?) -> [(path: String, imageURL: String?)] {
    var out: [(path: String, imageURL: String?)] = []
    var seen = Set<String>()
    for entry in khCXSets() where entry.artist == artist {
        for set in entry.sets {
            for item in set.items {
                guard let full = khCXOwnedPath(rel: item.relPath, byDir: byDir, issuePaths: issuePaths),
                      !seen.contains(full) else { continue }
                seen.insert(full)
                out.append((path: full, imageURL: item.imageURL))
            }
        }
    }
    return out
}

// MARK: Seasonal rows (home.js SEASONAL / seasonalRows)

struct KHSeasonal: Equatable {
    var id: String
    var months: [Int]
    var title: String
    var subtitle: String
    var pattern: String
}

let khSeasonals: [KHSeasonal] = [
    KHSeasonal(id: "christmas", months: [12], title: "Christmas Comics",
               subtitle: "Holiday specials and Christmas stories from your library",
               pattern: #"christmas|x-mas|\bnoel\b|santa claus|season's beatings|holiday special"#),
    KHSeasonal(id: "halloween", months: [10], title: "Halloween Comics",
               subtitle: "Spooky specials and Halloween stories, including Star Trek: Holo-Ween",
               pattern: #"halloween|holo-?ween|spooktacular"#),
    KHSeasonal(id: "valentine", months: [2], title: "Valentine's Day Comics",
               subtitle: "Romance specials and Valentine stories from your library",
               pattern: #"valentine|love romances|romance redux"#),
    KHSeasonal(id: "summer", months: [6, 7, 8], title: "Summer Comics",
               subtitle: "Swimsuit specials and summer stories from your library",
               pattern: #"swimsuit|summer special|\bbeach\b"#),
]

// MARK: Villain spotlights (home.js VILLAINS)
//
// [name, subtitle, headline-series pattern, event-name pattern
// (or nil), pitch-text pattern, series exclude pattern (or
// nil), pitch publisher guard (or nil)]. A villain deals only
// with >= 4 cards across the three sources.

struct KHVillain: Equatable {
    var name: String
    var subtitle: String
    var seriesPattern: String
    var eventPattern: String?
    var pitchPattern: String
    var excludePattern: String?
    var pitchPublisher: String?
}

let khVillains: [KHVillain] = [
    KHVillain(name: "Thanos", subtitle: "The Mad Titan — his own series, and the stories where he comes for the Stones",
              seriesPattern: #"\bthanos\b"#, eventPattern: #"^(infinity gauntlet|infinity war|infinity crusade|infinity abyss|infinity countdown|infinity wars|infinity ending)\b"#, pitchPattern: #"\bthanos\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Kang", subtitle: "The Conqueror — a time-traveling warlord at war with his own past and future selves",
              seriesPattern: #"\bkang\b|avengers forever|\btimeless\b"#, eventPattern: nil, pitchPattern: #"\bkang\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Doctor Doom", subtitle: "Victor von Doom — monarch of Latveria, master of science and sorcery",
              seriesPattern: #"doctor doom|\bdoom\b"#, eventPattern: #"^(secret wars|secret wars ii|one world under doom|doomwar)\b"#, pitchPattern: #"doctor doom|victor von doom"#, excludePattern: #"doom patrol|star wars"#, pitchPublisher: nil),
    KHVillain(name: "Magneto", subtitle: "The Master of Magnetism — mutantkind's most dangerous defender",
              seriesPattern: #"\bmagneto\b"#, eventPattern: #"^(house of m|fatal attractions)\b"#, pitchPattern: #"\bmagneto\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Loki", subtitle: "The God of Mischief — Thor's brother and Asgard's greatest schemer",
              seriesPattern: #"\bloki\b"#, eventPattern: #"^siege$"#, pitchPattern: #"\bloki\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Ultron", subtitle: "The killer robot who keeps rebuilding himself to end humanity",
              seriesPattern: #"\bultron\b"#, eventPattern: #"^(age of ultron|ultron forever)\b"#, pitchPattern: #"\bultron\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Galactus", subtitle: "The Devourer of Worlds — a cosmic force older than the universe itself",
              seriesPattern: #"\bgalactus\b"#, eventPattern: #"ultimate galactus"#, pitchPattern: #"\bgalactus\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Red Skull", subtitle: "Johann Schmidt — Captain America's oldest enemy",
              seriesPattern: #"red skull"#, eventPattern: #"^axis$"#, pitchPattern: #"red skull"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Kingpin", subtitle: "Wilson Fisk — the crime lord who runs New York's underworld",
              seriesPattern: #"\bkingpin\b"#, eventPattern: #"^(devil's reign|shadowland)\b"#, pitchPattern: #"\bkingpin\b|wilson fisk"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Green Goblin", subtitle: "Norman Osborn — the Goblin, and the man who once ran the Marvel Universe",
              seriesPattern: #"green goblin|\bosborn\b"#, eventPattern: #"^(dark reign|siege|goblin nation|sinister war)$"#, pitchPattern: #"green goblin|norman osborn"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Doctor Octopus", subtitle: "Otto Octavius — a brilliant mind, four mechanical arms, and a grudge against Spider-Man",
              seriesPattern: #"doctor octopus|superior spider-man|superior octopus"#, eventPattern: #"^(death spiral|sinister war|ends of the earth)$"#, pitchPattern: #"doctor octopus|otto octavius"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Venom", subtitle: "The symbiote saga — Eddie Brock, the Venom line, and the King in Black",
              seriesPattern: #"\bvenom\b"#, eventPattern: #"^(king in black|absolute carnage|venomverse|venom war|extreme carnage|maximum carnage|venomized)\b"#, pitchPattern: #"\bvenom\b|eddie brock"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Carnage", subtitle: "Cletus Kasady — the symbiote serial killer",
              seriesPattern: #"\bcarnage\b"#, eventPattern: #"^(absolute carnage|maximum carnage|extreme carnage)\b"#, pitchPattern: #"\bcarnage\b|cletus kasady"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Apocalypse", subtitle: "En Sabah Nur — the first mutant, preaching survival of the fittest",
              seriesPattern: #"\bapocalypse\b"#, eventPattern: #"^(age of apocalypse|apocalypse wars|fall of the mutants)\b"#, pitchPattern: #"en sabah nur|\bapocalypse\b"#, excludePattern: nil, pitchPublisher: "Marvel"),
    KHVillain(name: "Mister Sinister", subtitle: "Nathaniel Essex — the geneticist obsessed with mutant bloodlines",
              seriesPattern: #"sins of sinister|sinister four"#, eventPattern: #"^(sins of sinister|inferno|mutant massacre)\b"#, pitchPattern: #"mister sinister|mr\. sinister|nathaniel essex"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Mephisto", subtitle: "Marvel's devil — always ready to offer a deal",
              seriesPattern: #"\bmephisto\b"#, eventPattern: #"^(damnation|one more day)\b"#, pitchPattern: #"\bmephisto\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Annihilus", subtitle: "Lord of the Negative Zone, commander of the Annihilation Wave",
              seriesPattern: #"annihilus"#, eventPattern: #"^(annihilation|last annihilation)\b"#, pitchPattern: #"annihilus"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Sabretooth", subtitle: "Victor Creed — Wolverine's most savage enemy",
              seriesPattern: #"sabretooth"#, eventPattern: #"^weapon x"#, pitchPattern: #"sabretooth"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Mystique", subtitle: "Raven Darkhölme — the shapeshifter no one can trust",
              seriesPattern: #"\bmystique\b"#, eventPattern: #"^messiah complex$"#, pitchPattern: #"\bmystique\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Juggernaut", subtitle: "Cain Marko — the unstoppable Juggernaut, avatar of Cyttorak",
              seriesPattern: #"juggernaut"#, eventPattern: #"^onslaught\b"#, pitchPattern: #"juggernaut"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Joker", subtitle: "The Clown Prince of Crime — Batman's agent of chaos",
              seriesPattern: #"\bjoker\b"#, eventPattern: #"joker war|death of the family|war of jokes and riddles"#, pitchPattern: #"\bjoker\b"#, excludePattern: nil, pitchPublisher: nil),
    KHVillain(name: "Sinestro", subtitle: "Thaal Sinestro — the Yellow Lantern who rules through fear",
              seriesPattern: #"sinestro"#, eventPattern: #"sinestro corps|blackest night"#, pitchPattern: #"sinestro"#, excludePattern: nil, pitchPublisher: nil),
]

// MARK: Creator star tiers (home.js STAR_TOP / STAR_RING / starWeight / tierOrder)

let khStarTop = ["Jonathan Hickman", "Tom King", "Grant Morrison", "Neil Gaiman", "Mark Waid",
                 "Brian Michael Bendis", "Chris Claremont", "Stan Lee", "Jason Aaron", "Scott Snyder",
                 "Geoff Johns", "Chip Zdarsky", "John Byrne", "Frank Miller", "Jack Kirby",
                 "Steve Ditko", "Jim Lee", "Alex Ross", "John Romita Jr.", "George Pérez",
                 "Joe Quesada", "Leinil Francis Yu", "Mark Bagley", "Peach Momoko"]
let khStarRing = ["Kurt Busiek", "Ed Brubaker", "Matt Fraction", "Brian K. Vaughan", "Gail Simone",
                  "Peter David", "Donny Cates", "Dan Slott", "James Tynion IV", "Warren Ellis",
                  "Rick Remender", "Kieron Gillen", "Al Ewing", "Kelly Thompson", "Walter Simonson",
                  "John Romita", "Neal Adams", "John Buscema", "Steve McNiven", "Bryan Hitch",
                  "Stuart Immonen", "Sara Pichelli", "Greg Capullo", "Mark Brooks", "Russell Dauterman",
                  "Phil Noto"]

/// starNorm(): lowercase, diacritics stripped.
func khStarNorm(_ n: String) -> String {
    n.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US"))
}

/// starWeight(): 2 for STAR_TOP, 1 for STAR_RING, else 0
/// ("walt simonson" aliases Walter Simonson's ring weight).
func khStarWeight(_ name: String) -> Int {
    let key = khStarNorm(name)
    if khStarTop.contains(where: { khStarNorm($0) == key }) { return 2 }
    if key == "walt simonson" { return 1 }
    if khStarRing.contains(where: { khStarNorm($0) == key }) { return 1 }
    return 0
}

/// tierOrder(): a spotlight family's candidates with the star
/// cycle first (top names doubled) and the long tail first on
/// every tailEvery-th edition instead.
func khTierOrder<T>(_ list: [T], key: String, tailEvery: Int,
                    dayNumber: Int, slot: String, nameOf: (T) -> String) -> [T] {
    var stars: [T] = []
    var tail: [T] = []
    for x in list {
        let w = khStarWeight(nameOf(x))
        if w == 2 { stars.append(x); stars.append(x) }
        else if w == 1 { stars.append(x) }
        else { tail.append(x) }
    }
    let sc = khCyc(stars, key: key + "-star", dayNumber: dayNumber, slot: slot)
    let tc = khCyc(tail, key: key + "-tail", dayNumber: dayNumber, slot: slot)
    if sc.isEmpty { return tc }
    if tc.isEmpty { return sc }
    let edIx = dayNumber * 2 + (slot == "pm" ? 1 : 0)
    return edIx % tailEvery == tailEvery - 1 ? tc + sc : sc + tc
}

// MARK: Writer spotlight blurbs (home.js WRITERS in rotating())

let khWriters: [(name: String, blurb: String)] = [
    ("Jonathan Hickman", "Architect of Fantastic Four, Avengers and Secret Wars — start with his #1s"),
    ("Grant Morrison", "New X-Men, All-Star Superman and Batman — Eisner-winning, mind-bending runs"),
    ("Alan Moore", "Watchmen and Swamp Thing — Eisner-winning, era-defining stories"),
    ("Neil Gaiman", "Sandman and Marvel 1602 — Eisner-winning storyteller"),
    ("Mark Waid", "Daredevil, Fantastic Four and Kingdom Come — Eisner-winning"),
    ("Kurt Busiek", "Marvels and Astro City — Eisner-winning"),
    ("Ed Brubaker", "Captain America and Daredevil — Eisner-winning noir superhero runs"),
    ("Matt Fraction", "Hawkeye and Invincible Iron Man — Eisner-winning"),
    ("Brian K. Vaughan", "Saga, Runaways and Y: The Last Man — Eisner-winning"),
    ("Tom King", "Vision, Mister Miracle and Batman — Eisner-winning"),
    ("Geoff Johns", "Green Lantern and The Flash — acclaimed, era-defining DC runs"),
    ("Gail Simone", "Birds of Prey, Batgirl and Secret Six — acclaimed fan-favorite runs"),
    ("Frank Miller", "Daredevil and The Dark Knight Returns — era-defining"),
    ("Warren Ellis", "Planetary, Transmetropolitan and Iron Man: Extremis — acclaimed"),
    ("Rick Remender", "Uncanny X-Force and Fear Agent — acclaimed, hard-edged runs"),
    ("Jason Aaron", "Thor, Wolverine and Scalped — acclaimed long runs"),
    ("Donny Cates", "Venom and Thor — cosmic, fan-favorite runs"),
    ("Chip Zdarsky", "Daredevil and Batman — Eisner-winning"),
    ("James Tynion IV", "Batman and Something Is Killing The Children — acclaimed"),
    ("Scott Snyder", "Batman and American Vampire — acclaimed, defining Batman run"),
    ("Brian Michael Bendis", "Ultimate Spider-Man, Avengers and Daredevil — Eisner-winning"),
    ("Peter David", "Incredible Hulk and X-Factor — Eisner-winning, decades-long runs"),
    ("Chris Claremont", "The definitive X-Men writer — Dark Phoenix Saga and Days of Future Past"),
]

// MARK: Themes (home.js THEMES / THEME_ROT / themeData)
//
// The Home "More" tail's theme sections. ser-based themes
// match Marvel series by name pattern (the web's ser():
// Marvel only, sorted newest-year first); spec-based
// themes resolve individual books (tributes, first
// appearances, Spider-Man through the ages). THEME_MIN
// in the web is the minimum count for a theme to show.

enum KHThemeKind: Equatable {
    case series(pattern: String, exclude: String?)
    case creator(pattern: String, specs: [KHSpec])
    case miller
    case firstAppearances
    case spiderAges
    case hellfireGala
    case newOnes
}

struct KHTheme: Equatable {
    var id: String
    var title: String
    var subtitle: String
    var min: Int
    var kind: KHThemeKind
}

/// The web's THEME_MIN default for theme sections.
let khThemeMinDefault = 3

let khLeeSpecs: [KHSpec] = [KHSpec(keys: ["fantasticfour"], n: 1, y: 1961, y0: 1961), KHSpec(keys: ["fantasticfour"], n: 5, y: 1961, y0: 1961), KHSpec(keys: ["fantasticfour"], n: 48, y: 1961, y0: 1961), KHSpec(keys: ["fantasticfour"], n: 52, y: 1961, y0: 1961), KHSpec(keys: ["xmen"], n: 1, y: 1963, y0: 1963), KHSpec(keys: ["journeyintomystery"], n: 83, y: 1952, y0: 1952), KHSpec(keys: ["amazingfantasy"], n: 15, y: 1962, y0: 1962), KHSpec(keys: ["amazingspiderman"], n: 1, y: 1963, y0: 1963), KHSpec(keys: ["amazingspiderman"], n: 50, y: 1963, y0: 1963), KHSpec(keys: ["strangetales"], n: 110, y: 1951, y0: 1951), KHSpec(keys: ["talesofsuspense"], n: 39, y: 1959, y0: 1959), KHSpec(keys: ["talestoastonish"], n: 27, y: 1959, y0: 1959), KHSpec(keys: ["daredevil"], n: 1, y: 1964, y0: 1964), KHSpec(keys: ["sgtfuryandhishowlingcommandos"], n: 1, y: 1963, y0: 1963), KHSpec(keys: ["silversurfer"], n: 3, y: 1968, y0: 1968)]
let khKirbySpecs: [KHSpec] = [KHSpec(keys: ["captainamericacomics"], n: 1, y: 1941, y0: 1941), KHSpec(keys: ["fantasticfour"], n: 1, y: 1961, y0: 1961), KHSpec(keys: ["fantasticfour"], n: 5, y: 1961, y0: 1961), KHSpec(keys: ["fantasticfour"], n: 19, y: 1961, y0: 1961), KHSpec(keys: ["fantasticfour"], n: 48, y: 1961, y0: 1961), KHSpec(keys: ["fantasticfour"], n: 52, y: 1961, y0: 1961), KHSpec(keys: ["xmen"], n: 1, y: 1963, y0: 1963), KHSpec(keys: ["xmen"], n: 4, y: 1963, y0: 1963), KHSpec(keys: ["journeyintomystery"], n: 83, y: 1952, y0: 1952), KHSpec(keys: ["journeyintomystery"], n: 85, y: 1952, y0: 1952), KHSpec(keys: ["avengers"], n: 8, y: 1963, y0: 1963), KHSpec(keys: ["talestoastonish"], n: 27, y: 1959, y0: 1959), KHSpec(keys: ["talestoastonish"], n: 13, y: 1959, y0: 1959), KHSpec(keys: ["talestoastonish"], n: 35, y: 1959, y0: 1959), KHSpec(keys: ["talestoastonish"], n: 44, y: 1959, y0: 1959)]
let khDitkoSpecs: [KHSpec] = [KHSpec(keys: ["amazingfantasy"], n: 15, y: 1962, y0: 1962), KHSpec(keys: ["amazingspiderman"], n: 1, y: 1963, y0: 1963), KHSpec(keys: ["amazingspiderman"], n: 3, y: 1963, y0: 1963), KHSpec(keys: ["amazingspiderman"], n: 14, y: 1963, y0: 1963), KHSpec(keys: ["amazingspiderman"], n: 25, y: 1963, y0: 1963), KHSpec(keys: ["amazingspiderman"], n: 31, y: 1963, y0: 1963), KHSpec(keys: ["strangetales"], n: 110, y: 1951, y0: 1951), KHSpec(keys: ["talestoastonish"], n: 13, y: 1959, y0: 1959)]

/// MILLER_SPECS: Daredevil #158-191 + Wolverine #1-4
/// (y0 = the series' start year, as the web sets it), and
/// MILLER_BAT: Batman #404-407.
let khMillerSpecs: [KHSpec] = khSpecRange(158, 191, y: 1964, keys: ["daredevil"], y0: 1964)
    + khSpecRange(1, 4, y: 1982, keys: ["wolverine"], y0: 1982)
let khMillerBatSpecs: [KHSpec] = khSpecRange(404, 407, y: 1940, keys: ["batman"])
let khMillerSeriesPattern = #"^(elektra:? assassin|elektra lives again|ronin|batman:? the dark knight returns|the dark knight returns|dark knight returns|the dark knight strikes again|dark knight iii|the dark knight: the master race|dark knight returns: the golden child|the dark knight returns: the last crusade|all.star batman (&|and) robin|sin city|300|give me liberty|hard boiled)\b"#
/// The last day the New Series Trio + Miller tribute are
/// pinned at the top of Home (MILLER_PIN_END).
let khMillerPinEnd = "2027-01-05"

func khMillerPinned(day: String) -> Bool { day <= khMillerPinEnd }

struct KHFirstAppearance: Equatable {
    var name: String
    var book: String
    var year: Int
    var spec: KHSpec
    var artSlug: String?
}

let khFirstAppearances: [KHFirstAppearance] = [
    KHFirstAppearance(name: "Spider-Man", book: "Amazing Fantasy #15", year: 1962, spec: KHSpec(keys: ["amazingfantasy"], n: 15, y: 1962, y0: 0), artSlug: "spider-man"),
    KHFirstAppearance(name: "Fantastic Four", book: "The Fantastic Four #1", year: 1961, spec: KHSpec(keys: ["fantasticfour"], n: 1, y: 1961, y0: 0), artSlug: "fantastic-four"),
    KHFirstAppearance(name: "Hulk", book: "The Incredible Hulk #1", year: 1962, spec: KHSpec(keys: ["incrediblehulk"], n: 1, y: 1962, y0: 0), artSlug: "hulk"),
    KHFirstAppearance(name: "Thor", book: "Journey into Mystery #83", year: 1962, spec: KHSpec(keys: ["journeyintomystery"], n: 83, y: 1962, y0: 0), artSlug: "thor"),
    KHFirstAppearance(name: "Ant-Man (Hank Pym)", book: "Tales to Astonish #27", year: 1962, spec: KHSpec(keys: ["talestoastonish"], n: 27, y: 1962, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Iron Man", book: "Tales of Suspense #39", year: 1962, spec: KHSpec(keys: ["talesofsuspense"], n: 39, y: 1962, y0: 0), artSlug: "iron-man"),
    KHFirstAppearance(name: "Doctor Doom", book: "The Fantastic Four #5", year: 1962, spec: KHSpec(keys: ["fantasticfour"], n: 5, y: 1962, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Doctor Strange", book: "Strange Tales #110", year: 1963, spec: KHSpec(keys: ["strangetales"], n: 110, y: 1963, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "X-Men", book: "The X-Men #1", year: 1963, spec: KHSpec(keys: ["xmen", "uncannyxmen"], n: 1, y: 1963, y0: 0), artSlug: "x-men"),
    KHFirstAppearance(name: "Avengers", book: "The Avengers #1", year: 1963, spec: KHSpec(keys: ["avengers"], n: 1, y: 1963, y0: 0), artSlug: "avengers"),
    KHFirstAppearance(name: "Scarlet Witch", book: "The X-Men #4", year: 1964, spec: KHSpec(keys: ["xmen", "uncannyxmen"], n: 4, y: 1964, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Daredevil", book: "Daredevil #1", year: 1964, spec: KHSpec(keys: ["daredevil"], n: 1, y: 1964, y0: 0), artSlug: "daredevil"),
    KHFirstAppearance(name: "Black Widow", book: "Tales of Suspense #52", year: 1964, spec: KHSpec(keys: ["talesofsuspense"], n: 52, y: 1964, y0: 0), artSlug: "black-widow"),
    KHFirstAppearance(name: "Hawkeye", book: "Tales of Suspense #57", year: 1964, spec: KHSpec(keys: ["talesofsuspense"], n: 57, y: 1964, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Kraven the Hunter", book: "The Amazing Spider-Man #15", year: 1964, spec: KHSpec(keys: ["amazingspiderman"], n: 15, y: 1964, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Silver Surfer", book: "The Fantastic Four #48", year: 1966, spec: KHSpec(keys: ["fantasticfour"], n: 48, y: 1966, y0: 0), artSlug: "silver-surfer"),
    KHFirstAppearance(name: "Black Panther", book: "Fantastic Four #52", year: 1966, spec: KHSpec(keys: ["fantasticfour"], n: 52, y: 1966, y0: 0), artSlug: "black-panther"),
    KHFirstAppearance(name: "Captain Marvel", book: "Marvel Super-Heroes #13", year: 1968, spec: KHSpec(keys: ["marvelsuperheroes"], n: 13, y: 1968, y0: 0), artSlug: "captain-marvel"),
    KHFirstAppearance(name: "Vision", book: "Avengers #57", year: 1968, spec: KHSpec(keys: ["avengers"], n: 57, y: 1968, y0: 0), artSlug: "vision"),
    KHFirstAppearance(name: "Luke Cage", book: "Luke Cage, Hero for Hire #1", year: 1972, spec: KHSpec(keys: ["lukecageheroforhire", "heroforhire"], n: 1, y: 1972, y0: 0), artSlug: "luke-cage"),
    KHFirstAppearance(name: "Ghost Rider", book: "Marvel Spotlight #5", year: 1972, spec: KHSpec(keys: ["marvelspotlight"], n: 5, y: 1972, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Thanos", book: "The Invincible Iron Man #55", year: 1973, spec: KHSpec(keys: ["ironman", "invincibleironman"], n: 55, y: 1973, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Punisher", book: "The Amazing Spider-Man #129", year: 1974, spec: KHSpec(keys: ["amazingspiderman"], n: 129, y: 1974, y0: 0), artSlug: "punisher"),
    KHFirstAppearance(name: "Wolverine", book: "The Incredible Hulk #181", year: 1974, spec: KHSpec(keys: ["incrediblehulk"], n: 181, y: 1974, y0: 0), artSlug: "wolverine"),
    KHFirstAppearance(name: "Storm", book: "Giant-Size X-Men #1", year: 1975, spec: KHSpec(keys: ["giantsizexmen"], n: 1, y: 1975, y0: 0), artSlug: "storm"),
    KHFirstAppearance(name: "Moon Knight", book: "Werewolf by Night #32", year: 1975, spec: KHSpec(keys: ["werewolfbynight"], n: 32, y: 1975, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Rocket Raccoon", book: "Marvel Preview #7", year: 1976, spec: KHSpec(keys: ["marvelpreview"], n: 7, y: 1976, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Black Cat", book: "The Amazing Spider-Man #194", year: 1979, spec: KHSpec(keys: ["amazingspiderman"], n: 194, y: 1979, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Venom", book: "The Amazing Spider-Man #300", year: 1988, spec: KHSpec(keys: ["amazingspiderman"], n: 300, y: 1988, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Deadpool", book: "The New Mutants #98", year: 1991, spec: KHSpec(keys: ["newmutants"], n: 98, y: 1991, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Carnage", book: "The Amazing Spider-Man #361", year: 1992, spec: KHSpec(keys: ["amazingspiderman"], n: 361, y: 1992, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Miles Morales", book: "Ultimate Fallout #4", year: 2011, spec: KHSpec(keys: ["ultimatefallout"], n: 4, y: 2011, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Ms. Marvel (Kamala Khan)", book: "All-New Marvel Now! Point One #1", year: 2014, spec: KHSpec(keys: ["allnewmarvelnowpointone"], n: 1, y: 2014, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Human Torch (Jim Hammond)", book: "Marvel Comics #1", year: 1939, spec: KHSpec(keys: ["marvelcomics"], n: 1, y: 1939, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Captain America", book: "Captain America Comics #1", year: 1941, spec: KHSpec(keys: ["captainamericacomics"], n: 1, y: 1941, y0: 0), artSlug: "captain-america"),
    KHFirstAppearance(name: "Loki", book: "Journey into Mystery #85", year: 1962, spec: KHSpec(keys: ["journeyintomystery"], n: 85, y: 1962, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Groot", book: "Tales to Astonish #13", year: 1960, spec: KHSpec(keys: ["talestoastonish"], n: 13, y: 1960, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Wasp", book: "Tales to Astonish #44", year: 1963, spec: KHSpec(keys: ["talestoastonish"], n: 44, y: 1963, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Kang the Conqueror", book: "The Avengers #8", year: 1964, spec: KHSpec(keys: ["avengers"], n: 8, y: 1964, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Ultron", book: "The Avengers #54", year: 1968, spec: KHSpec(keys: ["avengers"], n: 54, y: 1968, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Falcon", book: "Captain America #117", year: 1969, spec: KHSpec(keys: ["captainamerica"], n: 117, y: 1969, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Blade", book: "The Tomb of Dracula #10", year: 1973, spec: KHSpec(keys: ["tombofdracula"], n: 10, y: 1973, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Phoenix (Jean Grey)", book: "The X-Men #101", year: 1976, spec: KHSpec(keys: ["xmen", "uncannyxmen"], n: 101, y: 1976, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Star-Lord", book: "Marvel Preview #4", year: 1976, spec: KHSpec(keys: ["marvelpreview"], n: 4, y: 1976, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Nova (Richard Rider)", book: "Nova #1", year: 1976, spec: KHSpec(keys: ["nova"], n: 1, y: 1976, y0: 0), artSlug: "nova-richard-rider"),
    KHFirstAppearance(name: "Elektra", book: "Daredevil #168", year: 1981, spec: KHSpec(keys: ["daredevil"], n: 168, y: 1981, y0: 0), artSlug: "elektra"),
    KHFirstAppearance(name: "Kitty Pryde", book: "The X-Men #129", year: 1980, spec: KHSpec(keys: ["xmen", "uncannyxmen"], n: 129, y: 1980, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Apocalypse", book: "X-Factor #5", year: 1986, spec: KHSpec(keys: ["xfactor"], n: 5, y: 1986, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Cable", book: "The New Mutants #87", year: 1990, spec: KHSpec(keys: ["newmutants"], n: 87, y: 1990, y0: 0), artSlug: nil),
    KHFirstAppearance(name: "Gambit", book: "Uncanny X-Men #266", year: 1990, spec: KHSpec(keys: ["uncannyxmen"], n: 266, y: 1990, y0: 0), artSlug: nil),
]

/// SPAGES: (label year, spec) pairs for Spider-Man Through
/// the Ages — the #1 of each era, oldest first.
let khSpiderAges: [(label: String, spec: KHSpec)] = [
    ("1962", KHSpec(keys: ["amazingfantasy"], n: 15, y: 1962, y0: 0)),
    ("1963", KHSpec(keys: ["amazingspiderman"], n: 1, y: 1963, y0: 1963)),
    ("1976", KHSpec(keys: ["spectacularspiderman", "peterparkerthespectacularspiderman"], n: 1, y: 1976, y0: 1976)),
    ("1985", KHSpec(keys: ["webofspiderman"], n: 1, y: 1985, y0: 1985)),
    ("1990", KHSpec(keys: ["spiderman"], n: 1, y: 1990, y0: 1990)),
    ("1999", KHSpec(keys: ["amazingspiderman"], n: 1, y: 1999, y0: 1999)),
    ("2000", KHSpec(keys: ["ultimatespiderman"], n: 1, y: 2000, y0: 2000)),
    ("2013", KHSpec(keys: ["superiorspiderman"], n: 1, y: 2013, y0: 2013)),
    ("2014", KHSpec(keys: ["amazingspiderman"], n: 1, y: 2014, y0: 2014)),
    ("2015", KHSpec(keys: ["amazingspiderman"], n: 1, y: 2015, y0: 2015)),
    ("2018", KHSpec(keys: ["amazingspiderman"], n: 1, y: 2018, y0: 2018)),
    ("2018", KHSpec(keys: ["milesmoralesspiderman"], n: 1, y: 2018, y0: 2018)),
    ("2022", KHSpec(keys: ["amazingspiderman"], n: 1, y: 2022, y0: 2022)),
    ("2022", KHSpec(keys: ["milesmoralesspiderman"], n: 1, y: 2022, y0: 2022)),
    ("2023", KHSpec(keys: ["superiorspiderman"], n: 1, y: 2023, y0: 2023)),
    ("2024", KHSpec(keys: ["ultimatespiderman"], n: 1, y: 2024, y0: 2024)),
    ("2025", KHSpec(keys: ["amazingspiderman"], n: 1, y: 2025, y0: 2025)),
]

let khHellfireSpecs: [KHSpec] = [KHSpec(keys: ["marauders"], n: 21, y: 2019, y0: 2019), KHSpec(keys: ["xforce"], n: 20, y: 2019, y0: 2019), KHSpec(keys: ["hellions"], n: 12, y: 2020, y0: 2020), KHSpec(keys: ["excalibur"], n: 21, y: 2019, y0: 2019), KHSpec(keys: ["xmen"], n: 21, y: 2019, y0: 2019), KHSpec(keys: ["planetsizedxmen"], n: 1, y: 2021, y0: 2021), KHSpec(keys: ["planetsizexmen"], n: 1, y: 2021, y0: 2021), KHSpec(keys: ["newmutants"], n: 19, y: 2019, y0: 2019), KHSpec(keys: ["childrenoftheatom"], n: 6, y: 2021, y0: 2021), KHSpec(keys: ["xcorp"], n: 2, y: 2021, y0: 2021), KHSpec(keys: ["wolverine"], n: 13, y: 2020, y0: 2020), KHSpec(keys: ["sword"], n: 6, y: 2020, y0: 2020), KHSpec(keys: ["wayofx"], n: 3, y: 2021, y0: 2021), KHSpec(keys: ["xfactor"], n: 10, y: 2020, y0: 2020)]

let khThemes: [KHTheme] = [
    KHTheme(id: "swim", title: "Marvel Swimsuit Specials", subtitle: "Beach-day specials", min: 2, kind: .series(pattern: #"swimsuit"#, exclude: nil)),
    KHTheme(id: "hfg", title: "Hellfire Gala", subtitle: "Krakoa's annual party: the 2021 crossover, the 2022 and 2023 Galas and more", min: 3, kind: .hellfireGala),
    KHTheme(id: "momoko", title: "Demon Days by Peach Momoko", subtitle: "Superheroes reimagined through Japanese folktales", min: 3, kind: .series(pattern: #"^(demon days|demon wars)\b|^sai: dimensional rivals"#, exclude: nil)),
    KHTheme(id: "whatif", title: "What If…?", subtitle: "Alternate takes on familiar heroes", min: 3, kind: .series(pattern: #"what if"#, exclude: nil)),
    KHTheme(id: "miller", title: "In Memoriam: Frank Miller (1957–2026)", subtitle: "Frank Miller, the comics legend behind Daredevil, Batman and Sin City, has died aged 69.", min: 3, kind: .miller),
    KHTheme(id: "lee", title: "Remembering Stan Lee (1922–2018)", subtitle: "The co-creator of Spider-Man, the Fantastic Four, the X-Men and the Marvel Universe", min: 3, kind: .creator(pattern: #"stan lee"#, specs: khLeeSpecs)),
    KHTheme(id: "kirby", title: "Remembering Jack Kirby (1917–1994)", subtitle: "The King of Comics: co-creator of Captain America, the Fantastic Four and the New Gods", min: 3, kind: .creator(pattern: #"jack kirby"#, specs: khKirbySpecs)),
    KHTheme(id: "ditko", title: "Remembering Steve Ditko (1927–2018)", subtitle: "Co-creator of Spider-Man and Doctor Strange", min: 3, kind: .creator(pattern: #"steve ditko"#, specs: khDitkoSpecs)),
    KHTheme(id: "fa", title: "First Appearances", subtitle: "Where the biggest characters debuted", min: 3, kind: .firstAppearances),
    KHTheme(id: "spage", title: "Spider-Man Through the Ages", subtitle: "The #1 of each era, oldest first", min: 3, kind: .spiderAges),
    KHTheme(id: "annual", title: "Annuals and Giant-Size", subtitle: "The extra-big issues", min: 3, kind: .series(pattern: #"\bannual\b|giant-size"#, exclude: #"free comic book day"#)),
    KHTheme(id: "fcbd", title: "Free Comic Book Day", subtitle: "The free first-Saturday-in-May issues", min: 3, kind: .series(pattern: #"free comic book day|\bfcbd\b"#, exclude: nil)),
    KHTheme(id: "holiday", title: "Holiday Specials", subtitle: "Halloween, Christmas and more", min: 3, kind: .series(pattern: #"holiday|christmas|halloween|valentine|winter break|spooktacular|thanksgiving"#, exclude: nil)),
    KHTheme(id: "godzilla", title: "Godzilla Stomps the Marvel Universe", subtitle: "The King of the Monsters meets the heroes", min: 3, kind: .series(pattern: #"godzilla"#, exclude: nil)),
    KHTheme(id: "alien", title: "Alien and Predator", subtitle: "Xenomorphs and Yautja", min: 3, kind: .series(pattern: #"^(aliens?|predator)\b|\b(aliens?|predator) (vs\.?|kills)"#, exclude: nil)),
    KHTheme(id: "versus", title: "Who Would Win?", subtitle: "Versus one-shots", min: 3, kind: .series(pattern: #"\bvs\.?\s"#, exclude: #"godzilla|alien|predator"#)),
    KHTheme(id: "rivals", title: "Marvel Rivals Tie-Ins", subtitle: "Comics spun out of the game", min: 3, kind: .series(pattern: #"marvel rivals|dimensional rivals|foes (&|and) rivals"#, exclude: nil)),
    KHTheme(id: "animals", title: "Animal Heroes", subtitle: "Jeff, Howard and friends", min: 3, kind: .series(pattern: #"jeff the land shark|it's jeff|\\blockjaw|\\bcosmo\\b|pet avengers|howard the duck|\\bthrog\\b|hit-monkey|rocket raccoon"#, exclude: nil)),
    KHTheme(id: "new1", title: "#1s From This Year", subtitle: "New series that launched this year", min: 3, kind: .newOnes),
    KHTheme(id: "bwb", title: "Black, White and Blood", subtitle: "Three-color anthologies", min: 3, kind: .series(pattern: #"black,? white,? (&|and) blood"#, exclude: nil)),
    KHTheme(id: "infc", title: "Infinity Comics", subtitle: "Vertical-scroll originals", min: 3, kind: .series(pattern: #"infinity comic"#, exclude: nil)),
]

/// THEME_ROT: the order the web shuffles for the More tail.
let khThemeRotation = ["swim", "hfg", "momoko", "whatif", "fa", "spage", "annual", "fcbd",
                       "holiday", "godzilla", "alien", "versus", "rivals", "animals", "new1",
                       "bwb", "infc", "lee", "kirby", "ditko"]

// MARK: - Section builders (renderHome's fixed + More-tail blocks)
//
// The non-rotating blocks of the web Home, as KHHomeComposer
// methods so the view only renders: Milestones, My List,
// New Series, the drops rows, the theme sections (incl. the
// Frank Miller tribute), Eisner Winner and the Character
// Spotlights. Followed Issues is built by the view from the
// store's follows (device state, like the web's).

extension KHHomeComposer {

    /// creditPaths(re): every indexed issue whose writer or
    /// artist credit matches, in path order.
    func creditPaths(matching pattern: String) -> [String] {
        iss.keys.sorted().filter { path in
            let e = iss[path]
            let text = (e?.w ?? "") + " / " + (e?.a ?? "")
            return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// Comic Milestones — century issues #100…#1000 owned as
    /// single issues (milestonesRow).
    func milestonesRow() -> KHHomeRow? {
        let list = khMilestones(issuePaths: Array(issuePaths), byDir: byDir,
                                hasCover: { coverPaths.contains($0) })
        if list.isEmpty { return nil }
        let cards = list.map { ms -> KHHomeCard in
            var c = bookCard(ms.path)
            c.dedupeByPath = true
            c.badge = "#\(ms.n)"
            return c
        }
        return KHHomeRow(title: "Comic Milestones",
                         subtitle: "Landmark Issues · #100 to #1000", cards: cards)
    }

    /// My List (savedRow): the saved series, in saved order.
    /// The web row also leads with individually saved BOOKS
    /// and appends saved upcoming releases — neither exists
    /// in any native or server source (both live only in the
    /// web's localStorage), so the native row is series only.
    /// savedRow (web): the row leads with the saved BOOKS
    /// (bk: entries as book cards), then the saved series,
    /// then the saved upcoming issues (up: entries resolved
    /// against the drops feed). Item H #9: native rendered
    /// series only — the synced bk:/up: entries were in
    /// savedList all along but never reached this row.
    /// `ups` maps a drop id to (issue, week Friday).
    func savedRow(savedList: [String],
                  ups: [Int: (issue: KHDropIssue, fri: String)]) -> KHHomeRow? {
        var cards: [KHHomeCard] = []
        for entry in savedList where entry.hasPrefix("bk:") {
            cards.append(bookCard(String(entry.dropFirst(3))))
        }
        // Series entries are plain dirs (which may themselves
        // contain a colon — "Tony Stark: Iron Man (2018)"), so
        // the bk:/up: prefixes are the only discriminator.
        for entry in savedList where !entry.hasPrefix("bk:") && !entry.hasPrefix("up:") {
            if let s = byDir[entry] { cards.append(card(s)) }
        }
        for entry in savedList where entry.hasPrefix("up:") {
            guard let id = Int(entry.dropFirst(3)),
                  let hit = ups[id] else { continue }
            cards.append(KHHomeCard(
                seriesDir: "", title: hit.issue.t + " " + hit.issue.no,
                subtitle: khFmtFri(hit.fri, stripWeekday: true),
                badge: khFmtFri(hit.fri), coverKey: "", coverVersion: nil,
                hasLargeCover: false, done: false, imageURL: hit.issue.img,
                dropId: hit.issue.id))
        }
        if cards.isEmpty { return nil }
        return KHHomeRow(title: "My List",
                         subtitle: "\(cards.count) on My List",
                         cards: cards)
    }

    /// New Series (newSeriesRow): pitches flagged new within
    /// the last 28 days (newActive).
    func newSeriesRow() -> KHHomeRow? {
        let act = pitches.filter { p in
            guard let nd = p.new, !p.sheetOnly else { return false }
            return nd <= edition.day && khDayDiff(from: nd, to: edition.day) < 28
        }
        if act.isEmpty { return nil }
        let cards = act.compactMap { pitchCard($0) }
        if cards.isEmpty { return nil }
        return KHHomeRow(title: "New Series", subtitle: "Just landed in your library",
                         cards: cards, pitchIds: act.map { $0.id })
    }

    /// The two Marvel drops rows (dropsRows): Latest Comics
    /// and Coming Soon, from the split buckets.
    func dropsRows(latest: [KHDropWeek], soon: [KHDropWeek]) -> [KHHomeRow] {
        let split = khSplitDrops(latest: latest, soon: soon, today: khNYDay())
        var out: [KHHomeRow] = []
        if !split.latest.isEmpty {
            var cards: [KHHomeCard] = []
            for w in split.latest {
                for i in w.issues {
                    let own = khOwnedMarvel(series, t: i.t, y: i.y)
                    // Item 14 (Noah, Dec 30): the date caption is
                    // the day the issue became available to READ
                    // (its avail day — the split bucket day), not
                    // the print date. Owned issues keep the web's
                    // "In your library".
                    cards.append(KHHomeCard(
                        seriesDir: own?.d ?? "", title: i.t + " " + i.no,
                        subtitle: own != nil ? "In your library" : khFmtFri(w.fri, stripWeekday: true),
                        badge: khFmtFri(w.fri), coverKey: "", coverVersion: nil,
                        hasLargeCover: false, done: false, imageURL: i.img, dropId: i.id))
                }
            }
            // Item 13 (Noah, Dec 30): no subtext line under the
            // Latest Comics heading — just the heading.
            out.append(KHHomeRow(title: "Latest Comics", subtitle: "", cards: cards))
        }
        if !split.soon.isEmpty {
            var cards: [KHHomeCard] = []
            for w in split.soon {
                for i in w.issues {
                    // Item 15 (Noah, Dec 30): an upcoming issue
                    // that is already in the library shows as a
                    // normal card and taps through to its series;
                    // only not-yet-owned issues get the web's
                    // dimmed .up treatment.
                    if let own = khOwnedMarvel(series, t: i.t, y: i.y) {
                        cards.append(KHHomeCard(
                            seriesDir: own.d, title: i.t + " " + i.no,
                            subtitle: "In your library",
                            badge: khFmtFri(w.fri), coverKey: "", coverVersion: nil,
                            hasLargeCover: false, done: false, imageURL: i.img,
                            dropId: i.id))
                    } else {
                        cards.append(KHHomeCard(
                            seriesDir: "",
                            title: khFixCase(i.t) + (i.y.map { " (\($0))" } ?? ""),
                            subtitle: i.no + " · Available " + khFmtFri(w.fri, stripWeekday: true),
                            badge: khInDays(fri: w.fri),
                            coverKey: "", coverVersion: nil, hasLargeCover: false,
                            done: false, imageURL: i.img, dropId: i.id,
                            follow: KHPrefFollow(id: String(i.id), t: khFixCase(i.t),
                                                 y: i.y.map { String($0) } ?? "",
                                                 no: i.no, fri: w.fri, img: i.img),
                            dropUpcoming: true))
                    }
                }
            }
            out.append(KHHomeRow(title: "Coming Soon", subtitle: "", cards: cards))
        }
        return out
    }

    /// ser(): Marvel series whose name matches, newest first.
    private func themeSeries(pattern: String, exclude: String?) -> [KHSeriesLite] {
        series.filter { s in
            s.p == "Marvel"
                && s.n.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
                && !(exclude != nil && s.n.range(of: exclude!, options: [.regularExpression, .caseInsensitive]) != nil)
        }.sorted { a, b in
            let ya = khSeriesYear(a.n), yb = khSeriesYear(b.n)
            if ya != yb { return ya > yb }
            return a.n.localizedCaseInsensitiveCompare(b.n) == .orderedAscending
        }
    }

    /// themeData + themeRow for one theme id: resolves the
    /// theme's cards and total; nil below the theme's minimum.
    func themeRow(_ theme: KHTheme) -> KHHomeRow? {
        var cards: [KHHomeCard] = []
        var total = 0
        switch theme.kind {
        case .series(let pattern, let exclude):
            let list = themeSeries(pattern: pattern, exclude: exclude)
            total = list.reduce(0) { $0 + $1.c }
            cards = list.map { card($0) }
        case .newOnes:
            let y = Int(edition.day.prefix(4)) ?? 0
            let list = series.filter { $0.p == "Marvel" && khSeriesYear($0.n) == y && $0.one }
                .sorted { $0.n.localizedCaseInsensitiveCompare($1.n) == .orderedAscending }
            total = list.reduce(0) { $0 + $1.c }
            cards = list.map { card($0) }
        case .creator(let pattern, let specs):
            var seen = Set<String>()
            for sp in specs {
                if let p = khResolveSpec(sp, series: series, issuePaths: Array(issuePaths)), !seen.contains(p) {
                    seen.insert(p)
                    cards.append(bookCard(p))
                }
            }
            for p in creditPaths(matching: pattern) where !seen.contains(p) {
                seen.insert(p)
                cards.append(bookCard(p))
            }
            total = cards.count
        case .miller:
            let ms = series.filter {
                $0.n.range(of: khMillerSeriesPattern, options: [.regularExpression, .caseInsensitive]) != nil
            }
            let msDirs = Set(ms.map { $0.d })
            var seen = Set<String>()
            var tiles: [KHHomeCard] = []
            for sp in khMillerSpecs + khMillerBatSpecs {
                if let p = khResolveSpec(sp, series: series, issuePaths: Array(issuePaths)), !seen.contains(p) {
                    seen.insert(p)
                    tiles.append(bookCard(p))
                }
            }
            for p in creditPaths(matching: "frank miller") {
                if seen.contains(p) { continue }
                if msDirs.contains((p as NSString).deletingLastPathComponent) { continue }
                seen.insert(p)
                tiles.append(bookCard(p))
            }
            total = tiles.count + ms.reduce(0) { $0 + $1.c }
            cards = tiles + ms.map { card($0) }
        case .firstAppearances:
            for f in khFirstAppearances {
                if let p = khResolveSpec(f.spec, series: series, issuePaths: Array(issuePaths)) {
                    var c = bookCard(p)
                    c.subtitle = "First Appearance: " + f.name
                    cards.append(c)
                }
            }
            total = cards.count
        case .spiderAges:
            for x in khSpiderAges {
                if let p = khResolveSpec(x.spec, series: series, issuePaths: Array(issuePaths)) {
                    var c = bookCard(p)
                    c.subtitle = x.label
                    cards.append(c)
                }
            }
            total = cards.count
        case .hellfireGala:
            var seen = Set<String>()
            for sp in khHellfireSpecs {
                if let p = khResolveSpec(sp, series: series, issuePaths: Array(issuePaths)), !seen.contains(p) {
                    seen.insert(p)
                    cards.append(bookCard(p))
                }
            }
            let list = themeSeries(pattern: "hellfire (gala|vigil|murder)", exclude: "guide")
            total = list.reduce(0) { $0 + $1.c } + cards.count
            cards += list.map { card($0) }
        }
        if total < theme.min || cards.isEmpty { return nil }
        return KHHomeRow(title: theme.title, subtitle: theme.subtitle, cards: cards,
                         countLabel: "\(total) issue\(total == 1 ? "" : "s")")
    }

    /// Eisner Winner (eisnerRow): the kh-more stream's first
    /// shuffled owned entry.
    func eisnerPick(using r: inout KHRNG) -> (entry: KHEisnerEntry, series: KHSeriesLite)? {
        let ok = eisner.filter { byDir[khComicsRoot + $0.relDir] != nil }
        guard let e = khShuffle(ok, using: &r).first,
              let s = byDir[khComicsRoot + e.relDir] else { return nil }
        return (e, s)
    }

    /// Character Spotlights (spotlightRow ×2 in the More
    /// tail): r9-profiled characters with 3+ matched series;
    /// one-shot series first, shortest runs first.
    func spotlightRows(using r: inout KHRNG) -> [KHHomeRow] {
        var used = Set<String>()
        var out: [KHHomeRow] = []
        for _ in 0..<2 {
            let cs = khShuffle(chars.filter { c in
                r9CharNames.contains(c.name) && !used.contains(c.name)
                    && KHNameMatch.matchAll(rx: c.rx, nameByRegex: nameByRegex, series: series).count >= 3
            }, using: &r)
            guard let c = cs.first else { break }
            used.insert(c.name)
            let m = KHNameMatch.matchAll(rx: c.rx, nameByRegex: nameByRegex, series: series)
            var st = m.filter { $0.one }.sorted { a, b in
                if a.c != b.c { return a.c < b.c }
                return khSeriesYear(a.n) < khSeriesYear(b.n)
            }
            if st.count < 3 { st = Array(m.prefix(10)) } else { st = Array(st.prefix(10)) }
            out.append(KHHomeRow(title: "Character Spotlight: " + c.name,
                                 subtitle: charIntros[c.name] ?? "",
                                 cards: st.map { card($0, badge: $0.one ? "#1" : nil) }))
        }
        return out
    }
}

// MARK: - Personal rows from the reader's history (CB-169)
//
// With a Home Edition on screen, Home only needs the personal
// rows (Continue Reading, My List, Followed Issues). Those start
// from the reader's own lists — a few hundred entries at most —
// and look up only the series those lists name, through the
// by-dir index and a lazily built follow-name index. Nothing
// here walks the whole series list or the ~20k issue list.

/// The (name, year) a series display name splits into for the
/// Followed Issues "owned" check: a trailing "(YYYY…)" is the
/// year, compared case-insensitively on the lowercased name.
func khFollowNameYear(_ seriesName: String) -> (name: String, year: String) {
    var name = seriesName.lowercased()
    var year = ""
    if let range = name.range(of: #"\(\d{4}[^)]*\)\s*$"#, options: .regularExpression) {
        year = String(name[range.lowerBound...].dropFirst().prefix(4))
        name = String(name[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
    }
    return (name, year)
}

/// Follow name -> the years of library series with that name
/// ("" for a series without a trailing year). Built once per
/// series list, off the Home rebuild path.
func khFollowOwnedIndex(seriesNames: [String]) -> [String: Set<String>] {
    var idx: [String: Set<String>] = [:]
    for n in seriesNames {
        let k = khFollowNameYear(n)
        idx[k.name, default: []].insert(k.year)
    }
    return idx
}

/// Same answer as scanning every series for
/// name == follow title && (follow year empty || year matches).
func khFollowOwned(_ f: KHPrefFollow, index: [String: Set<String>]) -> Bool {
    guard let years = index[f.t.lowercased()] else { return false }
    return f.y.isEmpty || years.contains(f.y)
}

/// My List, built from the saved list alone. `seriesForDir`
/// is the by-dir index lookup (converted to the lite row).
func khPersonalSavedRow(savedList: [String],
                        seriesForDir: (String) -> KHSeriesLite?,
                        reads: [String: KHReadState],
                        ups: [Int: (issue: KHDropIssue, fri: String)]) -> KHHomeRow? {
    guard !savedList.isEmpty else { return nil }
    var byDir: [String: KHSeriesLite] = [:]
    for entry in savedList where !entry.hasPrefix("bk:") && !entry.hasPrefix("up:") {
        if byDir[entry] == nil, let s = seriesForDir(entry) { byDir[entry] = s }
    }
    let composer = KHHomeComposer(
        series: [], byDir: byDir, reads: reads, pitches: [],
        chars: [], creators: [], eventsNamed: [],
        ratings: KHRatingsEngine(ratings: [:], series: [], chars: [], events: [], issues: [:]),
        edition: khEdition(at: Date()), heroDir: nil, nameByRegex: [:],
        iss: [:], eisner: [], r9CharNames: [], charIntros: [:],
        creatorIndex: [:], issuePaths: [], coverPaths: [],
        yrs: [:], events: [], eventOwned: [:], locations: [])
    return composer.savedRow(savedList: savedList, ups: ups)
}

/// Followed Issues, built from the follows list alone.
func khPersonalFollowedRow(follows: [KHPrefFollow],
                          ownedIndex: [String: Set<String>],
                          today: Date = Date()) -> KHHomeRow? {
    guard !follows.isEmpty else { return nil }
    let cards = follows.map { f -> KHHomeCard in
        let ownedF = khFollowOwned(f, index: ownedIndex)
        return KHHomeCard(
            seriesDir: "", title: f.t + (f.y.isEmpty ? "" : " (" + f.y + ")") + (f.no.isEmpty ? "" : " " + f.no),
            subtitle: khFollowStatus(owned: ownedF, fri: f.fri, today: today),
            badge: khInDays(fri: f.fri), coverKey: "", coverVersion: nil,
            hasLargeCover: false, done: false,
            imageURL: f.img.isEmpty ? nil : f.img,
            dropId: Int(f.id), follow: f)
    }
    return KHHomeRow(title: "Followed Issues",
                     subtitle: "\(follows.count) followed", cards: cards)
}

/// Whole days from one yyyy-mm-dd day string to another.
func khDayDiff(from: String, to: String) -> Int {
    func ord(_ d: String) -> Int {
        let p = d.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return 0 }
        // Days-from-civil (Howard Hinnant's algorithm).
        var y = p[0]
        let m = p[1], dd = p[2]
        if m <= 2 { y -= 1 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + dd - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe
    }
    return ord(to) - ord(from)
}

// MARK: - Hero CTA + ratings post-pass (home.js heroCta / seriesCur / ratingsHome)

/// home.js issLabel: '#N' (or 'Vol. N') from a book path's file
/// name, '' when neither pattern matches.
func khIssLabel(_ path: String) -> String {
    var n = (path as NSString).lastPathComponent
    n = n.replacingOccurrences(of: #"\.(pdf|cbz|cbr)$"#, with: "",
                               options: [.regularExpression, .caseInsensitive])
    if let m = khRegexFirst(#"#\s*0*(\d+(?:\.\d+)?[A-Za-z]?)(?![\w])"#, in: n) {
        return "#" + m
    }
    if let m = khRegexFirst(#"\bVol(?:ume)?\.?\s*0*(\d+)\b"#, in: n,
                            options: [.caseInsensitive]) {
        return "Vol. " + m
    }
    return ""
}

/// First capture group of `pattern` in `s`, nil when no match.
func khRegexFirst(_ pattern: String, in s: String,
                  options: NSRegularExpression.Options = []) -> String? {
    guard let re = try? NSRegularExpression(pattern: pattern, options: options),
          let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
          m.numberOfRanges > 1,
          let r = Range(m.range(at: 1), in: s) else { return nil }
    return String(s[r])
}

/// home.js readLabel.
func khReadLabel(started: Bool, path: String) -> String {
    let n = khIssLabel(path)
    return (started ? "Continue Reading" : "Start Reading") + (n.isEmpty ? "" : " " + n)
}

/// home.js partRead: started, not done, past page 1.
func khPartRead(_ st: KHReadState?) -> Bool {
    guard let st else { return false }
    return !st.done && st.page > 1
}

/// home.js seriesCur's result.
struct KHSeriesCur: Equatable {
    var p: String
    var started: Bool = false
    var page: Int = 0
    var pages: Int = 0
    var again: Bool = false
}

/// home.js seriesCur(dir, books): the in-progress book of a
/// series — the most recent part-read book (the /api/last recent
/// list first, in order), else the latest part-read book in the
/// reads map (books order wins over natural order), else the
/// first not-done book in books order, else the first book
/// again. nil when the series has no known books.
/// `recent` is the /api/last recent paths followed by the last
/// single path, as the web concatenates them.
func khSeriesCur(dir: String, books: [String]?, recent: [String],
                 reads: [String: KHReadState],
                 pagesOf: (String) -> Int) -> KHSeriesCur? {
    func inDir(_ q: String?) -> Bool {
        guard let q else { return false }
        return khDirOf(q) == dir
    }
    for b in recent where inDir(b) && khPartRead(reads[b]) {
        let st = reads[b]!
        return KHSeriesCur(p: b, started: true, page: st.page,
                           pages: st.pages > 0 ? st.pages : pagesOf(b))
    }
    var prog: String? = nil
    for k in reads.keys where inDir(k) && khPartRead(reads[k]) {
        if let cur = prog {
            let both = books != nil
                && books!.firstIndex(of: k) != nil && books!.firstIndex(of: cur) != nil
            let later = both ? books!.firstIndex(of: k)! > books!.firstIndex(of: cur)!
                             : khNatCmp(cur, k)
            if later { prog = k }
        } else {
            prog = k
        }
    }
    if let prog {
        let st = reads[prog]!
        return KHSeriesCur(p: prog, started: true, page: st.page, pages: st.pages)
    }
    if let books {
        for p in books where reads[p]?.done != true {
            return KHSeriesCur(p: p, started: false)
        }
        if let first = books.first {
            return KHSeriesCur(p: first, again: true)
        }
    }
    return nil
}

/// home.js curLabel.
func khCurLabel(_ c: KHSeriesCur) -> String {
    c.again ? "Read Again" : khReadLabel(started: c.started, path: c.p)
}

/// Build 101, Item 20 (Noah, Dec 30 2026): the showcase
/// hero's not-started button reads exactly "Start
/// Reading" — no issue number ("For the showcase can
/// it say 'Start Reading' instead of Start #1.").
/// Owner-directed divergence from web's hero label
/// (heroCta's readLabel carries the number). Applied
/// ONLY to the showcase heroes' labels (khHeroCta and
/// the edition hero's cta) — the character and series
/// pages keep khReadLabel's numbered labels (build
/// 100, Item 9). Part-read heroes keep "Continue
/// Reading #N" and finished heroes keep "Read Again":
/// only the Start label is rewritten.
///
/// Build 105, Item 23: build 104's rewrite only matched
/// the "Start Reading" prefix, but the EDITION hero's
/// label is not computed natively — it is the pitch
/// dataset's stored cta, serialized verbatim into the
/// home edition by the generator (a filename-derived
/// artifact: "Start #1", raw form "Start #1.pdf"). That
/// form leaked through, so Noah's edition hero still
/// said "Start #1" while the series hero (khHeroCta,
/// always the long form) was fixed. Every not-started
/// Start form now maps to exactly "Start Reading"; the
/// edition generator + shared model normalize the
/// stored cta at the source as well.
func khHeroLabel(_ label: String) -> String {
    if label.hasPrefix("Start Reading") || label.hasPrefix("Start #") {
        return "Start Reading"
    }
    return label
}

/// home.js heroCta(p): the hero's read target + label. Event
/// heroes walk their parts (first part-read, else first
/// not-done, else the first again); series heroes use
/// seriesCur over quickBooks; both fall back to the pitch path.
func khHeroCta(pitch: KHPitch, evParts: [String], books: [String]?,
               recent: [String], reads: [String: KHReadState],
               pagesOf: (String) -> Int) -> (path: String, label: String) {
    if pitch.ev {
        if !evParts.isEmpty {
            for p in evParts where khPartRead(reads[p]) {
                return (p, khHeroLabel(khReadLabel(started: true, path: p)))
            }
            for p in evParts where reads[p]?.done != true {
                return (p, khHeroLabel(khReadLabel(started: false, path: p)))
            }
            return (evParts[0], "Read Again")
        }
        let st = reads[pitch.path]
        return (pitch.path, khHeroLabel(khReadLabel(started: khPartRead(st), path: pitch.path)))
    }
    if let cur = khSeriesCur(dir: pitch.dir, books: books, recent: recent,
                             reads: reads, pagesOf: pagesOf) {
        return (cur.p, khHeroLabel(khCurLabel(cur)))
    }
    return (pitch.path, khHeroLabel(khReadLabel(started: false, path: pitch.path)))
}

/// home.js issueNumOf: the # number in a file name as a float.
func khIssueNumOf(_ path: String) -> Double? {
    var f = (path as NSString).lastPathComponent
    f = f.replacingOccurrences(of: #"\.(pdf|cbz|cbr)$"#, with: "",
                               options: [.regularExpression, .caseInsensitive])
    guard let m = khRegexFirst(#"#\s*(-?\d+(?:\.\d+)?)"#, in: f),
          let v = Double(m) else { return nil }
    return v
}

/// home.js sortSeriesBooks: when a folder's numbering splits
/// into runs (a gap of 100+) that interleave in the input order,
/// each run is re-sorted by number in place; anything else
/// keeps the input order. Magazine folders never sort.
func khSortSeriesBooks(_ books: [String]) -> [String] {
    if books.count < 2 { return books }
    if books.contains(where: { $0.hasPrefix("/Documents/Fun & Games/Magazines/") }) {
        return books
    }
    struct It { var b: String; var i: Int; var n: Double? }
    let it = books.enumerated().map { It(b: $0.element, i: $0.offset, n: khIssueNumOf($0.element)) }
    let num = it.filter { $0.n != nil }
    if num.count < 2 { return books }
    let byNum = num.sorted { a, b in a.n! != b.n! ? a.n! < b.n! : a.i < b.i }
    var runs: [[It]] = []
    var prev: Double? = nil
    for x in byNum {
        if runs.isEmpty || x.n! >= prev! + 100 { runs.append([]) }
        runs[runs.count - 1].append(x)
        prev = x.n
    }
    if runs.count < 2 { return books }
    var key: [Int: Int] = [:]   // input index -> run index
    for (k, r) in runs.enumerated() { for x in r { key[x.i] = k } }
    var seen = Set<Int>()
    var inter = false
    for (q, x) in num.enumerated() {
        let k0 = key[x.i]!
        if q == 0 || k0 != key[num[q - 1].i]! {
            if seen.contains(k0) { inter = true }
            seen.insert(k0)
        }
    }
    if !inter { return books }
    var order: [It] = []
    for (k, _) in runs.enumerated() {
        let sq = num.filter { key[$0.i] == k }
        var drop = false
        if sq.count > 1 {
            for q in 1..<sq.count where sq[q].n! <= sq[q - 1].n! - 1 { drop = true }
        }
        if drop {
            order += sq.sorted { a, b in
                if a.n! != b.n! { return a.n! < b.n! }
                if khNatCmp(a.b, b.b) { return true }
                if khNatCmp(b.b, a.b) { return false }
                return a.i < b.i
            }
        } else {
            order += sq
        }
    }
    var out: [String] = []
    var j = 0
    for x in it {
        if x.n != nil { out.append(order[j].b); j += 1 } else { out.append(x.b) }
    }
    return out
}

/// home.js quickBooks' index branch: the series' book paths
/// from the issue index (files directly under the dir, natural
/// order), run through sortSeriesBooks; the single-book series
/// falls back to the lite row's first file. nil when the index
/// has nothing for the dir (the web then has no books either,
/// apart from its session caches).
func khQuickBooks(dir: String, issKeys: [String], lite: KHSeriesLite?) -> [String]? {
    let rel = dir.hasPrefix(khComicsRoot) ? String(dir.dropFirst(khComicsRoot.count)) : dir
    let files = issKeys.filter { k in
        guard k.hasPrefix(rel + "/") else { return false }
        return !k.dropFirst(rel.count + 1).contains("/")
    }.sorted(by: khNatCmp)
    if !files.isEmpty {
        return khSortSeriesBooks(files.map { dir + "/" + ($0 as NSString).lastPathComponent })
    }
    if let lite, lite.c == 1, let f = lite.f {
        return [f]
    }
    return nil
}

/// home.js firstRelease(dir): the earliest release date known
/// for a series — the years index first (each year's first
/// date), then the first file's issue record, then the
/// earliest issue date in the dir. Dates are ISO strings;
/// '' when unknown. The native years map holds (a: firstDate,
/// z: lastDate) per year, decoded from years.json.
func khFirstRelease(dir: String,
                    yrs: [String: [String: (a: String, z: String)]]?,
                    iss: [String: KHIssueMeta],
                    lite: KHSeriesLite?) -> String {
    var best = ""
    if let y = yrs?[dir] {
        for v in y.values where !v.a.isEmpty {
            if best.isEmpty || v.a < best { best = v.a }
        }
    }
    if !best.isEmpty { return best }
    if let lite, let f = lite.f {
        let rel = f.hasPrefix(khComicsRoot) ? String(f.dropFirst(khComicsRoot.count)) : f
        if let e = iss[rel], let d = e.date, !d.isEmpty { return d }
    }
    let rel = dir.hasPrefix(khComicsRoot) ? String(dir.dropFirst(khComicsRoot.count)) : dir
    for (k, e) in iss where k.hasPrefix(rel + "/") {
        if let d = e.date, !d.isEmpty, best.isEmpty || d < best { best = d }
    }
    return best
}

/// home.js tierOf: the ratingsHome sort tier of a mean factor.
func khTierOf(_ f: Double) -> Int {
    f >= 1.25 ? 2 : (f >= 0.6 ? 1 : 0)
}

/// home.js ratingsHome: the affinity post-pass over the home
/// rows (a DOM pass on the web; here a value pass at snapshot
/// build). Runs only when the reader has ratings at all. Skips
/// the cont/saved/drops/cas/milestones kinds; a row needs at
/// least 3 cards (native rows are all cards by construction,
/// matching the web's cards == children check); a row whose
/// cards' mean factor is under 0.35 is dropped entirely; inside
/// a kept row, cards under 0.2 are removed when at least 3
/// remain, and the surviving cards sort by tier descending,
/// stable. `factor` is the web's cardFactor: the series factor
/// of the card's series.
func khRatingsHome(_ rows: [KHHomeRow], hasRatings: Bool,
                   factor: (KHHomeCard) -> Double) -> [KHHomeRow] {
    guard hasRatings else { return rows }
    let skip: Set<String> = ["cont", "saved", "drops", "cas", "milestones"]
    var out: [KHHomeRow] = []
    for row in rows {
        if skip.contains(row.rowKind) || row.cards.count < 3 {
            out.append(row)
            continue
        }
        let fs = row.cards.map(factor)
        let mean = fs.reduce(0, +) / Double(fs.count)
        if mean < 0.35 { continue }
        var items = row.cards.enumerated().map {
            (card: $0.element, f: fs[$0.offset], i: $0.offset)
        }
        let strong = items.filter { $0.f >= 0.2 }
        if strong.count >= 3 { items = strong }
        items.sort { a, b in
            let ta = khTierOf(a.f), tb = khTierOf(b.f)
            return ta != tb ? ta > tb : a.i < b.i
        }
        var r = row
        r.cards = items.map { $0.card }
        out.append(r)
    }
    return out
}


// MARK: - enforceHome (home.js enforceHome + HOMECAP)

/// The home feed's cap-and-dedupe pass. Units are processed
/// in render order: a card whose key was already seen in an
/// earlier unit (or the hero's series, which seeds the set)
/// is removed; a unit left with fewer than 2 kept cards (when
/// it had any) is dropped; once 12 units survive, the rest
/// are dropped. Card keys follow the web's cardKey: milestone
/// cards key by "ms|<path>", other cards by their series dir
/// (issue cards by the issue's dir). Units with no cards pass
/// through uncounted (the web skips empty units). Ids are
/// caller tags so the snapshot can redistribute the result.
func khEnforceHome(units: [(id: Int, row: KHHomeRow)],
                   heroDir: String?, cap: Int = 12)
    -> [(id: Int, row: KHHomeRow)] {
    var seen = Set<String>()
    if let heroDir { seen.insert(heroDir) }
    var keptUnits = 0
    var out: [(id: Int, row: KHHomeRow)] = []
    for u in units {
        if u.row.cards.isEmpty {
            out.append(u)
            continue
        }
        if keptUnits >= cap { continue }
        func key(_ c: KHHomeCard) -> String {
            if c.dedupeByPath {
                return "ms|" + (c.issuePath ?? c.seriesDir)
            }
            return !c.seriesDir.isEmpty ? c.seriesDir
                : khDirOf(c.issuePath ?? "")
        }
        var kept: [KHHomeCard] = []
        for c in u.row.cards where !seen.contains(key(c)) {
            kept.append(c)
        }
        // The web adds the surviving cards to the seen set
        // BEFORE the <2 drop check, so a dropped unit still
        // claims its series against later units.
        for c in kept { seen.insert(key(c)) }
        if kept.count < 2 { continue }
        var row = u.row
        row.cards = kept
        out.append((id: u.id, row: row))
        keptUnits += 1
    }
    return out
}

// MARK: - Showcase pill (web heroHtml / showcasePill, item 20)
//
// The hero's badge text is the web's showcasePill(p): the
// franchise/character label from showcaseLabel, plus the
// tagOf kind word unless the label already ends with it.
// Ported from home.js (cleanSeriesName, SHOWCASE_FRANCHISES,
// SHOWCASE_BY_ID, SHOWCASE_CHARACTER,
// SHOWCASE_CHARACTER_BY_SERIES, badgeCase, normShowcaseName,
// showcaseTitles / showcaseSeries / showcaseCharacter /
// showcaseLabel / showcasePill, tagOf) so the native hero
// names the franchise exactly like the web — e.g. the
// Fantastic Four one-shot "The FF That Gamma Built" reads
// "Fantastic Four Series", not the raw kicker.

func khShowcasePlain(_ n: String) -> String {
    var s = n
    s = s.replacingOccurrences(of: #"\s*\((?:19|20)\d\d[^)]*\)\s*$"#,
                               with: "", options: .regularExpression)
    s = s.replacingOccurrences(of: #"\s*\(Omnibus\)$"#,
                               with: "", options: .regularExpression)
    return s
}

func khCleanSeriesName(_ n: String) -> String {
    var s = n.replacingOccurrences(of: "_", with: "/")
    s = s.replacingOccurrences(of: #"\s*\((?:19|20)\d\d[^)]*\)\s*$"#,
                               with: "", options: .regularExpression)
    s = s.replacingOccurrences(of: #"\s*\([^)]*Omnibus[^)]*\)\s*$"#,
                               with: "", options: [.regularExpression, .caseInsensitive])
    s = s.replacingOccurrences(of: #"\s+(?:Alpha|Omega)\s*$"#,
                               with: "", options: [.regularExpression, .caseInsensitive])
    s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    return s.trimmingCharacters(in: .whitespaces)
}

private let khShowcaseFranchises: [(pattern: String, label: String)] = [
    (#"\bstar trek\b"#, "Star Trek"),
    (#"\bstar wars\b|\bdarth vader\b|\bpoe dameron\b|\bhigh republic\b|\bdoctor aphra\b|\bbounty hunters\b|\bbad batch\b"#, "Star Wars"),
    (#"\bjames bond\b|\b007\b"#, "James Bond"),
    (#"\bbatman\s*\/\s*superman\b"#, "Batman/Superman"),
    (#"spider[- ]?man|spider-gwen|spider-women|spider-geddon|spider-verse|spider-island|miles morales"#, "Spider-Man"),
    (#"\bx-men\b|\bx men\b|\bhouse of x\b|\bpowers of x\b|\bx of swords\b|\bage of x-man\b|\bhellfire gala\b|\bx-force\b|\bx-factor\b|\bnew mutants\b|\bmarauders\b|\bhellions\b|\bexcalibur\b|\bdnx\b|\bage of revelation\b|\bx-manhunt\b|\bsins of sinister\b|\bx lives\b|\bwolverine and the x-men\b|\binferno\b|\ba\.x\.e\b"#, "X-Men"),
    (#"\bavengers\b"#, "Avengers"),
    (#"\bgreen lantern\b|\bsinestro\b"#, "Green Lantern"),
    (#"\bbatman\b"#, "Batman"),
    (#"\bsuperman\b"#, "Superman"),
    (#"\bwonder woman\b"#, "Wonder Woman"),
    (#"\bdoctor strange\b"#, "Doctor Strange"),
    (#"\bwalking dead\b"#, "The Walking Dead"),
]

private let khShowcaseById: [String: String] = [
    "ev-road-to-armageddon": "Red Hulk",
    "ev-ultimate-universe": "Ultimate Universe",
]

private let khShowcaseCharacter: [String: String] = [
    "p6-journey-into-mystery-2011": "Loki", "hulk": "Hulk",
    "p6-immortal-thor-2023": "Thor", "booksofdoom": "Doctor Doom",
    "housem": "X-Men", "blackestnight": "Green Lantern",
    "p6-phoenix-2024": "X-Men", "p6-ff-2011": "Fantastic Four",
    "p6-age-of-ultron-2013": "Avengers", "p6-ultimate-wolverine-2025": "Wolverine",
    "p6-ultimate-black-panther-2024": "Black Panther",
    "ev-uncle-scrooge-disney-masters-collections": "Uncle Scrooge",
    "ev-smallville-season-11-guardian-to-olympus": "Superman",
    "p6-smallville-season-11": "Superman", "p6-detective-comics-2016": "Batman",
    "afterlife": "Archie", "jughead": "Archie",
    "p6-betty-veronica-vixens": "Archie", "p6-vampironica": "Archie",
    "sabrina": "Archie",
    "ev-the-clone-conspiracy": "Spider-Man", "ev-secret-empire": "Captain America",
    "ev-weapons-of-mutant-destruction": "X-Men",
    "ev-phoenix-resurrection": "X-Men", "ev-venomized": "Venom",
    "ev-extermination": "X-Men", "ev-venomverse": "Venom",
    "ev-hunt-for-wolverine": "Wolverine", "ev-world-war-hulk": "Hulk",
    "ev-secret-invasion": "Avengers", "ev-siege": "Avengers",
    "ev-war-of-the-realms": "Thor", "ev-absolute-carnage": "Spider-Man",
    "ev-iron-man-2020": "Iron Man", "ev-empyre": "Avengers",
    "ev-king-in-black": "Venom", "ev-heroes-reborn": "Avengers",
    "ev-extreme-carnage": "Spider-Man", "ev-sinister-war": "Spider-Man",
    "ev-devils-reign": "Daredevil", "ev-dark-web": "Spider-Man",
    "ev-venom-war": "Venom", "ev-infinity": "Avengers",
    "ev-queen-in-black": "Venom", "ev-one-world-under-doom": "Doctor Doom",
    "ev-doomquest": "Doctor Doom", "ev-challenges-of-doom": "Doctor Doom",
    "ev-2099": "Spider-Man", "ev-dark-knights-of-steel": "Batman",
    "x-orcists-2026": "X-Men", "marvel-spotlight-32-facsimile-2026": "Spider-Woman",
    "uncle-scrooge-a-christmas-carol-2026": "Uncle Scrooge",
]

private let khShowcaseCharacterBySeries: [String: String] = [
    "Detective Comics": "Batman", "Afterlife with Archie": "Archie",
    "Jughead": "Archie", "Betty & Veronica": "Archie",
    "Betty & Veronica Vixens": "Archie", "Vampironica": "Archie",
    "Chilling Adventures of Sabrina": "Archie", "Blossoms": "Archie",
    "Archie's Christmas Comics": "Archie",
]

private let khBadgeSmall: Set<String> = ["a", "an", "and", "as", "at", "but", "by",
    "for", "from", "in", "of", "on", "or", "the", "to", "vs", "with"]

/// badgeCase: title-case a showcase label the web's way
/// (initials and leading roman numerals stay upper, small
/// words after the first go lower).
func khBadgeCase(_ s: String) -> String {
    s.split(separator: " ", omittingEmptySubsequences: false).enumerated().map { i, w0 in
        let w = String(w0)
        if w.range(of: #"^(?:[A-Za-z]\.){2,}"#, options: .regularExpression) != nil {
            return w.uppercased()
        }
        if w.range(of: #"^(?:I|II|III|IV|V|VI|VII|VIII|IX)$"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
            || (w == "X" && i == 0) {
            return w.uppercased()
        }
        if i > 0 && khBadgeSmall.contains(w.lowercased()) {
            return w.lowercased()
        }
        // Capitalize after start or one of / - ( separators.
        var out = ""
        var capNext = true
        for ch in w {
            if capNext && ch.isLetter {
                out += ch.uppercased()
                capNext = false
            } else {
                out.append(ch)
                if ch == "/" || ch == "-" || ch == "(" { capNext = true }
            }
        }
        return out
    }.joined(separator: " ")
}

/// normShowcaseName: the comparison form of a name.
func khNormShowcaseName(_ n: String) -> String {
    var s = n.lowercased()
    s = s.replacingOccurrences(of: "_", with: "/")
    s = s.replacingOccurrences(of: "&", with: "and")
    s = s.replacingOccurrences(of: #"\((?:19|20)\d\d[^)]*\)"#, with: " ",
                               options: .regularExpression)
    s = s.replacingOccurrences(of: #"\([^)]*omnibus[^)]*\)"#, with: " ",
                               options: [.regularExpression, .caseInsensitive])
    s = s.replacingOccurrences(of: #"[^a-z0-9.]+"#, with: " ", options: .regularExpression)
    s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("the ") { s = String(s.dropFirst(4)) }
    return s
}

private func khShowcaseDirName(_ dir: String) -> String {
    khCleanSeriesName((dir as NSString).lastPathComponent)
}

/// showcaseSeries(p): the franchise/series the pill names.
func khShowcaseSeries(_ p: KHPitch, seriesName: String?) -> String {
    let dir = khShowcaseDirName(p.dir)
    let title = khCleanSeriesName(p.name).isEmpty ? dir : khCleanSeriesName(p.name)
    if dir.isEmpty && title.isEmpty { return "" }
    let hay = title + " | " + dir
    if let hit = khShowcaseById[p.id] { return hit }
    for f in khShowcaseFranchises {
        if f.label == "X-Men",
           hay.range(of: #"\binferno\b"#, options: [.regularExpression, .caseInsensitive]) != nil,
           !(p.dir + p.years).contains("2021") {
            continue
        }
        if hay.range(of: f.pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            return f.label
        }
    }
    var src = p.ev ? (dir.isEmpty ? title : dir) : title
    var cut = -1
    for sep in [": ", " - ", " \u{2014} "] {
        if let r = src.range(of: sep), r.lowerBound.utf16Offset(in: src) > 1 {
            let k = r.lowerBound.utf16Offset(in: src)
            if cut < 0 || k < cut { cut = k }
        }
    }
    if cut > 1 {
        src = String(src.prefix(cut))
    }
    src = src.replacingOccurrences(of: #"[:\-\u{2014}]\s*$"#, with: "",
                                   options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
    if title.hasPrefix("The "), title.dropFirst(4).lowercased() == src.lowercased() {
        src = title
    }
    _ = seriesName
    return khBadgeCase(src)
}

/// showcaseCharacter(p).
func khShowcaseCharacter(_ p: KHPitch) -> String {
    if let hit = khShowcaseCharacter[p.id] { return hit }
    let dir = khBadgeCase(khShowcaseDirName(p.dir))
    return khShowcaseCharacterBySeries[dir] ?? ""
}

/// showcaseLabel(p): the pill's label, or "" when the series
/// name already says it (the web then shows the bare kind).
func khShowcaseLabel(_ p: KHPitch, seriesName: String?) -> String {
    let sName = seriesName.map { khShowcasePlain($0) } ?? ""
    let titles: [String] = p.ev && !p.name.isEmpty
        ? [p.name].map(khNormShowcaseName)
        : [p.name, khShowcaseDirName(p.dir), sName]
            .filter { !$0.isEmpty }.map(khNormShowcaseName)
    func repeats(_ l: String) -> Bool {
        let n = khNormShowcaseName(l)
        return n.isEmpty || titles.contains(n)
    }
    if let c = khShowcaseCharacter[p.id], !repeats(c) { return c }
    var lab = khShowcaseSeries(p, seriesName: seriesName)
        .trimmingCharacters(in: .whitespaces)
    if let mapped = khShowcaseCharacterBySeries[lab] { lab = mapped }
    if !lab.isEmpty && !repeats(lab) { return lab }
    let ch = khShowcaseCharacter(p)
    if !ch.isEmpty && !repeats(ch) { return ch }
    return ""
}

/// tagOf(p): EVENT / SERIES / ISSUE / BOOK, the web's rule.
func khTagOf(_ p: KHPitch, seriesName: String?, seriesCount: Int,
             seriesFile: String?, eventNames: Set<String>) -> String {
    if let published = p.showcaseTag?.trimmingCharacters(in: .whitespacesAndNewlines),
       !published.isEmpty {
        return published
    }
    let base = seriesName ?? ((p.dir as NSString).lastPathComponent)
    var n = khShowcasePlain(base).lowercased()
    n = n.replacingOccurrences(of: #"\s*\((?:19|20)\d\d[^)]*\)\s*$"#,
                               with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
    if p.kicker.range(of: #"\bevent\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        || eventNames.contains(n) {
        return "EVENT"
    }
    if p.oneShot { return "SERIES" }
    if seriesCount > 1 { return "SERIES" }
    if let publishedCount = p.seriesCount, publishedCount > 0 {
        if publishedCount > 1 { return "SERIES" }
    } else if seriesCount <= 0 && !p.ev {
        // Older editions already carry the count, even when Home has
        // not loaded the library. Mirror the count shown beside the pill.
        if p.n > 1 { return "SERIES" }
        for part in p.kicker.split(separator: "\u{00B7}") {
            let text = part.trimmingCharacters(in: .whitespaces)
            if text.range(of: #"^(?:[2-9]|[1-9][0-9]+|[1-9][0-9]{0,2}(?:,[0-9]{3})+)\s+(?:issues|books|omnibuses)$"#,
                          options: [.regularExpression, .caseInsensitive]) != nil {
                return "SERIES"
            }
        }
    }
    let file = ((seriesFile ?? p.path) as NSString).lastPathComponent
    return file.range(of: #"#\s*\d"#, options: .regularExpression) != nil ? "ISSUE" : "BOOK"
}

/// showcasePill(p): label + kind, unless the label already
/// ends with the kind word.
func khShowcasePill(_ p: KHPitch, seriesName: String?, seriesCount: Int,
                    seriesFile: String?, eventNames: Set<String>) -> String {
    if let published = p.showcasePill?.trimmingCharacters(in: .whitespacesAndNewlines),
       !published.isEmpty {
        return published
    }
    let kind = khTagOf(p, seriesName: seriesName, seriesCount: seriesCount,
                       seriesFile: seriesFile, eventNames: eventNames)
    let lab = khShowcaseLabel(p, seriesName: seriesName)
    if lab.isEmpty { return kind }
    let tail = lab.split(separator: " ").last.map { $0.lowercased() } ?? ""
    if tail == kind.lowercased() { return lab }
    return lab + " " + kind
}

/// Find a showcase's library series even when the saved directory differs
/// only by a trailing slash, the comics root prefix, or Unicode encoding.
func khShowcaseLibrarySeries<T>(_ p: KHPitch, byDir: [String: T]) -> T? {
    if byDir.isEmpty { return nil }
    var candidates: [String] = []
    if !p.dir.isEmpty {
        var d = p.dir
        while d.count > 1 && d.hasSuffix("/") { d.removeLast() }
        candidates.append(d)
        if !d.hasPrefix("/") {
            candidates.append("/Documents/Fun & Games/Comics/" + d)
        }
    }
    if !p.path.isEmpty {
        var parent = (p.path as NSString).deletingLastPathComponent
        if !parent.isEmpty && !parent.hasPrefix("/") {
            parent = "/Documents/Fun & Games/Comics/" + parent
        }
        if !parent.isEmpty && !candidates.contains(parent) { candidates.append(parent) }
    }
    for c in candidates {
        if let hit = byDir[c] { return hit }
    }
    let normalized = Set(candidates.map { $0.precomposedStringWithCanonicalMapping.lowercased() })
    for (key, value) in byDir {
        var k = key
        while k.count > 1 && k.hasSuffix("/") { k.removeLast() }
        if normalized.contains(k.precomposedStringWithCanonicalMapping.lowercased()) {
            return value
        }
    }
    return nil
}

/// The hero tag line's meta text (heroHtml): the kicker with
/// its first "·"-separated segment dropped (the pill carries
/// it now); for non-events the series' issue/book counts
/// replace or extend any count already in the kicker. For
/// event pitches the web shows p.n as a parts count only in
/// heroMore — the tag line itself carries no parts text, and
/// a count of 1 is never shown anywhere (item 19).

/// Same signal as the Home New Series row: pitch.new within the last 28 days,
/// and not a one-shot. sheetOnly is not used here because the edition pitch
/// for a new ongoing series can be marked sheetOnly in the catalog.
func khPitchIsNewSeries(_ p: KHPitch, today: String = khNYDay()) -> Bool {
    guard !p.oneShot, !p.ev, let nd = p.new, !nd.isEmpty else { return false }
    return nd <= today && khDayDiff(from: nd, to: today) < 28
}

func khHeroMeta(_ p: KHPitch, series: KHSeriesLite?) -> String {
    var meta: String
    if !p.kicker.isEmpty {
        meta = p.kicker
    } else if let s = series {
        meta = s.p + " · \(s.c)"
    } else {
        meta = ""
    }
    if let r = meta.range(of: "·") {
        meta = String(meta[r.upperBound...]).trimmingCharacters(in: .whitespaces)
    }
    // Item N: the native hero tag line never carries the
    // "New Series" marker — Noah: "I don't think I need
    // to say new series if it's a Marvel one-shot." The
    // web hero also omits it for one-shots.
    meta = meta.split(separator: "\u{00B7}")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { $0.caseInsensitiveCompare("New Series") != .orderedSame }
        .joined(separator: " \u{00B7} ")
    if khPitchIsNewSeries(p) {
        return "New Series"
    }
    if p.oneShot {
        // The One-Shot label already identifies the format; omit redundant
        // counts, including a bare fallback count when there is no kicker.
        if p.kicker.isEmpty { return "" }
        return meta.split(separator: "\u{00B7}")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter {
                !$0.isEmpty &&
                $0.range(of: #"^\d[\d,]*\s+(?:books?|issues?|omnibus(?:es)?)$"#,
                         options: [.regularExpression, .caseInsensitive]) == nil
            }
            .joined(separator: " \u{00B7} ")
    }
    if !p.ev, let s = series {
        let cnt = khHeroCounts(s)
        if !cnt.isEmpty {
            if meta.range(of: #"\d+\s+(?:books?|issues?|omnibus(?:es)?)\b"#,
                          options: [.regularExpression, .caseInsensitive]) != nil {
                meta = meta.replacingOccurrences(
                    of: #"\d+\s+(?:books?|issues?|omnibus(?:es)?)\b"#,
                    with: cnt, options: [.regularExpression, .caseInsensitive])
            } else {
                meta = meta.isEmpty ? cnt : meta + " · " + cnt
            }
        }
    }
    return meta
}

/// The hero tag line's full trailing text (web heroHtml):
/// the "One-Shot" badge when the pitch is a one-shot and
/// the meta doesn't already carry it, then the meta.
/// Build 105, Item 24: shared by BOTH heroes — the
/// edition hero previously rendered no meta text at all,
/// so a one-shot's format never reached its tag line
/// even though the edition pitch carries it (kicker +
/// oneShot). The edition hero passes series: nil — its
/// pitches carry no series counts, so its meta is the
/// kicker-derived text only.
func khHeroMetaText(_ p: KHPitch, series: KHSeriesLite?) -> String {
    let meta = khHeroMeta(p, series: series)
    var parts: [String] = []
    if p.oneShot && !meta.contains("One-Shot") { parts.append("One-Shot") }
    if !meta.isEmpty { parts.append(meta) }
    return parts.joined(separator: " \u{00B7} ")
}

/// heroCounts(s): "N Issues · M Books" with grouped counts.
func khHeroCounts(_ s: KHSeriesLite) -> String {
    if s.c == 0 { return "" }
    let ni = s.m ? s.c : (s.ni ?? 0)
    let nb = s.m ? 0 : (s.nb ?? max(0, s.c - ni))
    func fmt(_ n: Int) -> String { n.formatted(.number.grouping(.automatic)) }
    var out: [String] = []
    if ni > 0 { out.append("\(fmt(ni)) " + (ni == 1 ? "Issue" : "Issues")) }
    if nb > 0 { out.append("\(fmt(nb)) " + (nb == 1 ? "Book" : "Books")) }
    return out.joined(separator: " · ")
}

/// A "N parts" label that hides a count of 1 (item 19): the
/// web never renders "1 parts" — heroMore's Parts row exists
/// only for multi-part events, and partText falls back to
/// "N of M" phrasing rather than a bare count.
func khPartsLabel(_ n: Int) -> String? {
    n > 1 ? "\(n) parts" : nil
}

// MARK: - Home Edition (Item A, Dec 30 2026)
//
// Noah's direction: the Home page's shared content is known
// in advance and changes twice a day (Morning Edition from
// 04:00 ET, Evening Edition from 17:00 ET — home.js EDITION_AM
// / EDITION_PM). A generator (web repo tools/gen-home-edition)
// renders the web Home once per edition and publishes the
// result as ONE small JSON (home-edition.json, served at
// /api/home-edition): hero + every shared row with
// render-ready cards. Clients render it directly — no
// /api/discover, no pitches dataset, no local assembly — so
// the hero is in the first paint from cache or from a single
// small fetch. Personal rows (Continue Reading, Downloaded,
// My List, Followed) are NOT in the edition; they merge in
// client-side from the personal datasets as today.

/// One edition card: a render-ready tile. Exactly one target
/// field is set (series dir, book path, event id, character,
/// creator, location, drop id), or `pid` for a wide pitch card
/// whose full pitch object rides in the edition's pitch map.
struct KHEditionCard: Equatable {
    var t: String
    var mt: String?
    var img: String?
    var series: String?
    var path: String?
    var evid: String?
    var charName: String?
    var creator: String?
    var loc: String?
    var pid: String?
    var wide: Bool = false
}

struct KHEditionRow: Equatable {
    var title: String
    var kind: String   // "row" | "picks" | "trio" | "tribute" | "drops" | "more"
    var cards: [KHEditionCard]
}

struct KHHomeEdition: Equatable {
    var edition: String          // "2026-12-30-am" (ET day + slot)
    var generatedAt: String?
    var heroPid: String?
    var heroArt: String?
    var heroLogo: String?
    var hero2Pid: String?
    var hero2Art: String?
    var hero2Logo: String?
    var rows: [KHEditionRow]
    var pitches: [String: KHPitch]
    /// Alternate Three Picks deals for the reroll button:
    /// each deal is a replacement card list for the picks row.
    var picksAlt: [[KHEditionCard]]
    var heroFocalY: Double? = nil
    var hero2FocalY: Double? = nil

    var label: String {
        edition.hasSuffix("-pm") ? "Evening Edition" : "Morning Edition"
    }
    var hero: KHPitch? { heroPid.flatMap { pitches[$0] } }
    var hero2: KHPitch? { hero2Pid.flatMap { pitches[$0] } }
}

/// KHPitch from a raw JSON object — the one mapping, shared by
/// the pitches dataset load and the edition parser.
func khPitchFromJSON(_ raw: Any) -> KHPitch {
    let p = khJDict(raw)
    let years: String
    if let ys = khJStr(p["years"]) {
        years = ys
    } else {
        let parts = khJArr(p["years"]).compactMap { khJStr($0) }
        years = parts.count == 2 ? parts[0] + "–" + parts[1] : parts.joined(separator: ", ")
    }
    return KHPitch(id: khJStr(p["id"]) ?? "",
                   pub: khJStr(p["pub"]) ?? "",
                   ev: khJBool(p["ev"]),
                   name: khJStr(p["name"]) ?? "",
                   kicker: khJStr(p["kicker"]) ?? "",
                   head: khJStr(p["head"]) ?? "",
                   hook: khJStr(p["hook"]) ?? "",
                   cr: khJStr(p["cr"]) ?? "",
                   cta: khJStr(p["cta"]) ?? "",
                   path: khJStr(p["path"]) ?? "",
                   dir: khJStr(p["dir"]) ?? "",
                   n: khJInt(p["n"]) ?? 0,
                   years: years,
                   k: khJStr(p["k"]) ?? "",
                   tag: khJStr(p["tag"]),
                   evid: khJStr(p["evid"]),
                   evparts: khJArr(p["evparts"]).compactMap { khJStr($0) },
                   oneShot: khJBool(p["oneShot"]),
                   sheetOnly: khJBool(p["sheetOnly"]),
                   new: khJStr(p["new"]),
                   src: khJArr(p["src"]).compactMap { khJStr($0) },
                   focalY: khFocalY(p["focalY"]),
                   showcaseTag: p["showcaseTag"] as? String,
                   seriesCount: p["seriesCount"] != nil ? khJInt(p["seriesCount"]) : nil,
                   showcasePill: p["showcasePill"] as? String)
}

func khEditionCardFromJSON(_ raw: Any) -> KHEditionCard {
    let c = khJDict(raw)
    return KHEditionCard(t: khJStr(c["t"]) ?? "",
                         mt: khJStr(c["mt"]),
                         img: khJStr(c["img"]),
                         series: khJStr(c["series"]),
                         path: khJStr(c["path"]),
                         evid: khJStr(c["evid"]),
                         charName: khJStr(c["char"]),
                         creator: khJStr(c["creator"]),
                         loc: khJStr(c["loc"]),
                         pid: khJStr(c["pid"]),
                         wide: khJBool(c["wide"]))
}

/// Parse a home-edition.json payload. Returns nil on any
/// structural problem — callers fall back to local assembly.
func khParseHomeEdition(_ obj: [String: Any]) -> KHHomeEdition? {
    guard let edition = khJStr(obj["edition"]), !edition.isEmpty else { return nil }
    var pitches: [String: KHPitch] = [:]
    for (id, raw) in khJDict(obj["pitches"]) {
        pitches[id] = khPitchFromJSON(raw)
    }
    let rows = khJArr(obj["rows"]).map { raw -> KHEditionRow in
        let r = khJDict(raw)
        return KHEditionRow(title: khJStr(r["title"]) ?? "",
                            kind: khJStr(r["kind"]) ?? "row",
                            cards: khJArr(r["cards"]).map(khEditionCardFromJSON))
    }
    let hero = khJDict(obj["hero"])
    let hero2 = khJDict(obj["hero2"])
    var ed = KHHomeEdition(edition: edition,
                         generatedAt: khJStr(obj["generatedAt"]),
                         heroPid: khJStr(hero["pid"]),
                         heroArt: khJStr(hero["art"]),
                         heroLogo: khJStr(hero["logo"]),
                         hero2Pid: khJStr(hero2["pid"]),
                         hero2Art: khJStr(hero2["art"]),
                         hero2Logo: khJStr(hero2["logo"]),
                         rows: rows,
                         pitches: pitches,
                         picksAlt: khJArr(obj["picksAlt"]).map { khJArr($0).map(khEditionCardFromJSON) })
    ed.heroFocalY = khFocalY(hero["focalY"]) ?? ed.hero?.focalY
    ed.hero2FocalY = khFocalY(hero2["focalY"]) ?? ed.hero2?.focalY
    return ed
}

/// Item J: the hero text reserve — how much of the hero's
/// width the text block must keep clear on the right. The
/// web's hero does it with CSS: at ≥700px wide the hero
/// body stops at 58% of the hero (right: 42%), so text
/// never runs under the Duo's floating sidebar rail; on
/// compact widths native keeps the item-32 rail reserve
/// (44pt) the row headers use.
func khHeroTextReserve(_ width: Double) -> Double {
    width >= 700 ? width * 0.42 : 44
}

/// Build 99, Items 1+2 (Noah, Dec 30): the hero text
/// column, computed from the card's own width and the
/// shell's REAL bar reading. Build 98's heroes padded the
/// text block, but a padded proposal can be defeated —
/// the tag line's fixed-size pill and the .fill logo
/// report ideal widths past the proposal, the stack then
/// lays every text out at that wider width, and the card's
/// clip cuts them at its edge (Noah's shot: the title,
/// hook, description and credits all ran to the card's
/// right edge and off). The views now give the column an
/// explicit frame of exactly `width`, so no child can
/// widen it: every hero text wraps inside the column,
/// always.
///
/// The reserve also follows the rail: when the chrome is
/// in sidebar form, the bar floats over the content on
/// its own side (the Duo pose puts it on the RIGHT, where
/// the old trailing-only 44pt reserve was measured against
/// nothing) — the column clears the strip the bar
/// actually occupies, on whichever side that is, at
/// compact widths too. The card sits 12pt inside the
/// window and the column's base inset is 16pt, so the
/// strip needs `strip - 20` of reserve to leave the text
/// clear of the bar.
func khHeroRailClearance(_ strip: Double) -> Double {
    max(0, strip - 20)
}

func khHeroTextColumn(cardWidth: Double, railSide: KHBarSide?,
                      railStrip: Double)
    -> (leading: Double, trailing: Double, width: Double) {
    let clearance = khHeroRailClearance(railStrip)
    let leading = 16 + (railSide == .leading ? clearance : 0)
    let trailing = 16 + max(khHeroTextReserve(cardWidth),
                            railSide == .trailing ? clearance : 0)
    return (leading, trailing, max(0, cardWidth - leading - trailing))
}

/// Stacked showcase: use the full card width with matching
/// insets on both sides. Only an actual sidebar rail (or the
/// closed Duo's safe-area strip) takes additional space.
func khHeroStackedTextColumn(cardWidth: Double, railSide: KHBarSide?,
                             railStrip: Double, trailingSafeInset: Double,
                             cardTrailingGap: Double, artworkWidth: Double)
    -> (leading: Double, trailing: Double, width: Double) {
    var side = railSide
    var strip = railStrip
    if side == nil && trailingSafeInset >= 44 {
        side = .trailing
        strip = max(strip, trailingSafeInset)
    }
    let leading = 16 + (side == .leading ? khHeroRailClearance(strip) : 0)
    var trailing = 16.0
    var required = side == .trailing ? max(0, strip) : 0
    if trailingSafeInset >= 44 {
        required = max(required, trailingSafeInset)
    }
    if required > 0 {
        let need = max(0, required + 8 - 12 - cardTrailingGap)
        trailing = max(trailing, need)
        if side == .trailing {
            trailing = max(trailing, 16 + khHeroRailClearance(strip))
        }
    } else if side == nil && artworkWidth <= 500 && artworkWidth > 0 {
        // Compact phones: before the shell reports its bar,
        // retain the existing conservative closed-Duo clearance.
        trailing = 60
    } else if side == .trailing {
        trailing = 60
    }
    return (leading, trailing, max(0, cardWidth - leading - trailing))
}

/// The showcase logo lives in the same column as the
/// text: its box is exactly the column's width, so a wide
/// logo scales DOWN to fit entirely — never clipped at
/// either edge (build 98 rendered it .fill inside a
/// 280pt max-width frame, and a wide logo's aspect-fill
/// width ran past the card).
func khHeroLogoMaxWidth(cardWidth: Double, railSide: KHBarSide?,
                        railStrip: Double) -> Double {
    khHeroTextColumn(cardWidth: cardWidth, railSide: railSide,
                     railStrip: railStrip).width
}

/// Bounds a measured hero card width to the active window width so
/// neither a stale pre-fold measurement nor an unconstrained child
/// can push the hero art or text column past the screen edge.
func khHeroConstrainedWidth(measured: Double, windowWidth: Double) -> Double {
    let win = max(0, windowWidth)
    if measured > 0 {
        return win > 0 ? min(measured, win) : measured
    }
    return win
}

/// Exact width for the hero artwork container: fills the available
/// container width up to the window width, never overflowing beyond it.
func khHeroArtFrameWidth(containerWidth: Double, windowWidth: Double) -> Double {
    khHeroConstrainedWidth(measured: containerWidth, windowWidth: windowWidth)
}

// MARK: - Item K: wide-row spacing (Noah's Home rhythm rule)
//
// Wide-card sections (rows rendered as wide pitch cards:
// Three Picks, New Series, the pitch rows, the creator
// spotlights) must never stack — any two are separated
// by at least TWO slider (cover-row) sections. The pass
// pulls later slider rows forward to fill a gap; when
// no sliders remain it leaves the order standing (rows
// are never invented or dropped here).

/// A row renders wide exactly when the view renders it
/// as wide pitch cards (NativeHomeView's rule).
func khIsWideRow(_ row: KHHomeRow) -> Bool {
    !row.pitchIds.isEmpty && row.pitchIds.count == row.cards.count
}

func khSpaceWideRows(_ rows: [KHHomeRow]) -> [KHHomeRow] {
    var out: [KHHomeRow] = []
    var rest = rows
    var since = 2
    while !rest.isEmpty {
        let u = rest[0]
        if khIsWideRow(u) && since < 2 {
            if let j = rest.indices.dropFirst().first(where: { !khIsWideRow(rest[$0]) }) {
                out.append(rest.remove(at: j))
                since += 1
                continue
            }
        }
        out.append(rest.removeFirst())
        since = khIsWideRow(u) ? 0 : since + 1
    }
    return out
}

/// The rendered Home feed's movable elements (the
/// rotation block): rows, the Three Picks splice, the
/// drops splice, the second hero. The spacing pass runs
/// over these so the Three Picks (wide) can't stack
/// against a wide rotation row either.
enum KHFeedItem: Equatable {
    case row(KHHomeRow)
    case three
    case drops([KHHomeRow])
    case hero2

    var isWide: Bool {
        switch self {
        case .three: return true
        case .row(let r): return khIsWideRow(r)
        case .drops, .hero2: return false
        }
    }
    var isSlider: Bool {
        switch self {
        case .row(let r): return !khIsWideRow(r)
        case .drops: return true
        case .three, .hero2: return false
        }
    }
}

func khSpaceFeed(_ feed: [KHFeedItem]) -> [KHFeedItem] {
    var out: [KHFeedItem] = []
    var rest = feed
    var since = 2
    while !rest.isEmpty {
        let u = rest[0]
        if u.isWide && since < 2 {
            if let j = rest.indices.dropFirst().first(where: { rest[$0].isSlider }) {
                out.append(rest.remove(at: j))
                since += 1
                continue
            }
        }
        out.append(rest.removeFirst())
        since = u.isWide ? 0 : (u.isSlider ? since + 1 : since)
    }
    return out
}

/// Item K: a spotlight's title carries the person's
/// ACTUAL role, title case. Cover-only record -> Cover
/// Artist; more writer dirs than artist dirs -> Writer;
/// more artist dirs -> Artist; a genuinely mixed record
/// (or no record) -> Creator.
func khSpotlightTitle(name: String, credit: KHCreatorCredit?) -> String {
    if let credit {
        let w = credit.writerDirs.count, a = credit.artistDirs.count
        if !credit.coverPaths.isEmpty && w == 0 && a == 0 {
            return "Cover Artist Spotlight: " + name
        }
        if w > a { return "Writer Spotlight: " + name }
        if a > w { return "Artist Spotlight: " + name }
    }
    return "Creator Spotlight: " + name
}

// MARK: - Home New Series horizontal row (home.css .rs and .pc)

enum KHNewSeriesLayout {
    static let cardWidth: Double = 280
    static let spacing: Double = 12
    static let inset: Double = 16

    /// Width of a card's text that stays clear of the right rail.
    static func visibleTextWidth(textMinX: Double, textWidth: Double,
                                 windowWidth: Double, rail: Double) -> Double {
        guard rail > 0 else { return textWidth }
        let limit = windowWidth - rail - 4
        return min(textWidth, max(0, limit - textMinX))
    }
}


/// The showcase title. Most series pitches carry no name of their own
/// (new-series picks and events usually do); derive it from the series,
/// as the web's heroHtml does.
func khHeroTitle(_ p: KHPitch, seriesName: String? = nil) -> String {
    func clean(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func folder(_ value: String) -> String {
        value.split(separator: "/").last.map(String.init) ?? ""
    }
    func plain(_ value: String) -> String {
        let stripped = value
            .replacingOccurrences(of: #"\s*\((?:19|20)\d\d[^)]*\)\s*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*\(Omnibus\)$"#, with: "", options: .regularExpression)
        return clean(stripped)
    }
    let own = clean(p.name)
    if !own.isEmpty { return own }
    let series = plain(clean(seriesName))
    if !series.isEmpty { return series }
    let dir = plain(folder(p.dir))
    if !dir.isEmpty { return dir }
    if !p.path.isEmpty {
        let parent = (p.path as NSString).deletingLastPathComponent
        let derived = plain(folder(parent))
        if !derived.isEmpty { return derived }
    }
    let head = clean(p.head)
    if !head.isEmpty { return head }
    return "Comics"
}

/// An edition that can be put on screen as the current showcase.
func khUsableHomeEdition(_ obj: [String: Any], now: Date = Date()) -> KHHomeEdition? {
    guard let ed = khParseHomeEdition(obj), ed.hero != nil,
          !khHomeEditionIsStale(ed, obj: obj, now: now) else { return nil }
    return ed
}

/// True when the stored Home Edition is not the current slot, or was
/// generated more than about 14 hours ago.
func khHomeEditionIsStale(_ ed: KHHomeEdition, obj: [String: Any]? = nil, now: Date = Date()) -> Bool {
    if let stale = obj?["stale"] as? Bool, stale { return true }
    let current = khEdition(at: now)
    let want = current.day + "-" + current.slot
    if ed.edition != want { return true }
    guard let raw = ed.generatedAt else { return false }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime]
    guard let built = iso.date(from: raw) else { return false }
    return now.timeIntervalSince(built) > 14 * 60 * 60
}
