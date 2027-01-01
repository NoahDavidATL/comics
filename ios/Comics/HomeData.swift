import Foundation

// MARK: - Loose JSON accessors
//
// Moved here from NativeSearchStore.swift (same precedent as
// KHIssueMeta below): HomeModel.swift's edition/pitch parsers
// use them, and the test target compiles the model files
// without the store — in the store file they were out of scope
// there and the test build failed with "cannot find 'khJStr'
// in scope" (Dec 30 2026). The web code is dynamically typed;
// payloads mix numbers, strings and missing keys freely.
func khJStr(_ v: Any?) -> String? {
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return nil
}
func khJInt(_ v: Any?) -> Int? {
    if let n = v as? NSNumber { return n.intValue }
    if let s = v as? String { return Int(s) }
    return nil
}
func khJBool(_ v: Any?) -> Bool {
    if let n = v as? NSNumber { return n.boolValue }
    return false
}
/// Vertical crop position: 0 shows the top, 0.5 is centered, 1 shows the bottom.
func khFocalY(_ v: Any?) -> Double? {
    guard let n = v as? NSNumber,
          CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
    let f = n.doubleValue
    return f.isFinite && f >= 0 && f <= 1 ? f : nil
}

func khJArr(_ v: Any?) -> [Any] { v as? [Any] ?? [] }
func khJDict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }

// MARK: - Connecting-variant set data (home.js CX_SETS)
//
// The curated connecting-cover sets, extracted verbatim
// from home.js CX_SETS (11 artists, 34 sets, 260 items,
// 2026-12-30) and embedded as base64 JSON so this file
// carries no quoting hazards. Item shape: [label,
// library-relative path, variant image URL?]. Regenerate
// from home.js if the web sets change.

/// One issues.json record (moved here from the store so the
/// model layer — and the test target — can use it).
struct KHIssueMeta {
    var date: String?      // issues.json "d"
    var w: String?         // writers
    var a: String?         // artists
    var cover: String?     // cover artists ("c")
    var pg: Int? = nil     // page count ("pg")
    var blurb: String? = nil  // issue description ("b")
    var col: String? = nil    // collected-issues text ("col")
    var fieldCount: Int = 0
}

struct KHSeriesRow {
    var d: String          // absolute series directory
    var n: String          // display name (normalized like useCore)
    var p: String          // publisher
    var c: Int             // owned count
    var k: String          // cover hash key
    var v: String?         // cover version
    var lg: Bool           // has a large cover
    var f: String?         // first book path
    var m: Bool            // magazine
    var one: Bool          // has a #1
    var ni: Int?
    var nb: Int?
    var dup: Bool
    var deep: Bool         // showcase depth rule (4+ numbered, or any trade/one-shot)
}

struct KHNamedRx {
    var name: String
    var rx: String
}

struct KHOrderGroup {
    var n: String
    var p: [String]
    var of: Int?
    /// The web ORD groups' d flag: d == 0 marks the story-arc
    /// groups (split at the "everything else" group); the main
    /// orders list skips d-flagged and "everything else" groups.
    var d: Int?
    var pt: String? = nil   // the group's parent title, when nested
    var b: String? = nil    // the group's blurb (segment hooks)
}

/// fullPath(p): absolute paths pass through; relative ones root at the
/// comics folder.
func khFullPath(_ p: String) -> String {
    if p.isEmpty { return p }
    return p.hasPrefix("/") ? p : khComicsRoot + p
}

/// dirOf(p): everything before the last '/'.
func khDirOf(_ p: String) -> String {
    guard let idx = p.lastIndex(of: "/") else { return p }
    return String(p[..<idx])
}

struct KHCXItem: Equatable {
    var label: String
    var relPath: String
    var imageURL: String?
}

struct KHCXSet: Equatable {
    var id: String
    var name: String
    var suffix: String?
    var theme: Bool
    var items: [KHCXItem]
    /// set.title || name + (suffix || " Connecting Variants")
    var title: String
    // The artist-page fields (the web's cxSetHtml): a cols > 0
    // set lays out as a grid, a nodl set has no panorama
    // download, and note renders under the heading. Home rows
    // ignore them.
    var cols: Int = 0
    var nodl: Bool = false
    var note: String? = nil
}

private let khCXSetsB64 =
    "eyJSdXNzZWxsIERhdXRlcm1hbiI6W3siaWQiOiJkYXV0ZXJtYW4taGVsbGZpcmUtZ2FsYSIsIm5hbWUiOiJIZWxsZmlyZSBHYWxhIiwicGFydHMiOiIxMi1Q" +
    "YXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIlgtRmFjdG9yICMxMCIsIk1hcnZlbC9YLUZhY3RvciAoMjAyMCkvWC1GYWN0b3IgKDIwMjApICMxMC5wZGYiLCJo" +
    "dHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2QvZGYvWC1GYWN0b3JfVm9sXzRfMTBfRGF1dGVybWFuX0Nv" +
    "bm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIlgtRm9yY2UgIzIwIiwiTWFydmVsL1gtRm9yY2UgKDIwMTkpL1gtRm9yY2UgKDIwMTkpICMyMC5wZGYiLCJodHRw" +
    "czovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzYvNjMvWC1Gb3JjZV9Wb2xfNl8yMF9EYXV0ZXJtYW5fQ29ubmVj" +
    "dGluZ19WYXJpYW50LmpwZyJdLFsiV29sdmVyaW5lICMxMyIsIk1hcnZlbC9Xb2x2ZXJpbmUgKDIwMjApL1dvbHZlcmluZSAoMjAyMCkgIzEzLnBkZiIsImh0" +
    "dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYi9iYS9Xb2x2ZXJpbmVfVm9sXzdfMTNfRGF1dGVybWFuX0Nv" +
    "bm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIlBsYW5ldC1TaXplIFgtTWVuICMxIiwiTWFydmVsL1BsYW5ldC1TaXplIFgtTWVuICgyMDIxKS9QbGFuZXQtU2l6" +
    "ZSBYLU1lbiAoMjAyMSkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9iL2JmL1BsYW5l" +
    "dC1TaXplX1gtTWVuX1ZvbF8xXzFfRGF1dGVybWFuX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIlgtTWVuICMyMSIsIk1hcnZlbC9YLU1lbiAoMjAyMSkv" +
    "WC1NZW4gKDIwMjEpICMyMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2IvYjIvWC1NZW5f" +
    "Vm9sXzVfMjFfRGF1dGVybWFuX0Nvbm5lY3RpbmdfVmFyaWFudF9UZXh0bGVzcy5qcGciXSxbIk1hcmF1ZGVycyAjMjEiLCJNYXJ2ZWwvTWFyYXVkZXJzICgy" +
    "MDE5KS9NYXJhdWRlcnMgKDIwMTkpICMyMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2Qv" +
    "ZGMvTWFyYXVkZXJzX1ZvbF8xXzIxX0RhdXRlcm1hbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJTLlcuTy5SLkQuICM2IiwiTWFydmVsL1MuVy5PLlIu" +
    "RC4gKDIwMjApL1MuVy5PLlIuRC4gKDIwMjApICM2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFn" +
    "ZXMvMy8zYy9TLlcuTy5SLkQuX1ZvbF8yXzZfRGF1dGVybWFuX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIkhlbGxpb25zICMxMiIsIk1hcnZlbC9IZWxs" +
    "aW9ucyAoMjAyMCkvSGVsbGlvbnMgKDIwMjApICMxMi5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1h" +
    "Z2VzLzEvMTcvSGVsbGlvbnNfVm9sXzFfMTJfRGF1dGVybWFuX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIkV4Y2FsaWJ1ciAjMjEiLCJNYXJ2ZWwvRXhj" +
    "YWxpYnVyICgyMDE5KS9FeGNhbGlidXIgKDIwMTkpICMyMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2Uv" +
    "aW1hZ2VzLzYvNmEvRXhjYWxpYnVyX1ZvbF80XzIxX0RhdXRlcm1hbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJYLUNvcnAgIzIiLCJNYXJ2ZWwvWC1D" +
    "b3JwICgyMDIxKS9YLUNvcnAgKDIwMjEpICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMv" +
    "Yy9jZi9YLUNvcnBfVm9sXzFfMl9EYXV0ZXJtYW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiTmV3IE11dGFudHMgIzE5IiwiTWFydmVsL05ldyBNdXRh" +
    "bnRzICgyMDE5KS9OZXcgTXV0YW50cyAoMjAxOSkgIzE5LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9p" +
    "bWFnZXMvMy8zNC9OZXdfTXV0YW50c19Wb2xfNF8xOV9EYXV0ZXJtYW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiV2F5IG9mIFggIzMiLCJNYXJ2ZWwv" +
    "V2F5IE9mIFggKDIwMjEpL1dheSBPZiBYICgyMDIxKSAjMy5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2Uv" +
    "aW1hZ2VzLzQvNDgvV2F5X29mX1hfVm9sXzFfM19EYXV0ZXJtYW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdXX0seyJpZCI6InJ1c3NlbGwtZGF1dGVybWFu" +
    "LWF2ZW5nZXJzIiwibmFtZSI6IkF2ZW5nZXJzIiwicGFydHMiOiIzLVBhcnQiLCJjb2xzIjowLCJzdWZmaXgiOiIgQ29ubmVjdGluZyBDb3ZlcnMiLCJpdGVt" +
    "cyI6W1siQXZlbmdlcnMgIzM0IiwiTWFydmVsL0F2ZW5nZXJzICgyMDIzKS9BdmVuZ2VycyAoMjAyMykgIzM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lh" +
    "Lm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMi8yNS9BdmVuZ2Vyc19Wb2xfOV8zNC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjYwNDIx" +
    "MTAyMjA3Il0sWyJBdmVuZ2VycyAjMzUiLCJNYXJ2ZWwvQXZlbmdlcnMgKDIwMjMpL0F2ZW5nZXJzICgyMDIzKSAjMzUucGRmIiwiaHR0cHM6Ly9zdGF0aWMu" +
    "d2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy84LzgyL0F2ZW5nZXJzX1ZvbF85XzM1LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAy" +
    "NjAyMDYxNTM0MDUiXSxbIkF2ZW5nZXJzICMzNiIsIk1hcnZlbC9BdmVuZ2VycyAoMjAyMykvQXZlbmdlcnMgKDIwMjMpICMzNi5wZGYiLCJodHRwczovL3N0" +
    "YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZWQvQXZlbmdlcnNfVm9sXzlfMzYuanBnL3JldmlzaW9uL2xhdGVzdD9j" +
    "Yj0yMDI2MDMwNDA4MTEzMSJdXX1dLCJHYWJyaWVsZSBEZWxsJ090dG8iOlt7ImlkIjoiZGVsbG90dG8tYmxvb2QtaHVudCIsIm5hbWUiOiJCbG9vZCBIdW50" +
    "IiwicGFydHMiOiI1LVBhcnQiLCJjb2xzIjowLCJpdGVtcyI6W1siQmxvb2QgSHVudCAjMSIsIk1hcnZlbC9CbG9vZCBIdW50ICgyMDI0KS9CbG9vZCBIdW50" +
    "ICgyMDI0KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZTMvQmxvb2RfSHVudF9W" +
    "b2xfMV8xX0RlbGwlMjdPdHRvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIkJsb29kIEh1bnQgIzIiLCJNYXJ2ZWwvQmxvb2QgSHVudCAoMjAyNCkvQmxv" +
    "b2QgSHVudCAoMjAyNCkgIzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy83LzdmL0Jsb29k" +
    "X0h1bnRfVm9sXzFfMl9EZWxsJTI3T3R0b19Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJCbG9vZCBIdW50ICMzIiwiTWFydmVsL0Jsb29kIEh1bnQgKDIw" +
    "MjQpL0Jsb29kIEh1bnQgKDIwMjQpICMzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvOC84" +
    "Ni9CbG9vZF9IdW50X1ZvbF8xXzNfRGVsbCUyN090dG9fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiQmxvb2QgSHVudCAjNCIsIk1hcnZlbC9CbG9vZCBI" +
    "dW50ICgyMDI0KS9CbG9vZCBIdW50ICgyMDI0KSAjNC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1h" +
    "Z2VzLzgvODUvQmxvb2RfSHVudF9Wb2xfMV80X0RlbGwlMjdPdHRvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIkJsb29kIEh1bnQgIzUiLCJNYXJ2ZWwv" +
    "Qmxvb2QgSHVudCAoMjAyNCkvQmxvb2QgSHVudCAoMjAyNCkgIzUucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFi" +
    "YXNlL2ltYWdlcy85LzkwL0Jsb29kX0h1bnRfVm9sXzFfNV9EZWxsJTI3T3R0b19Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl1dfSx7ImlkIjoiZGVsbG90dG8t" +
    "ZGVhdGgtb2YtdGhlLXZlbm9tdmVyc2UiLCJuYW1lIjoiRGVhdGggb2YgdGhlIFZlbm9tdmVyc2UiLCJwYXJ0cyI6IjUtUGFydCIsImNvbHMiOjAsIml0ZW1z" +
    "IjpbWyJEZWF0aCBvZiB0aGUgVmVub212ZXJzZSAjMSIsIk1hcnZlbC9EZWF0aCBPZiBUaGUgVmVub212ZXJzZSAoMjAyMykvRGVhdGggT2YgVGhlIFZlbm9t" +
    "dmVyc2UgKDIwMjMpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNS81Yy9EZWF0aF9v" +
    "Zl90aGVfVmVub212ZXJzZV9Wb2xfMV8xX0RlbGwlMjdPdHRvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjMwODA1MTgx" +
    "MjI0Il0sWyJEZWF0aCBvZiB0aGUgVmVub212ZXJzZSAjMiIsIk1hcnZlbC9EZWF0aCBPZiBUaGUgVmVub212ZXJzZSAoMjAyMykvRGVhdGggT2YgVGhlIFZl" +
    "bm9tdmVyc2UgKDIwMjMpICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMy8zZC9EZWF0" +
    "aF9vZl90aGVfVmVub212ZXJzZV9Wb2xfMV8yX0RlbGwlMjdPdHRvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjMwODEz" +
    "MDIxNDM3Il0sWyJEZWF0aCBvZiB0aGUgVmVub212ZXJzZSAjMyIsIk1hcnZlbC9EZWF0aCBPZiBUaGUgVmVub212ZXJzZSAoMjAyMykvRGVhdGggT2YgVGhl" +
    "IFZlbm9tdmVyc2UgKDIwMjMpICMzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMS8xYy9E" +
    "ZWF0aF9vZl90aGVfVmVub212ZXJzZV9Wb2xfMV8zX0RlbGwlMjdPdHRvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjMw" +
    "ODMxMTc0NzIyIl0sWyJEZWF0aCBvZiB0aGUgVmVub212ZXJzZSAjNCIsIk1hcnZlbC9EZWF0aCBPZiBUaGUgVmVub212ZXJzZSAoMjAyMykvRGVhdGggT2Yg" +
    "VGhlIFZlbm9tdmVyc2UgKDIwMjMpICM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMS8x" +
    "OS9EZWF0aF9vZl90aGVfVmVub212ZXJzZV9Wb2xfMV80X0RlbGwlMjdPdHRvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIw" +
    "MjMwOTE1MDU1MjQxIl0sWyJEZWF0aCBvZiB0aGUgVmVub212ZXJzZSAjNSIsIk1hcnZlbC9EZWF0aCBPZiBUaGUgVmVub212ZXJzZSAoMjAyMykvRGVhdGgg" +
    "T2YgVGhlIFZlbm9tdmVyc2UgKDIwMjMpICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMv" +
    "Yi9iNC9EZWF0aF9vZl90aGVfVmVub212ZXJzZV9Wb2xfMV81X0RlbGwlMjdPdHRvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2Ni" +
    "PTIwMjMwOTI3MDY0MDM4Il1dfSx7ImlkIjoiZGVsbG90dG8tYXNtLXNpbmlzdGVyLXNpeCIsIm5hbWUiOiJBbWF6aW5nIFNwaWRlci1NYW4iLCJwYXJ0cyI6" +
    "IjItUGFydCIsImNvbHMiOjAsIml0ZW1zIjpbWyJBbWF6aW5nIFNwaWRlci1NYW4gIzUzIiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAyMikvQW1h" +
    "emluZyBTcGlkZXItTWFuICgyMDIyKSAjNTMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9i" +
    "L2I5L0FtYXppbmdfU3BpZGVyLU1hbl9Wb2xfNl81M19EZWxsJTI3T3R0b19Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDI0" +
    "MDcxMjAyMjAwNCJdLFsiQW1hemluZyBTcGlkZXItTWFuICM1NCIsIk1hcnZlbC9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMjIpL0FtYXppbmcgU3BpZGVyLU1h" +
    "biAoMjAyMikgIzU0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZS9lNi9BbWF6aW5nX1Nw" +
    "aWRlci1NYW5fVm9sXzZfNTRfRGVsbCUyN090dG9fQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyNDA4MDExNzQxMzciXV19" +
    "LHsiaWQiOiJkZWxsb3R0by1wcmltZSIsIm5hbWUiOiJJbmh1bWFucyBQcmltZSAvIFgtTWVuIFByaW1lIiwicGFydHMiOiIyLVBhcnQiLCJjb2xzIjowLCJp" +
    "dGVtcyI6W1siSW5odW1hbnMgUHJpbWUgIzEiLCJNYXJ2ZWwvSW5odW1hbnMgUHJpbWUgKDIwMTcpL0luaHVtYW5zIFByaW1lICgyMDE3KSAjMS5wZGYiLCJo" +
    "dHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZWEvSW5odW1hbnNfUHJpbWVfVm9sXzFfMV9LUlNfQ29t" +
    "aWNzX0V4Y2x1c2l2ZV9EZWxsJTI3T3R0b19Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDIxMDIyNzAzMjM0NiJdLFsiWC1N" +
    "ZW4gUHJpbWUgIzEiLCJNYXJ2ZWwvWC1NZW4gUHJpbWUgKDIwMTcpL1gtTWVuIFByaW1lICgyMDE3KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5u" +
    "b2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzQvNGEvWC1NZW5fUHJpbWVfVm9sXzJfMV9LUlNfQ29taWNzX0V4Y2x1c2l2ZV9EZWxsJTI3T3R0" +
    "b19Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE5MDcyNTAxMjU0MSJdXX1dLCJBbGV4IFJvc3MiOlt7ImlkIjoiYWxleC1y" +
    "b3NzLXhtZW4tdHJpYnV0ZSIsIm5hbWUiOiIyMDIzIFgtTWVuIFRyaWJ1dGUiLCJwYXJ0cyI6IjQtUGFydCIsImNvbHMiOjAsIml0ZW1zIjpbWyJYLU1lbiAj" +
    "MjUiLCJNYXJ2ZWwvWC1NZW4gKDIwMjEpL1gtTWVuICgyMDIxKSAjMjUucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRh" +
    "dGFiYXNlL2ltYWdlcy84LzgxL1gtTWVuX1ZvbF82XzI1X1gtTWVuX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIkRhcmsgWC1NZW4gIzEiLCJNYXJ2ZWwv" +
    "RGFyayBYLU1lbiAoMjAyMykvRGFyayBYLU1lbiAoMjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFi" +
    "YXNlL2ltYWdlcy8yLzJkL0RhcmtfWC1NZW5fVm9sXzJfMV9YLU1lbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJVbmNhbm55IEF2ZW5nZXJzICMxIiwi" +
    "TWFydmVsL1VuY2FubnkgQXZlbmdlcnMgKDIwMjMpL1VuY2FubnkgQXZlbmdlcnMgKDIwMjMpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29v" +
    "a2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNS81Ni9VbmNhbm55X0F2ZW5nZXJzX1ZvbF80XzFfWC1NZW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJd" +
    "LFsiWC1NZW4gIzI2IiwiTWFydmVsL1gtTWVuICgyMDIxKS9YLU1lbiAoMjAyMSkgIzI2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5l" +
    "dC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNi82YS9YLU1lbl9Wb2xfNl8yNl9YLU1lbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl1dfSx7ImlkIjoiYWxleC1y" +
    "b3NzLWF2ZW5nZXJzLTYwdGgiLCJuYW1lIjoiQXZlbmdlcnMgNjB0aCBBbm5pdmVyc2FyeSIsInBhcnRzIjoiNC1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltb" +
    "IlVuY2FubnkgQXZlbmdlcnMgIzEiLCJNYXJ2ZWwvVW5jYW5ueSBBdmVuZ2VycyAoMjAyMykvVW5jYW5ueSBBdmVuZ2VycyAoMjAyMykgIzEucGRmIiwiaHR0" +
    "cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy83Lzc1L1VuY2FubnlfQXZlbmdlcnNfVm9sXzRfMV9BdmVuZ2Vy" +
    "c19Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDIzMDgyMDIzNDYwMyJdLFsiQXZlbmdlcnMgIzQiLCJNYXJ2ZWwvQXZlbmdl" +
    "cnMgKDIwMjMpL0F2ZW5nZXJzICgyMDIzKSAjNC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2Vz" +
    "LzgvODIvQXZlbmdlcnNfVm9sXzlfNF9BdmVuZ2Vyc19Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDIzMDgwNzA1MTcxNSJd" +
    "LFsiQXZlbmdlcnMgSW5jLiAjMSIsIk1hcnZlbC9BdmVuZ2VycyBJbmMuICgyMDIzKS9BdmVuZ2VycyBJbmMuICgyMDIzKSAjMS5wZGYiLCJodHRwczovL3N0" +
    "YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2QvZGYvQXZlbmdlcnNfSW5jLl9Wb2xfMV8xX0F2ZW5nZXJzX0Nvbm5lY3Rp" +
    "bmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjMwOTE0MjExMTA2Il0sWyJBdmVuZ2VycyAjNSIsIk1hcnZlbC9BdmVuZ2VycyAoMjAyMykv" +
    "QXZlbmdlcnMgKDIwMjMpICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMy8zMC9BdmVu" +
    "Z2Vyc19Wb2xfOV81X0F2ZW5nZXJzX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjMwOTI3MDYxOTI5Il1dfSx7ImlkIjoi" +
    "YWxleC1yb3NzLXRpbWVsZXNzIiwibmFtZSI6IlRpbWVsZXNzIiwicGFydHMiOiIxMDctUGFydCIsImNvbHMiOjAsInRpdGxlIjoiVGltZWxlc3MgVmFyaWFu" +
    "dHMiLCJub2RsIjp0cnVlLCJ0aGVtZSI6dHJ1ZSwiaXRlbXMiOltbIkFsbC1OZXcgU3BpZGVyLUd3ZW46IFRoZSBHaG9zdC1TcGlkZXIgKDIwMjUpICMyIiwi" +
    "TWFydmVsL0FsbC1OZXcgU3BpZGVyLUd3ZW46IFRoZSBHaG9zdC1TcGlkZXIgKDIwMjUpL0FsbC1OZXcgU3BpZGVyLUd3ZW46IFRoZSBHaG9zdC1TcGlkZXIg" +
    "KDIwMjUpICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYS9hYS9BbGwtTmV3X1NwaWRl" +
    "ci1Hd2VuX1RoZV9HaG9zdC1TcGlkZXJfVm9sXzFfMl9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQWxsLU5ldyBWZW5vbSAoMjAyNCkgIzEwIiwiTWFydmVs" +
    "L0FsbC1OZXcgVmVub20gKDIwMjQpL0FsbC1OZXcgVmVub20gKDIwMjQpICMxMC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFy" +
    "dmVsZGF0YWJhc2UvaW1hZ2VzLzIvMmQvQWxsLU5ld19WZW5vbV9Wb2xfMV8xMF9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQW1hemluZyBTcGlkZXItTWFu" +
    "ICgyMDE4KSAjNTAiLCJNYXJ2ZWwvQW1hemluZyBTcGlkZXItTWFuICgyMDE4KS9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMTgpICM1MC5wZGYiLCJodHRwczov" +
    "L3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2IvYjgvQW1hemluZ19TcGlkZXItTWFuX1ZvbF81XzUwX1NwaWRlci1N" +
    "YW5fVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkFtYXppbmcgU3BpZGVyLU1hbiAoMjAyMikgIzIzIiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAy" +
    "MikvQW1hemluZyBTcGlkZXItTWFuICgyMDIyKSAjMjMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2lt" +
    "YWdlcy9mL2ZkL0FtYXppbmdfU3BpZGVyLU1hbl9Wb2xfNl8yM19UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQW1hemluZyBTcGlkZXItTWFuICgyMDIyKSAj" +
    "MjQiLCJNYXJ2ZWwvQW1hemluZyBTcGlkZXItTWFuICgyMDIyKS9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMjIpICMyNC5wZGYiLCJodHRwczovL3N0YXRpYy53" +
    "aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzcvNzUvQW1hemluZ19TcGlkZXItTWFuX1ZvbF82XzI0X1RpbWVsZXNzX1ZhcmlhbnQu" +
    "anBnIl0sWyJBbWF6aW5nIFNwaWRlci1NYW4gKDIwMjUpICM0IiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAyNSkvQW1hemluZyBTcGlkZXItTWFu" +
    "ICgyMDI1KSAjNC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzEvMTIvQW1hemluZ19TcGlk" +
    "ZXItTWFuX1ZvbF83XzRfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkF2ZW5nZXJzICgyMDE4KSAjMzYiLCJNYXJ2ZWwvQXZlbmdlcnMgKDIwMTgpL0F2ZW5n" +
    "ZXJzICgyMDE4KSAjMzYucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9mL2YwL0F2ZW5nZXJz" +
    "X1ZvbF84XzM2X0dob3N0X1JpZGVyX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJBdmVuZ2VycyAoMjAxOCkgIzM3IiwiTWFydmVsL0F2ZW5nZXJzICgyMDE4" +
    "KS9BdmVuZ2VycyAoMjAxOCkgIzM3LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZS9lOC9B" +
    "dmVuZ2Vyc19Wb2xfOF8zN19CbGFja19QYW50aGVyX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJBdmVuZ2VycyAoMjAxOCkgIzQyIiwiTWFydmVsL0F2ZW5n" +
    "ZXJzICgyMDE4KS9BdmVuZ2VycyAoMjAxOCkgIzQyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFn" +
    "ZXMvNS81ZC9BdmVuZ2Vyc19Wb2xfOF80Ml9IYXdrZXllX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJBdmVuZ2VycyAoMjAxOCkgIzQzIiwiTWFydmVsL0F2" +
    "ZW5nZXJzICgyMDE4KS9BdmVuZ2VycyAoMjAxOCkgIzQzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9p" +
    "bWFnZXMvZC9kMS9BdmVuZ2Vyc19Wb2xfOF80M19WaXNpb25fVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkF2ZW5nZXJzICgyMDE4KSAjNjYiLCJNYXJ2ZWwv" +
    "QXZlbmdlcnMgKDIwMTgpL0F2ZW5nZXJzICgyMDE4KSAjNjYucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNl" +
    "L2ltYWdlcy8xLzFmL0F2ZW5nZXJzX1ZvbF84XzY2X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJBdmVuZ2VycyAoMjAyMykgIzI2IiwiTWFydmVsL0F2ZW5n" +
    "ZXJzICgyMDIzKS9BdmVuZ2VycyAoMjAyMykgIzI2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFn" +
    "ZXMvMS8xMC9BdmVuZ2Vyc19Wb2xfOV8yNl9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQXZlbmdlcnMgQXNzZW1ibGUgT21lZ2EgKDIwMjMpICMxIiwiTWFy" +
    "dmVsL0F2ZW5nZXJzIEFzc2VtYmxlIE9tZWdhICgyMDIzKS9BdmVuZ2VycyBBc3NlbWJsZSBPbWVnYSAoMjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMu" +
    "d2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy80LzQxL0F2ZW5nZXJzX0Fzc2VtYmxlX09tZWdhX1ZvbF8xXzFfVGltZWxlc3NfVmFy" +
    "aWFudC5qcGciXSxbIkF2ZW5nZXJzIEZvcmV2ZXIgKDIwMjEpICMxNSIsIk1hcnZlbC9BdmVuZ2VycyBGb3JldmVyICgyMDIxKS9BdmVuZ2VycyBGb3JldmVy" +
    "ICgyMDIxKSAjMTUucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9mL2Y3L0F2ZW5nZXJzX0Zv" +
    "cmV2ZXJfVm9sXzJfMTVfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkJsYWNrIENhdCAoMjAyNSkgIzIiLCJNYXJ2ZWwvQmxhY2sgQ2F0ICgyMDI1KS9CbGFj" +
    "ayBDYXQgKDIwMjUpICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMS8xMy9CbGFja19D" +
    "YXRfVm9sXzNfMl9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQmxhY2sgV2lkb3cgKDIwMjApICMyIiwiTWFydmVsL0JsYWNrIFdpZG93ICgyMDIwKS9CbGFj" +
    "ayBXaWRvdyAoMjAyMCkgIzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy85LzlmL0JsYWNr" +
    "X1dpZG93X1ZvbF84XzJfQmxhY2tfV2lkb3dfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkNhcHRhaW4gQW1lcmljYSAoMjAxOCkgIzIzIiwiTWFydmVsL0Nh" +
    "cHRhaW4gQW1lcmljYSAoMjAxOCkvQ2FwdGFpbiBBbWVyaWNhICgyMDE4KSAjMjMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21h" +
    "cnZlbGRhdGFiYXNlL2ltYWdlcy9mL2YzL0NhcHRhaW5fQW1lcmljYV9Wb2xfMTBfMjNfQ2FwdGFpbl9BbWVyaWNhX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0s" +
    "WyJDYXB0YWluIEFtZXJpY2EgKDIwMTgpICMyNCIsIk1hcnZlbC9DYXB0YWluIEFtZXJpY2EgKDIwMTgpL0NhcHRhaW4gQW1lcmljYSAoMjAxOCkgIzI0LnBk" +
    "ZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNi82Zi9DYXB0YWluX0FtZXJpY2FfVm9sXzEwXzI0" +
    "X0ZhbGNvbl9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQ2FwdGFpbiBBbWVyaWNhICgyMDI1KSAjMTUiLCJNYXJ2ZWwvQ2FwdGFpbiBBbWVyaWNhICgyMDI1" +
    "KS9DYXB0YWluIEFtZXJpY2EgKDIwMjUpICMxNS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2Vz" +
    "LzEvMWMvQ2FwdGFpbl9BbWVyaWNhX1ZvbF8xNF8xNV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQ2FwdGFpbiBBbWVyaWNhOiBDb2xkIFdhciBBbHBoYSAo" +
    "MjAyMykgIzEiLCJNYXJ2ZWwvQ2FwdGFpbiBBbWVyaWNhOiBDb2xkIFdhciBBbHBoYSAoMjAyMykvQ2FwdGFpbiBBbWVyaWNhOiBDb2xkIFdhciBBbHBoYSAo" +
    "MjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy83Lzc3L0NhcHRhaW5fQW1lcmlj" +
    "YV9Db2xkX1dhcl9BbHBoYV9Wb2xfMV8xX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJDYXB0YWluIEFtZXJpY2E6IFNlbnRpbmVsIE9mIExpYmVydHkgKDIw" +
    "MjIpICMxMSIsIk1hcnZlbC9DYXB0YWluIEFtZXJpY2E6IFNlbnRpbmVsIE9mIExpYmVydHkgKDIwMjIpL0NhcHRhaW4gQW1lcmljYTogU2VudGluZWwgT2Yg" +
    "TGliZXJ0eSAoMjAyMikgIzExLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYi9iOS9DYXB0" +
    "YWluX0FtZXJpY2FfU2VudGluZWxfb2ZfTGliZXJ0eV9Wb2xfMl8xMV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQ2FwdGFpbiBBbWVyaWNhOiBTeW1ib2wg" +
    "T2YgVHJ1dGggKDIwMjIpICMxMSIsIk1hcnZlbC9DYXB0YWluIEFtZXJpY2E6IFN5bWJvbCBPZiBUcnV0aCAoMjAyMikvQ2FwdGFpbiBBbWVyaWNhOiBTeW1i" +
    "b2wgT2YgVHJ1dGggKDIwMjIpICMxMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZTgv" +
    "Q2FwdGFpbl9BbWVyaWNhX1N5bWJvbF9vZl9UcnV0aF9Wb2xfMV8xMV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiQ2FwdGFpbiBNYXJ2ZWwgKDIwMTkpICM0" +
    "NyIsIk1hcnZlbC9DYXB0YWluIE1hcnZlbCAoMjAxOSkvQ2FwdGFpbiBNYXJ2ZWwgKDIwMTkpICM0Ny5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nv" +
    "b2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2EvYTkvQ2FwdGFpbl9NYXJ2ZWxfVm9sXzExXzQ3X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJDYXJu" +
    "YWdlICgyMDIyKSAjMTIiLCJNYXJ2ZWwvQ2FybmFnZSAoMjAyMikvQ2FybmFnZSAoMjAyMikgIzEyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29v" +
    "a2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNy83OS9DYXJuYWdlX1ZvbF8zXzEyX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJEYXJlZGV2aWwgKDIw" +
    "MTkpICMyMyIsIk1hcnZlbC9EYXJlZGV2aWwgKDIwMTkpL0RhcmVkZXZpbCAoMjAxOSkgIzIzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2ll" +
    "Lm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMC8wMi9EYXJlZGV2aWxfVm9sXzZfMjNfRGFyZWRldmlsX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJEYXJl" +
    "ZGV2aWwgKDIwMjIpICM5IiwiTWFydmVsL0RhcmVkZXZpbCAoMjAyMikvRGFyZWRldmlsICgyMDIyKSAjOS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5u" +
    "b2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzYvNjQvRGFyZWRldmlsX1ZvbF83XzlfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkRhcmVkZXZp" +
    "bCAoMjAyMykgIzIxIiwiTWFydmVsL0RhcmVkZXZpbCAoMjAyMykvRGFyZWRldmlsICgyMDIzKSAjMjEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9j" +
    "b29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8zLzMyL0RhcmVkZXZpbF9Wb2xfOF8yMV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiRGVhZHBvb2wg" +
    "KDIwMjIpICM2IiwiTWFydmVsL0RlYWRwb29sICgyMDIyKS9EZWFkcG9vbCAoMjAyMikgIzYucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUu" +
    "bmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9iL2I1L0RlYWRwb29sX1ZvbF84XzZfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkRvY3RvciBTdHJhbmdlICgy" +
    "MDIzKSAjMSIsIk1hcnZlbC9Eb2N0b3IgU3RyYW5nZSAoMjAyMykvRG9jdG9yIFN0cmFuZ2UgKDIwMjMpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lh" +
    "Lm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNi82My9Eb2N0b3JfU3RyYW5nZV9Wb2xfNl8xX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJF" +
    "ZGRpZSBCcm9jazogQ2FybmFnZSAoMjAyNSkgIzgiLCJNYXJ2ZWwvRWRkaWUgQnJvY2s6IENhcm5hZ2UgKDIwMjUpL0VkZGllIEJyb2NrOiBDYXJuYWdlICgy" +
    "MDI1KSAjOC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzUvNTAvRWRkaWVfQnJvY2tfQ2Fy" +
    "bmFnZV9Wb2xfMV84X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJFbW1hIEZyb3N0OiBUaGUgV2hpdGUgUXVlZW4gKDIwMjUpICM0IiwiTWFydmVsL0VtbWEg" +
    "RnJvc3Q6IFRoZSBXaGl0ZSBRdWVlbiAoMjAyNSkvRW1tYSBGcm9zdDogVGhlIFdoaXRlIFF1ZWVuICgyMDI1KSAjNC5wZGYiLCJodHRwczovL3N0YXRpYy53" +
    "aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzgvOGMvRW1tYV9Gcm9zdF9UaGVfV2hpdGVfUXVlZW5fVm9sXzFfNF9UaW1lbGVzc19W" +
    "YXJpYW50LmpwZyJdLFsiRW1weXJlOiBGYWxsb3V0IEZhbnRhc3RpYyBGb3VyICgyMDIwKSAjMSIsIk1hcnZlbC9FbXB5cmU6IEZhbGxvdXQgRmFudGFzdGlj" +
    "IEZvdXIgKDIwMjApL0VtcHlyZTogRmFsbG91dCBGYW50YXN0aWMgRm91ciAoMjAyMCkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUu" +
    "bmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy81LzVhL0VtcHlyZV9GYWxsb3V0X0ZhbnRhc3RpY19Gb3VyX1ZvbF8xXzFfTmFtb3JfVGltZWxlc3NfVmFyaWFu" +
    "dC5qcGciXSxbIkV4Y2FsaWJ1ciAoMjAxOSkgIzEzIiwiTWFydmVsL0V4Y2FsaWJ1ciAoMjAxOSkvRXhjYWxpYnVyICgyMDE5KSAjMTMucGRmIiwiaHR0cHM6" +
    "Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8wLzA1L0V4Y2FsaWJ1cl9Wb2xfNF8xM19OaWdodGNyYXdsZXJfVGlt" +
    "ZWxlc3NfVmFyaWFudC5qcGciXSxbIkV4Y2VwdGlvbmFsIFgtTWVuICgyMDI0KSAjMTMiLCJNYXJ2ZWwvRXhjZXB0aW9uYWwgWC1NZW4gKDIwMjQpL0V4Y2Vw" +
    "dGlvbmFsIFgtTWVuICgyMDI0KSAjMTMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy82LzYx" +
    "L0V4Y2VwdGlvbmFsX1gtTWVuX1ZvbF8xXzEzX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJGYW50YXN0aWMgRm91ciAoMjAxOCkgIzI0IiwiTWFydmVsL0Zh" +
    "bnRhc3RpYyBGb3VyICgyMDE4KS9GYW50YXN0aWMgRm91ciAoMjAxOCkgIzI0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2" +
    "ZWxkYXRhYmFzZS9pbWFnZXMvMS8xZi9GYW50YXN0aWNfRm91cl9Wb2xfNl8yNF9UaGVfVGhpbmdfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkZhbnRhc3Rp" +
    "YyBGb3VyICgyMDE4KSAjMjUiLCJNYXJ2ZWwvRmFudGFzdGljIEZvdXIgKDIwMTgpL0ZhbnRhc3RpYyBGb3VyICgyMDE4KSAjMjUucGRmIiwiaHR0cHM6Ly9z" +
    "dGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy84Lzg1L0ZhbnRhc3RpY19Gb3VyX1ZvbF82XzI1X0JsYWNrX0JvbHRfVGlt" +
    "ZWxlc3NfVmFyaWFudC5qcGciXSxbIkZhbnRhc3RpYyBGb3VyICgyMDIyKSAjNiIsIk1hcnZlbC9GYW50YXN0aWMgRm91ciAoMjAyMikvRmFudGFzdGljIEZv" +
    "dXIgKDIwMjIpICM2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZi9mOC9GYW50YXN0aWNf" +
    "Rm91cl9Wb2xfN182X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJGYW50YXN0aWMgRm91ciAoMjAyMikgIzMyIiwiTWFydmVsL0ZhbnRhc3RpYyBGb3VyICgy" +
    "MDIyKS9GYW50YXN0aWMgRm91ciAoMjAyMikgIzMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFn" +
    "ZXMvMC8wZC9GYW50YXN0aWNfRm91cl9Wb2xfN18zMl9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiRmFudGFzdGljIEZvdXIgKDIwMjUpICMxNiIsIk1hcnZl" +
    "bC9GYW50YXN0aWMgRm91ciAoMjAyNSkvRmFudGFzdGljIEZvdXIgKDIwMjUpICMxNi5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQv" +
    "bWFydmVsZGF0YWJhc2UvaW1hZ2VzL2YvZjIvRmFudGFzdGljX0ZvdXJfVm9sXzhfMTZfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkZhbnRhc3RpYyBGb3Vy" +
    "ICgyMDI1KSAjMTciLCJNYXJ2ZWwvRmFudGFzdGljIEZvdXIgKDIwMjUpL0ZhbnRhc3RpYyBGb3VyICgyMDI1KSAjMTcucGRmIiwiaHR0cHM6Ly9zdGF0aWMu" +
    "d2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy82LzYzL0ZhbnRhc3RpY19Gb3VyX1ZvbF84XzE3X1RpbWVsZXNzX1ZhcmlhbnQuanBn" +
    "Il0sWyJGYW50YXN0aWMgRm91cjogQW50aXRoZXNpcyAoMjAyMCkgIzIiLCJNYXJ2ZWwvRmFudGFzdGljIEZvdXI6IEFudGl0aGVzaXMgKDIwMjApL0ZhbnRh" +
    "c3RpYyBGb3VyOiBBbnRpdGhlc2lzICgyMDIwKSAjMi5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1h" +
    "Z2VzL2UvZWYvRmFudGFzdGljX0ZvdXJfQW50aXRoZXNpc19Wb2xfMV8yX1NpbHZlcl9TdXJmZXJfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkZhbnRhc3Rp" +
    "YyBGb3VyOiBBbnRpdGhlc2lzICgyMDIwKSAjMyIsIk1hcnZlbC9GYW50YXN0aWMgRm91cjogQW50aXRoZXNpcyAoMjAyMCkvRmFudGFzdGljIEZvdXI6IEFu" +
    "dGl0aGVzaXMgKDIwMjApICMzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYy9jNC9GYW50" +
    "YXN0aWNfRm91cl9BbnRpdGhlc2lzX1ZvbF8xXzNfTWVkdXNhX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJHaWFudC1TaXplIFgtTWVuOiBTdG9ybSAoMjAy" +
    "MCkgIzEiLCJNYXJ2ZWwvR2lhbnQtU2l6ZSBYLU1lbjogU3Rvcm0gKDIwMjApL0dpYW50LVNpemUgWC1NZW46IFN0b3JtICgyMDIwKSAjMS5wZGYiLCJodHRw" +
    "czovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZTQvR2lhbnQtU2l6ZV9YLU1lbl9TdG9ybV9Wb2xfMV8xX1N0" +
    "b3JtX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJHdWFyZGlhbnMgT2YgVGhlIEdhbGF4eSAoMjAyMykgIzEiLCJNYXJ2ZWwvR3VhcmRpYW5zIE9mIFRoZSBH" +
    "YWxheHkgKDIwMjMpL0d1YXJkaWFucyBPZiBUaGUgR2FsYXh5ICgyMDIzKSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFy" +
    "dmVsZGF0YWJhc2UvaW1hZ2VzLzcvNzcvR3VhcmRpYW5zX29mX3RoZV9HYWxheHlfVm9sXzhfMV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiSGFsbG93cycg" +
    "RXZlICgyMDIzKSAjMSIsIk1hcnZlbC9IYWxsb3dzJyBFdmUgKDIwMjMpL0hhbGxvd3MnIEV2ZSAoMjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lr" +
    "aWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy80LzRmL0hhbGxvd3MlMjdfRXZlX1ZvbF8xXzFfVGltZWxlc3NfVmFyaWFudC5qcGciXSxb" +
    "IkhlbGxpb25zICgyMDIwKSAjNSIsIk1hcnZlbC9IZWxsaW9ucyAoMjAyMCkvSGVsbGlvbnMgKDIwMjApICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lh" +
    "Lm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZi9mMS9IZWxsaW9uc19Wb2xfMV81X1Bob2VuaXhfVGltZWxlc3NfVmFyaWFudC5qcGciXSxb" +
    "Ikh1bGsgKDIwMjEpICMxMyIsIk1hcnZlbC9IdWxrICgyMDIxKS9IdWxrICgyMDIxKSAjMTMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUu" +
    "bmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8wLzA1L0h1bGtfVm9sXzVfMTNfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkh1bGsgKDIwMjEpICMxNCIsIk1h" +
    "cnZlbC9IdWxrICgyMDIxKS9IdWxrICgyMDIxKSAjMTQucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2lt" +
    "YWdlcy8xLzE3L0h1bGtfVm9sXzVfMTRfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkltbW9ydGFsIEh1bGsgKDIwMTgpICMzNyIsIk1hcnZlbC9JbW1vcnRh" +
    "bCBIdWxrICgyMDE4KS9JbW1vcnRhbCBIdWxrICgyMDE4KSAjMzcucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFi" +
    "YXNlL2ltYWdlcy9mL2ZiL0ltbW9ydGFsX0h1bGtfVm9sXzFfMzdfSHVsa19UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiSW1tb3J0YWwgU2hlLUh1bGsgKDIw" +
    "MjApICMxIiwiTWFydmVsL0ltbW9ydGFsIFNoZS1IdWxrICgyMDIwKS9JbW1vcnRhbCBTaGUtSHVsayAoMjAyMCkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMu" +
    "d2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy85LzljL0ltbW9ydGFsX1NoZS1IdWxrX1ZvbF8xXzFfU2hlLUh1bGtfVGltZWxlc3Nf" +
    "VmFyaWFudC5qcGciXSxbIkltbW9ydGFsIFRob3IgKDIwMjMpICMyMyIsIk1hcnZlbC9JbW1vcnRhbCBUaG9yICgyMDIzKS9JbW1vcnRhbCBUaG9yICgyMDIz" +
    "KSAjMjMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9hL2E5L0ltbW9ydGFsX1Rob3JfVm9s" +
    "XzFfMjNfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkltcGVyaWFsIFdhcjogRXhpbGVzICgyMDI1KSAjMSIsIk1hcnZlbC9JbXBlcmlhbCBXYXI6IEV4aWxl" +
    "cyAoMjAyNSkvSW1wZXJpYWwgV2FyOiBFeGlsZXMgKDIwMjUpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRh" +
    "YmFzZS9pbWFnZXMvZS9lOC9JbXBlcmlhbF9XYXJfRXhpbGVzX1ZvbF8xXzFfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIkluY3JlZGlibGUgSHVsayAoMjAy" +
    "MykgIzI1IiwiTWFydmVsL0luY3JlZGlibGUgSHVsayAoMjAyMykvSW5jcmVkaWJsZSBIdWxrICgyMDIzKSAjMjUucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lr" +
    "aWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8yLzJiL0luY3JlZGlibGVfSHVsa19Wb2xfNl8yNV9UaW1lbGVzc19WYXJpYW50LmpwZyJd" +
    "LFsiSW52aW5jaWJsZSBJcm9uIE1hbiAoMjAyMikgIzQiLCJNYXJ2ZWwvSW52aW5jaWJsZSBJcm9uIE1hbiAoMjAyMikvSW52aW5jaWJsZSBJcm9uIE1hbiAo" +
    "MjAyMikgIzQucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9mL2Y2L0ludmluY2libGVfSXJv" +
    "bl9NYW5fVm9sXzVfNF9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiSXJvbiBNYW4gKDIwMjApICMxIiwiTWFydmVsL0lyb24gTWFuICgyMDIwKS9Jcm9uIE1h" +
    "biAoMjAyMCkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8zLzM0L0lyb25fTWFuX1Zv" +
    "bF81XzFfSXJvbl9NYW5fVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIklyb24gTWFuICgyMDI0KSAjOCIsIk1hcnZlbC9Jcm9uIE1hbiAoMjAyNCkvSXJvbiBN" +
    "YW4gKDIwMjQpICM4LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZC9kOC9Jcm9uX01hbl9W" +
    "b2xfNl84X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJJcm9uIE1hbiAoMjAyNikgIzkiLCJNYXJ2ZWwvSXJvbiBNYW4gKDIwMjYpL0lyb24gTWFuICgyMDI2" +
    "KSAjOS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzMvMzkvSXJvbl9NYW5fVm9sXzdfOV9U" +
    "aW1lbGVzc19WYXJpYW50LmpwZyJdLFsiSmVmZiBUaGUgTGFuZCBTaGFyazogU3VwZXJzdGFyICgyMDI2KSAjMyIsIk1hcnZlbC9KZWZmIFRoZSBMYW5kIFNo" +
    "YXJrOiBTdXBlcnN0YXIgKDIwMjYpL0plZmYgVGhlIExhbmQgU2hhcms6IFN1cGVyc3RhciAoMjAyNikgIzMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEu" +
    "bm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9hL2E2L0plZmZfdGhlX0xhbmRfU2hhcmtfU3VwZXJzdGFyX1ZvbF8xXzNfVGltZWxlc3NfVmFy" +
    "aWFudC5qcGciXSxbIkxhdXJhIEtpbm5leTogV29sdmVyaW5lICgyMDI0KSAjMTAiLCJNYXJ2ZWwvTGF1cmEgS2lubmV5OiBXb2x2ZXJpbmUgKDIwMjQpL0xh" +
    "dXJhIEtpbm5leTogV29sdmVyaW5lICgyMDI0KSAjMTAucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2lt" +
    "YWdlcy9kL2Q0L0xhdXJhX0tpbm5leV9Xb2x2ZXJpbmVfVm9sXzFfMTBfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIk1hZ2lrICgyMDI1KSAjOSIsIk1hcnZl" +
    "bC9NYWdpayAoMjAyNSkvTWFnaWsgKDIwMjUpICM5LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFn" +
    "ZXMvMi8yMC9NYWdpa19Wb2xfMl85X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJNYXJhdWRlcnMgKDIwMTkpICMxMyIsIk1hcnZlbC9NYXJhdWRlcnMgKDIw" +
    "MTkpL01hcmF1ZGVycyAoMjAxOSkgIzEzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZi9m" +
    "ZS9NYXJhdWRlcnNfVm9sXzFfMTNfSWNlbWFuX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJNYXJjIFNwZWN0b3I6IE1vb24gS25pZ2h0ICgyMDI2KSAjOCIs" +
    "Ik1hcnZlbC9NYXJjIFNwZWN0b3I6IE1vb24gS25pZ2h0ICgyMDI2KS9NYXJjIFNwZWN0b3I6IE1vb24gS25pZ2h0ICgyMDI2KSAjOC5wZGYiLCJodHRwczov" +
    "L3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzAvMDEvTWFyY19TcGVjdG9yX01vb25fS25pZ2h0X1ZvbF8yXzhfVGlt" +
    "ZWxlc3NfVmFyaWFudC5qcGciXSxbIk1hcnkgSmFuZSAmIEJsYWNrIENhdCAoMjAyMikgIzQiLCJNYXJ2ZWwvTWFyeSBKYW5lICYgQmxhY2sgQ2F0ICgyMDIy" +
    "KS9NYXJ5IEphbmUgJiBCbGFjayBDYXQgKDIwMjIpICM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9p" +
    "bWFnZXMvYS9hNS9NYXJ5X0phbmVfJTI2X0JsYWNrX0NhdF9Wb2xfMV80X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJNaWxlcyBNb3JhbGVzOiBTcGlkZXIt" +
    "TWFuICgyMDIyKSAjNCIsIk1hcnZlbC9NaWxlcyBNb3JhbGVzOiBTcGlkZXItTWFuICgyMDIyKS9NaWxlcyBNb3JhbGVzOiBTcGlkZXItTWFuICgyMDIyKSAj" +
    "NC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzEvMTgvTWlsZXNfTW9yYWxlc19TcGlkZXIt" +
    "TWFuX1ZvbF8yXzRfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIk1pbGVzIE1vcmFsZXM6IFNwaWRlci1NYW4gKDIwMjIpICM1IiwiTWFydmVsL01pbGVzIE1v" +
    "cmFsZXM6IFNwaWRlci1NYW4gKDIwMjIpL01pbGVzIE1vcmFsZXM6IFNwaWRlci1NYW4gKDIwMjIpICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5v" +
    "Y29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNi82MS9NaWxlc19Nb3JhbGVzX1NwaWRlci1NYW5fVm9sXzJfNV9UaW1lbGVzc19WYXJpYW50Lmpw" +
    "ZyJdLFsiTW9vbiBLbmlnaHQgKDIwMjEpICMyMiIsIk1hcnZlbC9Nb29uIEtuaWdodCAoMjAyMSkvTW9vbiBLbmlnaHQgKDIwMjEpICMyMi5wZGYiLCJodHRw" +
    "czovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzUvNWYvTW9vbl9LbmlnaHRfVm9sXzlfMjJfVGltZWxlc3NfVmFy" +
    "aWFudC5qcGciXSxbIk1vb24gS25pZ2h0OiBGaXN0IE9mIEtob25zaHUgKDIwMjQpICM4IiwiTWFydmVsL01vb24gS25pZ2h0OiBGaXN0IE9mIEtob25zaHUg" +
    "KDIwMjQpL01vb24gS25pZ2h0OiBGaXN0IE9mIEtob25zaHUgKDIwMjQpICM4LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2" +
    "ZWxkYXRhYmFzZS9pbWFnZXMvMy8zNy9Nb29uX0tuaWdodF9GaXN0X29mX0tob25zaHVfVm9sXzFfOF9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiTmV3IE11" +
    "dGFudHMgKDIwMTkpICMxMyIsIk1hcnZlbC9OZXcgTXV0YW50cyAoMjAxOSkvTmV3IE11dGFudHMgKDIwMTkpICMxMy5wZGYiLCJodHRwczovL3N0YXRpYy53" +
    "aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZWEvTmV3X011dGFudHNfVm9sXzRfMTNfQ29sb3NzdXNfVGltZWxlc3NfVmFyaWFu" +
    "dC5qcGciXSxbIk9uZSBXb3JsZCBVbmRlciBEb29tICgyMDI1KSAjNCIsIk1hcnZlbC9PbmUgV29ybGQgVW5kZXIgRG9vbSAoMjAyNSkvT25lIFdvcmxkIFVu" +
    "ZGVyIERvb20gKDIwMjUpICM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZS9lNi9PbmVf" +
    "V29ybGRfVW5kZXJfRG9vbV9Wb2xfMV80X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJQb3dlciBNYW46IFRpbWVsZXNzICgyMDI1KSAjNCIsIk1hcnZlbC9Q" +
    "b3dlciBNYW46IFRpbWVsZXNzICgyMDI1KS9Qb3dlciBNYW46IFRpbWVsZXNzICgyMDI1KSAjNC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tp" +
    "ZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2YvZjYvUG93ZXJfTWFuX1RpbWVsZXNzX1ZvbF8xXzRfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIlB1bmlz" +
    "aGVyICgyMDIyKSAjMSIsIk1hcnZlbC9QdW5pc2hlciAoMjAyMikvUHVuaXNoZXIgKDIwMjIpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29v" +
    "a2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMi8yMi9QdW5pc2hlcl9Wb2xfMTNfMV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiUmVkIEdvYmxpbiAo" +
    "MjAyMykgIzMiLCJNYXJ2ZWwvUmVkIEdvYmxpbiAoMjAyMykvUmVkIEdvYmxpbiAoMjAyMykgIzMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29r" +
    "aWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9mL2YzL1JlZF9Hb2JsaW5fVm9sXzFfM19UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiUm9ndWUgJiBHYW1i" +
    "aXQgKDIwMjMpICMxIiwiTWFydmVsL1JvZ3VlICYgR2FtYml0ICgyMDIzKS9Sb2d1ZSAmIEdhbWJpdCAoMjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMu" +
    "d2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy80LzQ4L1JvZ3VlXyUyNl9HYW1iaXRfVm9sXzJfMV9UaW1lbGVzc19WYXJpYW50Lmpw" +
    "ZyJdLFsiU2NhcmxldCBXaXRjaCAoMjAyMykgIzMiLCJNYXJ2ZWwvU2NhcmxldCBXaXRjaCAoMjAyMykvU2NhcmxldCBXaXRjaCAoMjAyMykgIzMucGRmIiwi" +
    "aHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9mL2ZmL1NjYXJsZXRfV2l0Y2hfVm9sXzNfM19UaW1lbGVz" +
    "c19WYXJpYW50LmpwZyJdLFsiU2NhcmxldCBXaXRjaCAoMjAyMykgIzQiLCJNYXJ2ZWwvU2NhcmxldCBXaXRjaCAoMjAyMykvU2NhcmxldCBXaXRjaCAoMjAy" +
    "MykgIzQucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8wLzBjL1NjYXJsZXRfV2l0Y2hfVm9s" +
    "XzNfNF9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiU2hhbmctQ2hpICgyMDIwKSAjMiIsIk1hcnZlbC9TaGFuZy1DaGkgKDIwMjApL1NoYW5nLUNoaSAoMjAy" +
    "MCkgIzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8yLzJhL1NoYW5nLUNoaV9Wb2xfMV8y" +
    "X1NoYW5nLUNoaV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiU2lucyBPZiBTaW5pc3RlciBEb21pbmlvbiAoMjAyMykgIzEiLCJNYXJ2ZWwvU2lucyBPZiBT" +
    "aW5pc3RlciBEb21pbmlvbiAoMjAyMykvU2lucyBPZiBTaW5pc3RlciBEb21pbmlvbiAoMjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9j" +
    "b29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9mL2ZmL1NpbnNfb2ZfU2luaXN0ZXJfRG9taW5pb25fVm9sXzFfMV9UaW1lbGVzc19WYXJpYW50Lmpw" +
    "ZyJdLFsiU3BpZGVyLUdpcmwgKDIwMjUpICM0IiwiTWFydmVsL1NwaWRlci1HaXJsICgyMDI1KS9TcGlkZXItR2lybCAoMjAyNSkgIzQucGRmIiwiaHR0cHM6" +
    "Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy83LzcxL1NwaWRlci1HaXJsX1ZvbF8zXzRfVGltZWxlc3NfVmFyaWFu" +
    "dC5qcGciXSxbIlNwaWRlci1NYW4gKDIwMjIpICM3IiwiTWFydmVsL1NwaWRlci1NYW4gKDIwMjIpL1NwaWRlci1NYW4gKDIwMjIpICM3LnBkZiIsImh0dHBz" +
    "Oi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNi82ZC9TcGlkZXItTWFuX1ZvbF80XzdfVGltZWxlc3NfVmFyaWFu" +
    "dC5qcGciXSxbIlNwaWRlci1NYW4gLSBIdWxrIC0gRmlyZSBBbmQgQnJpbXN0b25lICgyMDI2KSAjMiIsIk1hcnZlbC9TcGlkZXItTWFuIC0gSHVsayAtIEZp" +
    "cmUgQW5kIEJyaW1zdG9uZSAoMjAyNikvU3BpZGVyLU1hbiAtIEh1bGsgLSBGaXJlIEFuZCBCcmltc3RvbmUgKDIwMjYpICMyLnBkZiIsImh0dHBzOi8vc3Rh" +
    "dGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMi8yYy9TcGlkZXItTWFuX0h1bGtfRmlyZV8lMjZfQnJpbXN0b25lX1ZvbF8x" +
    "XzJfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIlNwaWRlci1Xb21hbiAoMjAyMCkgIzUiLCJNYXJ2ZWwvU3BpZGVyLVdvbWFuICgyMDIwKS9TcGlkZXItV29t" +
    "YW4gKDIwMjApICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZC9kYS9TcGlkZXItV29t" +
    "YW5fVm9sXzdfNV9TcGlkZXItV29tYW5fVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIlN0cmFuZ2UgQWNhZGVteSAoMjAyMCkgIzMiLCJNYXJ2ZWwvU3RyYW5n" +
    "ZSBBY2FkZW15ICgyMDIwKS9TdHJhbmdlIEFjYWRlbXkgKDIwMjApICMzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxk" +
    "YXRhYmFzZS9pbWFnZXMvOS85NS9TdHJhbmdlX0FjYWRlbXlfVm9sXzFfM19Eb2N0b3JfU3RyYW5nZV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiU3RyYW5n" +
    "ZSBBY2FkZW15ICgyMDIwKSAjNCIsIk1hcnZlbC9TdHJhbmdlIEFjYWRlbXkgKDIwMjApL1N0cmFuZ2UgQWNhZGVteSAoMjAyMCkgIzQucGRmIiwiaHR0cHM6" +
    "Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9iL2I2L1N0cmFuZ2VfQWNhZGVteV9Wb2xfMV80X1NjYXJsZXRfV2l0" +
    "Y2hfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIlN1cGVyaW9yIEF2ZW5nZXJzICgyMDI1KSAjMiIsIk1hcnZlbC9TdXBlcmlvciBBdmVuZ2VycyAoMjAyNSkv" +
    "U3VwZXJpb3IgQXZlbmdlcnMgKDIwMjUpICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMv" +
    "YS9hYy9TdXBlcmlvcl9BdmVuZ2Vyc19Wb2xfMV8yX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJUaG9yICgyMDIwKSAjOCIsIk1hcnZlbC9UaG9yICgyMDIw" +
    "KS9UaG9yICgyMDIwKSAjOC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2IvYjQvVGhvcl9W" +
    "b2xfNl84X1Rob3JfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIlRob3IgKDIwMjApICMzMyIsIk1hcnZlbC9UaG9yICgyMDIwKS9UaG9yICgyMDIwKSAjMzMu" +
    "cGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8zLzMxL1Rob3JfVm9sXzZfMzNfVGltZWxlc3Nf" +
    "VmFyaWFudC5qcGciXSxbIlRob3IgKDIwMjYpICM4MDEiLCJNYXJ2ZWwvVGhvciAoMjAyNikvVGhvciAoMjAyNikgIzgwMS5wZGYiLCJodHRwczovL3N0YXRp" +
    "Yy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzMvM2QvVGhvcl9Wb2xfN184MDFfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIlRo" +
    "dW5kZXJib2x0czogRG9vbXN0cmlrZSAoMjAyNSkgIzQiLCJNYXJ2ZWwvVGh1bmRlcmJvbHRzOiBEb29tc3RyaWtlICgyMDI1KS9UaHVuZGVyYm9sdHM6IERv" +
    "b21zdHJpa2UgKDIwMjUpICM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMC8wYi9UaHVu" +
    "ZGVyYm9sdHNfRG9vbXN0cmlrZV9Wb2xfMV80X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJVbmNhbm55IFgtTWVuICgyMDI0KSAjMjAiLCJNYXJ2ZWwvVW5j" +
    "YW5ueSBYLU1lbiAoMjAyNCkvVW5jYW5ueSBYLU1lbiAoMjAyNCkgIzIwLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxk" +
    "YXRhYmFzZS9pbWFnZXMvMS8xOC9VbmNhbm55X1gtTWVuX1ZvbF82XzIwX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJVbmNhbm55IFgtTWVuICgyMDI0KSAj" +
    "MjEiLCJNYXJ2ZWwvVW5jYW5ueSBYLU1lbiAoMjAyNCkvVW5jYW5ueSBYLU1lbiAoMjAyNCkgIzIxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29v" +
    "a2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMi8yNC9VbmNhbm55X1gtTWVuX1ZvbF82XzIxX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJVbmNhbm55" +
    "IFgtTWVuICgyMDI0KSAjMzUiLCJNYXJ2ZWwvVW5jYW5ueSBYLU1lbiAoMjAyNCkvVW5jYW5ueSBYLU1lbiAoMjAyNCkgIzM1LnBkZiIsImh0dHBzOi8vc3Rh" +
    "dGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYS9hZS9VbmNhbm55X1gtTWVuX1ZvbF82XzM1X1RpbWVsZXNzX1ZhcmlhbnQu" +
    "anBnIl0sWyJWZW5vbSAoMjAyMSkgIzE4IiwiTWFydmVsL1Zlbm9tICgyMDIxKS9WZW5vbSAoMjAyMSkgIzE4LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lh" +
    "Lm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNS81Yi9WZW5vbV9Wb2xfNV8xOF9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiVmVub206IExl" +
    "dGhhbCBQcm90ZWN0b3IgSWkgKDIwMjMpICMxIiwiTWFydmVsL1Zlbm9tOiBMZXRoYWwgUHJvdGVjdG9yIElpICgyMDIzKS9WZW5vbTogTGV0aGFsIFByb3Rl" +
    "Y3RvciBJaSAoMjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9hL2E3L1Zlbm9t" +
    "X0xldGhhbF9Qcm90ZWN0b3JfSUlfVm9sXzFfMV9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiV2FybG9jazogUmViaXJ0aCAoMjAyMykgIzEiLCJNYXJ2ZWwv" +
    "V2FybG9jazogUmViaXJ0aCAoMjAyMykvV2FybG9jazogUmViaXJ0aCAoMjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0" +
    "L21hcnZlbGRhdGFiYXNlL2ltYWdlcy85LzljL1dhcmxvY2tfUmViaXJ0aF9Wb2xfMV8xX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJXZXN0IENvYXN0IEF2" +
    "ZW5nZXJzICgyMDI0KSAjNyIsIk1hcnZlbC9XZXN0IENvYXN0IEF2ZW5nZXJzICgyMDI0KS9XZXN0IENvYXN0IEF2ZW5nZXJzICgyMDI0KSAjNy5wZGYiLCJo" +
    "dHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzgvODIvV2VzdF9Db2FzdF9BdmVuZ2Vyc19Wb2xfNF83X1Rp" +
    "bWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJXb2x2ZXJpbmUgKDIwMjApICM2IiwiTWFydmVsL1dvbHZlcmluZSAoMjAyMCkvV29sdmVyaW5lICgyMDIwKSAjNi5w" +
    "ZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzkvOWEvV29sdmVyaW5lX1ZvbF83XzZfV29sdmVy" +
    "aW5lX1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJXb2x2ZXJpbmUgKDIwMjApICMzMSIsIk1hcnZlbC9Xb2x2ZXJpbmUgKDIwMjApL1dvbHZlcmluZSAoMjAy" +
    "MCkgIzMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNy83Mi9Xb2x2ZXJpbmVfVm9sXzdf" +
    "MzFfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIldvbHZlcmluZSAoMjAyMCkgIzMyIiwiTWFydmVsL1dvbHZlcmluZSAoMjAyMCkvV29sdmVyaW5lICgyMDIw" +
    "KSAjMzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9mL2Y5L1dvbHZlcmluZV9Wb2xfN18z" +
    "Ml9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiV29sdmVyaW5lICgyMDI0KSAjMTMiLCJNYXJ2ZWwvV29sdmVyaW5lICgyMDI0KS9Xb2x2ZXJpbmUgKDIwMjQp" +
    "ICMxMy5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2YvZjMvV29sdmVyaW5lX1ZvbF84XzEz" +
    "X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJYLUZhY3RvciAoMjAyMCkgIzQiLCJNYXJ2ZWwvWC1GYWN0b3IgKDIwMjApL1gtRmFjdG9yICgyMDIwKSAjNC5w" +
    "ZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzgvOGUvWC1GYWN0b3JfVm9sXzRfNF9BbmdlbF9U" +
    "aW1lbGVzc19WYXJpYW50LmpwZyJdLFsiWC1Gb3JjZSAoMjAxOSkgIzEzIiwiTWFydmVsL1gtRm9yY2UgKDIwMTkpL1gtRm9yY2UgKDIwMTkpICMxMy5wZGYi" +
    "LCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2EvYTUvWC1Gb3JjZV9Wb2xfNl8xM19CZWFzdF9UaW1l" +
    "bGVzc19WYXJpYW50LmpwZyJdLFsiWC1NZW4gKDIwMTkpICMxMyIsIk1hcnZlbC9YLU1lbiAoMjAxOSkvWC1NZW4gKDIwMTkpICMxMy5wZGYiLCJodHRwczov" +
    "L3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzQvNDkvWC1NZW5fVm9sXzVfMTNfQ3ljbG9wc19UaW1lbGVzc19WYXJp" +
    "YW50LmpwZyJdLFsiWC1NZW4gKDIwMjEpICMyMCIsIk1hcnZlbC9YLU1lbiAoMjAyMSkvWC1NZW4gKDIwMjEpICMyMC5wZGYiLCJodHRwczovL3N0YXRpYy53" +
    "aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2IvYmMvWC1NZW5fVm9sXzZfMjBfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIlgtTWVu" +
    "ICgyMDI0KSAjMTYiLCJNYXJ2ZWwvWC1NZW4gKDIwMjQpL1gtTWVuICgyMDI0KSAjMTYucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0" +
    "L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8xLzFjL1gtTWVuX1ZvbF83XzE2X1RpbWVsZXNzX1ZhcmlhbnQuanBnIl0sWyJYLU1lbiAoMjAyNCkgIzIyIiwiTWFy" +
    "dmVsL1gtTWVuICgyMDI0KS9YLU1lbiAoMjAyNCkgIzIyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9p" +
    "bWFnZXMvZC9kYS9YLU1lbl9Wb2xfN18yMl9UaW1lbGVzc19WYXJpYW50LmpwZyJdLFsiWC1NZW4gKDIwMjQpICMzNyIsIk1hcnZlbC9YLU1lbiAoMjAyNCkv" +
    "WC1NZW4gKDIwMjQpICMzNy5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzYvNjEvWC1NZW5f" +
    "Vm9sXzdfMzdfVGltZWxlc3NfVmFyaWFudC5qcGciXSxbIlgtTWVuIFVuaXRlZCAoMjAyNikgIzciLCJNYXJ2ZWwvWC1NZW4gVW5pdGVkICgyMDI2KS9YLU1l" +
    "biBVbml0ZWQgKDIwMjYpICM3LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvOC84Yi9YLU1l" +
    "bl9Vbml0ZWRfVm9sXzFfN19UaW1lbGVzc19WYXJpYW50LmpwZyJdXX1dLCJBcnRodXIgQWRhbXMiOlt7ImlkIjoiYXJ0aHVyLWFkYW1zLW9yaWdpbmFsLXNp" +
    "biIsIm5hbWUiOiJPcmlnaW5hbCBTaW4iLCJwYXJ0cyI6IjgtUGFydCIsImNvbHMiOjQsIm5vdGUiOiIyw5c0IEdyaWQgwrcgVG9wOiAjMywgIzQsICM1LCAj" +
    "NiDCtyBCb3R0b206ICMyLCAjMSwgIzgsICM3IiwiaXRlbXMiOltbIk9yaWdpbmFsIFNpbiAjMyIsIk1hcnZlbC9PcmlnaW5hbCBTaW4gKDIwMTQpL09yaWdp" +
    "bmFsIFNpbiAoMjAxNCkgIzMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8yLzIzL09yaWdp" +
    "bmFsX1Npbl9Wb2xfMV8zX0FkYW1zX1ZhcmlhbnQuanBnIl0sWyJPcmlnaW5hbCBTaW4gIzQiLCJNYXJ2ZWwvT3JpZ2luYWwgU2luICgyMDE0KS9PcmlnaW5h" +
    "bCBTaW4gKDIwMTQpICM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYy9jNS9PcmlnaW5h" +
    "bF9TaW5fVm9sXzFfNF9BZGFtc19WYXJpYW50LmpwZyJdLFsiT3JpZ2luYWwgU2luICM1IiwiTWFydmVsL09yaWdpbmFsIFNpbiAoMjAxNCkvT3JpZ2luYWwg" +
    "U2luICgyMDE0KSAjNS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZTQvT3JpZ2luYWxf" +
    "U2luX1ZvbF8xXzVfQWRhbXNfVmFyaWFudC5qcGciXSxbIk9yaWdpbmFsIFNpbiAjNiIsIk1hcnZlbC9PcmlnaW5hbCBTaW4gKDIwMTQpL09yaWdpbmFsIFNp" +
    "biAoMjAxNCkgIzYucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8wLzBkL09yaWdpbmFsX1Np" +
    "bl9Wb2xfMV82X0FkYW1zX1ZhcmlhbnQuanBnIl0sWyJPcmlnaW5hbCBTaW4gIzIiLCJNYXJ2ZWwvT3JpZ2luYWwgU2luICgyMDE0KS9PcmlnaW5hbCBTaW4g" +
    "KDIwMTQpICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNy83ZC9PcmlnaW5hbF9TaW5f" +
    "Vm9sXzFfMl9BZGFtc19WYXJpYW50LmpwZyJdLFsiT3JpZ2luYWwgU2luICMxIiwiTWFydmVsL09yaWdpbmFsIFNpbiAoMjAxNCkvT3JpZ2luYWwgU2luICgy" +
    "MDE0KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2QvZDMvT3JpZ2luYWxfU2luX1Zv" +
    "bF8xXzFfQWRhbXNfVmFyaWFudC5qcGciXSxbIk9yaWdpbmFsIFNpbiAjOCIsIk1hcnZlbC9PcmlnaW5hbCBTaW4gKDIwMTQpL09yaWdpbmFsIFNpbiAoMjAx" +
    "NCkgIzgucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9iL2I2L09yaWdpbmFsX1Npbl9Wb2xf" +
    "MV84X0FkYW1zX1ZhcmlhbnQuanBnIl0sWyJPcmlnaW5hbCBTaW4gIzciLCJNYXJ2ZWwvT3JpZ2luYWwgU2luICgyMDE0KS9PcmlnaW5hbCBTaW4gKDIwMTQp" +
    "ICM3LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZS9lZC9PcmlnaW5hbF9TaW5fVm9sXzFf" +
    "N19BZGFtc19WYXJpYW50LmpwZyJdXX0seyJpZCI6ImFydGh1ci1hZGFtcy1hc20iLCJuYW1lIjoiQW1hemluZyBTcGlkZXItTWFuOiBTcGlkZXItVmVyc2Ui" +
    "LCJwYXJ0cyI6IjMtUGFydCIsImNvbHMiOjAsIml0ZW1zIjpbWyJBbWF6aW5nIFNwaWRlci1NYW4gIzMyIiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAo" +
    "MjAxOCkvQW1hemluZyBTcGlkZXItTWFuICgyMDE4KSAjMzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNl" +
    "L2ltYWdlcy8yLzIyL0FtYXppbmdfU3BpZGVyLU1hbl9Wb2xfNV8zMl9BZGFtc19Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0y" +
    "MDE5MTAyMDAxNTAwMCJdLFsiQW1hemluZyBTcGlkZXItTWFuICMzNCIsIk1hcnZlbC9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMTgpL0FtYXppbmcgU3BpZGVy" +
    "LU1hbiAoMjAxOCkgIzM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZS9lYy9BbWF6aW5n" +
    "X1NwaWRlci1NYW5fVm9sXzVfMzRfQWRhbXNfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTExMTcwNjE1MDciXSxbIkFt" +
    "YXppbmcgU3BpZGVyLU1hbiAjMzUiLCJNYXJ2ZWwvQW1hemluZyBTcGlkZXItTWFuICgyMDE4KS9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMTgpICMzNS5wZGYi" +
    "LCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzAvMDIvQW1hemluZ19TcGlkZXItTWFuX1ZvbF81XzM1" +
    "X0FkYW1zX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTkxMjAxMDM1MDM3Il1dfV0sIlBoaWwgTm90byI6W3siaWQiOiJw" +
    "aGlsLW5vdG8teC1tYW5odW50IiwibmFtZSI6IlgtTWFuaHVudCIsInBhcnRzIjoiNy1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIk5ZWCAjOSIsIk1hcnZl" +
    "bC9OeXggKDIwMjQpL055eCAoMjAyNCkgIzkucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy80" +
    "LzQwL05ZWF9Wb2xfMl85X1gtTWFuaHVudF9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJTdG9ybSAjNiIsIk1hcnZlbC9TdG9ybSAoMjAyNCkvU3Rvcm0g" +
    "KDIwMjQpICM2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYS9hNy9TdG9ybV9Wb2xfNV82" +
    "X1gtTWFuaHVudF9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJVbmNhbm55IFgtTWVuICMxMSIsIk1hcnZlbC9VbmNhbm55IFgtTWVuICgyMDI0KS9VbmNh" +
    "bm55IFgtTWVuICgyMDI0KSAjMTEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy81LzUwL1Vu" +
    "Y2FubnlfWC1NZW5fVm9sXzZfMTFfWC1NYW5odW50X0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIlgtRmFjdG9yICM4IiwiTWFydmVsL1gtRmFjdG9yICgy" +
    "MDI0KS9YLUZhY3RvciAoMjAyNCkgIzgucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy80LzRi" +
    "L1gtRmFjdG9yX1ZvbF81XzhfWC1NYW5odW50X0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIlgtRm9yY2UgIzkiLCJNYXJ2ZWwvWC1Gb3JjZSAoMjAyNCkv" +
    "WC1Gb3JjZSAoMjAyNCkgIzkucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8yLzI4L1gtRm9y" +
    "Y2VfVm9sXzdfOV9YLU1hbmh1bnRfQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiWC1NZW4gIzEzIiwiTWFydmVsL1gtTWVuICgyMDI0KS9YLU1lbiAoMjAy" +
    "NCkgIzEzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYS9hNy9YLU1lbl9Wb2xfN18xM19Y" +
    "LU1hbmh1bnRfQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiWC1NYW5odW50IE9tZWdhICMxIiwiTWFydmVsL1gtTWFuaHVudCBPbWVnYSAoMjAyNSkvWC1N" +
    "YW5odW50IE9tZWdhICgyMDI1KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzcvNzcv" +
    "WC1NYW5odW50X09tZWdhX1ZvbF8xXzFfWC1NYW5odW50X0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXV19LHsiaWQiOiJwaGlsLW5vdG8tbm8tcm9hZC1ob21l" +
    "IiwibmFtZSI6IkF2ZW5nZXJzOiBObyBSb2FkIEhvbWUiLCJwYXJ0cyI6IjQtUGFydCIsImNvbHMiOjAsIml0ZW1zIjpbWyJBdmVuZ2VycyBObyBSb2FkIEhv" +
    "bWUgIzQiLCJNYXJ2ZWwvQXZlbmdlcnMgTm8gUm9hZCBIb21lICgyMDE5KS9BdmVuZ2VycyBObyBSb2FkIEhvbWUgKDIwMTkpICM0LnBkZiIsImh0dHBzOi8v" +
    "c3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMy8zMC9BdmVuZ2Vyc19Ob19Sb2FkX0hvbWVfVm9sXzFfNF9Ob3RvX0Nv" +
    "bm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTkwMzAzMjI0NDM4Il0sWyJBdmVuZ2VycyBObyBSb2FkIEhvbWUgIzUiLCJNYXJ2" +
    "ZWwvQXZlbmdlcnMgTm8gUm9hZCBIb21lICgyMDE5KS9BdmVuZ2VycyBObyBSb2FkIEhvbWUgKDIwMTkpICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lh" +
    "Lm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYS9hZS9BdmVuZ2Vyc19Ob19Sb2FkX0hvbWVfVm9sXzFfNV9Ob3RvX0Nvbm5lY3RpbmdfVmFy" +
    "aWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTkwMzExMDU0MTIzIl0sWyJBdmVuZ2VycyBObyBSb2FkIEhvbWUgIzYiLCJNYXJ2ZWwvQXZlbmdlcnMg" +
    "Tm8gUm9hZCBIb21lICgyMDE5KS9BdmVuZ2VycyBObyBSb2FkIEhvbWUgKDIwMTkpICM2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5l" +
    "dC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvOS85Yi9BdmVuZ2Vyc19Ob19Sb2FkX0hvbWVfVm9sXzFfNl9Ob3RvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2" +
    "aXNpb24vbGF0ZXN0P2NiPTIwMTkwMzE4MDEzNTI1Il0sWyJBdmVuZ2VycyBObyBSb2FkIEhvbWUgIzciLCJNYXJ2ZWwvQXZlbmdlcnMgTm8gUm9hZCBIb21l" +
    "ICgyMDE5KS9BdmVuZ2VycyBObyBSb2FkIEhvbWUgKDIwMTkpICM3LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRh" +
    "YmFzZS9pbWFnZXMvZC9kMi9BdmVuZ2Vyc19Ob19Sb2FkX0hvbWVfVm9sXzFfN19Ob3RvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0" +
    "P2NiPTIwMTkwMzI1MDYwNzE4Il1dfSx7ImlkIjoicGhpbC1ub3RvLXNpbnMtb2Ytc2luaXN0ZXIiLCJuYW1lIjoiU2lucyBvZiBTaW5pc3RlciIsInBhcnRz" +
    "IjoiMy1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIkltbW9yYWwgWC1NZW4gIzEiLCJNYXJ2ZWwvSW1tb3JhbCBYLU1lbiAoMjAyMykvSW1tb3JhbCBYLU1l" +
    "biAoMjAyMykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9jL2MxL0ltbW9yYWxfWC1N" +
    "ZW5fVm9sXzFfMV9Ob3RvX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjMwMjIzMjA0MjUzIl0sWyJOaWdodGNyYXdsZXJz" +
    "ICMxIiwiTWFydmVsL05pZ2h0Y3Jhd2xlcnMgKDIwMjMpL05pZ2h0Y3Jhd2xlcnMgKDIwMjMpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29v" +
    "a2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMC8wMC9OaWdodGNyYXdsZXJzX1ZvbF8xXzFfTm90b19Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3Jldmlz" +
    "aW9uL2xhdGVzdD9jYj0yMDIzMDIyMDA4NDMxNyJdLFsiU3Rvcm0gJiB0aGUgQnJvdGhlcmhvb2Qgb2YgTXV0YW50cyAjMSIsIk1hcnZlbC9TdG9ybSAmIFRo" +
    "ZSBCcm90aGVyaG9vZCBPZiBNdXRhbnRzICgyMDIzKS9TdG9ybSAmIFRoZSBCcm90aGVyaG9vZCBPZiBNdXRhbnRzICgyMDIzKSAjMS5wZGYiLCJodHRwczov" +
    "L3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzkvOTEvU3Rvcm1fJTI2X3RoZV9Ccm90aGVyaG9vZF9vZl9NdXRhbnRz" +
    "X1ZvbF8xXzFfTm90b19Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDIzMDIwNTA1MTM1NCJdXX1dLCJSLkIuIFNpbHZhIjpb" +
    "eyJpZCI6InJiLXNpbHZhLW9yaWdpbmFsLXgtbWVuIiwibmFtZSI6Ik9yaWdpbmFsIFgtTWVuIiwicGFydHMiOiI2LVBhcnQiLCJjb2xzIjozLCJub3RlIjoi" +
    "MsOXMyBHcmlkIMK3IFRvcDogWC1NZW4gIzEyLCBYLUZhY3RvciAjNywgVW5jYW5ueSBYLU1lbiAjMTAgwrcgQm90dG9tOiBYLU1lbiAjMTEsIFBob2VuaXgg" +
    "IzgsIEV4Y2VwdGlvbmFsIFgtTWVuICM2IiwiaXRlbXMiOltbIlgtTWVuICMxMiIsIk1hcnZlbC9YLU1lbiAoMjAyNCkvWC1NZW4gKDIwMjQpICMxMi5wZGYi" +
    "LCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzcvNzAvWC1NZW5fVm9sXzdfMTJfT3JpZ2luYWxfWC1N" +
    "ZW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiWC1GYWN0b3IgIzciLCJNYXJ2ZWwvWC1GYWN0b3IgKDIwMjQpL1gtRmFjdG9yICgyMDI0KSAjNy5wZGYi" +
    "LCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzYvNjgvWC1GYWN0b3JfVm9sXzVfN19PcmlnaW5hbF9Y" +
    "LU1lbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJVbmNhbm55IFgtTWVuICMxMCIsIk1hcnZlbC9VbmNhbm55IFgtTWVuICgyMDI0KS9VbmNhbm55IFgt" +
    "TWVuICgyMDI0KSAjMTAucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8yLzI5L1VuY2Fubnlf" +
    "WC1NZW5fVm9sXzZfMTBfT3JpZ2luYWxfWC1NZW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiWC1NZW4gIzExIiwiTWFydmVsL1gtTWVuICgyMDI0KS9Y" +
    "LU1lbiAoMjAyNCkgIzExLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZi9mMi9YLU1lbl9W" +
    "b2xfN18xMV9PcmlnaW5hbF9YLU1lbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJQaG9lbml4ICM4IiwiTWFydmVsL1Bob2VuaXggKDIwMjQpL1Bob2Vu" +
    "aXggKDIwMjQpICM4LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYi9iZi9QaG9lbml4X1Zv" +
    "bF8xXzhfT3JpZ2luYWxfWC1NZW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiRXhjZXB0aW9uYWwgWC1NZW4gIzYiLCJNYXJ2ZWwvRXhjZXB0aW9uYWwg" +
    "WC1NZW4gKDIwMjQpL0V4Y2VwdGlvbmFsIFgtTWVuICgyMDI0KSAjNi5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0" +
    "YWJhc2UvaW1hZ2VzL2MvY2YvRXhjZXB0aW9uYWxfWC1NZW5fVm9sXzFfNl9PcmlnaW5hbF9YLU1lbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl1dfSx7Imlk" +
    "IjoicmItc2lsdmEtY2FwdGFpbi1hbWVyaWNhIiwibmFtZSI6IkNhcHRhaW4gQW1lcmljYSIsInBhcnRzIjoiMi1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltb" +
    "IkNhcHRhaW4gQW1lcmljYTogU2FtIFdpbHNvbiAjMjEiLCJNYXJ2ZWwvQ2FwdGFpbiBBbWVyaWNhOiBTYW0gV2lsc29uICgyMDE1KS9DYXB0YWluIEFtZXJp" +
    "Y2E6IFNhbSBXaWxzb24gKDIwMTUpICMyMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzcv" +
    "NzMvQ2FwdGFpbl9BbWVyaWNhX1NhbV9XaWxzb25fVm9sXzFfMjFfUi5CLl9TaWx2YV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9j" +
    "Yj0yMDE3MDQwNzA3MTEyMCJdLFsiQ2FwdGFpbiBBbWVyaWNhOiBTdGV2ZSBSb2dlcnMgIzE2IiwiTWFydmVsL0NhcHRhaW4gQW1lcmljYTogU3RldmUgUm9n" +
    "ZXJzICgyMDE2KS9DYXB0YWluIEFtZXJpY2E6IFN0ZXZlIFJvZ2VycyAoMjAxNikgIzE2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5l" +
    "dC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYy9jNS9DYXB0YWluX0FtZXJpY2FfU3RldmVfUm9nZXJzX1ZvbF8xXzE2X1IuQi5fU2lsdmFfQ29ubmVjdGluZ19W" +
    "YXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxNzA0MTYwNDQyNDAiXV19XSwiTGVpbmlsIEZyYW5jaXMgWXUiOlt7ImlkIjoibGVpbmlsLXl1LWtp" +
    "bmctaW4tYmxhY2siLCJuYW1lIjoiS2luZyBpbiBCbGFjayIsInBhcnRzIjoiNS1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIktpbmcgaW4gQmxhY2sgIzEi" +
    "LCJNYXJ2ZWwvS2luZyBJbiBCbGFjayAoMjAyMCkvS2luZyBJbiBCbGFjayAoMjAyMCkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUu" +
    "bmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9hL2FlL0tpbmdfaW5fQmxhY2tfVm9sXzFfMV9ZdV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJLaW5nIGlu" +
    "IEJsYWNrICMyIiwiTWFydmVsL0tpbmcgSW4gQmxhY2sgKDIwMjApL0tpbmcgSW4gQmxhY2sgKDIwMjApICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lh" +
    "Lm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMi8yNy9LaW5nX2luX0JsYWNrX1ZvbF8xXzJfWXVfQ29ubmVjdGluZ19WYXJpYW50LmpwZyJd" +
    "LFsiS2luZyBpbiBCbGFjayAjMyIsIk1hcnZlbC9LaW5nIEluIEJsYWNrICgyMDIwKS9LaW5nIEluIEJsYWNrICgyMDIwKSAjMy5wZGYiLCJodHRwczovL3N0" +
    "YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2MvYzUvS2luZ19pbl9CbGFja19Wb2xfMV8zX1l1X0Nvbm5lY3RpbmdfVmFy" +
    "aWFudC5qcGciXSxbIktpbmcgaW4gQmxhY2sgIzQiLCJNYXJ2ZWwvS2luZyBJbiBCbGFjayAoMjAyMCkvS2luZyBJbiBCbGFjayAoMjAyMCkgIzQucGRmIiwi" +
    "aHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy85LzkyL0tpbmdfaW5fQmxhY2tfVm9sXzFfNF9ZdV9Db25u" +
    "ZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJLaW5nIGluIEJsYWNrICM1IiwiTWFydmVsL0tpbmcgSW4gQmxhY2sgKDIwMjApL0tpbmcgSW4gQmxhY2sgKDIwMjAp" +
    "ICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMi8yNy9LaW5nX2luX0JsYWNrX1ZvbF8x" +
    "XzVfWXVfQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdXX0seyJpZCI6ImxlaW5pbC15dS1hdmVuZ2VycyIsIm5hbWUiOiJBdmVuZ2VycyIsInBhcnRzIjoiNS1Q" +
    "YXJ0IiwiY29scyI6MCwic3VmZml4IjoiIENvbm5lY3RpbmcgQ292ZXJzIiwiaXRlbXMiOltbIkF2ZW5nZXJzICMzMCIsIk1hcnZlbC9BdmVuZ2VycyAoMjAx" +
    "MikvQXZlbmdlcnMgKDIwMTIpICMzMC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZTcv" +
    "QXZlbmdlcnNfVm9sXzVfMzAuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE0MDUwMjIzMjgyOSJdLFsiQXZlbmdlcnMgIzMxIiwiTWFydmVsL0F2ZW5nZXJz" +
    "ICgyMDEyKS9BdmVuZ2VycyAoMjAxMikgIzMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMv" +
    "Ni82NS9BdmVuZ2Vyc19Wb2xfNV8zMS5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTQwNjEyMTgwMTQ2Il0sWyJBdmVuZ2VycyAjMzIiLCJNYXJ2ZWwvQXZl" +
    "bmdlcnMgKDIwMTIpL0F2ZW5nZXJzICgyMDEyKSAjMzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2lt" +
    "YWdlcy8wLzA5L0F2ZW5nZXJzX1ZvbF81XzMyLmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxNDA3MDQyMDEwNTUiXSxbIkF2ZW5nZXJzICMzMyIsIk1hcnZl" +
    "bC9BdmVuZ2VycyAoMjAxMikvQXZlbmdlcnMgKDIwMTIpICMzMy5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJh" +
    "c2UvaW1hZ2VzL2QvZGYvQXZlbmdlcnNfVm9sXzVfMzMuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE0MDcyNTE2NDI0MiJdLFsiQXZlbmdlcnMgIzM0Iiwi" +
    "TWFydmVsL0F2ZW5nZXJzICgyMDEyKS9BdmVuZ2VycyAoMjAxMikgIzM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxk" +
    "YXRhYmFzZS9pbWFnZXMvMy8zMS9BdmVuZ2Vyc19Wb2xfNV8zNC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTQwODI3MjEzOTMxIl1dfSx7ImlkIjoibGVp" +
    "bmlsLXl1LWFzbS1odW50ZWQiLCJuYW1lIjoiQW1hemluZyBTcGlkZXItTWFuOiBIdW50ZWQiLCJwYXJ0cyI6IjYtUGFydCIsImNvbHMiOjAsIml0ZW1zIjpb" +
    "WyJBbWF6aW5nIFNwaWRlci1NYW4gIzE3IiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxOCkvQW1hemluZyBTcGlkZXItTWFuICgyMDE4KSAjMTcu" +
    "cGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy85LzlmL0FtYXppbmdfU3BpZGVyLU1hbl9Wb2xf" +
    "NV8xN19ZdV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE5MDMxMTA1NDEyMyJdLFsiQW1hemluZyBTcGlkZXItTWFuICMx" +
    "OCIsIk1hcnZlbC9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMTgpL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxOCkgIzE4LnBkZiIsImh0dHBzOi8vc3RhdGljLndp" +
    "a2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZS9lYy9BbWF6aW5nX1NwaWRlci1NYW5fVm9sXzVfMThfWXVfQ29ubmVjdGluZ19WYXJp" +
    "YW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTAzMjUwNjA3MTgiXSxbIkFtYXppbmcgU3BpZGVyLU1hbiAjMTkiLCJNYXJ2ZWwvQW1hemluZyBTcGlk" +
    "ZXItTWFuICgyMDE4KS9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMTgpICMxOS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVs" +
    "ZGF0YWJhc2UvaW1hZ2VzL2IvYjYvQW1hemluZ19TcGlkZXItTWFuX1ZvbF81XzE5X1l1X0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0" +
    "P2NiPTIwMTkwNDA0MTkzNjQ1Il0sWyJBbWF6aW5nIFNwaWRlci1NYW4gIzIwIiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxOCkvQW1hemluZyBT" +
    "cGlkZXItTWFuICgyMDE4KSAjMjAucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9lL2U2L0Ft" +
    "YXppbmdfU3BpZGVyLU1hbl9Wb2xfNV8yMF9ZdV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE5MDQwODE2MTcwNiJdLFsi" +
    "QW1hemluZyBTcGlkZXItTWFuICMyMSIsIk1hcnZlbC9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMTgpL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxOCkgIzIxLnBk" +
    "ZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZi9mMi9BbWF6aW5nX1NwaWRlci1NYW5fVm9sXzVf" +
    "MjFfWXVfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTA1MTEyMTQwMjUiXSxbIkFtYXppbmcgU3BpZGVyLU1hbiAjMjIi" +
    "LCJNYXJ2ZWwvQW1hemluZyBTcGlkZXItTWFuICgyMDE4KS9BbWF6aW5nIFNwaWRlci1NYW4gKDIwMTgpICMyMi5wZGYiLCJodHRwczovL3N0YXRpYy53aWtp" +
    "YS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzUvNTMvQW1hemluZ19TcGlkZXItTWFuX1ZvbF81XzIyX1l1X0Nvbm5lY3RpbmdfVmFyaWFu" +
    "dF9UZXh0bGVzcy5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTkwNTI3MDEwNDUxIl1dfSx7ImlkIjoibGVpbmlsLXl1LXZlbm9tdmVyc2UtcmVib3JuIiwi" +
    "bmFtZSI6IlZlbm9tdmVyc2UgUmVib3JuIiwicGFydHMiOiI0LVBhcnQiLCJjb2xzIjowLCJpdGVtcyI6W1siVmVub212ZXJzZSBSZWJvcm4gIzEiLCJNYXJ2" +
    "ZWwvVmVub212ZXJzZSBSZWJvcm4gKDIwMjQpL1Zlbm9tdmVyc2UgUmVib3JuICgyMDI0KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tp" +
    "ZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzQvNDIvVmVub212ZXJzZV9SZWJvcm5fVm9sXzFfMV9ZdV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3Jldmlz" +
    "aW9uL2xhdGVzdD9jYj0yMDI0MDYxNzE3NTMwMiJdLFsiVmVub212ZXJzZSBSZWJvcm4gIzIiLCJNYXJ2ZWwvVmVub212ZXJzZSBSZWJvcm4gKDIwMjQpL1Zl" +
    "bm9tdmVyc2UgUmVib3JuICgyMDI0KSAjMi5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzkv" +
    "OTYvVmVub212ZXJzZV9SZWJvcm5fVm9sXzFfMl9ZdV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDI0MDcyMTAyMzYzNiJd" +
    "LFsiVmVub212ZXJzZSBSZWJvcm4gIzMiLCJNYXJ2ZWwvVmVub212ZXJzZSBSZWJvcm4gKDIwMjQpL1Zlbm9tdmVyc2UgUmVib3JuICgyMDI0KSAjMy5wZGYi" +
    "LCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2YvZmIvVmVub212ZXJzZV9SZWJvcm5fVm9sXzFfM19Z" +
    "dV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDI0MDkwMTAwMTAyNyJdLFsiVmVub212ZXJzZSBSZWJvcm4gIzQiLCJNYXJ2" +
    "ZWwvVmVub212ZXJzZSBSZWJvcm4gKDIwMjQpL1Zlbm9tdmVyc2UgUmVib3JuICgyMDI0KSAjNC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tp" +
    "ZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzMvMzQvVmVub212ZXJzZV9SZWJvcm5fVm9sXzFfNF9ZdV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3Jldmlz" +
    "aW9uL2xhdGVzdD9jYj0yMDI0MDkxNTAwMDgxNyJdXX0seyJpZCI6ImxlaW5pbC15dS1oZXJvZXMtcmVib3JuIiwibmFtZSI6Ikhlcm9lcyBSZWJvcm4iLCJw" +
    "YXJ0cyI6IjQtUGFydCIsImNvbHMiOjAsInN1ZmZpeCI6IiBDb25uZWN0aW5nIENvdmVycyIsIml0ZW1zIjpbWyJIZXJvZXMgUmVib3JuICMxIiwiTWFydmVs" +
    "L0hlcm9lcyBSZWJvcm4gKDIwMjEpL0hlcm9lcyBSZWJvcm4gKDIwMjEpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2" +
    "ZWxkYXRhYmFzZS9pbWFnZXMvMS8xYS9IZXJvZXNfUmVib3JuX1ZvbF8yXzEuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDIxMDUwMjA0NTM1NiJdLFsiSGVy" +
    "b2VzIFJlYm9ybiAjMiIsIk1hcnZlbC9IZXJvZXMgUmVib3JuICgyMDIxKS9IZXJvZXMgUmVib3JuICgyMDIxKSAjMi5wZGYiLCJodHRwczovL3N0YXRpYy53" +
    "aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzQvNDUvSGVyb2VzX1JlYm9ybl9Wb2xfMl8yLmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9" +
    "MjAyMTA1MDkwNDAwMDUiXSxbIkhlcm9lcyBSZWJvcm4gIzMiLCJNYXJ2ZWwvSGVyb2VzIFJlYm9ybiAoMjAyMSkvSGVyb2VzIFJlYm9ybiAoMjAyMSkgIzMu" +
    "cGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9jL2M1L0hlcm9lc19SZWJvcm5fVm9sXzJfMy5q" +
    "cGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjEwNTE5MjAyOTI1Il0sWyJIZXJvZXMgUmVib3JuICM0IiwiTWFydmVsL0hlcm9lcyBSZWJvcm4gKDIwMjEpL0hl" +
    "cm9lcyBSZWJvcm4gKDIwMjEpICM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMi8yYi9I" +
    "ZXJvZXNfUmVib3JuX1ZvbF8yXzQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDIxMDUyMzA0NDc0NyJdXX1dLCJNYXJrIEJhZ2xleSI6W3siaWQiOiJtYXJr" +
    "LWJhZ2xleS1kZXZpbHMtcmVpZ24iLCJuYW1lIjoiRGV2aWwncyBSZWlnbiIsInBhcnRzIjoiNi1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIkRldmlsJ3Mg" +
    "UmVpZ24gIzEiLCJNYXJ2ZWwvRGV2aWwncyBSZWlnbiAoMjAyMSkvRGV2aWwncyBSZWlnbiAoMjAyMSkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEu" +
    "bm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9lL2U2L0RldmlsJTI3c19SZWlnbl9Wb2xfMV8xX0JhZ2xleV9Db25uZWN0aW5nX1ZhcmlhbnQu" +
    "anBnIl0sWyJEZXZpbCdzIFJlaWduICMyIiwiTWFydmVsL0RldmlsJ3MgUmVpZ24gKDIwMjEpL0RldmlsJ3MgUmVpZ24gKDIwMjEpICMyLnBkZiIsImh0dHBz" +
    "Oi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNi82OS9EZXZpbCUyN3NfUmVpZ25fVm9sXzFfMl9CYWdsZXlfQ29u" +
    "bmVjdGluZ19WYXJpYW50LmpwZyJdLFsiRGV2aWwncyBSZWlnbiAjMyIsIk1hcnZlbC9EZXZpbCdzIFJlaWduICgyMDIxKS9EZXZpbCdzIFJlaWduICgyMDIx" +
    "KSAjMy5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2QvZGEvRGV2aWwlMjdzX1JlaWduX1Zv" +
    "bF8xXzNfQmFnbGV5X0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIkRldmlsJ3MgUmVpZ24gIzQiLCJNYXJ2ZWwvRGV2aWwncyBSZWlnbiAoMjAyMSkvRGV2" +
    "aWwncyBSZWlnbiAoMjAyMSkgIzQucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy83LzczL0Rl" +
    "dmlsJTI3c19SZWlnbl9Wb2xfMV80X0JhZ2xleV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJEZXZpbCdzIFJlaWduICM1IiwiTWFydmVsL0RldmlsJ3Mg" +
    "UmVpZ24gKDIwMjEpL0RldmlsJ3MgUmVpZ24gKDIwMjEpICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFz" +
    "ZS9pbWFnZXMvNy83Yi9EZXZpbCUyN3NfUmVpZ25fVm9sXzFfNV9CYWdsZXlfQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiRGV2aWwncyBSZWlnbiAjNiIs" +
    "Ik1hcnZlbC9EZXZpbCdzIFJlaWduICgyMDIxKS9EZXZpbCdzIFJlaWduICgyMDIxKSAjNi5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5u" +
    "ZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzAvMDQvRGV2aWwlMjdzX1JlaWduX1ZvbF8xXzZfQmFnbGV5X0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXV19LHsi" +
    "aWQiOiJtYXJrLWJhZ2xleS1zY3JlYW0iLCJuYW1lIjoiQWJzb2x1dGUgQ2FybmFnZTogU2NyZWFtIiwicGFydHMiOiIzLVBhcnQiLCJjb2xzIjowLCJpdGVt" +
    "cyI6W1siQWJzb2x1dGUgQ2FybmFnZTogU2NyZWFtICMxIiwiTWFydmVsL0Fic29sdXRlIENhcm5hZ2U6IFNjcmVhbSAoMjAxOSkvQWJzb2x1dGUgQ2FybmFn" +
    "ZTogU2NyZWFtICgyMDE5KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzgvODUvQWJz" +
    "b2x1dGVfQ2FybmFnZV9TY3JlYW1fVm9sXzFfMV9CYWdsZXlfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTA5MDEwNzU2" +
    "MjciXSxbIkFic29sdXRlIENhcm5hZ2U6IFNjcmVhbSAjMiIsIk1hcnZlbC9BYnNvbHV0ZSBDYXJuYWdlOiBTY3JlYW0gKDIwMTkpL0Fic29sdXRlIENhcm5h" +
    "Z2U6IFNjcmVhbSAoMjAxOSkgIzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9jL2M4L0Fi" +
    "c29sdXRlX0Nhcm5hZ2VfU2NyZWFtX1ZvbF8xXzJfQmFnbGV5X0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTkwODMxMTg0" +
    "NjMwIl0sWyJBYnNvbHV0ZSBDYXJuYWdlOiBTY3JlYW0gIzMiLCJNYXJ2ZWwvQWJzb2x1dGUgQ2FybmFnZTogU2NyZWFtICgyMDE5KS9BYnNvbHV0ZSBDYXJu" +
    "YWdlOiBTY3JlYW0gKDIwMTkpICMzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZC9kYS9B" +
    "YnNvbHV0ZV9DYXJuYWdlX1NjcmVhbV9Wb2xfMV8zX0JhZ2xleV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE5MTAxMzAx" +
    "MTAxMiJdXX0seyJpZCI6Im1hcmstYmFnbGV5LXNpbmlzdGVyLXdhciIsIm5hbWUiOiJTaW5pc3RlciBXYXIiLCJwYXJ0cyI6IjQtUGFydCIsImNvbHMiOjAs" +
    "Iml0ZW1zIjpbWyJTaW5pc3RlciBXYXIgIzEiLCJNYXJ2ZWwvU2luaXN0ZXIgV2FyICgyMDIxKS9TaW5pc3RlciBXYXIgKDIwMjEpICMxLnBkZiIsImh0dHBz" +
    "Oi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYy9jZC9TaW5pc3Rlcl9XYXJfVm9sXzFfMV9CYWdsZXlfQ29ubmVj" +
    "dGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyMTA3MTQxOTU5MzAiXSxbIlNpbmlzdGVyIFdhciAjMiIsIk1hcnZlbC9TaW5pc3RlciBX" +
    "YXIgKDIwMjEpL1NpbmlzdGVyIFdhciAoMjAyMSkgIzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2lt" +
    "YWdlcy8yLzI4L1NpbmlzdGVyX1dhcl9Wb2xfMV8yX0JhZ2xleV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDIxMDgwMjAy" +
    "NTIyNyJdLFsiU2luaXN0ZXIgV2FyICMzIiwiTWFydmVsL1NpbmlzdGVyIFdhciAoMjAyMSkvU2luaXN0ZXIgV2FyICgyMDIxKSAjMy5wZGYiLCJodHRwczov" +
    "L3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzIvMmMvU2luaXN0ZXJfV2FyX1ZvbF8xXzNfQmFnbGV5X0Nvbm5lY3Rp" +
    "bmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjEwODE4MDY1NTU3Il0sWyJTaW5pc3RlciBXYXIgIzQiLCJNYXJ2ZWwvU2luaXN0ZXIgV2Fy" +
    "ICgyMDIxKS9TaW5pc3RlciBXYXIgKDIwMjEpICM0LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFn" +
    "ZXMvYi9iYS9TaW5pc3Rlcl9XYXJfVm9sXzFfNF9CYWdsZXlfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyMTA5MDExNjE5" +
    "MTkiXV19LHsiaWQiOiJtYXJrLWJhZ2xleS12ZW5vbWl6ZWQiLCJuYW1lIjoiVmVub21pemVkIiwicGFydHMiOiI1LVBhcnQiLCJjb2xzIjowLCJpdGVtcyI6" +
    "W1siVmVub21pemVkICMxIiwiTWFydmVsL1Zlbm9taXplZCAoMjAxOCkvVmVub21pemVkICgyMDE4KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5u" +
    "b2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2UvZWIvVmVub21pemVkX1ZvbF8xXzFfQmFnbGV5X0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2" +
    "aXNpb24vbGF0ZXN0P2NiPTIwMTgwMzI5MjI1MTQ3Il0sWyJWZW5vbWl6ZWQgIzIiLCJNYXJ2ZWwvVmVub21pemVkICgyMDE4KS9WZW5vbWl6ZWQgKDIwMTgp" +
    "ICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNy83My9WZW5vbWl6ZWRfVm9sXzFfMl9C" +
    "YWdsZXlfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxODA0MDYwMTU2MjMiXSxbIlZlbm9taXplZCAjMyIsIk1hcnZlbC9W" +
    "ZW5vbWl6ZWQgKDIwMTgpL1Zlbm9taXplZCAoMjAxOCkgIzMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNl" +
    "L2ltYWdlcy9hL2E0L1Zlbm9taXplZF9Wb2xfMV8zX0JhZ2xleV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE5MDkyNTIz" +
    "NTgxMSJdLFsiVmVub21pemVkICM0IiwiTWFydmVsL1Zlbm9taXplZCAoMjAxOCkvVmVub21pemVkICgyMDE4KSAjNC5wZGYiLCJodHRwczovL3N0YXRpYy53" +
    "aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2YvZjMvVmVub21pemVkX1ZvbF8xXzRfQmFnbGV5X0Nvbm5lY3RpbmdfVmFyaWFudC5q" +
    "cGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTgwNDIwMTAwNDE4Il0sWyJWZW5vbWl6ZWQgIzUiLCJNYXJ2ZWwvVmVub21pemVkICgyMDE4KS9WZW5vbWl6ZWQg" +
    "KDIwMTgpICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMS8xMy9WZW5vbWl6ZWRfVm9s" +
    "XzFfNV9CYWdsZXlfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTA5MjUyMzQxMjUiXV19LHsiaWQiOiJtYXJrLWJhZ2xl" +
    "eS11c20iLCJuYW1lIjoiVWx0aW1hdGUgU3BpZGVyLU1hbiIsInBhcnRzIjoiMy1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIlVsdGltYXRlIFNwaWRlci1N" +
    "YW4gIzEiLCJNYXJ2ZWwvVWx0aW1hdGUgU3BpZGVyLU1hbiAoMjAyNCkvVWx0aW1hdGUgU3BpZGVyLU1hbiAoMjAyNCkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0" +
    "aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9iL2JmL1VsdGltYXRlX1NwaWRlci1NYW5fVm9sXzNfMV9CYWdsZXlfQ29ubmVj" +
    "dGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyNDAxMDcwNTE1MzYiXSxbIlVsdGltYXRlIFNwaWRlci1NYW4gIzIiLCJNYXJ2ZWwvVWx0" +
    "aW1hdGUgU3BpZGVyLU1hbiAoMjAyNCkvVWx0aW1hdGUgU3BpZGVyLU1hbiAoMjAyNCkgIzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUu" +
    "bmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy84Lzg2L1VsdGltYXRlX1NwaWRlci1NYW5fVm9sXzNfMl9CYWdsZXlfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9y" +
    "ZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyNDAyMjkwODIzMTUiXSxbIlVsdGltYXRlIFNwaWRlci1NYW4gIzMiLCJNYXJ2ZWwvVWx0aW1hdGUgU3BpZGVyLU1hbiAo" +
    "MjAyNCkvVWx0aW1hdGUgU3BpZGVyLU1hbiAoMjAyNCkgIzMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNl" +
    "L2ltYWdlcy9lL2VlL1VsdGltYXRlX1NwaWRlci1NYW5fVm9sXzNfM19CYWdsZXlfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9" +
    "MjAyNDAzMjgyMDI3MDkiXV19LHsiaWQiOiJtYXJrLWJhZ2xleS1ldmVyeS1tdXRhbnQtZXZlciIsIm5hbWUiOiJFdmVyeSBNdXRhbnQgRXZlciIsInBhcnRz" +
    "IjoiNi1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIlgtTWVuICMxIiwiTWFydmVsL1gtTWVuICgyMDE5KS9YLU1lbiAoMjAxOSkgIzEucGRmIiwiaHR0cHM6" +
    "Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy81LzU5L1gtTWVuX1ZvbF81XzFfRXZlcnlfTXV0YW50X0V2ZXJfVmFy" +
    "aWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMTkxMDEzMjMzNzM3Il0sWyJNYXJhdWRlcnMgIzEiLCJNYXJ2ZWwvTWFyYXVkZXJzICgyMDE5KS9NYXJh" +
    "dWRlcnMgKDIwMTkpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYS9hZi9NYXJhdWRl" +
    "cnNfVm9sXzFfMV9FdmVyeV9NdXRhbnRfRXZlcl9WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTEwMDUwNzMwNTkiXSxbIkV4Y2FsaWJ1ciAj" +
    "MSIsIk1hcnZlbC9FeGNhbGlidXIgKDIwMTkpL0V4Y2FsaWJ1ciAoMjAxOSkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21h" +
    "cnZlbGRhdGFiYXNlL2ltYWdlcy8zLzM3L0V4Y2FsaWJ1cl9Wb2xfNF8xX0V2ZXJ5X011dGFudF9FdmVyX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9j" +
    "Yj0yMDE5MTAyMDAyMDYyOCJdLFsiWC1Gb3JjZSAjMSIsIk1hcnZlbC9YLUZvcmNlICgyMDE5KS9YLUZvcmNlICgyMDE5KSAjMS5wZGYiLCJodHRwczovL3N0" +
    "YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2IvYjUvWC1Gb3JjZV9Wb2xfNl8xX0V2ZXJ5X011dGFudF9FdmVyX1Zhcmlh" +
    "bnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE5MTExMDA0MTE1MiJdLFsiTmV3IE11dGFudHMgIzEiLCJNYXJ2ZWwvTmV3IE11dGFudHMgKDIwMTkpL05l" +
    "dyBNdXRhbnRzICgyMDE5KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzkvOTUvTmV3" +
    "X011dGFudHNfVm9sXzRfMV9FdmVyeV9NdXRhbnRfRXZlcl9WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTEwMTMxMTM3MDMiXSxbIkZhbGxl" +
    "biBBbmdlbHMgIzEiLCJNYXJ2ZWwvRmFsbGVuIEFuZ2VscyAoMjAxOSkvRmFsbGVuIEFuZ2VscyAoMjAxOSkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lr" +
    "aWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy84LzgwL0ZhbGxlbl9BbmdlbHNfVm9sXzJfMV9FdmVyeV9NdXRhbnRfRXZlcl9WYXJpYW50" +
    "LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTExMTAwMjQ5MTkiXV19XSwiQ2xheXRvbiBDcmFpbiI6W3siaWQiOiJjbGF5dG9uLWNyYWluLXZlbm9tdmVy" +
    "c2UiLCJuYW1lIjoiVmVub212ZXJzZSIsInBhcnRzIjoiNS1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIlZlbm9tdmVyc2UgIzEiLCJNYXJ2ZWwvVmVub212" +
    "ZXJzZSAoMjAxNykvVmVub212ZXJzZSAoMjAxNykgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2lt" +
    "YWdlcy8yLzJiL1Zlbm9tdmVyc2VfVm9sXzFfMV9DcmFpbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJWZW5vbXZlcnNlICMyIiwiTWFydmVsL1Zlbm9t" +
    "dmVyc2UgKDIwMTcpL1Zlbm9tdmVyc2UgKDIwMTcpICMyLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9p" +
    "bWFnZXMvNy83MC9WZW5vbXZlcnNlX1ZvbF8xXzJfQ3JhaW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiVmVub212ZXJzZSAjMyIsIk1hcnZlbC9WZW5v" +
    "bXZlcnNlICgyMDE3KS9WZW5vbXZlcnNlICgyMDE3KSAjMy5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2Uv" +
    "aW1hZ2VzLzIvMmIvVmVub212ZXJzZV9Wb2xfMV8zX0NyYWluX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIlZlbm9tdmVyc2UgIzQiLCJNYXJ2ZWwvVmVu" +
    "b212ZXJzZSAoMjAxNykvVmVub212ZXJzZSAoMjAxNykgIzQucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNl" +
    "L2ltYWdlcy82LzZiL1Zlbm9tdmVyc2VfVm9sXzFfNF9DcmFpbl9Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJWZW5vbXZlcnNlICM1IiwiTWFydmVsL1Zl" +
    "bm9tdmVyc2UgKDIwMTcpL1Zlbm9tdmVyc2UgKDIwMTcpICM1LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFz" +
    "ZS9pbWFnZXMvNS81Mi9WZW5vbXZlcnNlX1ZvbF8xXzVfQ3JhaW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdXX0seyJpZCI6ImNsYXl0b24tY3JhaW4tYXNt" +
    "IiwibmFtZSI6IkFtYXppbmcgU3BpZGVyLU1hbiIsInBhcnRzIjoiNS1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltbIkFtYXppbmcgU3BpZGVyLU1hbiAjNzk2" +
    "IiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxNSkvQW1hemluZyBTcGlkZXItTWFuICgyMDE1KSAjNzk2LnBkZiIsImh0dHBzOi8vc3RhdGljLndp" +
    "a2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZC9kMi9BbWF6aW5nX1NwaWRlci1NYW5fVm9sXzRfNzk2X0NvbWljWHBvc3VyZV9FeGNs" +
    "dXNpdmVfQ3JhaW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxODAyMTYwMDA4MTkiXSxbIkFtYXppbmcgU3BpZGVyLU1h" +
    "biAjNzk3IiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxNSkvQW1hemluZyBTcGlkZXItTWFuICgyMDE1KSAjNzk3LnBkZiIsImh0dHBzOi8vc3Rh" +
    "dGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvNi82Zi9BbWF6aW5nX1NwaWRlci1NYW5fVm9sXzRfNzk3X0NvbWljWHBvc3Vy" +
    "ZV9FeGNsdXNpdmVfQ3JhaW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyMTAyMjMyMjIxMDUiXSxbIkFtYXppbmcgU3Bp" +
    "ZGVyLU1hbiAjNzk4IiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxNSkvQW1hemluZyBTcGlkZXItTWFuICgyMDE1KSAjNzk4LnBkZiIsImh0dHBz" +
    "Oi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMS8xZC9BbWF6aW5nX1NwaWRlci1NYW5fVm9sXzRfNzk4X0NvbWlj" +
    "WHBvc3VyZV9FeGNsdXNpdmVfQ3JhaW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxODAzMTAwMjI3MzMiXSxbIkFtYXpp" +
    "bmcgU3BpZGVyLU1hbiAjNzk5IiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxNSkvQW1hemluZyBTcGlkZXItTWFuICgyMDE1KSAjNzk5LnBkZiIs" +
    "Imh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvOS85Yy9BbWF6aW5nX1NwaWRlci1NYW5fVm9sXzRfNzk5" +
    "X0NvbWljWHBvc3VyZV9FeGNsdXNpdmVfQ3JhaW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyMTAyMjMyMjM1MjUiXSxb" +
    "IkFtYXppbmcgU3BpZGVyLU1hbiAjODAwIiwiTWFydmVsL0FtYXppbmcgU3BpZGVyLU1hbiAoMjAxNSkvQW1hemluZyBTcGlkZXItTWFuICgyMDE1KSAjODAw" +
    "LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvOS85MS9BbWF6aW5nX1NwaWRlci1NYW5fVm9s" +
    "XzRfODAwX0NvbWljWHBvc3VyZV9FeGNsdXNpdmVfQ3JhaW5fQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTExMTMxNTMz" +
    "NTAiXV19XSwiU2ltb25lIEJpYW5jaGkiOlt7ImlkIjoic2ltb25lLWJpYW5jaGktc2VjcmV0LXdhcnMiLCJuYW1lIjoiU2VjcmV0IFdhcnMiLCJwYXJ0cyI6" +
    "IjgtUGFydCIsImNvbHMiOjQsIm5vdGUiOiIyw5c0IEdyaWQgwrcgVG9wOiAjMSwgIzIsICMzLCAjNCDCtyBCb3R0b206ICM1LCAjNiwgIzcsICM4IiwiaXRl" +
    "bXMiOltbIlNlY3JldCBXYXJzICMxIiwiTWFydmVsL1NlY3JldCBXYXJzICgyMDE1KS9TZWNyZXQgV2FycyAoMjAxNSkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0" +
    "aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8wLzAyL1NlY3JldF9XYXJzX1ZvbF8xXzFfQmlhbmNoaV9WYXJpYW50LmpwZyJd" +
    "LFsiU2VjcmV0IFdhcnMgIzIiLCJNYXJ2ZWwvU2VjcmV0IFdhcnMgKDIwMTUpL1NlY3JldCBXYXJzICgyMDE1KSAjMi5wZGYiLCJodHRwczovL3N0YXRpYy53" +
    "aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2YvZmUvU2VjcmV0X1dhcnNfVm9sXzFfMl9CaWFuY2hpX1ZhcmlhbnQuanBnIl0sWyJT" +
    "ZWNyZXQgV2FycyAjMyIsIk1hcnZlbC9TZWNyZXQgV2FycyAoMjAxNSkvU2VjcmV0IFdhcnMgKDIwMTUpICMzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lh" +
    "Lm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvYS9hYy9TZWNyZXRfV2Fyc19Wb2xfMV8zX0JpYW5jaGlfVmFyaWFudC5qcGciXSxbIlNlY3Jl" +
    "dCBXYXJzICM0IiwiTWFydmVsL1NlY3JldCBXYXJzICgyMDE1KS9TZWNyZXQgV2FycyAoMjAxNSkgIzQucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9j" +
    "b29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy84LzhmL1NlY3JldF9XYXJzX1ZvbF8xXzRfQmlhbmNoaV9WYXJpYW50LmpwZyJdLFsiU2VjcmV0IFdh" +
    "cnMgIzUiLCJNYXJ2ZWwvU2VjcmV0IFdhcnMgKDIwMTUpL1NlY3JldCBXYXJzICgyMDE1KSAjNS5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tp" +
    "ZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzgvOGEvU2VjcmV0X1dhcnNfVm9sXzFfNV9CaWFuY2hpX1ZhcmlhbnQuanBnIl0sWyJTZWNyZXQgV2FycyAj" +
    "NiIsIk1hcnZlbC9TZWNyZXQgV2FycyAoMjAxNSkvU2VjcmV0IFdhcnMgKDIwMTUpICM2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5l" +
    "dC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvOS85OC9TZWNyZXRfV2Fyc19Wb2xfMV82X0JpYW5jaGlfQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiU2VjcmV0" +
    "IFdhcnMgIzciLCJNYXJ2ZWwvU2VjcmV0IFdhcnMgKDIwMTUpL1NlY3JldCBXYXJzICgyMDE1KSAjNy5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nv" +
    "b2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzL2EvYTEvU2VjcmV0X1dhcnNfVm9sXzFfN19CaWFuY2hpX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxb" +
    "IlNlY3JldCBXYXJzICM4IiwiTWFydmVsL1NlY3JldCBXYXJzICgyMDE1KS9TZWNyZXQgV2FycyAoMjAxNSkgIzgucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lr" +
    "aWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy82LzY0L1NlY3JldF9XYXJzX1ZvbF8xXzhfQmlhbmNoaV9Db25uZWN0aW5nX1ZhcmlhbnQu" +
    "anBnIl1dfSx7ImlkIjoic2ltb25lLWJpYW5jaGktaXJvbi1tYW4tMjAyMCIsIm5hbWUiOiJJcm9uIE1hbiAyMDIwIiwicGFydHMiOiI2LVBhcnQiLCJjb2xz" +
    "IjowLCJpdGVtcyI6W1siSXJvbiBNYW4gMjAyMCAjMSIsIk1hcnZlbC9Jcm9uIE1hbiAyMDIwICgyMDIwKS9Jcm9uIE1hbiAyMDIwICgyMDIwKSAjMS5wZGYi" +
    "LCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzQvNDEvSXJvbl9NYW5fMjAyMF9Wb2xfMl8xX0JpYW5j" +
    "aGlfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyMDAxMTIyMzA2NDYiXSxbIklyb24gTWFuIDIwMjAgIzIiLCJNYXJ2ZWwv" +
    "SXJvbiBNYW4gMjAyMCAoMjAyMCkvSXJvbiBNYW4gMjAyMCAoMjAyMCkgIzIucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZl" +
    "bGRhdGFiYXNlL2ltYWdlcy82LzZjL0lyb25fTWFuXzIwMjBfVm9sXzJfMl9CaWFuY2hpX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0" +
    "P2NiPTIwMjAwMjA2MjA1MDI1Il0sWyJJcm9uIE1hbiAyMDIwICMzIiwiTWFydmVsL0lyb24gTWFuIDIwMjAgKDIwMjApL0lyb24gTWFuIDIwMjAgKDIwMjAp" +
    "ICMzLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvMC8wMy9Jcm9uX01hbl8yMDIwX1ZvbF8y" +
    "XzNfQmlhbmNoaV9Db25uZWN0aW5nX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDIwMDIyNzE5Mzc0MSJdLFsiSXJvbiBNYW4gMjAyMCAjNCIs" +
    "Ik1hcnZlbC9Jcm9uIE1hbiAyMDIwICgyMDIwKS9Jcm9uIE1hbiAyMDIwICgyMDIwKSAjNC5wZGYiLCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5u" +
    "ZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzcvNzAvSXJvbl9NYW5fMjAyMF9Wb2xfMl80X0JpYW5jaGlfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lv" +
    "bi9sYXRlc3Q/Y2I9MjAyMDA0MDcwMDE3MDkiXSxbIklyb24gTWFuIDIwMjAgIzUiLCJNYXJ2ZWwvSXJvbiBNYW4gMjAyMCAoMjAyMCkvSXJvbiBNYW4gMjAy" +
    "MCAoMjAyMCkgIzUucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy8wLzAzL0lyb25fTWFuXzIw" +
    "MjBfVm9sXzJfNV9CaWFuY2hpX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjAwNzIzMDQ0NjQyIl0sWyJJcm9uIE1hbiAy" +
    "MDIwICM2IiwiTWFydmVsL0lyb24gTWFuIDIwMjAgKDIwMjApL0lyb24gTWFuIDIwMjAgKDIwMjApICM2LnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5v" +
    "Y29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvZS9lYi9Jcm9uX01hbl8yMDIwX1ZvbF8yXzZfQmlhbmNoaV9Db25uZWN0aW5nX1ZhcmlhbnQuanBn" +
    "L3JldmlzaW9uL2xhdGVzdD9jYj0yMDIwMDgyMjA1MzQ0MCJdXX1dLCJNYXJrIEJyb29rcyI6W3siaWQiOiJtYXJrLWJyb29rcy14bWVuLWZhbnRhc3RpYy1m" +
    "b3VyIiwibmFtZSI6IlgtTWVuL0ZhbnRhc3RpYyBGb3VyIiwicGFydHMiOiI0LVBhcnQiLCJjb2xzIjoyLCJub3RlIjoiMsOXMiBHcmlkIMK3IFRvcDogIzEs" +
    "ICMyIMK3IEJvdHRvbTogIzMsICM0IiwiaXRlbXMiOltbIlgtTWVuL0ZhbnRhc3RpYyBGb3VyICMxIiwiTWFydmVsL1gtTWVuIC0gRmFudGFzdGljIEZvdXIg" +
    "KDIwMjApL1gtTWVuIC0gRmFudGFzdGljIEZvdXIgKDIwMjApICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRh" +
    "YmFzZS9pbWFnZXMvZS9lZi9YLU1lbl9GYW50YXN0aWNfRm91cl9Wb2xfMl8xX0Jyb29rc19Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl0sWyJYLU1lbi9GYW50" +
    "YXN0aWMgRm91ciAjMiIsIk1hcnZlbC9YLU1lbiAtIEZhbnRhc3RpYyBGb3VyICgyMDIwKS9YLU1lbiAtIEZhbnRhc3RpYyBGb3VyICgyMDIwKSAjMi5wZGYi" +
    "LCJodHRwczovL3N0YXRpYy53aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzMvMzgvWC1NZW5fRmFudGFzdGljX0ZvdXJfVm9sXzJf" +
    "Ml9Ccm9va3NfQ29ubmVjdGluZ19WYXJpYW50LmpwZyJdLFsiWC1NZW4vRmFudGFzdGljIEZvdXIgIzMiLCJNYXJ2ZWwvWC1NZW4gLSBGYW50YXN0aWMgRm91" +
    "ciAoMjAyMCkvWC1NZW4gLSBGYW50YXN0aWMgRm91ciAoMjAyMCkgIzMucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRh" +
    "dGFiYXNlL2ltYWdlcy8yLzJjL1gtTWVuX0ZhbnRhc3RpY19Gb3VyX1ZvbF8yXzNfQnJvb2tzX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGciXSxbIlgtTWVuL0Zh" +
    "bnRhc3RpYyBGb3VyICM0IiwiTWFydmVsL1gtTWVuIC0gRmFudGFzdGljIEZvdXIgKDIwMjApL1gtTWVuIC0gRmFudGFzdGljIEZvdXIgKDIwMjApICM0LnBk" +
    "ZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvOS85OC9YLU1lbl9GYW50YXN0aWNfRm91cl9Wb2xf" +
    "Ml80X0Jyb29rc19Db25uZWN0aW5nX1ZhcmlhbnQuanBnIl1dfSx7ImlkIjoibWFyay1icm9va3MtaG91c2Utb2YteCIsIm5hbWUiOiJIb3VzZSBvZiBYIC8g" +
    "UG93ZXJzIG9mIFgiLCJwYXJ0cyI6IjItUGFydCIsImNvbHMiOjAsIml0ZW1zIjpbWyJIb3VzZSBvZiBYICMxIiwiTWFydmVsL0hvdXNlIE9mIFggKDIwMTkp" +
    "L0hvdXNlIE9mIFggKDIwMTkpICMxLnBkZiIsImh0dHBzOi8vc3RhdGljLndpa2lhLm5vY29va2llLm5ldC9tYXJ2ZWxkYXRhYmFzZS9pbWFnZXMvOS85Yy9I" +
    "b3VzZV9vZl9YX1ZvbF8xXzFfQnJvb2tzX0Nvbm5lY3RpbmdfVmlyZ2luX1ZhcmlhbnQuanBnL3JldmlzaW9uL2xhdGVzdD9jYj0yMDE5MDcyNTEzMjY1MiJd" +
    "LFsiUG93ZXJzIG9mIFggIzEiLCJNYXJ2ZWwvUG93ZXJzIE9mIFggKDIwMTkpL1Bvd2VycyBPZiBYICgyMDE5KSAjMS5wZGYiLCJodHRwczovL3N0YXRpYy53" +
    "aWtpYS5ub2Nvb2tpZS5uZXQvbWFydmVsZGF0YWJhc2UvaW1hZ2VzLzgvODcvUG93ZXJzX29mX1hfVm9sXzFfMV9Ccm9va3NfQ29ubmVjdGluZ19WYXJpYW50" +
    "LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAxOTA5MDgwMzI5MDUiXV19LHsiaWQiOiJtYXJrLWJyb29rcy1mYWxsLW9mLXRoZS1ob3VzZS1vZi14IiwibmFt" +
    "ZSI6IkZhbGwgb2YgdGhlIEhvdXNlIG9mIFggLyBSaXNlIG9mIHRoZSBQb3dlcnMgb2YgWCIsInBhcnRzIjoiMi1QYXJ0IiwiY29scyI6MCwiaXRlbXMiOltb" +
    "IkZhbGwgb2YgdGhlIEhvdXNlIG9mIFggIzEiLCJNYXJ2ZWwvRmFsbCBPZiBUaGUgSG91c2UgT2YgWCAoMjAyNCkvRmFsbCBvZiB0aGUgSG91c2Ugb2YgWCAo" +
    "MjAyNCkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9mL2YyL0ZhbGxfb2ZfdGhlX0hv" +
    "dXNlX29mX1hfVm9sXzFfMV9Ccm9va3NfQ29ubmVjdGluZ19WYXJpYW50LmpwZy9yZXZpc2lvbi9sYXRlc3Q/Y2I9MjAyMzEyMzEwMzIwNDciXSxbIlJpc2Ug" +
    "b2YgdGhlIFBvd2VycyBvZiBYICMxIiwiTWFydmVsL1Jpc2UgT2YgVGhlIFBvd2VycyBPZiBYICgyMDI0KS9SaXNlIG9mIHRoZSBQb3dlcnMgb2YgWCAoMjAy" +
    "NCkgIzEucGRmIiwiaHR0cHM6Ly9zdGF0aWMud2lraWEubm9jb29raWUubmV0L21hcnZlbGRhdGFiYXNlL2ltYWdlcy9kL2RmL1Jpc2Vfb2ZfdGhlX1Bvd2Vy" +
    "c19vZl9YX1ZvbF8xXzFfQnJvb2tzX0Nvbm5lY3RpbmdfVmFyaWFudC5qcGcvcmV2aXNpb24vbGF0ZXN0P2NiPTIwMjQwMTA3MDM1OTUyIl1dfV19"

/// The decoded CX_SETS, keyed by artist, in the web's order.
func khCXSets() -> [(artist: String, sets: [KHCXSet])] {
    struct Cache { static let value = khDecodeCXSets() }
    return Cache.value
}

private func khDecodeCXSets() -> [(artist: String, sets: [KHCXSet])] {
    guard let data = Data(base64Encoded: khCXSetsB64),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
    // Artist order follows the web object's insertion order,
    // which JSONSerialization does not preserve — so the
    // order is pinned here, exactly as in home.js.
    let artistOrder = ["Russell Dauterman", "Gabriele Dell'Otto", "Alex Ross",
                       "Arthur Adams", "Phil Noto", "R.B. Silva", "Leinil Francis Yu",
                       "Mark Bagley", "Clayton Crain", "Simone Bianchi", "Mark Brooks"]
    return artistOrder.compactMap { artist in
        guard let rawSets = obj[artist] as? [Any] else { return nil }
        let sets = rawSets.compactMap { raw -> KHCXSet? in
            guard let s = raw as? [String: Any], let id = s["id"] as? String,
                  let name = s["name"] as? String else { return nil }
            let items = (s["items"] as? [Any] ?? []).compactMap { iraw -> KHCXItem? in
                guard let parts = iraw as? [Any], parts.count >= 2,
                      let label = parts[0] as? String, let rel = parts[1] as? String else { return nil }
                return KHCXItem(label: label, relPath: rel,
                                imageURL: parts.count > 2 ? parts[2] as? String : nil)
            }
            let suffix = s["suffix"] as? String
            let title = (s["title"] as? String) ?? (name + (suffix ?? " Connecting Variants"))
            return KHCXSet(id: id, name: name, suffix: suffix,
                           theme: (s["theme"] as? Bool) ?? false, items: items, title: title,
                           cols: (s["cols"] as? NSNumber)?.intValue ?? 0,
                           nodl: (s["nodl"] as? Bool) ?? false,
                           note: s["note"] as? String)
        }
        return (artist: artist, sets: sets)
    }
}

// MARK: - Shared regex + book-name helpers (moved from
// SearchMatcher so the test-target model files can use them)

// MARK: - Regex helpers (JS RegExp, case-insensitive unless noted)

final class KHRegexes {
    static let shared = KHRegexes()
    private var cache: [String: NSRegularExpression] = [:]
    private let cacheLock = NSLock()

    func re(_ pattern: String, caseInsensitive: Bool = true) -> NSRegularExpression? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        let key = (caseInsensitive ? "i:" : "s:") + pattern
        if let hit = cache[key] { return hit }
        let r = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
        if let r { cache[key] = r }
        return r
    }

    func test(_ pattern: String, _ s: String, caseInsensitive: Bool = true) -> Bool {
        guard let r = re(pattern, caseInsensitive: caseInsensitive) else { return false }
        return r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// First match's capture groups (index 0 = whole match), or nil.
    func groups(_ pattern: String, _ s: String, caseInsensitive: Bool = true) -> [String?]? {
        guard let r = re(pattern, caseInsensitive: caseInsensitive),
              let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i -> String? in
            let rg = m.range(at: i)
            guard rg.location != NSNotFound, let swiftRange = Range(rg, in: s) else { return nil }
            return String(s[swiftRange])
        }
    }

    /// Global replace with a per-match transform (JS replace with a
    /// function callback). Groups are passed like JS arguments.
    func replace(_ s: String, _ pattern: String, caseInsensitive: Bool = true,
                 _ transform: (String, [String?]) -> String) -> String {
        guard let r = re(pattern, caseInsensitive: caseInsensitive) else { return s }
        let matches = r.matches(in: s, range: NSRange(s.startIndex..., in: s))
        if matches.isEmpty { return s }
        var out = ""
        var cursor = s.startIndex
        for m in matches {
            guard let whole = Range(m.range, in: s) else { continue }
            out += s[cursor..<whole.lowerBound]
            let groups: [String?] = (0..<m.numberOfRanges).map { i -> String? in
                let rg = m.range(at: i)
                guard rg.location != NSNotFound, let swiftRange = Range(rg, in: s) else { return nil }
                return String(s[swiftRange])
            }
            out += transform(String(s[whole]), groups)
            cursor = whole.upperBound
        }
        out += s[cursor...]
        return out
    }

    /// Split on a regex separator (JS String.split with a RegExp).
    func split(_ s: String, _ pattern: String) -> [String] {
        guard let r = re(pattern) else { return [s] }
        let matches = r.matches(in: s, range: NSRange(s.startIndex..., in: s))
        if matches.isEmpty { return [s] }
        var out: [String] = []
        var cursor = s.startIndex
        for m in matches {
            guard let rg = Range(m.range, in: s) else { continue }
            out.append(String(s[cursor..<rg.lowerBound]))
            cursor = rg.upperBound
        }
        out.append(String(s[cursor...]))
        return out
    }
}

private let khDroids: Set<String> = ["C-3PO", "K-2SO", "R2-D2", "BB-8", "IG-88", "4-LOM", "BT-1", "L3-37",
                                      "R5-D4", "IG-11", "BD-1", "BB-9E", "R4-P17", "C1-10P", "AP-5", "R2-KT",
                                      "0-0-0", "BT-16", "IG-100", "R7-A7", "3PO"]

/// dispName(n): display-name normalization (ordinals, droid names, dotted
/// acronyms, DC casing).
func khDispName(_ input: String) -> String {
    let rx = KHRegexes.shared
    var n = input
    n = rx.replace(n, #"\b(\d+)(st|nd|rd|th)\b"#) { _, g in (g[1] ?? "") + (g[2] ?? "").lowercased() }
    n = rx.replace(n, #"[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*"#) { m, _ in
        let u = m.uppercased()
        return (khDroids.contains(u) && rx.test(#"\d"#, u)) ? u : m
    }
    n = rx.replace(n, #"9\s*-\s*11 20th Anniversary Tribute\s*[:\-]\s*The Four Fives"#) { _, _ in
        "9/11 20th Anniversary Tribute: The Four Fives"
    }
    n = rx.replace(n, #"(^|[\s(\["'\/-])((?:[A-Za-z]\.){2,}(?:[A-Za-z](?![A-Za-z]))?)"#, caseInsensitive: false) { _, g in
        (g[1] ?? "") + (g[2] ?? "").uppercased()
    }
    n = rx.replace(n, #"\bdc\b"#) { _, _ in "DC" }
    return n
}

/// bookName(p): the file's display title (dispName of the base name,
/// .pdf stripped — only .pdf, as on the web).
func khBookName(_ p: String) -> String {
    let last = p.split(separator: "/").last.map(String.init) ?? p
    let stripped = KHRegexes.shared.replace(last, #"\.pdf$"#) { _, _ in "" }
    return khDispName(stripped)
}
