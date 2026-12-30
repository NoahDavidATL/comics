import Foundation

// MARK: - Variant-cover artists (variant-artists.json)
//
// Pure logic for the VA artist pages, Foundation-only for the
// test bundle. The payload is variant-artists.json:
// { artists: { name: { default, issues: [[relPath, flag, imgURL,
// [altPaths]], ...], sets: [{ name, kind, layout, dl,
// items: [[relPath, imgURL], ...] }] } } } — the semantics below
// are the web's own, from home.js: vaOwnedPath, renderVariantArtist
// (sets + filter pills + paging), vaGalleryListFrom /
// vaGalleryIndex, createdByNames / createdCharsHtml.

struct KHVariantRecord: Equatable {
    var relPath: String
    var isVariant: Bool    // rec[1] == 1
    var img: String        // rec[2]
    var altPaths: [String] // rec[3]
}

struct KHVariantSetItem: Equatable {
    var relPath: String
    var img: String?       // the set's own image for the issue, when it carries one
}

struct KHVariantSet: Equatable {
    var name: String
    var kind: String?      // "panorama" | "theme" | ...
    var layout: String?    // "square" | ...
    var dl: String?        // /api/connected?id= for Download Connected Image
    var items: [KHVariantSetItem]
}

struct KHVariantArtistData: Equatable {
    var defaultMode: String = "all"   // the payload's "default" ("variants" for some artists)
    var issues: [KHVariantRecord] = []
    var sets: [KHVariantSet] = []
}

struct KHVariantOwnedIssue: Equatable {
    var relPath: String    // the OWNED path (an alt path may have won)
    var isVariant: Bool
    var img: String
}

struct KHVariantSetResolved: Equatable {
    var name: String
    var kind: String?
    var layout: String?
    var dl: String?
    var items: [KHVariantOwnedIssue]
}

struct KHVAGalleryEntry: Equatable {
    var path: String       // full library path
    var img: String        // variant image URL, "" = the book's own cover
    var variant: Bool
    var alt: Bool          // a set-specific alternate image of an owned book
}

// Local JSON helpers keep this file standalone for the test
// bundle, like the other model files.
private func vaJStr(_ v: Any?) -> String? { v as? String }
private func vaJInt(_ v: Any?) -> Int? { (v as? NSNumber)?.intValue }
private func vaJArr(_ v: Any?) -> [Any] { v as? [Any] ?? [] }
private func vaJDict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }

/// Parse variant-artists.json into per-artist data (issues keep
/// their variant flag + alt paths; sets keep kind/layout/dl).
func khParseVariantArtists(_ obj: [String: Any]) -> [String: KHVariantArtistData] {
    var out: [String: KHVariantArtistData] = [:]
    for (name, raw) in vaJDict(obj["artists"]) {
        let a = vaJDict(raw)
        var data = KHVariantArtistData()
        data.defaultMode = vaJStr(a["default"]) ?? "all"
        data.issues = vaJArr(a["issues"]).compactMap { entry -> KHVariantRecord? in
            let parts = vaJArr(entry)
            guard let rel = vaJStr(parts.count > 0 ? parts[0] : nil) else { return nil }
            return KHVariantRecord(
                relPath: rel,
                isVariant: (vaJInt(parts.count > 1 ? parts[1] : nil) ?? 0) == 1,
                img: vaJStr(parts.count > 2 ? parts[2] : nil) ?? "",
                altPaths: parts.count > 3
                    ? vaJArr(parts[3]).compactMap { vaJStr($0) } : [])
        }
        data.sets = vaJArr(a["sets"]).compactMap { entry -> KHVariantSet? in
            let s = vaJDict(entry)
            guard let nm = vaJStr(s["name"]) else { return nil }
            let items = vaJArr(s["items"]).compactMap { rawItem -> KHVariantSetItem? in
                let parts = vaJArr(rawItem)
                guard let rel = vaJStr(parts.count > 0 ? parts[0] : nil) else { return nil }
                return KHVariantSetItem(relPath: rel,
                                        img: parts.count > 1 ? vaJStr(parts[1]) : nil)
            }
            return KHVariantSet(name: nm, kind: vaJStr(s["kind"]),
                                layout: vaJStr(s["layout"]), dl: vaJStr(s["dl"]),
                                items: items)
        }
        if !data.issues.isEmpty || !data.sets.isEmpty { out[name] = data }
    }
    return out
}

/// vaOwnedPath: the first candidate (the record's own path,
/// then its alt paths) that is actually in the library — the
/// series dir must exist, and when the issues index is loaded
/// the file must be in it (exact, else case-insensitive on both
/// the dir key and the file name).
func khVAOwnedPath(_ rec: KHVariantRecord,
                   seriesDirs: Set<String>,
                   iixRaw: [String: [String]]?) -> String? {
    let raw = (iixRaw?.isEmpty == false) ? iixRaw : nil
    for rel in [rec.relPath] + rec.altPaths {
        let dir = khDirOf(rel)
        let file = (rel as NSString).lastPathComponent
        if !seriesDirs.contains(khComicsRoot + dir) && !seriesDirs.contains(dir) { continue }
        if let raw {
            var files = raw[dir]
            if files == nil {
                for k in raw.keys where k.lowercased() == dir.lowercased() {
                    files = raw[k]; break
                }
            }
            guard let files,
                  files.contains(where: { $0 == file || $0.lowercased() == file.lowercased() })
            else { continue }
        }
        return rel
    }
    return nil
}

/// The artist's owned issues, in payload order (renderVariantArtist).
func khVAOwnedIssues(_ data: KHVariantArtistData,
                     seriesDirs: Set<String>,
                     iixRaw: [String: [String]]?) -> [KHVariantOwnedIssue] {
    data.issues.compactMap { rec -> KHVariantOwnedIssue? in
        guard let rel = khVAOwnedPath(rec, seriesDirs: seriesDirs, iixRaw: iixRaw)
        else { return nil }
        return KHVariantOwnedIssue(relPath: rel, isVariant: rec.isVariant, img: rec.img)
    }
}


/// Index owned issues by their RECORD's canonical rel path:
/// a record owns the issue whose resolved path is the record's
/// own path or one of its alt paths (vaOwnedPath's candidates).
func khVAOwnedByRecord(_ data: KHVariantArtistData,
                       owned: [KHVariantOwnedIssue]) -> [String: KHVariantOwnedIssue] {
    var out: [String: KHVariantOwnedIssue] = [:]
    for rec in data.issues {
        if let o = owned.first(where: {
            $0.relPath == rec.relPath || rec.altPaths.contains($0.relPath)
        }) {
            out[rec.relPath] = o
        }
    }
    return out
}

/// The sets with only their owned items kept (an item's image
/// falls back to the owned record's image); empty sets drop.
func khVAResolvedSets(_ data: KHVariantArtistData,
                      owned: [KHVariantOwnedIssue]) -> [KHVariantSetResolved] {
    let byRecord = khVAOwnedByRecord(data, owned: owned)
    return data.sets.compactMap { s -> KHVariantSetResolved? in
        let items = s.items.compactMap { it -> KHVariantOwnedIssue? in
            guard let x = byRecord[it.relPath] else { return nil }
            let u = (it.img?.isEmpty == false) ? it.img! : x.img
            return KHVariantOwnedIssue(relPath: it.relPath, isVariant: x.isVariant, img: u)
        }
        if items.isEmpty { return nil }
        return KHVariantSetResolved(name: s.name, kind: s.kind, layout: s.layout,
                                    dl: s.dl, items: items)
    }
}

/// The filter pills (renderVariantArtist): All Covers /
/// Variant Covers, plus Cover Art when the artist has any
/// non-variant covers; an artist whose default is 'variants'
/// leads with Variant Covers and starts in that mode.
func khVAPills(_ data: KHVariantArtistData,
               owned: [KHVariantOwnedIssue]) -> [(mode: String, label: String, count: Int)] {
    let nVar = owned.filter { $0.isVariant }.count
    let nCov = owned.count - nVar
    var pills: [(mode: String, label: String, count: Int)] = [
        ("all", "All Covers", owned.count),
        ("variants", "Variant Covers", nVar),
    ]
    if nCov > 0 { pills.append(("cover", "Cover Art", nCov)) }
    if data.defaultMode == "variants" && pills.count > 1 {
        pills = [pills[1], pills[0]] + pills.dropFirst(2)
    }
    return pills
}

/// The starting filter mode: 'variants' only when the artist's
/// default says so, else 'all'.
func khVADefaultMode(_ data: KHVariantArtistData) -> String {
    data.defaultMode == "variants" ? "variants" : "all"
}

/// pick(): the issues a filter mode shows.
func khVAFilter(_ owned: [KHVariantOwnedIssue], mode: String) -> [KHVariantOwnedIssue] {
    switch mode {
    case "variants": return owned.filter { $0.isVariant }
    case "cover": return owned.filter { !$0.isVariant }
    default: return owned
    }
}

/// vaGalleryListFrom: the Cover Flow list for a VA artist —
/// set-specific alternate images first (set order, only when
/// the set's image differs from the record's), then every
/// owned issue, then the artist's credited covers (galList)
/// that are not already present. Deduped by (path, img);
/// `have` tracks paths.
func khVAGalleryList(_ data: KHVariantArtistData,
                     owned: [KHVariantOwnedIssue],
                     galPaths: [String]) -> [KHVAGalleryEntry] {
    let byRecord = khVAOwnedByRecord(data, owned: owned)
    var out: [KHVAGalleryEntry] = []
    var seen = Set<String>()
    var have = Set<String>()
    func add(_ p: String, _ u: String, _ v: Bool, _ alt: Bool) {
        let k = p + "\n" + u
        if seen.contains(k) { return }
        seen.insert(k)
        have.insert(p)
        out.append(KHVAGalleryEntry(path: p, img: u, variant: v, alt: alt))
    }
    for set in data.sets {
        for it in set.items {
            guard let x = byRecord[it.relPath],
                  let iu = it.img, !iu.isEmpty, iu != x.img else { continue }
            add(khComicsRoot + it.relPath, iu, true, true)
        }
    }
    for x in owned {
        add(khComicsRoot + x.relPath, x.img, x.isVariant, false)
    }
    for p in galPaths where !have.contains(p) {
        have.insert(p)
        add(p, "", false, false)
    }
    return out
}

/// vaGalleryIndex: exact (path, img) first, then the first
/// non-alt entry for the path, then any entry for the path.
func khVAGalleryIndex(_ list: [KHVAGalleryEntry], path: String, img: String) -> Int {
    if !img.isEmpty, let i = list.firstIndex(where: { $0.path == path && $0.img == img }) {
        return i
    }
    if let i = list.firstIndex(where: { $0.path == path && !$0.alt }) { return i }
    return list.firstIndex(where: { $0.path == path }) ?? -1
}

/// createdByNames (home.js): split a "Created by" credit into
/// individual names — ';' groups, parentheticals dropped, then
/// split on ',', '&' and the word 'and'; deduped, order kept.
func khCreatedByNames(_ t: String) -> [String] {
    var out: [String] = []
    for group in t.components(separatedBy: ";") {
        let cleaned = group.replacingOccurrences(
            of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
        let parts = cleaned.components(separatedBy: CharacterSet(charactersIn: ",&"))
        for part in parts {
            for piece in part.components(separatedBy: " and ") {
                let n = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                if !n.isEmpty && !out.contains(n) { out.append(n) }
            }
        }
    }
    return out
}

/// createdCharsHtml: the characters this creator is credited
/// with creating — R9.C entries whose "Created by" names the
/// creator (exact lowercase, or equal after fixName), limited
/// to characters the Explore data knows (KD.chars) with at
/// least one library match. `charRx` supplies the KD.chars
/// order (the web iterates R9.C's key order; the set is the
/// same, chip order follows KD.chars here).
func khCreatedChars(creator: String,
                    facts: [String: KHCharFact],
                    charRx: [KHNamedRx],
                    fixName: (String) -> String,
                    matchCount: (String) -> Int) -> [String] {
    let nl = creator.lowercased()
    let l = fixName(creator).lowercased()
    var out: [String] = []
    for entry in charRx {
        guard let fact = facts[entry.name] else { continue }
        let ok = khCreatedByNames(fact.cr).contains { n in
            n.lowercased() == nl || fixName(n).lowercased() == l
        }
        if ok && matchCount(entry.rx) > 0 { out.append(entry.name) }
    }
    return out
}
