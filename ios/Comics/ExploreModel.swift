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
