import Foundation
import CoreGraphics
import UIKit
import PDFKit
import Darwin

// MARK: - Skeleton binary payload (/api/skeleton)

/// Parsed /api/skeleton response: 4-byte big-endian JSON header length,
/// UTF-8 JSON header, followed by concatenated chunk bytes for each index
/// listed in `chunks`. Matches web src/lib/skeleton.js & reader.js.
struct KHSkeleton {
    let chunkSize: Int
    let chunkIndices: [Int]
    let chunks: [Int: Data]
    let pages: Int
    let virtualSize: Int64
    let origSize: Int64

    static func parse(data: Data, defaultSize: Int64) -> KHSkeleton? {
        guard data.count >= 4 else { return nil }
        let b0 = Int(data[data.startIndex])
        let b1 = Int(data[data.startIndex + 1])
        let b2 = Int(data[data.startIndex + 2])
        let b3 = Int(data[data.startIndex + 3])
        let headerLen = (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
        guard headerLen > 0, 4 + headerLen <= data.count else { return nil }
        let headData = data.subdata(in: (data.startIndex + 4)..<(data.startIndex + 4 + headerLen))
        guard let obj = try? JSONSerialization.jsonObject(with: headData) as? [String: Any] else {
            return nil
        }
        guard let chunkSize = (obj["chunkSize"] as? NSNumber)?.intValue, chunkSize > 0,
              let rawChunks = obj["chunks"] as? [NSNumber] else {
            return nil
        }
        let chunkIndices = rawChunks.map { $0.intValue }
        let pages = (obj["pages"] as? NSNumber)?.intValue ?? 0
        let vsize = (obj["virtualSize"] as? NSNumber)?.int64Value ?? defaultSize
        let osize = (obj["origSize"] as? NSNumber)?.int64Value ?? defaultSize
        guard vsize > 0 else { return nil }
        let lastIdx = Int((vsize - 1) / Int64(chunkSize))
        var map: [Int: Data] = [:]
        map.reserveCapacity(chunkIndices.count)
        var offset = data.startIndex + 4 + headerLen
        for idx in chunkIndices {
            guard idx >= 0, idx <= lastIdx else { return nil }
            let expectedLen: Int = (idx == lastIdx)
                ? Int(vsize - Int64(idx) * Int64(chunkSize))
                : chunkSize
            guard expectedLen > 0, offset + expectedLen <= data.endIndex else { return nil }
            map[idx] = data.subdata(in: offset..<(offset + expectedLen))
            offset += expectedLen
        }
        return KHSkeleton(
            chunkSize: chunkSize,
            chunkIndices: chunkIndices,
            chunks: map,
            pages: pages,
            virtualSize: vsize,
            origSize: osize
        )
    }

    /// Reads `count` bytes at `offset` if every chunk spanning the range
    /// is present in the skeleton. Returns nil if any chunk is missing.
    func read(offset: Int64, count: Int) -> Data? {
        guard count > 0, offset >= 0, offset < virtualSize else { return nil }
        let clampedCount = Int(min(Int64(count), virtualSize - offset))
        guard clampedCount > 0 else { return nil }
        let end = offset + Int64(clampedCount) - 1
        let firstIdx = Int(offset / Int64(chunkSize))
        let lastIdx = Int(end / Int64(chunkSize))
        for idx in firstIdx...lastIdx {
            if chunks[idx] == nil { return nil }
        }
        var out = Data(capacity: clampedCount)
        var pos = offset
        var remaining = clampedCount
        while remaining > 0 {
            let idx = Int(pos / Int64(chunkSize))
            guard let chunk = chunks[idx] else { return nil }
            let inChunk = Int(pos - Int64(idx) * Int64(chunkSize))
            let take = min(remaining, chunk.count - inChunk)
            guard take > 0 else { return nil }
            out.append(chunk.subdata(in: (chunk.startIndex + inChunk)..<(chunk.startIndex + inChunk + take)))
            pos += Int64(take)
            remaining -= take
        }
        return out
    }
}

// MARK: - Byte coverage tracking

/// Tracks sorted, non-overlapping half-open byte intervals `[start, end)`
/// that have been written to the sparse cache file.
struct KHByteCoverage: Equatable {
    struct Span: Equatable {
        var start: Int64
        var end: Int64 // exclusive
    }

    private(set) var spans: [Span] = []

    mutating func add(start: Int64, end: Int64) {
        guard end > start else { return }
        var newStart = start
        var newEnd = end
        var result: [Span] = []
        result.reserveCapacity(spans.count + 1)
        var inserted = false
        for s in spans {
            if s.end < newStart {
                result.append(s)
            } else if s.start > newEnd {
                if !inserted {
                    result.append(Span(start: newStart, end: newEnd))
                    inserted = true
                }
                result.append(s)
            } else {
                newStart = min(newStart, s.start)
                newEnd = max(newEnd, s.end)
            }
        }
        if !inserted {
            result.append(Span(start: newStart, end: newEnd))
        }
        spans = result
    }

    func contains(start: Int64, end: Int64) -> Bool {
        guard end > start else { return true }
        for s in spans {
            if s.start <= start && s.end >= end { return true }
            if s.start > start { return false }
        }
        return false
    }

    func missingSubranges(start: Int64, end: Int64) -> [(start: Int64, end: Int64)] {
        guard end > start else { return [] }
        var missing: [(Int64, Int64)] = []
        var cursor = start
        for s in spans {
            if s.end <= cursor { continue }
            if s.start >= end { break }
            if s.start > cursor {
                missing.append((cursor, min(s.start, end)))
            }
            cursor = max(cursor, s.end)
            if cursor >= end { break }
        }
        if cursor < end {
            missing.append((cursor, end))
        }
        return missing
    }

    func isComplete(totalSize: Int64) -> Bool {
        guard totalSize > 0 else { return true }
        return contains(start: 0, end: totalSize)
    }

    func bytesCovered(upTo totalSize: Int64) -> Int64 {
        guard totalSize > 0 else { return 0 }
        var total: Int64 = 0
        for s in spans {
            let a = max(0, s.start)
            let b = min(totalSize, s.end)
            if b > a { total += (b - a) }
        }
        return total
    }

    /// Picks the next missing chunk (half-open `[start, end)`) to download in the background,
    /// avoiding `inFlight` ranges and prioritizing chunks near `preferredOffsets`.
    func nextMissingChunk(
        totalSize: Int64,
        chunkSize: Int64,
        inFlight: [Span],
        preferredOffsets: [Int64]
    ) -> (start: Int64, end: Int64)? {
        guard totalSize > 0, chunkSize > 0 else { return nil }
        var combined = self
        for s in inFlight { combined.add(start: s.start, end: s.end) }
        let gaps = combined.missingSubranges(start: 0, end: totalSize)
        guard !gaps.isEmpty else { return nil }

        for pref in preferredOffsets {
            let clamped = max(0, min(totalSize - 1, pref))
            if let g = gaps.first(where: { $0.start <= clamped && clamped < $0.end }) {
                let s = max(g.start, (clamped / chunkSize) * chunkSize)
                let e = min(g.end, s + chunkSize)
                if e > s { return (s, e) }
            }
            if let g = gaps.first(where: { $0.start >= clamped }) {
                let e = min(g.end, g.start + chunkSize)
                if e > g.start { return (g.start, e) }
            }
        }

        let g = gaps[0]
        let e = min(g.end, g.start + chunkSize)
        return e > g.start ? (g.start, e) : nil
    }
}

/// Returns page indices prioritized around `current`: current, +1, +2, -1.
func khStreamingPagePriority(current: Int, pageCount: Int) -> [Int] {
    guard pageCount > 0 else { return [] }
    let clamped = max(0, min(pageCount - 1, current))
    let candidates = [clamped, clamped + 1, clamped + 2, clamped - 1]
    var out: [Int] = []
    for c in candidates where c >= 0 && c < pageCount && !out.contains(c) {
        out.append(c)
    }
    return out
}

// MARK: - Range fetch result

enum KHPDFRangeResult: Equatable {
    case ok(Data)
    case changed
    case offline
    case server
    case incomplete
    case cancelled
}

// MARK: - CGDataProvider callback box

private final class KHStreamingDataProviderBox {
    let reader: (UnsafeMutableRawPointer, Int64, Int) -> Int

    init(reader: @escaping (UnsafeMutableRawPointer, Int64, Int) -> Int) {
        self.reader = reader
    }
}

// MARK: - Streaming PDF Source

/// Streams a comic PDF on demand from a /api/skeleton payload + /api/pdf range fetches,
/// while downloading remaining chunks in parallel into a sparse cache file.
/// Once complete, atomically promotes the file into the reading cache keyed by rev + size.
final class KHStreamingPDFSource {
    typealias RangeFetcher = (_ start: Int64, _ endInclusive: Int64) async -> KHPDFRangeResult

    let rev: String
    let origSize: Int64
    let virtualSize: Int64
    let skeleton: KHSkeleton
    private(set) var pageCount: Int = 0
    private(set) var pageMediaBoxes: [CGRect] = []
    private(set) var pageRotations: [Int] = []

    private let cacheDest: URL
    private let cacheSidecar: URL
    private let cachePart: URL
    private let fetcher: RangeFetcher
    private let backgroundWorkers: Int
    private let backgroundChunkSize: Int64

    /// Invoked on the main thread when a page finishes rendering.
    var onPageReady: ((Int) -> Void)?
    /// Invoked on the main thread when the entire PDF has finished caching to `cacheDest`.
    var onFileComplete: ((URL) -> Void)?
    /// Invoked on the main thread if a fatal error (e.g. 409 file changed) occurs.
    var onFatalError: ((KHPDFRangeResult) -> Void)?

    private let lock = NSLock()
    private var fd: Int32 = -1
    private var coverage = KHByteCoverage()
    private var inFlightSpans: [KHByteCoverage.Span] = []
    private var cancelled = false
    private var completed = false
    private var allowNetworkDuringRead = false
    private var firstPageRendered = false
    private var currentPageIndex = 0
    private var preferredOffsets: [Int64] = []
    private var coverPlaceholderImage: UIImage?

    // Rendered page caches (guarded by lock)
    private var renderedImages: [Int: CGImage] = [:]
    private var renderedLRU: [Int] = []
    private let maxCachedFullImages = 6
    private var thumbImages: [Int: UIImage] = [:]
    private var placeholderDrawnPages: Set<Int> = []
    private var pendingRenderPages: [Int] = []
    private var renderWorkerRunning = false
    private var activeSemaphores: [DispatchSemaphore] = []
    private var completionWaiters: [Int: [(CGImage?) -> Void]] = [:]

    // Background tasks (guarded by lock)
    private var bgTask: Task<Void, Never>?

    private let renderQueue = DispatchQueue(label: "com.kody.comics.stream-render", qos: .userInitiated)
    private var cgDocument: CGPDFDocument?

    /// Readahead for on-demand page misses: 1 MB before first page shows, 2 MB after.
    private let readAheadFirst: Int64 = 1 * 1024 * 1024
    private let readAheadSubsequent: Int64 = 2 * 1024 * 1024
    private let maxSingleRange: Int64 = 4 * 1024 * 1024

    var isFileComplete: Bool {
        lock.lock()
        let v = completed
        lock.unlock()
        return v
    }

    var isCancelled: Bool {
        lock.lock()
        let v = cancelled
        lock.unlock()
        return v
    }

    init?(
        rev: String,
        origSize: Int64,
        skeleton: KHSkeleton,
        cacheDest: URL,
        cacheSidecar: URL,
        cachePart: URL,
        coverImage: UIImage? = nil,
        backgroundWorkers: Int = 4,
        backgroundChunkSize: Int64 = 4 * 1024 * 1024,
        fetcher: @escaping RangeFetcher
    ) {
        guard origSize > 0, skeleton.virtualSize >= origSize else { return nil }
        self.rev = rev
        self.origSize = origSize
        self.virtualSize = skeleton.virtualSize
        self.skeleton = skeleton
        self.cacheDest = cacheDest
        self.cacheSidecar = cacheSidecar
        self.cachePart = cachePart
        self.coverPlaceholderImage = coverImage
        self.backgroundWorkers = max(1, min(6, backgroundWorkers))
        self.backgroundChunkSize = max(64 * 1024, backgroundChunkSize)
        self.fetcher = fetcher

        let fm = FileManager.default
        try? fm.createDirectory(at: cachePart.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: cachePart)
        let opened = Darwin.open(cachePart.path, O_RDWR | O_CREAT | O_TRUNC, 0o644)
        guard opened >= 0 else { return nil }
        if Darwin.ftruncate(opened, off_t(origSize)) != 0 {
            Darwin.close(opened)
            try? fm.removeItem(at: cachePart)
            return nil
        }
        self.fd = opened

        // Seed sparse .part file with skeleton chunks inside 0..<origSize.
        for idx in skeleton.chunkIndices {
            guard let chunkData = skeleton.chunks[idx] else { continue }
            let start = Int64(idx) * Int64(skeleton.chunkSize)
            if start >= origSize { continue }
            let writeLen = Int(min(Int64(chunkData.count), origSize - start))
            guard writeLen > 0 else { continue }
            let wrote = chunkData.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.pwrite(opened, base, writeLen, off_t(start))
            }
            if wrote == writeLen {
                self.coverage.add(start: start, end: start + Int64(writeLen))
            }
        }

        // Open CGPDFDocument purely from skeleton chunks (allowNetworkDuringRead == false).
        guard let doc = Self.makeCGDocument(virtualSize: skeleton.virtualSize, readHandler: { [weak self] buffer, offset, count in
            guard let self else { return 0 }
            return self.readBytesBlocking(into: buffer, offset: offset, count: count)
        }) else {
            cleanupFailedInit()
            return nil
        }

        let count = doc.numberOfPages
        guard count > 0 else {
            cleanupFailedInit()
            return nil
        }

        var boxes: [CGRect] = []
        var rots: [Int] = []
        boxes.reserveCapacity(count)
        rots.reserveCapacity(count)
        for i in 1...count {
            if let p = doc.page(at: i) {
                let b = p.getBoxRect(.mediaBox)
                boxes.append((b.width > 0 && b.height > 0) ? b : CGRect(x: 0, y: 0, width: 612, height: 792))
                rots.append(Int(p.rotationAngle))
            } else {
                boxes.append(CGRect(x: 0, y: 0, width: 612, height: 792))
                rots.append(0)
            }
        }

        self.cgDocument = doc
        self.pageCount = count
        self.pageMediaBoxes = boxes
        self.pageRotations = rots
        self.allowNetworkDuringRead = true

        // If the skeleton itself already covered the entire small PDF, promote immediately.
        checkAndPromoteIfCompleteLocked(alreadyLocked: false)
    }

    deinit {
        cancel()
    }

    private func cleanupFailedInit() {
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
        try? FileManager.default.removeItem(at: cachePart)
    }

    private static func makeCGDocument(
        virtualSize: Int64,
        readHandler: @escaping (UnsafeMutableRawPointer, Int64, Int) -> Int
    ) -> CGPDFDocument? {
        let box = KHStreamingDataProviderBox(reader: readHandler)
        let retained = Unmanaged.passRetained(box).toOpaque()
        var callbacks = CGDataProviderDirectCallbacks(
            version: 0,
            getBytePointer: nil,
            releaseBytePointer: nil,
            getBytesAtPosition: { info, buffer, position, count -> Int in
                guard let info else { return 0 }
                let b = Unmanaged<KHStreamingDataProviderBox>.fromOpaque(info).takeUnretainedValue()
                return b.reader(buffer, Int64(position), count)
            },
            releaseInfo: { info in
                guard let info else { return }
                Unmanaged<KHStreamingDataProviderBox>.fromOpaque(info).release()
            }
        )
        guard let provider = CGDataProvider(directInfo: retained, size: off_t(virtualSize), callbacks: &callbacks) else {
            Unmanaged<KHStreamingDataProviderBox>.fromOpaque(retained).release()
            return nil
        }
        return CGPDFDocument(provider)
    }

    // MARK: - Document factory

    func makeDocument() -> PDFDocument {
        let doc = PDFDocument()
        for i in 0..<pageCount {
            let page = KHStreamingPDFPage(
                source: self,
                pageIndex: i,
                mediaBox: pageMediaBoxes[i],
                pageRotation: pageRotations[i]
            )
            doc.insert(page, at: i)
        }
        return doc
    }

    // MARK: - Lifecycle & Priority

    /// Renders only the initial page (`index`) on the background render queue so the
    /// reader can open immediately without waiting for the rest of the PDF.
    func prepareInitialPage(index: Int) async -> Bool {
        let target = max(0, min(pageCount - 1, index))
        lock.lock()
        currentPageIndex = target
        lock.unlock()
        let img = await renderPageImageAsync(index: target)
        lock.lock()
        if img != nil { firstPageRendered = true }
        lock.unlock()
        return img != nil
    }

    /// Updates the reader's current page, prioritizing nearby pages for both
    /// background rendering and parallel chunk downloads.
    func setCurrentPage(_ index: Int) {
        let clamped = max(0, min(pageCount - 1, index))
        lock.lock()
        currentPageIndex = clamped
        lock.unlock()
        let order = khStreamingPagePriority(current: clamped, pageCount: pageCount)
        for p in order {
            requestPageRender(index: p, highPriority: p == clamped)
        }
    }

    func updateCoverPlaceholder(_ image: UIImage?) {
        lock.lock()
        coverPlaceholderImage = image
        lock.unlock()
    }

    func coverPlaceholder() -> UIImage? {
        lock.lock()
        let img = coverPlaceholderImage
        lock.unlock()
        return img
    }

    func hasRenderedPage(_ index: Int) -> Bool {
        lock.lock()
        let has = renderedImages[index] != nil
        lock.unlock()
        return has
    }

    func cachedPageImage(at index: Int) -> CGImage? {
        lock.lock()
        let img = renderedImages[index]
        if img != nil {
            renderedLRU.removeAll { $0 == index }
            renderedLRU.append(index)
        }
        lock.unlock()
        return img
    }

    func cachedThumbnail(at index: Int) -> UIImage? {
        lock.lock()
        let t = thumbImages[index]
        lock.unlock()
        return t
    }

    func markPlaceholderDrawn(for index: Int) {
        lock.lock()
        placeholderDrawnPages.insert(index)
        lock.unlock()
    }

    func consumePlaceholderDrawn(for index: Int) -> Bool {
        lock.lock()
        let was = placeholderDrawnPages.remove(index) != nil
        lock.unlock()
        return was
    }

    /// Starts `backgroundWorkers` parallel range-fetch workers to download all remaining
    /// chunks into the reading cache while prioritizing bytes near `prioritizingPage`.
    func startBackgroundDownload(prioritizingPage: Int) {
        lock.lock()
        if cancelled || completed || bgTask != nil {
            lock.unlock()
            return
        }
        currentPageIndex = max(0, min(pageCount - 1, prioritizingPage))
        let task = Task(priority: .utility) { [weak self] in
            await self?.runBackgroundDownloadPool()
        }
        bgTask = task
        lock.unlock()

        // Also kick off background rendering of the next 1–2 pages right away.
        setCurrentPage(prioritizingPage)
    }

    func cancel() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        cancelled = true
        let taskToCancel = bgTask
        bgTask = nil
        let sems = activeSemaphores
        activeSemaphores.removeAll()
        let waiters = completionWaiters
        completionWaiters.removeAll()
        pendingRenderPages.removeAll()
        let shouldRemovePart = !completed
        let closeFd = fd
        fd = -1
        lock.unlock()

        taskToCancel?.cancel()
        for s in sems { s.signal() }
        for (_, list) in waiters {
            for cb in list { cb(nil) }
        }
        if closeFd >= 0 { Darwin.close(closeFd) }
        if shouldRemovePart {
            try? FileManager.default.removeItem(at: cachePart)
        }
    }

    // MARK: - On-demand page rendering (background renderQueue only)

    func renderPageImageAsync(index: Int) async -> CGImage? {
        if let existing = cachedPageImage(at: index) { return existing }
        if isCancelled { return nil }
        return await withCheckedContinuation { cont in
            lock.lock()
            if cancelled {
                lock.unlock()
                cont.resume(returning: nil)
                return
            }
            if let existing = renderedImages[index] {
                lock.unlock()
                cont.resume(returning: existing)
                return
            }
            completionWaiters[index, default: []].append { img in
                cont.resume(returning: img)
            }
            lock.unlock()
            requestPageRender(index: index, highPriority: true)
        }
    }

    func requestPageRender(index: Int, highPriority: Bool) {
        guard index >= 0, index < pageCount else { return }
        lock.lock()
        if cancelled || renderedImages[index] != nil {
            lock.unlock()
            return
        }
        pendingRenderPages.removeAll { $0 == index }
        if highPriority {
            pendingRenderPages.insert(index, at: 0)
        } else {
            pendingRenderPages.append(index)
        }
        let shouldSchedule = !renderWorkerRunning
        if shouldSchedule { renderWorkerRunning = true }
        lock.unlock()

        if shouldSchedule {
            renderQueue.async { [weak self] in
                self?.drainRenderQueue()
            }
        }
    }

    private func drainRenderQueue() {
        while true {
            lock.lock()
            if cancelled || pendingRenderPages.isEmpty {
                renderWorkerRunning = false
                lock.unlock()
                return
            }
            let idx = pendingRenderPages.removeFirst()
            let already = renderedImages[idx]
            lock.unlock()

            if let already {
                notifyPageRendered(index: idx, image: already)
                continue
            }

            let image = renderSinglePageSynchronously(index: idx)
            notifyPageRendered(index: idx, image: image)
        }
    }

    private func notifyPageRendered(index: Int, image: CGImage?) {
        lock.lock()
        if let image {
            renderedImages[index] = image
            renderedLRU.removeAll { $0 == index }
            renderedLRU.append(index)
            while renderedLRU.count > maxCachedFullImages {
                let evict = renderedLRU.removeFirst()
                if evict != currentPageIndex {
                    renderedImages.removeValue(forKey: evict)
                }
            }
            if thumbImages[index] == nil {
                thumbImages[index] = makeThumbnail(from: image, maxSide: 192)
            }
        }
        let waiters = completionWaiters.removeValue(forKey: index) ?? []
        let ready = onPageReady
        let isCanc = cancelled
        lock.unlock()

        for cb in waiters { cb(image) }
        if image != nil, !isCanc, let ready {
            DispatchQueue.main.async { ready(index) }
        }
    }

    private func renderSinglePageSynchronously(index: Int) -> CGImage? {
        guard let doc = cgDocument, let cgPage = doc.page(at: index + 1) else { return nil }
        let mediaBox = pageMediaBoxes[index]
        guard mediaBox.width > 0, mediaBox.height > 0 else { return nil }

        // Render up to 2200 px on the long side — crisp on iPhone/Duo Retina while fast & memory-safe.
        let longSide = max(mediaBox.width, mediaBox.height)
        let scale = min(3.0, 2200.0 / longSide)
        let pxW = max(1, Int((mediaBox.width * scale).rounded()))
        let pxH = max(1, Int((mediaBox.height * scale).rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        ctx.interpolationQuality = .high
        ctx.scaleBy(x: CGFloat(pxW) / mediaBox.width, y: CGFloat(pxH) / mediaBox.height)
        ctx.translateBy(x: -mediaBox.origin.x, y: -mediaBox.origin.y)
        ctx.drawPDFPage(cgPage)

        if isCancelled { return nil }
        return ctx.makeImage()
    }

    private func makeThumbnail(from cgImage: CGImage, maxSide: CGFloat) -> UIImage {
        let w = CGFloat(cgImage.width), h = CGFloat(cgImage.height)
        guard w > 0, h > 0 else { return UIImage(cgImage: cgImage) }
        let k = min(1.0, maxSide / max(w, h))
        let size = CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIImage(cgImage: cgImage).draw(in: CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - Blocking byte provider for CGPDFDocument (never called on Main Thread)

    private func readBytesBlocking(into buffer: UnsafeMutableRawPointer, offset: Int64, count: Int) -> Int {
        guard count > 0, offset >= 0, offset < virtualSize else { return 0 }
        let want = Int(min(Int64(count), virtualSize - offset))
        guard want > 0 else { return 0 }

        // 1. Fast path: skeleton chunks (also serves repaired virtual tail >= origSize).
        if let skelBytes = skeleton.read(offset: offset, count: want) {
            skelBytes.copyBytes(to: buffer.assumingMemoryBound(to: UInt8.self), count: skelBytes.count)
            return skelBytes.count
        }

        // Bytes beyond origSize that weren't in skeleton cannot be fetched from Dropbox.
        if offset >= origSize { return 0 }
        let fileEnd = min(origSize, offset + Int64(want))

        // 2. Fast path: already written to sparse .part (or completed .pdf) file.
        if readFromFileIfCovered(into: buffer, offset: offset, length: Int(fileEnd - offset)) {
            if offset + Int64(want) > origSize {
                // Hybrid read straddling origSize into skeleton virtual tail.
                let tailOffset = origSize
                let tailLen = Int(offset + Int64(want) - origSize)
                if let tail = skeleton.read(offset: tailOffset, count: tailLen) {
                    tail.copyBytes(
                        to: buffer.advanced(by: Int(origSize - offset)).assumingMemoryBound(to: UInt8.self),
                        count: tail.count
                    )
                    return Int(origSize - offset) + tail.count
                }
            }
            return Int(fileEnd - offset)
        }

        // 3. Network disabled during init or already cancelled.
        lock.lock()
        let canNet = allowNetworkDuringRead && !cancelled
        let ra = firstPageRendered ? readAheadSubsequent : readAheadFirst
        preferredOffsets.removeAll { abs($0 - offset) < backgroundChunkSize }
        preferredOffsets.insert(offset, at: 0)
        if preferredOffsets.count > 4 { preferredOffsets.removeLast() }
        lock.unlock()
        guard canNet else { return 0 }

        // 4. Fetch missing subranges on demand (with read-ahead so a page needs 1–2 round trips).
        let expandedEnd = min(origSize, max(fileEnd, offset + ra))
        lock.lock()
        let missing = coverage.missingSubranges(start: offset, end: expandedEnd)
        lock.unlock()

        for gap in missing {
            var cursor = gap.start
            while cursor < gap.end {
                if isCancelled { return 0 }
                let pieceEnd = min(gap.end, cursor + maxSingleRange)
                let ok = fetchAndStoreBlocking(start: cursor, endExclusive: pieceEnd)
                if !ok { return 0 }
                cursor = pieceEnd
            }
        }

        if readFromFileIfCovered(into: buffer, offset: offset, length: Int(fileEnd - offset)) {
            return Int(fileEnd - offset)
        }
        return 0
    }

    private func readFromFileIfCovered(into buffer: UnsafeMutableRawPointer, offset: Int64, length: Int) -> Bool {
        lock.lock()
        guard fd >= 0, coverage.contains(start: offset, end: offset + Int64(length)) else {
            lock.unlock()
            return false
        }
        let currentFd = fd
        lock.unlock()

        var totalRead = 0
        while totalRead < length {
            let n = Darwin.pread(currentFd, buffer.advanced(by: totalRead), length - totalRead, off_t(offset + Int64(totalRead)))
            if n <= 0 { return false }
            totalRead += n
        }
        return true
    }

    private func fetchAndStoreBlocking(start: Int64, endExclusive: Int64) -> Bool {
        guard endExclusive > start else { return true }
        let sem = DispatchSemaphore(value: 0)
        lock.lock()
        if cancelled {
            lock.unlock()
            return false
        }
        activeSemaphores.append(sem)
        lock.unlock()

        var success = false
        Task(priority: .userInitiated) { [weak self] in
            defer {
                self?.removeSemaphore(sem)
                sem.signal()
            }
            guard let self else { return }
            success = await self.fetchRangeWithRetries(start: start, endExclusive: endExclusive)
        }
        sem.wait()
        return success && !isCancelled
    }

    private func removeSemaphore(_ sem: DispatchSemaphore) {
        lock.lock()
        if let idx = activeSemaphores.firstIndex(where: { $0 === sem }) {
            activeSemaphores.remove(at: idx)
        }
        lock.unlock()
    }

    // MARK: - Parallel background chunk downloader

    private func runBackgroundDownloadPool() async {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<backgroundWorkers {
                group.addTask { [weak self] in
                    await self?.backgroundWorkerLoop()
                }
            }
        }
    }

    private func backgroundWorkerLoop() async {
        while !Task.isCancelled && !isCancelled && !isFileComplete {
            guard let span = claimNextBackgroundChunk() else {
                // No unclaimed gaps left; wait briefly in case an in-flight chunk fails.
                try? await Task.sleep(nanoseconds: 250_000_000)
                if isFileComplete { break }
                continue
            }
            let ok = await fetchRangeWithRetries(start: span.start, endExclusive: span.end)
            releaseInFlight(span)
            if !ok {
                if isCancelled || Task.isCancelled { break }
                // Pause briefly on transient failure before trying again.
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    private func claimNextBackgroundChunk() -> KHByteCoverage.Span? {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled, !completed else { return nil }
        guard let next = coverage.nextMissingChunk(
            totalSize: origSize,
            chunkSize: backgroundChunkSize,
            inFlight: inFlightSpans,
            preferredOffsets: preferredOffsets
        ) else { return nil }
        let span = KHByteCoverage.Span(start: next.start, end: next.end)
        inFlightSpans.append(span)
        return span
    }

    private func releaseInFlight(_ span: KHByteCoverage.Span) {
        lock.lock()
        if let idx = inFlightSpans.firstIndex(of: span) {
            inFlightSpans.remove(at: idx)
        }
        lock.unlock()
    }

    /// Fetches `[start, endExclusive)` with up to 3 attempts (exponential backoff),
    /// writes bytes into the sparse file, updates coverage, and promotes on completion.
    private func fetchRangeWithRetries(start: Int64, endExclusive: Int64) async -> Bool {
        var cursor = start
        var attempt = 0
        while cursor < endExclusive {
            if Task.isCancelled || isCancelled { return false }
            let result = await fetcher(cursor, endExclusive - 1)
            switch result {
            case .ok(let data):
                if data.isEmpty {
                    attempt += 1
                    if attempt >= 3 { return false }
                    try? await Task.sleep(nanoseconds: UInt64(400_000_000 * (1 << (attempt - 1))))
                    continue
                }
                let want = Int(endExclusive - cursor)
                let slice = data.count > want ? data.prefix(want) : data
                if !writeSlice(slice, at: cursor) { return false }
                cursor += Int64(slice.count)
                attempt = 0
            case .changed:
                lock.lock()
                let fatal = onFatalError
                lock.unlock()
                if let fatal {
                    DispatchQueue.main.async { fatal(.changed) }
                }
                cancel()
                return false
            case .cancelled:
                return false
            case .offline, .server, .incomplete:
                attempt += 1
                if attempt >= 3 { return false }
                try? await Task.sleep(nanoseconds: UInt64(400_000_000 * (1 << (attempt - 1))))
            }
        }
        return true
    }

    private func writeSlice(_ data: Data, at offset: Int64) -> Bool {
        lock.lock()
        guard !cancelled, fd >= 0 else {
            lock.unlock()
            return false
        }
        let currentFd = fd
        let len = data.count
        let wrote = data.withUnsafeBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return Darwin.pwrite(currentFd, base, len, off_t(offset))
        }
        guard wrote == len else {
            lock.unlock()
            return false
        }
        coverage.add(start: offset, end: offset + Int64(len))
        checkAndPromoteIfCompleteLocked(alreadyLocked: true)
        lock.unlock()
        return true
    }

    private func checkAndPromoteIfCompleteLocked(alreadyLocked: Bool) {
        if !alreadyLocked { lock.lock() }
        defer { if !alreadyLocked { lock.unlock() } }
        guard !completed, !cancelled, coverage.isComplete(totalSize: origSize), fd >= 0 else { return }

        Darwin.fsync(fd)
        Darwin.close(fd)
        fd = -1

        let fm = FileManager.default
        try? fm.removeItem(at: cacheDest)
        do {
            try fm.moveItem(at: cachePart, to: cacheDest)
            let side: [String: Any] = ["rev": rev, "size": origSize]
            if let raw = try? JSONSerialization.data(withJSONObject: side) {
                try? raw.write(to: cacheSidecar)
            }
            // Re-open completed file read-only so any in-progress render calls keep working.
            fd = Darwin.open(cacheDest.path, O_RDONLY)
            completed = true
            let dest = cacheDest
            let cb = onFileComplete
            if let cb {
                DispatchQueue.main.async { cb(dest) }
            }
        } catch {
            // Re-open .part so reads continue working even if rename failed.
            fd = Darwin.open(cachePart.path, O_RDWR)
        }
    }
}

// MARK: - Streaming PDFPage subclass

/// PDFPage backed by KHStreamingPDFSource. Never blocks the main thread:
/// draws the rendered page image when ready, or a clean placeholder while
/// triggering a high-priority background render.
final class KHStreamingPDFPage: PDFPage {
    weak var source: KHStreamingPDFSource?
    let pageIndex: Int
    private let pageBounds: CGRect

    init(source: KHStreamingPDFSource, pageIndex: Int, mediaBox: CGRect, pageRotation: Int) {
        self.source = source
        self.pageIndex = pageIndex
        self.pageBounds = CGRect(origin: .zero, size: mediaBox.size)
        super.init()
        self.rotation = pageRotation
    }

    override func bounds(for box: PDFDisplayBox) -> CGRect {
        pageBounds
    }

    override func draw(with box: PDFDisplayBox, to context: CGContext) {
        let rect = bounds(for: box)
        context.saveGState()
        defer { context.restoreGState() }

        if let cgImage = source?.cachedPageImage(at: pageIndex) {
            context.interpolationQuality = .high
            context.draw(cgImage, in: rect)
            return
        }

        // Not rendered yet: never block main thread! Draw placeholder and kick off background render.
        source?.markPlaceholderDrawn(for: pageIndex)
        source?.requestPageRender(index: pageIndex, highPriority: true)

        if pageIndex == 0, let cover = source?.coverPlaceholder()?.cgImage {
            context.interpolationQuality = .high
            context.draw(cover, in: rect)
            return
        }

        context.setFillColor(UIColor(red: 22.0 / 255.0, green: 22.0 / 255.0, blue: 28.0 / 255.0, alpha: 1.0).cgColor)
        context.fill(rect)
    }

    override func thumbnail(of size: CGSize, for box: PDFDisplayBox) -> UIImage {
        if let cgImage = source?.cachedPageImage(at: pageIndex) {
            return renderScaled(cgImage: cgImage, to: size)
        }
        if let cached = source?.cachedThumbnail(at: pageIndex) {
            return cached
        }
        if pageIndex == 0, let cover = source?.coverPlaceholder() {
            return cover
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: max(1, size.width), height: max(1, size.height)), format: format).image { ctx in
            UIColor(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 32.0 / 255.0, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func renderScaled(cgImage: CGImage, to size: CGSize) -> UIImage {
        let target = CGSize(width: max(1, size.width), height: max(1, size.height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            UIImage(cgImage: cgImage).draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
