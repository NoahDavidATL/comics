import Foundation

// MARK: - Explore / event / creator model (Phase 5, Dec 30 2026)
//
// Pure logic for the native Explore surfaces, Foundation-only
// for the test bundle. Event part resolution itself reuses the
// search engine's evPartPath (the web's own matching, already
// ported for Search); what lives here is the counting and
// matching the pages present.

struct KHEventProgress: Equatable {
    var total: Int
    var owned: Int
    var finished: Int
}

/// Count an event's parts: how many resolve into the library and
/// how many of those are finished, from the resolved path list
/// (nil = not in the library).
/// The web's CHAR_IMG table (home.js): character name ->
/// slug of the curated character art file served at
/// /v/<assetVersion>/char-<slug>.jpg.
let khCharImageSlugs: [String: String] = [
    "Punisher": "punisher",
    "Silver Surfer": "silver-surfer",
    "Storm": "storm",
    "Ghost Rider": "ghost-rider",
    "Hawkeye": "hawkeye",
    "Scarlet Witch": "scarlet-witch",
    "Agatha Harkness": "agatha-harkness",
    "Doctor Doom": "doctor-doom",
    "Wolverine": "wolverine",
    "Spider-Man": "spider-man",
    "X-Men": "x-men",
    "Avengers": "avengers",
    "Star Wars": "star-wars",
    "Batman": "batman",
    "Superman": "superman",
    "Wonder Woman": "wonder-woman",
    "Green Lantern": "green-lantern",
    "Daredevil": "daredevil",
    "Captain America": "captain-america",
    "Iron Man": "iron-man",
    "Thor": "thor",
    "Hulk": "hulk",
    "Fantastic Four": "fantastic-four",
    "Doctor Strange": "doctor-strange",
    "Black Widow": "black-widow",
    "Deadpool": "deadpool",
    "Captain Marvel": "captain-marvel",
    "Guardians of the Galaxy": "guardians",
    "Black Panther": "black-panther",
    "Moon Knight": "moon-knight",
    "Star Trek": "star-trek",
    "Archie": "archie",
    "Scrooge McDuck": "scrooge-mcduck",
    "Donald Duck": "donald-duck",
    "Mickey Mouse": "mickey-mouse",
    "James Bond": "james-bond",
    "Hellboy & Dark Horse Horror": "hellboy",
    "Venom": "venom",
    "Supergirl": "supergirl",
    "Robin": "robin",
    "Batgirl": "batgirl",
    "Thanos": "thanos",
    "Galactus": "galactus",
    "Miles Morales": "miles-morales",
    "Spider-Gwen": "spider-gwen",
    "Teenage Mutant Ninja Turtles": "tmnt",
]

/// charImg's slug lookup: the curated art slug for a
/// character name, nil when the web falls back to a cover fan.
func khCharImageSlug(_ name: String) -> String? {
    khCharImageSlugs[name]
}

struct KHEventPart: Equatable {
    var key: String        // o[i][0]
    var label: String      // o[i][1]
    var volYear: Int       // o[i][2]
    var issue: String      // o[i][3]
    var kind: String       // o[i][4] — "c" core / "t" tie-in
    var year: Int          // o[i][5]
    var explicit: String?  // o[i][6] — explicit rel path when present
}

struct KHEvent: Equatable {
    var id: String
    var n: String
    var sn: String?
    var y: [Int]
    var b: [String]
    var o: [KHEventPart]
    var app: String?
    var pub: String
    var h: String = ""       // the hook (ev.h)
    var full: Bool = false   // ev.full — a full sourced order exists
}

struct KHLocation: Equatable {
    var id: String
    var n: String
    var g: String
    var rx: String
}

func khEventProgress(resolved: [String?], reads: [String: KHReadState]) -> KHEventProgress {
    var owned = 0
    var finished = 0
    for path in resolved {
        guard let path else { continue }
        owned += 1
        if reads[path]?.done == true { finished += 1 }
    }
    return KHEventProgress(total: resolved.count, owned: owned, finished: finished)
}

/// Whether a credits string credits the named person: the
/// string is split into credit tokens on the usual separators
/// (commas, ampersands, sentence stops), leading role words
/// ("Written by", "Cover by", ...) are stripped, and a token must
/// equal the full name — so "Al Ewing" never matches inside
/// "Sal Ewing" the way a raw substring search would.
func khCreditMatch(_ credits: String?, name: String) -> Bool {
    guard let credits, !name.isEmpty else { return false }
    let target = name.lowercased().trimmingCharacters(in: .whitespaces)
    let roles = ["written by", "drawn by", "art by", "cover by", "story by",
                 "script by", "pencils by", "inks by", "colors by", "letters by", "by"]
    let tokens = credits.lowercased()
        .components(separatedBy: CharacterSet(charactersIn: ",&.;"))
        .map { raw -> String in
            var t = raw.trimmingCharacters(in: .whitespaces)
            for role in roles where t.hasPrefix(role) {
                t = String(t.dropFirst(role.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            return t
        }
    return tokens.contains(target)
}

/// The series directories a creator is credited in, from issue
/// credit tuples (path, writer, artist, cover artist): a dir is
/// theirs when any of its issues credit them in any role.
func khCreatorDirs(issues: [(path: String, w: String?, a: String?, c: String?)],
                   name: String) -> [String] {
    var dirs = Set<String>()
    for issue in issues {
        if khCreditMatch(issue.w, name: name)
            || khCreditMatch(issue.a, name: name)
            || khCreditMatch(issue.c, name: name) {
            dirs.insert((issue.path as NSString).deletingLastPathComponent)
        }
    }
    return dirs.sorted()
}

/// The library path for a variant-artists.json relative path
/// (those are relative to the comics root).
func khLibraryPath(forVariantRel rel: String) -> String {
    "/Documents/Fun & Games/Comics/" + rel
}

// MARK: - Explore tabs + event grouping (web Explore parity)

/// The web Explore's section tabs, in the web's order:
/// events, characters, locations, creators, reading orders,
/// years. (The web's "topics" live inside Events as its
/// "More Events" section.)
let khExploreTabs = ["Events", "Characters", "Locations", "Creators", "Reading Orders", "Years"]

enum KHEventSort: Equatable {
    case newest, oldest, az
}

/// An event's decade: the decade of its latest year (9999
/// when it has none, grouped with the oldest).
func khEventDecade(_ ev: KHEvent) -> Int {
    let y = ev.y.max() ?? 9999
    return (y / 10) * 10
}

/// The decade section label the web uses: "2020s", …,
/// "Before 1990" for anything earlier.
func khDecadeLabel(_ decade: Int) -> String {
    decade < 1990 ? "Before 1990" : "\(decade)s"
}

/// Events grouped into decade sections, decades newest
/// first; inside a section, the chosen sort applies.
func khEventsByDecade(_ events: [KHEvent], sort: KHEventSort) -> [(decade: Int, events: [KHEvent])] {
    var by: [Int: [KHEvent]] = [:]
    for ev in events { by[khEventDecade(ev), default: []].append(ev) }
    let sortedEvents: ([KHEvent]) -> [KHEvent] = { list in
        switch sort {
        case .newest:
            return list.sorted { a, b in
                let ya = a.y.max() ?? 0, yb = b.y.max() ?? 0
                if ya != yb { return ya > yb }
                return a.n.localizedCaseInsensitiveCompare(b.n) == .orderedAscending
            }
        case .oldest:
            return list.sorted { a, b in
                let ya = a.y.min() ?? 9999, yb = b.y.min() ?? 9999
                if ya != yb { return ya < yb }
                return a.n.localizedCaseInsensitiveCompare(b.n) == .orderedAscending
            }
        case .az:
            return list.sorted { $0.n.localizedCaseInsensitiveCompare($1.n) == .orderedAscending }
        }
    }
    return by.keys.sorted(by: >).map { (decade: $0, events: sortedEvents(by[$0] ?? [])) }
}

/// An event's years line for its tile: "2019" or "2019–2021".
func khEventYearsText(_ ev: KHEvent) -> String {
    guard let lo = ev.y.min(), let hi = ev.y.max() else { return "" }
    return lo == hi ? "\(lo)" : "\(lo)–\(hi)"
}

/// openEvent's part filter: with tie-ins included every part
/// is kept; without, only Core ('c') parts. Returns indices
/// into ev.o.
func khEvKeepIndices(_ ev: KHEvent, includeTieIns: Bool) -> [Int] {
    ev.o.indices.filter { includeTieIns || ev.o[$0].kind == "c" }
}

/// openEvent's progress pill: "rd of own read · N parts"
/// (own = the owned kept parts; rd = the read ones among them).
func khEvProgressText(read: Int, owned: Int, kept: Int) -> String {
    "\(read) of \(owned) read · \(kept) part\(kept == 1 ? "" : "s")"
}

/// evHeadCover's pick: the first owned Core part (in order),
/// else the first owned part. `resolved` parallels ev.o with
/// nil for parts not in the library.
func khEvHeadCoverIndex(_ ev: KHEvent, resolved: [String?]) -> Int? {
    var any: Int? = nil
    for i in ev.o.indices {
        guard i < resolved.count, resolved[i] != nil else { continue }
        if ev.o[i].kind == "c" { return i }
        if any == nil { any = i }
    }
    return any
}

/// One R9.C character fact record (r9-data.js): first
/// appearance, its date, the "Created by" credit, powers, and
/// the source URL — the data behind the Character page's facts
/// and the creator page's Characters Created chips.
struct KHCharFact: Equatable {
    var fa: String = ""
    var fd: String = ""
    var cr: String = ""
    var pw: [String] = []
    var src: String? = nil
}

/// One notes.json cr entry (KN.cr): the creator bio note —
/// hook line, spotlight pitch id, source, long bio.
struct KHCreatorNote: Equatable {
    var h: String = ""
    var s: String? = nil
    var src: String? = nil
    var bio: String = ""
}

/// One notes.json ch entry (KN.ch): the character note —
/// hook line, order/series hint, source.
struct KHCharNote: Equatable {
    var h: String = ""
    var o: String = ""
    var src: String? = nil
}

// MARK: - Reading Order page (exploreSheet group / mountOrderTimeline)

/// cfExtractYear: the issue's year — the issues-index date
/// first, then a single-year years-index entry for its dir,
/// then the first (YYYY in the path.
func khCfExtractYear(_ path: String,
                     iss: [String: KHIssueMeta],
                     yrs: [String: [String: (a: String, z: String)]]?) -> Int {
    let rel = path.hasPrefix(khComicsRoot) ? String(path.dropFirst(khComicsRoot.count)) : path
    if let e = iss[rel] ?? iss[path], let d = e.date, d.count >= 4,
       let y = Int(d.prefix(4)), (1900...2100).contains(y) {
        return y
    }
    if let yrs {
        let dir = khDirOf(path)
        let ymap = yrs[dir] ?? yrs[khDirOf(rel)]
        if let ymap, ymap.count == 1, let key = ymap.keys.first,
           key.count == 4, let y = Int(key) {
            return y
        }
    }
    if let m = khRegexFirst(#"\((19\d\d|20\d\d)"#, in: path), let y = Int(m) {
        return y
    }
    return 0
}

/// cfYearRange: "YYYY" or "YYYY–YYYY" over the paths' years.
func khCfYearRange(_ paths: [String],
                   iss: [String: KHIssueMeta],
                   yrs: [String: [String: (a: String, z: String)]]?) -> String {
    var mn = 9999, mx = 0
    for p in paths {
        let y = khCfExtractYear(p, iss: iss, yrs: yrs)
        if y != 0 { mn = min(mn, y); mx = max(mx, y) }
    }
    if mx == 0 { return "" }
    return mn == mx ? "\(mn)" : "\(mn)\u{2013}\(mx)"
}

/// cfFirstYear: the first path's year that resolves.
func khCfFirstYear(_ paths: [String],
                   iss: [String: KHIssueMeta],
                   yrs: [String: [String: (a: String, z: String)]]?) -> Int {
    for p in paths {
        let y = khCfExtractYear(p, iss: iss, yrs: yrs)
        if y != 0 { return y }
    }
    return 0
}

/// nBooksOrIssues: "3 Books · 12 Issues" / "12 Issues" /
/// "1 Book" — pathFmt splits books from issues.
func khNBooksOrIssues(_ paths: [String]) -> String {
    let i = paths.filter { khPathFmt($0) == "i" }.count
    let b = paths.count - i
    func nBooks(_ n: Int) -> String { "\(n) Book\(n == 1 ? "" : "s")" }
    func nIssues(_ n: Int) -> String { "\(n) Issue\(n == 1 ? "" : "s")" }
    if i > 0 && b > 0 { return nBooks(b) + " \u{00B7} " + nIssues(i) }
    if i > 0 { return nIssues(i) }
    return nBooks(b)
}

/// readPctLabel: "3/12 Read - 25%".
func khReadPctLabel(_ rd: Int, _ total: Int) -> String {
    let pct = total > 0 ? Int((Double(rd) * 100 / Double(total)).rounded()) : 0
    return "\(rd)/\(total) Read - \(pct)%"
}

/// issueCountLabel: "1 Issue" / "12 Issues".
func khIssueCountLabel(_ n: Int) -> String { "\(n) Issue\(n == 1 ? "" : "s")" }

/// xoProgHtml's text + bar fraction: "12 Issues" alone, or
/// "12 Issues · 3/12 Read" with the percentage when started.
func khXoProg(_ rd: Int, _ total: Int) -> (text: String, pct: Int) {
    if total == 0 { return ("No Issues Yet", 0) }
    var text = khIssueCountLabel(total)
    var pct = 0
    if rd > 0 {
        pct = Int((Double(rd) * 100 / Double(total)).rounded())
        text += " \u{00B7} \(rd)/\(total) Read"
    }
    return (text, pct)
}

/// ordCount (tile label): "3 of 12 read" once anything is
/// read; else the catalog total when the group knows more
/// than the library holds ("5 of 9 Issues"); else the owned
/// books/issues label.
func khOrdCount(_ g: KHOrderGroup, own: [String],
                reads: [String: KHReadState]) -> String {
    let rd = own.filter { reads[khFullPath($0)]?.done == true }.count
    if rd > 0 { return "\(rd) of \(own.count) read" }
    if let of = g.of, of > own.count {
        let nbi = khNBooksOrIssues(own)
        let isBooks = nbi == "1 Book"
            || (nbi.hasSuffix("Books") && !nbi.lowercased().contains("issue"))
        return "\(own.count) of \(of) \(isBooks ? "Books" : "Issues")"
    }
    return khNBooksOrIssues(own)
}

/// exploreSheet's kid collection: the groups nested directly
/// under group gi — following groups while their d exceeds
/// g.d, keeping d == g.d + 1 with owned books.
func khOrdKids(_ groups: [KHOrderGroup], gi: Int, ownedCounts: [Int]) -> [Int] {
    guard gi >= 0, gi < groups.count, let gd = groups[gi].d else { return [] }
    var kids: [Int] = []
    var i = gi + 1
    while i < groups.count, let d = groups[i].d, d > gd {
        if d == gd + 1 && ownedCounts[i] > 0 { kids.append(i) }
        i += 1
    }
    return kids
}

/// One kid (sub-order) as buildOrderSegments consumes it.
struct KHOrderKid: Equatable {
    var index: Int
    var title: String
    var blurb: String
    var ownedPaths: [String]   // full paths
}

/// One timeline segment (buildOrderSegments): an Event chunk
/// (paths belonging to one kid order, accumulated across the
/// whole list) or an Ongoing Run chunk (consecutive non-kid
/// paths).
struct KHOrderSegment: Equatable {
    var type: String           // "event" | "run"
    var kidIndex: Int = -1
    var title: String = ""
    var blurb: String = ""
    var paths: [String] = []
    var years: String = ""
    var year: Int = 0
    var read: Int = 0
    var total: Int = 0
    var done: Bool = false
    var primary: Bool = false  // the first segment of its kid
}

/// buildOrderSegments: group the order's owned paths into
/// event and run segments. With kids present a run segment
/// absorbs every consecutive non-kid path; without kids it
/// only continues within the same year (or the same dir under
/// 40 paths).
func khBuildOrderSegments(paths: [String],
                          kids: [KHOrderKid],
                          reads: [String: KHReadState],
                          iss: [String: KHIssueMeta],
                          yrs: [String: [String: (a: String, z: String)]]?,
                          seriesNames: [String: String]) -> [KHOrderSegment] {
    var pathKid: [String: Int] = [:]
    for kid in kids {
        for p in kid.ownedPaths where pathKid[p] == nil {
            pathKid[p] = kid.index
        }
    }
    var segs: [KHOrderSegment] = []
    var evSeg: [Int: Int] = [:]   // kid index -> segment index
    var curRunDirs: Set<String> = []
    var curRunYear = 0
    for p in paths {
        let ki = pathKid[p] ?? -1
        let yr = khCfExtractYear(p, iss: iss, yrs: yrs)
        if ki >= 0 {
            if let si = evSeg[ki] {
                segs[si].paths.append(p)
            } else {
                let kid = kids.first { $0.index == ki }
                segs.append(KHOrderSegment(type: "event", kidIndex: ki,
                                           title: kid?.title ?? "",
                                           blurb: kid?.blurb ?? "", paths: [p]))
                evSeg[ki] = segs.count - 1
            }
            curRunDirs = []
            continue
        }
        let d = khDirOf(p)
        var continued = false
        if let last = segs.last, last.type == "run" {
            let sameDir = curRunDirs.contains(d) && last.paths.count < 40
            let yearRule = kids.isEmpty ? (curRunYear == yr) : true
            if sameDir || yearRule {
                segs[segs.count - 1].paths.append(p)
                curRunDirs.insert(d)
                continued = true
            }
        }
        if !continued {
            segs.append(KHOrderSegment(type: "run", paths: [p]))
            curRunDirs = [d]
            curRunYear = yr
        }
    }
    var seenKid = Set<Int>()
    for i in segs.indices {
        var s = segs[i]
        s.years = khCfYearRange(s.paths, iss: iss, yrs: yrs)
        let fy = khCfFirstYear(s.paths, iss: iss, yrs: yrs)
        s.year = fy != 0 ? fy : (s.paths.first.map {
            khCfExtractYear($0, iss: iss, yrs: yrs)
        } ?? 0)
        s.read = s.paths.filter { reads[$0]?.done == true }.count
        s.total = s.paths.count
        s.done = s.total > 0 && s.read >= s.total
        if s.type == "event" {
            if !seenKid.contains(s.kidIndex) {
                s.primary = true
                seenKid.insert(s.kidIndex)
            }
        } else {
            let dirs = Set(s.paths.map { khDirOf($0) })
            if dirs.count == 1, let d = dirs.first {
                s.title = seriesNames[d] ?? (d as NSString).lastPathComponent
            } else {
                s.title = "Ongoing Runs & Standalone Issues"
            }
        }
        segs[i] = s
    }
    return segs
}
