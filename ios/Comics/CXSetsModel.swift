import Foundation

// MARK: - Connecting-cover sets (CX_SETS) model
//
// Pure logic for the curated connecting-cover sets behind the
// artist pages, Foundation-only for the test bundle. The data is
// NOT re-typed here: it ships as public/cx-sets.json in @noah/comics,
// generated from the CX_SETS / CX_ALIAS literals in the web's
// home.js by tools/gen-cx-sets.mjs (a web test pins the JSON to the
// literal), and is served like the other external data files
// (Dropbox-backed, /v/<ver>/cx-sets.json). The semantics below are
// the web's own, from home.js: cxArtist (alias lookup), cxSetHtml
// (set title), vaIssuesWord (the count label), cxVariantList /
// cxGalleryList (the Cover Flow list).

struct KHCXItem: Equatable {
    var title: String
    var rel: String        // library-relative path ("Marvel/... .pdf")
    var img: String        // variant cover image URL (may be "")
}

struct KHCXSet: Equatable {
    var id: String
    var name: String
    var parts: String
    var cols: Int
    var suffix: String?
    var title: String?
    var nodl: Bool
    var theme: Bool
    var note: String?
    var items: [KHCXItem]
}

/// The set's heading, exactly as the web renders it (cxSetHtml):
/// an explicit title wins, else name + suffix (default
/// " Connecting Variants").
func khCXDisplayTitle(_ set: KHCXSet) -> String {
    if let t = set.title, !t.isEmpty { return t }
    return set.name + (set.suffix ?? " Connecting Variants")
}

/// "1 Issue" / "12 Issues" (vaIssuesWord, en-US grouping).
func khCXIssuesWord(_ n: Int) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "en_US")
    f.numberStyle = .decimal
    let s = f.string(from: NSNumber(value: n)) ?? "\(n)"
    return s + (n == 1 ? " Issue" : " Issues")
}

/// The web's cxArtist key normalization: trim, lowercase, curly
/// apostrophes to straight, whitespace runs to single spaces.
func khCXArtistKey(_ name: String) -> String {
    let lowered = name.trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
        .replacingOccurrences(of: "\u{2019}", with: "'")
    return lowered.components(separatedBy: .whitespacesAndNewlines)
        .filter { !$0.isEmpty }
        .joined(separator: " ")
}

/// Resolve a displayed creator name to its CX_SETS artist key, or
/// nil when the creator has no connecting sets (cxArtist).
func khCXArtist(forName name: String, alias: [String: String]) -> String? {
    alias[khCXArtistKey(name)]
}

struct KHCXGalleryEntry: Equatable {
    var path: String       // full library path
    var img: String        // variant cover URL, "" = use the book's own cover
    var variant: Bool
}

/// The Cover Flow list for a CX artist (cxGalleryList): the
/// connecting variant covers first — every set in order, items in
/// set order, owned only, deduped by full path — then the artist's
/// remaining credited covers (the web's galList: every book whose
/// credits name the artist), skipping ones already present.
/// `creditedPaths` must arrive in the web's order (natural sort).
func khCXGalleryList(sets: [KHCXSet],
                     creditedPaths: [String],
                     isOwned: (String) -> Bool) -> [KHCXGalleryEntry] {
    var out: [KHCXGalleryEntry] = []
    var seen = Set<String>()
    for set in sets {
        for item in set.items {
            let full = khLibraryPath(forVariantRel: item.rel)
            guard isOwned(full), !seen.contains(full) else { continue }
            seen.insert(full)
            out.append(KHCXGalleryEntry(path: full, img: item.img, variant: true))
        }
    }
    for path in creditedPaths where !seen.contains(path) {
        seen.insert(path)
        out.append(KHCXGalleryEntry(path: path, img: "", variant: false))
    }
    return out
}

/// The gallery index a set card opens at (cxGalIndex): match on
/// (path, img) first, then on path alone; -1 when the book is not
/// in the gallery (the card then opens the book itself, as the
/// web's plain-link card does).
func khCXGalleryIndex(_ list: [KHCXGalleryEntry], path: String, img: String) -> Int {
    if !img.isEmpty, let i = list.firstIndex(where: { $0.path == path && $0.img == img }) {
        return i
    }
    return list.firstIndex(where: { $0.path == path }) ?? -1
}

/// Parse cx-sets.json: { v, artists: { name: [set, ...] },
/// alias: { key: artist } }. Tolerant per-entry, strict about the
/// top-level shape. (Local JSON helpers keep this file standalone
/// for the test bundle, like the other model files.)
private func cxJStr(_ v: Any?) -> String? { v as? String }
private func cxJInt(_ v: Any?) -> Int? { (v as? NSNumber)?.intValue }
private func cxJBool(_ v: Any?) -> Bool { (v as? NSNumber)?.boolValue ?? false }
private func cxJArr(_ v: Any?) -> [Any] { v as? [Any] ?? [] }
private func cxJDict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }

func khParseCXSets(_ obj: [String: Any]) -> (artists: [String: [KHCXSet]], alias: [String: String]) {
    var artists: [String: [KHCXSet]] = [:]
    for (name, raw) in cxJDict(obj["artists"]) {
        let sets = cxJArr(raw).compactMap { entry -> KHCXSet? in
            let s = cxJDict(entry)
            guard let id = cxJStr(s["id"]), let nm = cxJStr(s["name"]) else { return nil }
            let items = cxJArr(s["items"]).compactMap { rawItem -> KHCXItem? in
                let parts = cxJArr(rawItem)
                guard parts.count >= 2,
                      let title = cxJStr(parts[0]),
                      let rel = cxJStr(parts[1]) else { return nil }
                return KHCXItem(title: title, rel: rel,
                                img: parts.count > 2 ? (cxJStr(parts[2]) ?? "") : "")
            }
            return KHCXSet(
                id: id, name: nm,
                parts: cxJStr(s["parts"]) ?? "",
                cols: cxJInt(s["cols"]) ?? 0,
                suffix: cxJStr(s["suffix"]),
                title: cxJStr(s["title"]),
                nodl: cxJBool(s["nodl"]),
                theme: cxJBool(s["theme"]),
                note: cxJStr(s["note"]),
                items: items)
        }
        if !sets.isEmpty { artists[name] = sets }
    }
    var alias: [String: String] = [:]
    for (k, v) in cxJDict(obj["alias"]) {
        if let a = cxJStr(v) { alias[k] = a }
    }
    return (artists, alias)
}
