import Foundation

// MARK: - Online reader model (Phase 3, Dec 30 2026)
//
// Pure logic for the unified native reader, Foundation-only so
// the test bundle compiles it directly. The wire shapes mirror
// the web reader (src/client/reader.js): byte ranges come from
// /api/pdf?path=&rev=&start=&end= with INCLUSIVE ends (the same
// math BackgroundDownloadManager.startNextChunk uses), and
// progress saves carry a per-session sid + a monotonically
// increasing seq so the server can drop stale saves.

/// Inclusive [start, end] byte ranges covering `size` bytes in
/// chunks of at most `chunkSize`.
func khChunkRanges(size: Int64, chunkSize: Int64) -> [(start: Int64, end: Int64)] {
    guard size > 0, chunkSize > 0 else { return [] }
    var out: [(start: Int64, end: Int64)] = []
    var start: Int64 = 0
    while start < size {
        out.append((start: start, end: min(size - 1, start + chunkSize - 1)))
        start += chunkSize
    }
    return out
}

/// One progress save, in the web reader's body shape.
struct KHProgressSave: Equatable {
    var id: String
    var path: String
    var title: String
    var page: Int          // 1-based, as the web saves it
    var pages: Int
    var finished: Bool
    var sid: String
    var seq: Int
    var panel: Int = 0                 // guided step index (the web saves it)
    var rect: KHPanelRect? = nil       // guided step rect (ditto)
    var mode: String = "page"          // "guided" | "page"

    var body: [String: Any] {
        ["id": id, "path": path, "title": title, "page": page,
         "panel": panel,
         "rect": rect.map { ["x": $0.x, "y": $0.y, "w": $0.w, "h": $0.h] } ?? NSNull(),
         "finished": finished,
         "pages": pages, "mode": mode, "sid": sid, "seq": seq]
    }
}

/// The finished rule for page mode: the reader is finished when
/// it is showing the last page (the web's atEnd in page mode).
func khReaderFinished(page: Int, pages: Int) -> Bool {
    pages > 0 && page >= pages
}

/// Assemble a save for a 0-based page index (what PDFKit reports)
/// with the caller's session stamp.
func khProgressSave(id: String, path: String, title: String,
                    pageIndex: Int, pageCount: Int,
                    sid: String, seq: Int) -> KHProgressSave {
    let page = pageIndex + 1
    return KHProgressSave(id: id, path: path, title: title, page: page,
                          pages: pageCount,
                          finished: khReaderFinished(page: page, pages: pageCount),
                          sid: sid, seq: seq)
}

// MARK: - Guided (panel) mode

/// One panel rect in normalized page coordinates (0..1), the
/// detector's output shape. A rect may carry a `shape` polygon in
/// the web data; native framing uses the rect only.
struct KHPanelRect: Equatable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double

    static let wholePage = KHPanelRect(x: 0, y: 0, w: 1, h: 1)
}

/// The steps for one page: the panels in reading order plus the
/// detector's fallback/gutter markers, mirroring the web's det
/// record ({ panels, fallback, gutter }).
struct KHPageSteps: Equatable {
    var panels: [KHPanelRect]
    var fallback: String?
    var gutter: String?
}

/// Parse one page's steps from the /api/meta panels payload or a
/// detector result (same {panels, fallback, gutter} shape).
/// (Local JSON helpers keep this file standalone for the test
/// bundle, like the other model files.)
private func rmJArr(_ v: Any?) -> [Any] { v as? [Any] ?? [] }
private func rmJDict(_ v: Any?) -> [String: Any] { v as? [String: Any] ?? [:] }
private func rmJStr(_ v: Any?) -> String? { v as? String }
private func rmJNum(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

func khParsePageSteps(_ obj: [String: Any]) -> KHPageSteps? {
    let panels = rmJArr(obj["panels"]).compactMap { raw -> KHPanelRect? in
        let r = rmJDict(raw)
        guard let x = rmJNum(r["x"]), let y = rmJNum(r["y"]),
              let w = rmJNum(r["w"]), let h = rmJNum(r["h"]) else { return nil }
        return KHPanelRect(x: x, y: y, w: w, h: h)
    }
    // A steps record always carries at least one panel (the
    // web's writers never store an empty page); anything else
    // is not a steps payload.
    if panels.isEmpty { return nil }
    return KHPageSteps(panels: panels,
                       fallback: rmJStr(obj["fallback"]),
                       gutter: rmJStr(obj["gutter"]))
}

/// Where a page's steps come from, in the web reader's order
/// (loadPage): a hand correction wins, then the cover rule, then
/// the server-cached panels, then live detection — and when
/// detection does not apply, the whole page is the only step.
enum KHStepsSource: Equatable {
    case fix, cover, cached, detect, wholePage
}

func khStepsSource(page: Int, hasFix: Bool, hasCached: Bool,
                   isMagazine: Bool, mode: String) -> KHStepsSource {
    if hasFix { return .fix }
    if page == 1 { return .cover }
    if hasCached { return .cached }
    // shouldDetectPanels(kind, mode, page, cached: false): a
    // magazine outside Guided never detects (its steps are only
    // ever resolved when Guided asks for them, which is the web's
    // ensureDetected path — so in guided mode detection applies).
    if isMagazine && mode != "guided" { return .wholePage }
    return .detect
}

/// The finished rule in Guided: the book ends at the last step of
/// the last page (the web's atEnd in guided mode).
func khGuidedFinished(page: Int, pages: Int, panel: Int, stepsOnPage: Int) -> Bool {
    pages > 0 && page >= pages && stepsOnPage > 0 && panel >= stepsOnPage - 1
}

/// The web reader's default mode (reading.js defaultMode):
/// Guided for comics, Full Page for magazines.
func khDefaultReaderMode(isMagazine: Bool) -> String {
    isMagazine ? "page" : "guided"
}

/// Where an online read should resume: the server's saved page
/// (cross-device truth) when it is ahead of the device-local
/// page; otherwise the local page. Both are 0-based indices;
/// finished books start over at 0.
func khResumeIndex(serverPage: Int?, serverFinished: Bool,
                   localIndex: Int, pageCount: Int) -> Int {
    if serverFinished { return 0 }
    var idx = localIndex
    if let serverPage {
        idx = max(idx, serverPage - 1)
    }
    if pageCount > 0 {
        idx = min(max(idx, 0), pageCount - 1)
    }
    return max(idx, 0)
}
