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

struct KHSeriesLite: Equatable {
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
}

struct KHHomeRow: Equatable {
    var title: String
    var subtitle: String
    var cards: [KHHomeCard]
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

    func rotatingRows() -> [KHHomeRow] {
        var r = KHRNG(seed: "kh-rows-" + edition.day + edition.slot)
        var rows: [KHHomeRow] = []
        let pool = comics
        let hasAff = ratings.hasAffinity
        func wshuf(_ list: [KHSeriesLite]) -> [KHSeriesLite] {
            khWeightedShuffle(list, using: &r, hasAffinity: hasAff) { ratings.seriesFactor($0) }
        }

        // Try a #1 — first issues of series never opened.
        do {
            let picks = wshuf(pool.filter { $0.one && khUnreadSeries($0, reads: reads) }).prefix(14)
            if !picks.isEmpty {
                rows.append(KHHomeRow(title: "Try a #1", subtitle: "First issues you haven't opened",
                                      cards: picks.map { card($0, badge: "#1") }))
            }
        }

        // More from <publisher> — a non-Marvel/DC publisher with 5+.
        do {
            var cnt: [String: Int] = [:]
            for s in pool where s.p != "Marvel" && s.p != "DC" { cnt[s.p, default: 0] += 1 }
            let pubs = cnt.filter { $0.value >= 5 }.map { $0.key }.sorted()
            if !pubs.isEmpty {
                let pub = pubs[Int(r.next() * Double(pubs.count))]
                let picks = wshuf(pool.filter { $0.p == pub }).prefix(14)
                rows.append(KHHomeRow(title: "More from " + pub,
                                      subtitle: "\(cnt[pub] ?? 0) series in your library",
                                      cards: picks.map { card($0) }))
            }
        }

        // Long runs — 40+ issues, unopened.
        do {
            let picks = wshuf(pool.filter { $0.c >= 40 && khUnreadSeries($0, reads: reads) }).prefix(14)
            if !picks.isEmpty {
                rows.append(KHHomeRow(title: "Long runs", subtitle: "40+ issues, settle in",
                                      cards: picks.map { card($0, badge: "\($0.c)") }))
            }
        }

        // Character shelves — one shuffled pick + one cycle pick.
        do {
            var used = Set<String>()
            func shelf(_ c: (name: String, rx: String)) -> KHHomeRow? {
                if used.contains(c.name) { return nil }
                let m = KHNameMatch.matchAll(rx: c.rx, nameByRegex: nameByRegex, series: series)
                    .filter { pool.contains($0) }
                if m.count < 8 { return nil }
                used.insert(c.name)
                let picks = khWeightedShuffle(m, using: &r, hasAffinity: hasAff) { ratings.seriesFactor($0) }.prefix(14)
                return KHHomeRow(title: c.name == "Star Trek" ? "Star Trek: Boldly Going…" : c.name + " shelf",
                                 subtitle: "\(m.count) series", cards: picks.map { card($0) })
            }
            var made: [KHHomeRow] = []
            for c in khShuffle(chars, using: &r) {
                if ratings.charFactor(c.name) < 0.45 { continue }
                if let row = shelf(c) { made.append(row); break }
            }
            for c in khCyc(chars, key: "shelf", dayNumber: edition.dayNumber, slot: edition.slot) {
                if let row = shelf(c) { made.append(row); break }
            }
            rows.append(contentsOf: made)
        }

        // Pitches We Think You'll Like.
        do {
            let heroPool = KHHero.pool(pitches: pitches, byDir: byDir, reads: reads, ratings: ratings)
            let picks = khWeightedShuffle(heroPool, using: &r, hasAffinity: hasAff) {
                ratings.pitchFactor($0, byDir: byDir)
            }.prefix(10)
            let cards = picks.compactMap { pitchCard($0) }
            if !cards.isEmpty {
                rows.append(KHHomeRow(title: "Pitches We Think You'll Like",
                                      subtitle: "Hand-written, no spoilers",
                                      cards: cards, pitchIds: picks.map { $0.id }))
            }
        }

        // Creator spotlight — one shuffled + one cycle pick.
        do {
            var used = Set<String>()
            func deal(_ c: (name: String, ids: [String])) -> KHHomeRow? {
                if used.contains(c.name) { return nil }
                let ps = pitches.filter { c.ids.contains($0.id) && byDir[$0.dir] != nil }
                if ps.count < 3 { return nil }
                used.insert(c.name)
                return KHHomeRow(title: "Creator spotlight: " + c.name,
                                 subtitle: "\(ps.count) series in your library",
                                 cards: ps.compactMap { pitchCard($0) }, pitchIds: ps.map { $0.id })
            }
            var made: [KHHomeRow] = []
            let gated = creators.filter { $0.ids.count >= 3 && ratings.creatorFactor($0.name) >= 0.45 }
            for c in khShuffle(gated, using: &r) {
                if let row = deal(c) { made.append(row); break }
            }
            let open = creators.filter { $0.ids.count >= 3 }
            for c in khCyc(open, key: "creator", dayNumber: edition.dayNumber, slot: edition.slot) {
                if let row = deal(c) { made.append(row); break }
            }
            rows.append(contentsOf: made)
        }

        // Magazines.
        do {
            let mags = series.filter { $0.m && $0.hasCover }
            let picks = khShuffle(mags, using: &r).prefix(14)
            if !picks.isEmpty {
                rows.append(KHHomeRow(title: "Magazines", subtitle: "From your magazine rack",
                                      cards: picks.map { card($0, subtitle: "\($0.c) issue\($0.c == 1 ? "" : "s")") }))
            }
        }

        // Event rows — one shuffled + one cycle pick.
        do {
            var used = Set<String>()
            func deal(_ e: (name: String, rx: String)) -> KHHomeRow? {
                if used.contains(e.name) { return nil }
                let m = KHNameMatch.matchAll(rx: e.rx, nameByRegex: nameByRegex, series: series)
                    .filter { pool.contains($0) }
                if m.count < 3 { return nil }
                used.insert(e.name)
                return KHHomeRow(title: "Event: " + e.name,
                                 subtitle: "\(m.count) series and tie-ins",
                                 cards: m.prefix(14).map { card($0) })
            }
            var made: [KHHomeRow] = []
            for e in khShuffle(eventsNamed, using: &r) {
                if ratings.eventFactor(e.name) < 0.45 { continue }
                if let row = deal(e) { made.append(row); break }
            }
            for e in khCyc(eventsNamed, key: "event", dayNumber: edition.dayNumber, slot: edition.slot) {
                if let row = deal(e) { made.append(row); break }
            }
            rows.append(contentsOf: made)
        }

        // Complete in an evening — 2–6 books, unopened preferred.
        do {
            let pool2 = pool.filter { $0.c >= 2 && $0.c <= 6 }
            let un = pool2.filter { khUnreadSeries($0, reads: reads) }
            let picks = wshuf(un.count >= 3 ? un : pool2).prefix(14)
            if picks.count >= 3 {
                rows.append(KHHomeRow(title: "Complete in an Evening", subtitle: "Whole runs, one sitting",
                                      cards: picks.map { card($0) }))
            }
        }

        return enforceHome(rows)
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

    /// enforceHome: dedupe series across rows (hero's series counts
    /// as seen), drop emptied rows, cap the row count.
    func enforceHome(_ rows: [KHHomeRow]) -> [KHHomeRow] {
        var seen = Set<String>()
        if let heroDir { seen.insert(heroDir) }
        var out: [KHHomeRow] = []
        for row in rows {
            if out.count >= Self.homeCap { break }
            var kept: [KHHomeCard] = []
            var keptPitches: [String] = []
            for (i, c) in row.cards.enumerated() {
                if seen.contains(c.seriesDir) { continue }
                seen.insert(c.seriesDir)
                kept.append(c)
                if i < row.pitchIds.count { keptPitches.append(row.pitchIds[i]) }
            }
            if kept.isEmpty { continue }
            var r2 = row
            r2.cards = kept
            r2.pitchIds = keptPitches
            out.append(r2)
        }
        return out
    }
}
