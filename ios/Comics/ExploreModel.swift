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
