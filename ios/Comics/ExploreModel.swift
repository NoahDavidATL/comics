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
    var ch: [String] = []
    var ev: [String] = []
    var i: String = ""
    var src: String? = nil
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

/// Build 99, Item 5 (Noah, Dec 30): ONE chip height across
/// Explore — the tab chips and the Events sort/filter
/// pills are both exactly this tall, from this one
/// constant. (Build 98 claimed the unification but the
/// pills' capsule quietly carried +10pt of "hit area"
/// padding INSIDE the background, rendering 48pt against
/// the tabs' 38.) It is also the web .seg chip height
/// (min-height 38px). Any extra hit area lives OUTSIDE
/// the capsule.
let khExploreChipHeight: Double = 38

/// Build 99, Items 6–8 (Noah, Dec 30): the Explore tile's
/// cover box is ONE fixed height for every tile in the
/// grid — event, character, location, whatever the covers
/// inside it — and the fan's covers fill it to exactly
/// the reduced vertical padding (build 98: a 168pt box
/// with ~31pt of empty dark space above and below a
/// 3-cover fan on a phone-width tile).
let khTileBoxHeight: Double = 128
/// The box's vertical padding: the center cover never
/// gets taller than the box minus twice this.
let khTileBoxVPadding: Double = 10
/// The fan's side covers render at this fraction of the
/// center cover's height — the web's own round-8 rule
/// (.fan.f3 img:not(.mid) at 78% of the mid cover).
let khTileSideRatio: Double = 0.78

/// The fan's cover heights for a tile of the given width.
/// The center cover takes the web's TWO-cover size —
/// width (tileWidth + 20) / 2 at the 2:3 cover aspect —
/// whatever the fan's count, so a 1-, 2- and 3-cover fan
/// all stand the same height; the box cap then keeps the
/// vertical padding exact, and a final fit pass shrinks
/// the fan (never the box) if its overlapped width would
/// exceed a very narrow tile (Item L: the fan stays
/// self-contained). Side covers follow khTileSideRatio.
func khTileFanCoverHeights(tileWidth: Double)
    -> (center: Double, side: Double) {
    var center = min((tileWidth + 20) * 0.75,
                     khTileBoxHeight - 2 * khTileBoxVPadding)
    center = max(0, center)
    // Fan width at these heights: center cover + two side
    // covers, each side overlapped by 20pt.
    let fanWidth = center * (2.0 / 3.0) * (1 + 2 * khTileSideRatio) - 40
    if fanWidth > tileWidth, fanWidth > 0 {
        center *= tileWidth / fanWidth
    }
    return (center, center * khTileSideRatio)
}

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

// MARK: - Batch G: §7 event filters (EVF), §8 creator roles,
// §17 year cards — ports of home.js EVF + explore-tools.js
// buildCreators + yearsBody/yearCard.

// MARK: §7 EVF

let khEvDecades = ["2020s", "2010s", "2000s", "1990s", "Before 1990"]

/// evDecade(y): the decade bucket of an event's start year.
func khEvDecade(_ y: Int) -> String {
    y >= 2020 ? "2020s" : y >= 2010 ? "2010s" : y >= 2000 ? "2000s"
        : y >= 1990 ? "1990s" : "Before 1990"
}

/// evName: the display title — the short name when the
/// event carries one (web evName = sn || n; 161 of 281 r10
/// events have a distinct sn).
func khEvName(_ ev: KHEvent) -> String { ev.sn ?? ev.n }

/// evfSortKey: strip a leading article, lowercase.
func khEvfSortKey(_ s: String) -> String {
    var t = s.lowercased()
    for art in ["the ", "a ", "an "] where t.hasPrefix(art) {
        t = String(t.dropFirst(art.count))
        break
    }
    return t
}

/// evfList: decade (by start year) + character (any badge
/// match) filters over the visible events.
func khEvfFilter(_ events: [KHEvent], chars: [String], dec: String) -> [KHEvent] {
    events.filter { ev in
        if !dec.isEmpty && khEvDecade(ev.y.first ?? 0) != dec { return false }
        if !chars.isEmpty && !chars.contains(where: { ev.b.contains($0) }) { return false }
        return true
    }
}

/// evfSorted: 'az' by sort key; otherwise by (y[0], y[1])
/// descending for Newest, ascending for Oldest; the original
/// index breaks ties.
func khEvfSorted(_ events: [KHEvent], sort: KHEventSort) -> [KHEvent] {
    let indexed = Array(events.enumerated())
    let sorted: [(offset: Int, element: KHEvent)]
    switch sort {
    case .az:
        sorted = indexed.sorted { a, b in
            let ka = khEvfSortKey(a.element.n), kb = khEvfSortKey(b.element.n)
            if ka != kb { return ka.localizedCompare(kb) == .orderedAscending }
            return a.offset < b.offset
        }
    case .newest, .oldest:
        let d = sort == .oldest ? 1 : -1
        sorted = indexed.sorted { a, b in
            let y0a = a.element.y.first ?? 0, y0b = b.element.y.first ?? 0
            if y0a != y0b { return d * (y0a - y0b) < 0 }
            let y1a = a.element.y.last ?? 0, y1b = b.element.y.last ?? 0
            if y1a != y1b { return d * (y1a - y1b) < 0 }
            return a.offset < b.offset
        }
    }
    return sorted.map { $0.element }
}

/// Group a sorted list by decade in first-appearance order
/// (eventsGrid's non-A–Z rendering).
func khEvfGroups(_ events: [KHEvent]) -> [(decade: String, events: [KHEvent])] {
    var order: [String] = []
    var by: [String: [KHEvent]] = [:]
    for ev in events {
        let d = khEvDecade(ev.y.first ?? 0)
        if by[d] == nil { order.append(d) }
        by[d, default: []].append(ev)
    }
    return order.map { (decade: $0, events: by[$0] ?? []) }
}

let khEvfNotChar: Set<String> = ["DC", "Marvel", "Archie", "Disney", "Marvel UK"]

/// evfCharCounts: badge counts over the decade-filtered
/// events (publisher badges are not characters), selected
/// characters kept at 0, sorted count desc then name asc.
func khEvfCharCounts(_ events: [KHEvent], dec: String,
                     selected: [String]) -> [(name: String, count: Int)] {
    var m: [String: Int] = [:]
    for ev in events {
        if !dec.isEmpty && khEvDecade(ev.y.first ?? 0) != dec { continue }
        for b in ev.b where !khEvfNotChar.contains(b) {
            m[b, default: 0] += 1
        }
    }
    for c in selected where m[c] == nil { m[c] = 0 }
    return m.map { (name: $0.key, count: $0.value) }
        .sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            return a.name.localizedCompare(b.name) == .orderedAscending
        }
}

/// evfCount: the sheet's "Show N Events" — the filtered
/// events plus the More Events topics, but only unfiltered.
func khEvfCount(_ events: [KHEvent], chars: [String], dec: String,
                otherCount: Int) -> Int {
    khEvfFilter(events, chars: chars, dec: dec).count
        + (chars.isEmpty && dec.isEmpty ? otherCount : 0)
}

// MARK: §8 creator roles (explore-tools buildCreators)

/// nameKey: folded (diacritics stripped, lowercase), then
/// only [a-z0-9] kept.
func khCrNameKey(_ s: String) -> String {
    let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive],
                           locale: Locale(identifier: "en_US"))
    return folded.filter { ($0.isLetter || $0.isNumber) && $0.isASCII }
        .lowercased()
}

/// sortKey: folded name without a leading article.
func khCrSortKey(_ s: String) -> String {
    var t = s.folding(options: [.diacriticInsensitive, .caseInsensitive],
                      locale: Locale(identifier: "en_US"))
        .trimmingCharacters(in: .whitespaces)
    for art in ["the ", "a ", "an "] where t.hasPrefix(art) {
        t = String(t.dropFirst(art.count))
        break
    }
    return t
}

struct KHCreatorRole: Equatable {
    var name: String
    var wr: Int = 0
    var ar: Int = 0
    var cv: Int = 0
    var dirs: Set<String> = []

    /// buildCreators' roles: Artists when any art or cover
    /// credit, Writers when any writing credit, Creators when
    /// neither (a person can hold the first two at once).
    var roles: Set<String> {
        var out: Set<String> = []
        if ar > 0 || cv > 0 { out.insert("artists") }
        if wr > 0 { out.insert("writers") }
        if out.isEmpty { out.insert("creators") }
        return out
    }
}

/// The explore-tools creator index: per-person writing /
/// art / cover credit counts and distinct series dirs, from
/// the issues payload's credits (split like the web's split:
/// commas, &, "and"; names longer than 2 chars), keyed by
/// nameKey. Only issues in valid (full) series dirs count.
func khCreatorRoles(issues: [String: KHIssueCredits],
                    validDirs: Set<String>) -> [String: KHCreatorRole] {
    var m: [String: KHCreatorRole] = [:]
    func add(_ n: String, dir: String, kind: Int) {
        let key = khCrNameKey(n)
        if key.isEmpty { return }
        var x = m[key] ?? KHCreatorRole(name: n)
        x.dirs.insert(dir)
        if kind == 0 { x.wr += 1 } else if kind == 1 { x.ar += 1 } else { x.cv += 1 }
        m[key] = x
    }
    for (path, e) in issues {
        let dir = khDirOf(khFullPath(path))
        if !validDirs.contains(dir) { continue }
        for n in khSplitCreditNames(e.w) { add(n, dir: dir, kind: 0) }
        for n in khSplitCreditNames(e.a) { add(n, dir: dir, kind: 1) }
        for n in khSplitCreditNames(e.c) { add(n, dir: dir, kind: 2) }
    }
    return m
}

enum KHCrSort: String, Equatable { case pop, az, za
    var label: String {
        switch self {
        case .pop: return "Most Popular"
        case .az: return "A\u{2013}Z"
        case .za: return "Z\u{2013}A"
        }
    }
    var next: KHCrSort {
        switch self {
        case .pop: return .az
        case .az: return .za
        case .za: return .pop
        }
    }
}

/// buildCreators' section comparator: Most Popular = count
/// desc, then sortKey; A–Z / Z–A by sortKey (name tiebreak).
func khCrSorted(_ people: [(name: String, count: Int)],
                sort: KHCrSort) -> [(name: String, count: Int)] {
    switch sort {
    case .pop:
        return people.sorted { a, b in
            if a.count != b.count { return a.count > b.count }
            let ka = khCrSortKey(a.name), kb = khCrSortKey(b.name)
            if ka != kb { return ka.localizedCompare(kb) == .orderedAscending }
            return a.name.localizedCompare(b.name) == .orderedAscending
        }
    case .az:
        return people.sorted { a, b in
            let ka = khCrSortKey(a.name), kb = khCrSortKey(b.name)
            if ka != kb { return ka.localizedCompare(kb) == .orderedAscending }
            return a.name.localizedCompare(b.name) == .orderedAscending
        }
    case .za:
        return people.sorted { a, b in
            let ka = khCrSortKey(a.name), kb = khCrSortKey(b.name)
            if ka != kb { return ka.localizedCompare(kb) == .orderedDescending }
            return a.name.localizedCompare(b.name) == .orderedDescending
        }
    }
}

// MARK: §17 year cards (yearCard)

/// The series' latest-dated issue inside `year` (issByDir +
/// yearCard's best pick): full path + ISO date, or nil.
func khYearBestIssue(iss: [String: KHIssueMeta], dir: String,
                     year: Int) -> (path: String, date: String)? {
    var best: (path: String, date: String)? = nil
    for (key, meta) in iss {
        guard let d = meta.date, !d.isEmpty,
              d.hasPrefix(String(year)) else { continue }
        let full = khFullPath(key)
        if khDirOf(full) != dir { continue }
        if best == nil || d > best!.date { best = (full, d) }
    }
    return best
}

/// fmtDate: "Mar 5, 2020" (en-US, UTC).
func khFmtDate(_ iso: String) -> String {
    let inF = DateFormatter()
    inF.locale = Locale(identifier: "en_US_POSIX")
    inF.timeZone = TimeZone(identifier: "UTC")
    inF.dateFormat = "yyyy-MM-dd"
    guard let date = inF.date(from: String(iso.prefix(10))) else { return iso }
    let outF = DateFormatter()
    outF.locale = Locale(identifier: "en_US")
    outF.timeZone = TimeZone(identifier: "UTC")
    outF.dateFormat = "MMM d, yyyy"
    return outF.string(from: date)
}

/// countText(s) for a series lite (the yearCard fallback
/// detail when a series has no dated issue in the year).
func khYearCountText(_ s: KHSeriesLite) -> String {
    func n(_ v: Int, _ one: String, _ many: String) -> String {
        "\(v) \(v == 1 ? one : many)"
    }
    if s.m { return n(s.c, "Issue", "Issues") }
    let ni = s.ni ?? 0
    let nb = s.nb ?? (s.c - ni)
    if ni > 0 && nb > 0 {
        return n(nb, "Book", "Books") + " \u{00B7} " + n(ni, "Issue", "Issues")
    }
    return ni > 0 ? n(ni, "Issue", "Issues") : n(nb, "Book", "Books")
}

// MARK: - Character / Location / Topic pages (§10/§16, openChar / openLoc / openTopic)
//
// Pure logic ported from home.js: the FA debut table (var FA /
// FAART, home.js ~8720), seriesIssuesText, latestPath,
// charOrderFrom (the merged reading-order merge), the curated
// order engine (curatedOrderDef / coResolve / coOwnedPaths),
// buildCharTimelineData / buildKidTimelineData /
// cfEventsForApps, and the location event resolution
// (locEvents / locEvKey).

struct KHDebut: Equatable {
    var name: String
    var title: String
    var year: Int
    var keys: [String]
    var num: Int
    var art: String?
}

/// The web's FA table, transcribed verbatim from home.js
/// (generated from source, not retyped).
let khDebuts: [KHDebut] = [
    KHDebut(name: "Spider-Man", title: "Amazing Fantasy #15", year: 1962, keys: ["amazingfantasy"], num: 15, art: "spider-man"),
    KHDebut(name: "Fantastic Four", title: "The Fantastic Four #1", year: 1961, keys: ["fantasticfour"], num: 1, art: "fantastic-four"),
    KHDebut(name: "Hulk", title: "The Incredible Hulk #1", year: 1962, keys: ["incrediblehulk"], num: 1, art: "hulk"),
    KHDebut(name: "Thor", title: "Journey into Mystery #83", year: 1962, keys: ["journeyintomystery"], num: 83, art: "thor"),
    KHDebut(name: "Ant-Man (Hank Pym)", title: "Tales to Astonish #27", year: 1962, keys: ["talestoastonish"], num: 27, art: nil),
    KHDebut(name: "Iron Man", title: "Tales of Suspense #39", year: 1962, keys: ["talesofsuspense"], num: 39, art: "iron-man"),
    KHDebut(name: "Doctor Doom", title: "The Fantastic Four #5", year: 1962, keys: ["fantasticfour"], num: 5, art: nil),
    KHDebut(name: "Doctor Strange", title: "Strange Tales #110", year: 1963, keys: ["strangetales"], num: 110, art: nil),
    KHDebut(name: "X-Men", title: "The X-Men #1", year: 1963, keys: ["xmen", "uncannyxmen"], num: 1, art: "x-men"),
    KHDebut(name: "Avengers", title: "The Avengers #1", year: 1963, keys: ["avengers"], num: 1, art: "avengers"),
    KHDebut(name: "Scarlet Witch", title: "The X-Men #4", year: 1964, keys: ["xmen", "uncannyxmen"], num: 4, art: nil),
    KHDebut(name: "Daredevil", title: "Daredevil #1", year: 1964, keys: ["daredevil"], num: 1, art: "daredevil"),
    KHDebut(name: "Black Widow", title: "Tales of Suspense #52", year: 1964, keys: ["talesofsuspense"], num: 52, art: "black-widow"),
    KHDebut(name: "Hawkeye", title: "Tales of Suspense #57", year: 1964, keys: ["talesofsuspense"], num: 57, art: nil),
    KHDebut(name: "Kraven the Hunter", title: "The Amazing Spider-Man #15", year: 1964, keys: ["amazingspiderman"], num: 15, art: nil),
    KHDebut(name: "Silver Surfer", title: "The Fantastic Four #48", year: 1966, keys: ["fantasticfour"], num: 48, art: "silver-surfer"),
    KHDebut(name: "Black Panther", title: "Fantastic Four #52", year: 1966, keys: ["fantasticfour"], num: 52, art: "black-panther"),
    KHDebut(name: "Captain Marvel", title: "Marvel Super-Heroes #13", year: 1968, keys: ["marvelsuperheroes"], num: 13, art: "captain-marvel"),
    KHDebut(name: "Vision", title: "Avengers #57", year: 1968, keys: ["avengers"], num: 57, art: "vision"),
    KHDebut(name: "Luke Cage", title: "Luke Cage, Hero for Hire #1", year: 1972, keys: ["lukecageheroforhire", "heroforhire"], num: 1, art: "luke-cage"),
    KHDebut(name: "Ghost Rider", title: "Marvel Spotlight #5", year: 1972, keys: ["marvelspotlight"], num: 5, art: nil),
    KHDebut(name: "Thanos", title: "The Invincible Iron Man #55", year: 1973, keys: ["ironman", "invincibleironman"], num: 55, art: nil),
    KHDebut(name: "Punisher", title: "The Amazing Spider-Man #129", year: 1974, keys: ["amazingspiderman"], num: 129, art: "punisher"),
    KHDebut(name: "Wolverine", title: "The Incredible Hulk #181", year: 1974, keys: ["incrediblehulk"], num: 181, art: "wolverine"),
    KHDebut(name: "Storm", title: "Giant-Size X-Men #1", year: 1975, keys: ["giantsizexmen"], num: 1, art: "storm"),
    KHDebut(name: "Moon Knight", title: "Werewolf by Night #32", year: 1975, keys: ["werewolfbynight"], num: 32, art: nil),
    KHDebut(name: "Rocket Raccoon", title: "Marvel Preview #7", year: 1976, keys: ["marvelpreview"], num: 7, art: nil),
    KHDebut(name: "Black Cat", title: "The Amazing Spider-Man #194", year: 1979, keys: ["amazingspiderman"], num: 194, art: nil),
    KHDebut(name: "Venom", title: "The Amazing Spider-Man #300", year: 1988, keys: ["amazingspiderman"], num: 300, art: nil),
    KHDebut(name: "Deadpool", title: "The New Mutants #98", year: 1991, keys: ["newmutants"], num: 98, art: nil),
    KHDebut(name: "Carnage", title: "The Amazing Spider-Man #361", year: 1992, keys: ["amazingspiderman"], num: 361, art: nil),
    KHDebut(name: "Miles Morales", title: "Ultimate Fallout #4", year: 2011, keys: ["ultimatefallout"], num: 4, art: nil),
    KHDebut(name: "Ms. Marvel (Kamala Khan)", title: "All-New Marvel Now! Point One #1", year: 2014, keys: ["allnewmarvelnowpointone"], num: 1, art: nil),
    KHDebut(name: "Human Torch (Jim Hammond)", title: "Marvel Comics #1", year: 1939, keys: ["marvelcomics"], num: 1, art: nil),
    KHDebut(name: "Captain America", title: "Captain America Comics #1", year: 1941, keys: ["captainamericacomics"], num: 1, art: "captain-america"),
    KHDebut(name: "Loki", title: "Journey into Mystery #85", year: 1962, keys: ["journeyintomystery"], num: 85, art: nil),
    KHDebut(name: "Groot", title: "Tales to Astonish #13", year: 1960, keys: ["talestoastonish"], num: 13, art: nil),
    KHDebut(name: "Wasp", title: "Tales to Astonish #44", year: 1963, keys: ["talestoastonish"], num: 44, art: nil),
    KHDebut(name: "Kang the Conqueror", title: "The Avengers #8", year: 1964, keys: ["avengers"], num: 8, art: nil),
    KHDebut(name: "Ultron", title: "The Avengers #54", year: 1968, keys: ["avengers"], num: 54, art: nil),
    KHDebut(name: "Falcon", title: "Captain America #117", year: 1969, keys: ["captainamerica"], num: 117, art: nil),
    KHDebut(name: "Blade", title: "The Tomb of Dracula #10", year: 1973, keys: ["tombofdracula"], num: 10, art: nil),
    KHDebut(name: "Phoenix (Jean Grey)", title: "The X-Men #101", year: 1976, keys: ["xmen", "uncannyxmen"], num: 101, art: nil),
    KHDebut(name: "Star-Lord", title: "Marvel Preview #4", year: 1976, keys: ["marvelpreview"], num: 4, art: nil),
    KHDebut(name: "Nova (Richard Rider)", title: "Nova #1", year: 1976, keys: ["nova"], num: 1, art: "nova-richard-rider"),
    KHDebut(name: "Elektra", title: "Daredevil #168", year: 1981, keys: ["daredevil"], num: 168, art: "elektra"),
    KHDebut(name: "Kitty Pryde", title: "The X-Men #129", year: 1980, keys: ["xmen", "uncannyxmen"], num: 129, art: nil),
    KHDebut(name: "Apocalypse", title: "X-Factor #5", year: 1986, keys: ["xfactor"], num: 5, art: nil),
    KHDebut(name: "Cable", title: "The New Mutants #87", year: 1990, keys: ["newmutants"], num: 87, art: nil),
    KHDebut(name: "Gambit", title: "Uncanny X-Men #266", year: 1990, keys: ["uncannyxmen"], num: 266, art: nil),
]

func khDebutFor(_ name: String) -> KHDebut? {
    khDebuts.first { $0.name == name }
}

/// titleKey (home.js): lowercase, (year) groups removed, a
/// leading "the" removed, non [a-z0-9#] stripped.
func khTitleKey(_ x: String) -> String {
    var s = x.lowercased()
    s = s.replacingOccurrences(of: "\\((?:19|20)\\d\\d[^)]*\\)",
                               with: "", options: .regularExpression)
    if s.hasPrefix("the ") { s = String(s.dropFirst(4)) }
    return s.filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "#" }
}

/// resolveSpec's book match: `#0*n` not followed by a digit or
/// '.' (the exact variant also excludes '-').
func khIssReMatch(_ text: String, num: Int, exact: Bool) -> Bool {
    let pat = "#0*\(num)" + (exact ? "(?![0-9.\\-])" : "(?![0-9.])")
    return text.range(of: pat, options: .regularExpression) != nil
}

/// faResolve + specSeries: candidate series are Marvel series
/// whose titleKey is one of the debut's keys and whose year is
/// not after the debut year, newest first; the first candidate
/// with a book matching the exact issue regex (against the book
/// name) or the loose one (against title or path) wins.
func khResolveDebut(_ debut: KHDebut,
                    series: [(dir: String, name: String, year: Int,
                              books: [String])]) -> String? {
    let cands = series.filter {
        debut.keys.contains(khTitleKey($0.name))
            && ($0.year == 0 || $0.year <= debut.year)
    }.sorted { $0.year > $1.year }
    for c in cands {
        if let hit = c.books.first(where: {
            khIssReMatch(khBookName($0), num: debut.num, exact: true)
        }) { return hit }
        if let hit = c.books.first(where: {
            khIssReMatch($0, num: debut.num, exact: false)
        }) { return hit }
    }
    return nil
}

/// seriesIssuesText: "N Series · M Issues · K Books" (the
/// Books segment only when nonzero; singular forms at 1).
func khSeriesIssuesText(_ m: [KHSeriesLite]) -> String {
    var ni = 0, nb = 0
    for s in m {
        let i = s.ni ?? s.c
        ni += i
        nb += s.nb ?? max(0, s.c - i)
    }
    func fmt(_ n: Int) -> String {
        n.formatted(.number.grouping(.automatic))
    }
    var out = "\(fmt(m.count)) Series \u{00B7} \(fmt(ni)) "
        + (ni == 1 ? "Issue" : "Issues")
    if nb > 0 {
        out += " \u{00B7} \(fmt(nb)) " + (nb == 1 ? "Book" : "Books")
    }
    return out
}

/// latestPath: the series with the newest years-index latest
/// entry wins; otherwise the newest-year series' first book.
func khLatestPath(_ m: [KHSeriesLite],
                  yrsLatest: [String: (date: String, path: String)],
                  yearOf: (KHSeriesLite) -> Int) -> String? {
    var best: (date: String, path: String)? = nil
    for s in m {
        if let l = yrsLatest[s.d], best == nil || l.date > best!.date {
            best = l
        }
    }
    if let best { return best.path }
    return m.sorted { yearOf($0) < yearOf($1) }.last?.f
}

/// coBookKey: the curated engine's dedupe key for a path.
func khCoBookKey(_ p: String) -> String {
    var base = (p as NSString).lastPathComponent.lowercased()
    base = base.replacingOccurrences(of: "\u{2026}", with: "...")
    base = base.replacingOccurrences(of: "&", with: " and ")
    return base.filter {
        ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9")
            || $0 == "#" || $0 == "."
    }
}

/// charOrderFrom: the character page's merged reading order.
/// Base = the order group's owned paths; each matched series'
/// books that are not already present (by path or book key)
/// form an "add" block, sorted naturally, and blocks are
/// inserted in release-date order — backing off so an event's
/// books are never split and a same-series run is not divided.
func khCharOrderFrom(base: [String],
                     adds: [(rel: String, year: Int, name: String,
                            books: [String])],
                     evOf: [String: Int],
                     itemRel: (String) -> String) -> [String] {
    var have = Set<String>()
    var haveK = Set<String>()
    for p in base { have.insert(p); haveK.insert("k:" + khCoBookKey(p)) }
    var blocks: [(rel: String, year: Int, name: String, books: [String])] = []
    for a in adds {
        var bs = a.books.filter { !have.contains($0) && !haveK.contains("k:" + khCoBookKey($0)) }
        bs = Array(Set(bs)).sorted { khNatCmp($0, $1) }
        for p in bs { have.insert(p); haveK.insert("k:" + khCoBookKey(p)) }
        if !bs.isEmpty {
            blocks.append((rel: a.rel, year: a.year, name: a.name, books: bs))
        }
    }
    blocks.sort {
        if $0.rel != $1.rel { return $0.rel < $1.rel }
        if $0.year != $1.year { return $0.year < $1.year }
        return khNatCmp($0.name, $1.name)
    }
    var out = base
    for a in blocks {
        var at = out.count
        for i in out.indices where itemRel(out[i]) > a.rel { at = i; break }
        if at > 0 && at < out.count {
            if let evk = evOf[out[at]], evOf[out[at - 1]] == evk {
                while at > 0 && evOf[out[at - 1]] == evk { at -= 1 }
            }
            let d = khDirOf(out[at])
            while at > 0 && khDirOf(out[at - 1]) == d
                    && itemRel(out[at - 1]) > a.rel { at -= 1 }
        }
        out.insert(contentsOf: a.books, at: at)
    }
    return out
}

// MARK: Curated orders (R9.CO / R9.XO)

struct KHCuratedItem: Equatable {
    var rel: String
    var tie: Int = 0
    var lab: String = ""
}

struct KHCuratedRule: Equatable {
    var xo: String? = nil
    var file: String? = nil
    var ord: String? = nil
    var dir: String? = nil
    var rx: String? = nil
    var nums: (Int, Int)? = nil
    var fexcl: String? = nil
    var fmatch: String? = nil
    var forder: Bool = false
    var excl: String? = nil
    var tie: Int = 0
    var lab: String = ""

    static func == (a: KHCuratedRule, b: KHCuratedRule) -> Bool {
        a.xo == b.xo && a.file == b.file && a.ord == b.ord
            && a.dir == b.dir && a.rx == b.rx
            && a.nums?.0 == b.nums?.0 && a.nums?.1 == b.nums?.1
            && a.fexcl == b.fexcl && a.fmatch == b.fmatch
            && a.forder == b.forder && a.excl == b.excl
            && a.tie == b.tie && a.lab == b.lab
    }
}

struct KHCuratedArc: Equatable {
    var n: String = ""
    var items: [KHCuratedItem] = []
    var rules: [KHCuratedRule] = []
}

struct KHCuratedChapter: Equatable {
    var id: String
    var k: String = ""
    var t: String = ""
    var y: String = ""
    var b: String = ""
    var track: String = "main"
    var arcs: [KHCuratedArc] = []
}

struct KHCuratedDef: Equatable {
    var ch: [KHCuratedChapter] = []
    var src: String? = nil
    var start: String? = nil
    var startLabel: String? = nil
}

struct KHCoRow: Equatable {
    var chId: String
    var arc: String
    var path: String
    var tie: Int
    var lab: String
    var n: Int
}

struct KHCoChapter: Equatable {
    var id: String
    var k: String
    var t: String
    var y: String
    var b: String
    var track: String
    var items: [KHCoRow]
    var read: Int
    var done: Bool
    var cover: String?
    var paths: [String] { items.map { $0.path } }
}

/// coIssNum: the first # number in a file name.
func khCoIssNum(_ p: String) -> Double? {
    let base = (p as NSString).lastPathComponent
    guard let r = base.range(of: "#\\s*(\\d+(?:\\.\\d+)?)",
                             options: .regularExpression) else { return nil }
    return Double(base[r].dropFirst().trimmingCharacters(in: .whitespaces))
}

/// coResolve: expand a curated definition into chapters of
/// owned rows. `owned` works on REL paths; dirFiles returns a
/// directory's REL file paths; ordPaths returns an order
/// group's owned FULL paths; rxDirs returns REL series dirs
/// matching a regex. Dedupe is by full path and by book key,
/// and — as on web — a side-story row consumes its dedupe keys
/// even when side stories are hidden.
func khCoResolve(_ def: KHCuratedDef?,
                 xo: [String: KHCuratedChapter],
                 incSide: Bool,
                 owned: (String) -> Bool,
                 dirFiles: (String) -> [String],
                 ordPaths: (String) -> [String],
                 rxDirs: (String) -> [String],
                 isDone: (String) -> Bool) -> (chs: [KHCoChapter], items: [KHCoRow]) {
    guard let def else { return ([], []) }
    var seen = Set<String>(), seenK = Set<String>()
    var chs: [KHCoChapter] = []
    var items: [KHCoRow] = []
    var step = 0
    for c in def.ch {
        var chItems: [KHCoRow] = []
        func push(rel: String, tie: Int, lab: String, arc: String) {
            guard owned(rel) else { return }
            let fp = khFullPath(rel)
            let k = khCoBookKey(rel)
            if seen.contains(fp) || seenK.contains(k) { return }
            seen.insert(fp); seenK.insert(k)
            if tie != 0 && !incSide { return }
            step += 1
            let row = KHCoRow(chId: c.id, arc: arc, path: fp,
                              tie: tie, lab: lab, n: step)
            chItems.append(row); items.append(row)
        }
        for a in c.arcs {
            if !a.items.isEmpty && a.rules.isEmpty {
                for it in a.items {
                    push(rel: it.rel, tie: it.tie, lab: it.lab, arc: a.n)
                }
            } else {
                for r in a.rules {
                    var got: [(rel: String, tie: Int, lab: String, arc: String)] = []
                    if let xid = r.xo, let xc = xo[xid] {
                        for xa in xc.arcs {
                            for it in xa.items {
                                if owned(it.rel) {
                                    got.append((rel: it.rel,
                                                tie: it.tie != 0 ? it.tie : r.tie,
                                                lab: it.lab, arc: xa.n.isEmpty ? a.n : xa.n))
                                }
                            }
                        }
                    } else if let f = r.file {
                        if owned(f) {
                            got.append((rel: f, tie: r.tie, lab: r.lab, arc: a.n))
                        }
                    } else if let ordName = r.ord {
                        let exRe = r.excl
                        for op in ordPaths(ordName) {
                            let rel = op.hasPrefix(khComicsRoot)
                                ? String(op.dropFirst(khComicsRoot.count)) : op
                            if let exRe, rel.range(of: exRe, options: [.regularExpression, .caseInsensitive]) != nil { continue }
                            got.append((rel: rel, tie: r.tie, lab: "", arc: a.n))
                        }
                    } else if let d = r.dir {
                        var fs = dirFiles(d)
                        if let nums = r.nums {
                            fs = fs.filter {
                                guard let n = khCoIssNum($0) else { return false }
                                let f = n.rounded(.down)
                                return f >= Double(nums.0) && f <= Double(nums.1)
                            }
                        }
                        if let fx = r.fexcl {
                            fs = fs.filter {
                                ($0 as NSString).lastPathComponent.range(
                                    of: fx, options: [.regularExpression, .caseInsensitive]) == nil
                            }
                        }
                        if let fm = r.fmatch {
                            fs = fs.filter {
                                ($0 as NSString).lastPathComponent.range(
                                    of: fm, options: [.regularExpression, .caseInsensitive]) != nil
                            }
                            if r.forder {
                                let alts = fm.components(separatedBy: "|")
                                fs.sort { x, y in
                                    let fx = (x as NSString).lastPathComponent
                                    let fy = (y as NSString).lastPathComponent
                                    let ix = alts.firstIndex {
                                        fx.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil
                                    } ?? -1
                                    let iy = alts.firstIndex {
                                        fy.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil
                                    } ?? -1
                                    return ix != iy ? ix < iy : khNatCmp(x, y)
                                }
                            } else {
                                fs.sort { khNatCmp($0, $1) }
                            }
                        } else {
                            fs.sort { khNatCmp($0, $1) }
                        }
                        for rp in fs {
                            got.append((rel: rp, tie: r.tie, lab: r.lab, arc: a.n))
                        }
                    } else if let rx = r.rx {
                        for rd in rxDirs(rx).sorted(by: khNatCmp) {
                            for rp in dirFiles(rd).sorted(by: khNatCmp) {
                                got.append((rel: rp, tie: r.tie, lab: "", arc: a.n))
                            }
                        }
                    }
                    for g in got {
                        push(rel: g.rel, tie: g.tie, lab: g.lab, arc: g.arc)
                    }
                }
            }
        }
        if chItems.isEmpty { continue }
        let paths = chItems.map { $0.path }
        let rd = paths.filter { isDone($0) }.count
        chs.append(KHCoChapter(
            id: c.id, k: c.k, t: c.t,
            y: c.y.isEmpty ? khCfYearRange(paths, iss: [:], yrs: nil) : c.y,
            b: c.b, track: c.track, items: chItems, read: rd,
            done: rd >= paths.count, cover: paths.first))
    }
    return (chs, items)
}

/// coCta: the curated sheet's primary action — the def's start
/// book when set, else the first unfinished row (or the first
/// row, labelled Read Again, when all are done).
func khCoCta(_ def: KHCuratedDef?, items: [KHCoRow],
             isDone: (String) -> Bool)
    -> (path: String, label: String)? {
    guard !items.isEmpty else { return nil }
    if let start = def?.start, !start.isEmpty {
        let p = khFullPath(start)
        return (p, def?.startLabel ?? "")
    }
    if let next = items.first(where: { !isDone($0.path) }) {
        let started = items.contains { isDone($0.path) }
        return (next.path, (started ? "Continue Reading: " : "Start Reading: ")
                + khBookName(next.path))
    }
    return (items[0].path, "Read Again")
}

// MARK: Character events timeline

struct KHCharTlPart: Equatable {
    var n: Int
    var name: String
    var role: String
    var year: Int
    var path: String
    var read: Bool
    var next: Bool
}

struct KHCharTlItem: Equatable {
    var id: String
    var kid: Int? = nil
    var title: String
    var years: String
    var year: Int
    var era: String
    var hook: String
    var cover: String?
    var total: Int
    var read: Int
    var done: Bool
    var nextPath: String?
    var nextName: String
    var parts: [KHCharTlPart]
}

/// buildCharTimelineData: events sorted chronologically, each
/// with its owned parts in order (role/year from the part
/// record), progress, and next-unread pointer.
func khBuildCharTimelineData(
    _ evs: [KHEvent],
    state: (KHEvent) -> (paths: [String?], own: [String]),
    isDone: (String) -> Bool,
    leadCover: (KHEvent) -> String?) -> [KHCharTlItem] {
    let ordered = evs.sorted { a, b in
        let a1 = a.y.count > 1 ? a.y[1] : a.y[0]
        let b1 = b.y.count > 1 ? b.y[1] : b.y[0]
        if a.y[0] != b.y[0] { return a.y[0] < b.y[0] }
        if a1 != b1 { return a1 < b1 }
        return (a.sn ?? a.n).localizedStandardCompare(b.sn ?? b.n) == .orderedAscending
    }
    return ordered.map { ev in
        let st = state(ev)
        let own = st.own
        let rd = own.filter { isDone($0) }.count
        let nextPath = own.first { !isDone($0) } ?? own.first
        var parts: [KHCharTlPart] = []
        for (i, it) in ev.o.enumerated() {
            guard i < st.paths.count, let p = st.paths[i] else { continue }
            parts.append(KHCharTlPart(
                n: parts.count + 1, name: khBookName(p),
                role: it.kind == "c" ? "Core" : "Tie-In",
                year: it.year > 0 ? it.year : ev.y[0], path: p,
                read: isDone(p), next: p == nextPath))
        }
        return KHCharTlItem(
            id: ev.id, title: ev.sn ?? ev.n,
            years: khEvYearRangeText(ev.y), year: ev.y[0],
            era: khEvDecade(ev.y[0]), hook: ev.h,
            cover: leadCover(ev), total: own.count, read: rd,
            done: !own.isEmpty && rd >= own.count,
            nextPath: nextPath,
            nextName: nextPath.map { khBookName($0) } ?? (ev.sn ?? ev.n),
            parts: parts)
    }
}

/// buildKidTimelineData: the same card shape for reading-order
/// child groups (all parts Core).
func khBuildKidTimelineData(
    _ kids: [(index: Int, group: KHOrderGroup, own: [String])],
    isDone: (String) -> Bool,
    extractYear: @escaping (String) -> Int,
    yearRange: ([String]) -> String) -> [KHCharTlItem] {
    kids.map { ki in
        let own = ki.own
        let rd = own.filter { isDone($0) }.count
        let nextPath = own.first { !isDone($0) } ?? own.first
        let yr = own.lazy.map { extractYear($0) }.first { $0 > 0 } ?? 0
        return KHCharTlItem(
            id: "ord-\(ki.index)", kid: ki.index, title: ki.group.n,
            years: yearRange(own), year: yr, era: khEvDecade(yr),
            hook: ki.group.b ?? "", cover: own.first,
            total: own.count, read: rd,
            done: !own.isEmpty && rd >= own.count,
            nextPath: nextPath,
            nextName: nextPath.map { khBookName($0) } ?? ki.group.n,
            parts: own.enumerated().map { i, p in
                KHCharTlPart(n: i + 1, name: khBookName(p), role: "Core",
                             year: extractYear(p) > 0 ? extractYear(p) : yr,
                             path: p, read: isDone(p), next: p == nextPath)
            })
    }.sorted {
        if $0.year != $1.year { return $0.year < $1.year }
        return $0.title.localizedStandardCompare($1.title) == .orderedAscending
    }
}

/// cfIssueKey / cfSameIssue: same series + same issue number,
/// across volumes.
func khCfIssueKey(_ p: String) -> (series: String, num: String) {
    let n = khBookName(p)
    var num = ""
    if let r = n.range(of: "#\\s*(\\d+(?:\\.\\d+)?)",
                       options: .regularExpression) {
        let raw = n[r].dropFirst().trimmingCharacters(in: .whitespaces)
        if let d = Double(raw) { num = String(d) }
    }
    let head = n.components(separatedBy: "#").first ?? n
    return (khTitleKey(head), num)
}

func khCfSameIssue(_ a: String?, _ b: String?) -> Bool {
    guard let a, let b else { return false }
    if a == b { return true }
    let ka = khCfIssueKey(a), kb = khCfIssueKey(b)
    return !ka.num.isEmpty && ka.num == kb.num
        && !ka.series.isEmpty && ka.series == kb.series
}

/// cfMatchesFirstAppearance: the path is the character's debut
/// issue (by resolved book, or by series key / title + number).
func khCfMatchesFirstAppearance(_ f: KHDebut, _ p: String,
                                resolved: String?) -> Bool {
    if let resolved, khCfSameIssue(resolved, p) { return true }
    let k = khCfIssueKey(p)
    if k.num.isEmpty || k.num != String(Double(f.num)) { return false }
    let faSeries = khTitleKey(f.title.components(separatedBy: "#").first ?? f.title)
    return k.series == faSeries || f.keys.contains(k.series)
}

/// cfEventsForApps: drop a 1-issue event from the appearances
/// Cover Flow when its only issue is already the pinned First
/// Appearance or Latest Appearance (the Events tab keeps it).
func khCfEventsForApps(_ items: [KHCharTlItem], debut: KHDebut?,
                       debutResolved: String?, latest: String?)
    -> [KHCharTlItem] {
    items.filter { it in
        let paths = it.parts.map { $0.path }
        if it.total != 1 || paths.count != 1 { return true }
        let p = paths[0]
        if let latest, khCfSameIssue(latest, p) { return false }
        if let debut, khCfMatchesFirstAppearance(debut, p, resolved: debutResolved) { return false }
        return true
    }
}

// MARK: Location events

/// The event year-range label ("2010" / "2010–2012").
func khEvYearRangeText(_ y: [Int]) -> String {
    guard let first = y.first else { return "" }
    if y.count > 1 && y[1] != first { return "\(first)\u{2013}\(y[1])" }
    return "\(first)"
}

/// locEvKey: lowercase, non-alphanumeric runs to one space.
func khLocEvKey(_ s: String) -> String {
    var out = ""
    var lastSpace = true
    for ch in s.lowercased() {
        if ch.isLetter || ch.isNumber {
            out.append(ch); lastSpace = false
        } else if !lastSpace {
            out.append(" "); lastSpace = true
        }
    }
    return out.trimmingCharacters(in: .whitespaces)
}

/// evMatchesRx (share default 4): the event name matches, or
/// at least 3 part labels match and they make up at least a
/// quarter of the parts. (The web's publisher-strict variant
/// applies when the pattern carries a publisher prefix; the
/// character patterns are name patterns, matched here as-is.)
func khEvMatchesRx(_ ev: KHEvent, rx: String, share: Int = 4) -> Bool {
    guard let re = try? NSRegularExpression(pattern: rx, options: [.caseInsensitive]) else {
        return false
    }
    func test(_ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    if test(ev.n) { return true }
    let hit = ev.o.filter { test($0.label) }.count
    return hit >= 3 && hit * share >= ev.o.count
}

/// evsForChar: events matching the character pattern (or, when
/// none match, events badged with the character), most-owned
/// first, capped at the limit.
func khEvsForChar(_ events: [KHEvent], name: String, rx: String,
                  limit: Int = 30,
                  ownCount: (KHEvent) -> Int) -> [KHEvent] {
    // Queen in Black belongs to Venom. Spider-Man's broad series pattern
    // includes Venom titles, but none of the event's core issues are Spider-Man.
    func characterMatches(_ ev: KHEvent) -> Bool? {
        if ev.id == "queen-in-black" && (name == "Venom" || name == "Spider-Man") {
            return name == "Venom"
        }
        return nil
    }
    let others = events.filter { characterMatches($0) == nil }
    var list = others.filter { khEvMatchesRx($0, rx: rx) }
    if list.isEmpty {
        list = others.filter { $0.b.contains(name) }
    }
    list.append(contentsOf: events.filter { characterMatches($0) == true })
    return list.sorted { ownCount($0) > ownCount($1) }.prefix(limit).map { $0 }
}

// MARK: - Explore global search (§13, KH_GS.query / explore-tools)
//
// The grouping rules live in the engine (SearchMatcher); what
// lives here is the pure ranking/ titling the results use.

/// The KH_GS groups in web order.
let khGsGroups: [(id: String, label: String)] = [
    ("chars", "Characters"), ("teams", "Teams"), ("events", "Events"),
    ("series", "Series"), ("orders", "Reading Orders"),
    ("creators", "Creators"), ("locs", "Locations"),
    ("pubs", "Publishers"), ("years", "Years"),
]

/// normQ for ranking: lowercase, non-alphanumeric runs become
/// one space, trimmed.
func khGsNorm(_ s: String) -> String {
    var out = ""
    var lastSpace = true
    for ch in s.lowercased() {
        if ch.isLetter || ch.isNumber {
            out.append(ch); lastSpace = false
        } else if !lastSpace {
            out.append(" "); lastSpace = true
        }
    }
    return out.trimmingCharacters(in: .whitespaces)
}

/// gsRank: exact 0, prefix 1, word-boundary contains 2, else 3.
func khGsRank(_ name: String, _ qn: String) -> Int {
    let n = khGsNorm(name)
    if n == qn { return 0 }
    if n.hasPrefix(qn) { return 1 }
    if (" " + n + " ").contains(" " + qn) { return 2 }
    return 3
}

/// gsTitle: capitalize the count unit after a number
/// ("12 issues" -> "12 Issues").
func khGsTitle(_ s: String) -> String {
    guard let re = try? NSRegularExpression(
        pattern: "(\\d[\\d,]*) (issues?|books?|series|covers?)\\b",
        options: [.caseInsensitive]) else { return s }
    let ns = s as NSString
    var out = ""
    var cursor = 0
    for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
        out += ns.substring(with: NSRange(location: cursor,
                                          length: m.range.location - cursor))
        let num = ns.substring(with: m.range(at: 1))
        let word = ns.substring(with: m.range(at: 2))
        out += num + " " + word.prefix(1).uppercased() + word.dropFirst().lowercased()
        cursor = m.range.location + m.range.length
    }
    out += ns.substring(from: cursor)
    return out
}

/// gsFanPaths: the first cover-bearing path per distinct
/// series directory, at most 3 (coverOf returns nil for a
/// path with no cover).
func khGsFanPaths(_ paths: [String], coverOf: (String) -> String?) -> [String] {
    var seen = Set<String>(), out: [String] = []
    for p in paths {
        if out.count >= 3 { break }
        let d = khDirOf(p)
        if seen.contains(d) { continue }
        if let c = coverOf(p) { seen.insert(d); out.append(c) }
    }
    return out
}

/// The group order for the results: the active tab's group(s)
/// first (the Characters tab leads with Characters + Teams),
/// then the rest in web order.
func khGsGroupOrder(activeTab: String) -> [String] {
    let first: [String]
    switch activeTab {
    case "Characters": first = ["chars", "teams"]
    case "Events": first = ["events"]
    case "Locations": first = ["locs"]
    case "Creators": first = ["creators"]
    case "Reading Orders": first = ["orders"]
    case "Years": first = ["years"]
    default: first = []
    }
    return first + khGsGroups.map { $0.id }.filter { !first.contains($0) }
}

// MARK: - Dec 30 fix batch (Noah's device notes)

/// The Explore Characters tile order — the web's exact rule
/// (home.js paintExplore chars branch): each character's
/// matched-series count times its ratings charFactor, highest
/// first; ties keep the KD.chars order (the web's sort is
/// stable and KD.chars is popularity-ordered). Characters
/// with no matched series are dropped, as on the web.
/// Extracted as a pure function so the view has exactly one
/// ordering implementation and it is pinned by tests with the
/// real library counts (item 6).
func khCharTileOrder(_ entries: [(name: String, count: Int)],
                     factor: (String) -> Double) -> [String] {
    entries.enumerated()
        .filter { $0.element.count > 0 }
        .sorted { a, b in
            let sa = Double(a.element.count) * factor(a.element.name)
            let sb = Double(b.element.count) * factor(b.element.name)
            if sa != sb { return sa > sb }
            return a.offset < b.offset
        }
        .map { $0.element.name }
}

/// A year rendered as text: ALWAYS the plain digits ("1992"),
/// never locale-grouped ("1,992"). SwiftUI's Text with a
/// string interpolation formats interpolated integers through
/// LocalizedStringKey, which groups thousands — every year
/// label must be built as a plain Swift String first (this
/// helper) and handed to Text as a value (item 23).
func khYearText(_ year: Int) -> String {
    String(year)
}

/// "Title (Year)" for a debut tile, built as a plain string
/// so the year is never grouped (item 23).
func khDebutLabel(title: String, year: Int) -> String {
    year > 0 ? "\(title) (\(khYearText(year)))" : title
}

// MARK: - Item M: one-pass books-by-dir (the crash fix)
//
// khQuickBooks(dir:issKeys:lite:) filters the WHOLE iss
// key list for every series it is asked about — O(series ×
// keys). The character page asked it for every Marvel
// series (debut resolution) plus every matched series, on
// every body render: ~74M string operations per pass for
// Spider-Man, re-run on every store publish — the main
// thread never yielded and the watchdog killed the app.
// Grouping the keys by their parent dir ONCE makes every
// later lookup O(1).

/// Group relative iss keys by their immediate parent dir,
/// each group sorted exactly as khQuickBooks sorts.
func khBooksByDir(_ issKeys: [String]) -> [String: [String]] {
    var map: [String: [String]] = [:]
    for k in issKeys {
        guard let slash = k.lastIndex(of: "/") else { continue }
        map[String(k[..<slash]), default: []].append(k)
    }
    for (d, v) in map { map[d] = v.sorted(by: khNatCmp) }
    return map
}

/// khQuickBooks over a precomputed khBooksByDir map —
/// identical results to the scanning version (same filter,
/// same sort, same one-shot fallback).
func khQuickBooks(dir: String, booksByDir: [String: [String]],
                  lite: KHSeriesLite?) -> [String]? {
    let rel = dir.hasPrefix(khComicsRoot)
        ? String(dir.dropFirst(khComicsRoot.count)) : dir
    if let files = booksByDir[rel], !files.isEmpty {
        return khSortSeriesBooks(files.map {
            dir + "/" + ($0 as NSString).lastPathComponent
        })
    }
    if let lite, lite.c == 1, let f = lite.f {
        return [f]
    }
    return nil
}

/// The web's curatedHeroForGroup / ordKey: a reading-order group
/// named for a curated hero maps to that hero.
func khCuratedHeroForGroup(_ name: String, heroes: [String]) -> String? {
    func key(_ n: String) -> String {
        let lowered = n.lowercased().replacingOccurrences(of: "\u{2026}", with: "...")
        return String(lowered.filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }
    let k = key(name)
    guard !k.isEmpty else { return nil }
    let kt = k.hasPrefix("the") ? String(k.dropFirst(3)) : k
    return heroes.sorted().first { let hk = key($0); return hk == k || (!kt.isEmpty && (hk.hasPrefix("the") ? String(hk.dropFirst(3)) : hk) == kt) }
}

