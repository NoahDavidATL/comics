import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// MARK: - Online reader model (Phase 3, Dec 30 2026)
//
// Pure logic for the unified native reader, Foundation-only so
// the test bundle compiles it directly. The wire shapes mirror
// the web reader (src/client/reader.js): byte ranges come from
// /api/pdf?path=&rev=&start=&end= with INCLUSIVE ends (the same
// math BackgroundDownloadManager.startNextChunk uses), and
// progress saves carry a per-session sid + a monotonically
// increasing seq so the server can drop stale saves.


/// Why an online comic failed to load, shown under the Retry button.
enum KHComicLoadKind: Equatable {
    case offline
    case server
    case changed
    case incomplete
}

struct KHComicLoadError: Error {
    var kind: KHComicLoadKind
}

func khComicLoadFailureReason(_ error: Error) -> String {
    if let load = error as? KHComicLoadError {
        switch load.kind {
        case .offline:
            return "Couldn't load this comic. You're offline."
        case .changed:
            return "Couldn't load this comic. The file changed."
        case .incomplete:
            return "Couldn't load this comic. The download was incomplete."
        case .server:
            return "Couldn't load this comic. Server error."
        }
    }
    let ns = error as NSError
    if ns.domain == NSURLErrorDomain {
        switch ns.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed:
            return "Couldn't load this comic. You're offline."
        default:
            return "Couldn't load this comic. Server error."
        }
    }
    return "Couldn't load this comic. Server error."
}

// The server returns at most 4 MB per /api/pdf range (was 8 MB).
// Shared by background downloads and the online reader.
let khComicChunkSize: Int64 = 4 * 1024 * 1024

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

/// A panel's shaped outline (the web's shape record):
/// `v` = the visible polygons, `c` = optional cutouts, each
/// polygon a flat [x0, y0, x1, y1, …] list in normalized
/// page coordinates — exactly the wire shape panels.js
/// emits and src/lib/store.js cleanShape validates.
struct KHPanelShape: Equatable {
    var v: [[Double]]
    var c: [[Double]]? = nil
}

/// One panel rect in normalized page coordinates (0..1), the
/// detector's output shape. A rect may carry a `shape` (its
/// non-rectangular outline).
///
/// Item H #7: the shape used to be STRIPPED here at parse —
/// and because the reader POSTs its detected pages to the
/// SHARED /api/panels cache, natively-detected pages entered
/// the cache shapeless and degraded later WEB reads of the
/// same book. The shape now round-trips: parse keeps it, the
/// POST payload re-emits it. (Native guided framing still
/// frames the rect; shaped masks remain a named limit.)
struct KHPanelRect: Equatable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double
    var shape: KHPanelShape? = nil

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

/// cleanShape's validity rules, mirrored: a polygon is a
/// flat list of 6...80 numbers (even count); v must hold at
/// least one valid polygon or the shape is dropped whole.
private func khParsePanelShape(_ raw: Any?) -> KHPanelShape? {
    let s = rmJDict(raw)
    if s.isEmpty { return nil }
    func poly(_ v: Any?) -> [Double]? {
        let a = rmJArr(v).compactMap { rmJNum($0) }
        guard a.count >= 6, a.count <= 80, a.count % 2 == 0,
              rmJArr(v).count == a.count else { return nil }
        return a
    }
    func list(_ v: Any?) -> [[Double]] {
        Array(rmJArr(v).prefix(24)).compactMap { poly($0) }
    }
    let v = list(s["v"])
    if v.isEmpty { return nil }
    let c = list(s["c"])
    return KHPanelShape(v: v, c: c.isEmpty ? nil : c)
}

func khParsePageSteps(_ obj: [String: Any]) -> KHPageSteps? {
    let panels = rmJArr(obj["panels"]).compactMap { raw -> KHPanelRect? in
        let r = rmJDict(raw)
        guard let x = rmJNum(r["x"]), let y = rmJNum(r["y"]),
              let w = rmJNum(r["w"]), let h = rmJNum(r["h"]) else { return nil }
        return KHPanelRect(x: x, y: y, w: w, h: h,
                           shape: khParsePanelShape(r["shape"]))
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

// MARK: - End of book / Up Next (§6)
//
// The web reader's end card (reader.js fetchNextBook /
// endNext / leaveBook + reading.js orderNext): reaching the
// end arms the card; a second Next past the 300 ms guard
// leaves — to the next book when there is one, else back to
// the library. The next book comes from the Reading Order
// record when the book was opened from one (the order's next
// not-finished book, resolved through /api/next?to=), else
// from /api/next (the next book in the same folder).

struct KHNextBook: Equatable {
    var nextPath: String? = nil
    var nextTitle: String? = nil
    var nextCover: String? = nil
    var folderName: String = ""
    var order: Bool = false
    var orderEnd: Bool = false
}

/// Parse a GET /api/next payload: { next: {path, title,
/// cover?} | null, folder, folderName, order? }.
func khParseNextBook(_ obj: [String: Any]) -> KHNextBook {
    var out = KHNextBook()
    if let next = obj["next"] as? [String: Any] {
        out.nextPath = next["path"] as? String
        out.nextTitle = next["title"] as? String
        out.nextCover = next["cover"] as? String
    }
    out.folderName = (obj["folderName"] as? String) ?? ""
    out.order = (obj["order"] as? NSNumber)?.boolValue ?? false
    return out
}

struct KHOrderNext: Equatable {
    var to: String?
    var end: Bool
}

/// orderNext(record, path, isDone): the step after `path` in
/// a Reading Order record's paths. With an isDone test, a
/// finished `to` is skipped forward to the first unfinished
/// book after it. nil when the record does not contain path.
func khOrderNext(paths: [String], path: String,
                 isDone: ((String) -> Bool)?) -> KHOrderNext? {
    guard let i = paths.firstIndex(of: path) else { return nil }
    var to: String? = i + 1 < paths.count ? paths[i + 1] : nil
    if let isDone, let first = to, isDone(first) {
        for j in (i + 2)..<paths.count {
            if paths[j] != path && !isDone(paths[j]) { to = paths[j]; break }
        }
    }
    return KHOrderNext(to: to, end: to == nil)
}

enum KHEndNextAction: Equatable { case showCard, wait, leave }

/// endNext(): the card hidden → show it; a second Next inside
/// END_GUARD_MS (300) of arming is the same tap → wait; after
/// that, leave the book.
func khEndNextAction(cardVisible: Bool, nowMs: Int, armedMs: Int) -> KHEndNextAction {
    if !cardVisible { return .showCard }
    if nowMs - armedMs < 300 { return .wait }
    return .leave
}

// MARK: - Duo / spread (§6)
//
// facing.js: the Pooh book is the only per-book facing book;
// every other book pairs pages in landscape when facing is
// 'spread' (the default unless prefs say otherwise). Guided
// never pairs on the facing-book path; the web's guided
// spread steps (spread-panels.js) are NOT ported — native
// Guided stays single-page (named deviation).

let khFacingBookPath = "/Documents/Fun & Games/Magazines/TIME/TIME Winnie the Pooh.pdf"

func khIsFacingBook(_ path: String) -> Bool { path == khFacingBookPath }

/// duoActive(): facing wanted AND (landscape OR the facing
/// book outside Guided).
func khDuoActive(facingSpread: Bool, landscape: Bool,
                 isFacingBook: Bool, mode: String) -> Bool {
    if !facingSpread { return false }
    if landscape { return true }
    if isFacingBook && mode != "guided" { return true }
    return false
}

/// A page is "wide" (shown single even in a spread) when its
/// aspect exceeds WIDE = 1.15 (facing.js). PDFKit's two-up
/// does not special-case wide pages — named deviation.
func khIsWidePage(width: Double, height: Double) -> Bool {
    width > 0 && height > 0 && width / height > 1.15
}

/// The saved Reading Order record: the group name and its
/// book paths in order (full paths, as the web stores them).
struct KHReadingOrderRecord: Equatable {
    var name: String
    var paths: [String]
}

private let khROKey = "kh.ro"

func khSaveReadingOrder(name: String, paths: [String]) {
    let obj: [String: Any] = ["g": name, "paths": paths]
    if let data = try? JSONSerialization.data(withJSONObject: obj) {
        UserDefaults.standard.set(data, forKey: khROKey)
    }
}

func khReadingOrder() -> KHReadingOrderRecord? {
    guard let data = UserDefaults.standard.data(forKey: khROKey),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let paths = obj["paths"] as? [String] else { return nil }
    return KHReadingOrderRecord(name: (obj["g"] as? String) ?? "", paths: paths)
}

func khClearReadingOrder() {
    UserDefaults.standard.removeObject(forKey: khROKey)
}

/// The 1-based page a Next (+1) or Previous (-1) should open when
/// two-page spreads are on, matching facing.js spreadStep.
/// Cover (page 1) stands alone, then 2-3, 4-5, and so on.
/// Returns nil when the step would leave the book.
func khSpreadStep(page: Int, pageCount: Int, dir: Int) -> Int? {
    guard page >= 1, page <= pageCount else { return nil }
    let first: Int
    let last: Int
    if page == 1 {
        first = 1
        last = 1
    } else if page % 2 == 0 {
        first = page
        last = (page + 1 <= pageCount) ? page + 1 : page
    } else {
        first = page - 1 >= 2 ? page - 1 : page
        last = page
    }
    let dest = dir > 0 ? last + 1 : first - 1
    if dest < 1 || dest > pageCount { return nil }
    return dest
}

/// Full Page fits comic pages between the reader's top bar and bottom
/// controls so the whole page stays visible. Guided View and Fill Screen
/// keep the full screen.
/// Full Page fits the whole page to the full screen height, whether or not
/// the controls are showing. The controls overlay the comic, so showing or
/// hiding them never resizes or moves the page. (Replaces the earlier
/// between-the-bars fit.)
func khReaderFitsPagesBetweenBars(mode: String, fill: Bool) -> Bool {
    _ = mode
    _ = fill
    return false
}

/// Horizontal insets for the page area: the closed Duo's side rail (and any
/// safe-area side inset) so the page never runs under the rail. Height is
/// always the full screen.
func khReaderPageSideInsets(safeLeft: CGFloat, safeRight: CGFloat,
                            railLeft: CGFloat, railRight: CGFloat) -> (left: CGFloat, right: CGFloat) {
    (max(0, safeLeft, railLeft), max(0, safeRight, railRight))
}

/// A swipe turns the page only when the page is fully zoomed out.
/// While zoomed in, the swipe only pans.
func khReaderSwipeTurnsPage(scale: CGFloat, fitScale: CGFloat) -> Bool {
    guard fitScale > 0, fitScale.isFinite, scale.isFinite else { return true }
    return scale <= fitScale * 1.02
}

/// The rectangle the visible page (or two-page spread) occupies inside a
/// container, aspect-fit. In a two-page spread both pages share one height
/// and meet at the spine, so the pair is one rectangle.
func khReaderFittedPageRect(container: CGSize, pageSize: CGSize, pagesAcross: Int) -> CGRect {
    guard container.width > 0, container.height > 0, pageSize.width > 0, pageSize.height > 0 else {
        return CGRect(origin: .zero, size: container)
    }
    let across = CGFloat(max(1, pagesAcross))
    let content = CGSize(width: pageSize.width * across, height: pageSize.height)
    let scale = min(container.width / content.width, container.height / content.height)
    let size = CGSize(width: content.width * scale, height: content.height * scale)
    return CGRect(x: (container.width - size.width) / 2, y: (container.height - size.height) / 2,
                  width: size.width, height: size.height)
}

/// Where a curl leaf's page image sits inside its half.
/// Two-page spreads: the left page hugs the spine on its right, the right
/// page hugs the spine on its left. Single page: centered.
enum KHCurlLeafAlignment { case center, spineRight, spineLeft }

func khCurlLeafAlignment(leafIndex: Int, leafCount: Int) -> KHCurlLeafAlignment {
    guard leafCount == 2 else { return .center }
    return leafIndex == 0 ? .spineRight : .spineLeft
}

// MARK: - Guided View pinch zoom

/// Pinch zoom for the Guided View panel, matching the web reader: zoom in up
/// to 6x the panel fit, and pinch back out no further than the panel fit.
struct KHGuidedPinchZoom {
    var base: CGRect = .zero
    var current: CGRect = .zero
    var active = false

    static let maxZoom: CGFloat = 6

    static func clamp(_ frame: CGRect, viewport: CGSize) -> CGRect {
        guard viewport.width > 0, viewport.height > 0 else { return frame }
        var f = frame
        // As on the web: a page larger than the screen covers it; a smaller
        // page stays inside the screen.
        f.origin.x = min(max(f.origin.x, min(0, viewport.width - f.width)), max(0, viewport.width - f.width))
        f.origin.y = min(max(f.origin.y, min(0, viewport.height - f.height)), max(0, viewport.height - f.height))
        return f
    }

    mutating func reset(to frame: CGRect) {
        base = frame
        current = frame
        active = false
    }

    mutating func pinch(start: CGRect, factor: CGFloat, from anchor: CGPoint,
                        to midpoint: CGPoint, viewport: CGSize) -> CGRect {
        guard base.width > 0, base.height > 0, start.width > 0,
              factor.isFinite, factor > 0 else { return current }
        let requested = start.width * factor / base.width
        let zoom = min(max(requested, 1), Self.maxZoom)
        let width = base.width * zoom
        let height = base.height * zoom
        let k = width / start.width
        let f = CGRect(x: midpoint.x - (anchor.x - start.origin.x) * k,
                       y: midpoint.y - (anchor.y - start.origin.y) * k,
                       width: width, height: height)
        current = Self.clamp(f, viewport: viewport)
        active = zoom > 1.02
        return current
    }

    mutating func pan(start: CGRect, translation: CGPoint, viewport: CGSize) -> CGRect {
        guard active else { return current }
        current = Self.clamp(start.offsetBy(dx: translation.x, dy: translation.y), viewport: viewport)
        return current
    }

    /// Settle on the panel fit if the pinch ended there.
    mutating func finish() -> Bool {
        if !active {
            let changed = current != base
            current = base
            return changed
        }
        return false
    }
}
