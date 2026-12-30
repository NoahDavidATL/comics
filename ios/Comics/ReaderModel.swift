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

    var body: [String: Any] {
        ["id": id, "path": path, "title": title, "page": page,
         "panel": 0, "rect": NSNull(), "finished": finished,
         "pages": pages, "mode": "page", "sid": sid, "seq": seq]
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
