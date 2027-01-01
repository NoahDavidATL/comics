import XCTest
import UIKit
import PDFKit
import CoreGraphics

final class StreamingPDFTests: XCTestCase {

    // MARK: - Helpers

    private func makeSkeletonPayload(
        from pdfData: Data,
        chunkSize: Int = 4096,
        chunkIndices: [Int],
        pages: Int = 0,
        virtualSize: Int64? = nil,
        origSize: Int64? = nil,
        extraTail: Data? = nil
    ) -> Data {
        let vsize = virtualSize ?? Int64(pdfData.count)
        let osize = origSize ?? Int64(pdfData.count)
        let fullBytes: Data = {
            if let extraTail {
                var d = pdfData
                d.append(extraTail)
                return d
            }
            return pdfData
        }()
        let headObj: [String: Any] = [
            "chunkSize": chunkSize,
            "chunks": chunkIndices,
            "pages": pages,
            "virtualSize": vsize,
            "origSize": osize,
        ]
        let headJSON = try! JSONSerialization.data(withJSONObject: headObj)
        var out = Data()
        let len = UInt32(headJSON.count)
        out.append(UInt8((len >> 24) & 0xFF))
        out.append(UInt8((len >> 16) & 0xFF))
        out.append(UInt8((len >> 8) & 0xFF))
        out.append(UInt8(len & 0xFF))
        out.append(headJSON)
        for idx in chunkIndices {
            let start = idx * chunkSize
            let end = min(Int(vsize), start + chunkSize)
            out.append(fullBytes.subdata(in: start..<end))
        }
        return out
    }

    /// Generates a real multi-page PDF with large distinct-color raster pages so
    /// the PDF is big enough to span many 4 KB chunks.
    private func makeColoredPDF(colors: [UIColor], pageSize: CGSize = CGSize(width: 400, height: 600)) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
        return renderer.pdfData { ctx in
            for (idx, color) in colors.enumerated() {
                ctx.beginPage()
                // Create a unique uncompressed-like pattern per page so each page's stream is sizable.
                let imgSize = CGSize(width: 200, height: 300)
                let fmt = UIGraphicsImageRendererFormat()
                fmt.scale = 1
                fmt.opaque = true
                let img = UIGraphicsImageRenderer(size: imgSize, format: fmt).image { ic in
                    color.setFill()
                    ic.fill(CGRect(origin: .zero, size: imgSize))
                    // Small page marker in corner (center remains pure `color`).
                    UIColor.white.setFill()
                    ic.fill(CGRect(x: 4, y: 4, width: CGFloat(10 + idx * 5), height: 10))
                }
                img.draw(in: CGRect(origin: .zero, size: pageSize))
            }
        }
    }

    private func centerPixelRGB(of image: CGImage) -> (r: UInt8, g: UInt8, b: UInt8) {
        let w = image.width, h = image.height
        var px: [UInt8] = [0, 0, 0, 0]
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: &px,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        return (px[0], px[1], px[2])
    }

    // MARK: - KHSkeleton tests

    func testSkeletonParseAndReadAcrossChunks() {
        var raw = Data(count: 10_000)
        for i in 0..<raw.count { raw[i] = UInt8(i % 251) }
        // Include chunks 0 and 2 (skip chunk 1)
        let payload = makeSkeletonPayload(from: raw, chunkSize: 4096, chunkIndices: [0, 2], pages: 5)
        let skel = KHSkeleton.parse(data: payload, defaultSize: Int64(raw.count))
        XCTAssertNotNil(skel)
        XCTAssertEqual(skel?.chunkSize, 4096)
        XCTAssertEqual(skel?.pages, 5)
        XCTAssertEqual(skel?.virtualSize, 10_000)
        XCTAssertEqual(skel?.chunks[0]?.count, 4096)
        XCTAssertEqual(skel?.chunks[2]?.count, 10_000 - 8192)

        // Read inside chunk 0 succeeds
        XCTAssertEqual(skel?.read(offset: 100, count: 50), raw.subdata(in: 100..<150))
        // Read spanning missing chunk 1 returns nil
        XCTAssertNil(skel?.read(offset: 4000, count: 200))
        // Read inside final short chunk 2 succeeds
        XCTAssertEqual(skel?.read(offset: 9000, count: 1000), raw.subdata(in: 9000..<10_000))
    }

    func testSkeletonVirtualTailRead() {
        let orig = Data(repeating: 0x11, count: 4096)
        let tail = Data(repeating: 0x22, count: 500)
        let payload = makeSkeletonPayload(
            from: orig,
            chunkSize: 4096,
            chunkIndices: [0, 1],
            pages: 1,
            virtualSize: Int64(orig.count + tail.count),
            origSize: Int64(orig.count),
            extraTail: tail
        )
        let skel = KHSkeleton.parse(data: payload, defaultSize: Int64(orig.count))
        XCTAssertNotNil(skel)
        XCTAssertEqual(skel?.origSize, 4096)
        XCTAssertEqual(skel?.virtualSize, 4596)
        XCTAssertEqual(skel?.read(offset: 4096, count: 500), tail)
    }

    // MARK: - KHByteCoverage tests

    func testByteCoverageMergeAndMissing() {
        var cov = KHByteCoverage()
        cov.add(start: 100, end: 200)
        cov.add(start: 300, end: 400)
        cov.add(start: 200, end: 300) // bridges 100..400
        XCTAssertEqual(cov.spans, [KHByteCoverage.Span(start: 100, end: 400)])
        XCTAssertTrue(cov.contains(start: 100, end: 400))
        XCTAssertFalse(cov.contains(start: 0, end: 400))

        let missing = cov.missingSubranges(start: 0, end: 500)
        XCTAssertEqual(missing.count, 2)
        XCTAssertEqual(missing[0].start, 0)
        XCTAssertEqual(missing[0].end, 100)
        XCTAssertEqual(missing[1].start, 400)
        XCTAssertEqual(missing[1].end, 500)
        XCTAssertEqual(cov.bytesCovered(upTo: 500), 300)
        XCTAssertFalse(cov.isComplete(totalSize: 500))

        cov.add(start: 0, end: 100)
        cov.add(start: 400, end: 500)
        XCTAssertTrue(cov.isComplete(totalSize: 500))
    }

    func testByteCoverageNextMissingChunkPrioritizesPreferredAndAvoidsInFlight() {
        var cov = KHByteCoverage()
        cov.add(start: 0, end: 1000)
        let inFlight = [KHByteCoverage.Span(start: 1000, end: 2000)]

        // Preferred offset at 5200 should pick chunk starting at 5000..6000
        let next = cov.nextMissingChunk(
            totalSize: 10_000,
            chunkSize: 1000,
            inFlight: inFlight,
            preferredOffsets: [5200]
        )
        XCTAssertEqual(next?.start, 5000)
        XCTAssertEqual(next?.end, 6000)

        // Without preferred offsets, skips covered (0..1000) and inFlight (1000..2000) -> 2000..3000
        let nextDefault = cov.nextMissingChunk(
            totalSize: 10_000,
            chunkSize: 1000,
            inFlight: inFlight,
            preferredOffsets: []
        )
        XCTAssertEqual(nextDefault?.start, 2000)
        XCTAssertEqual(nextDefault?.end, 3000)
    }

    func testStreamingPagePriorityOrder() {
        XCTAssertEqual(khStreamingPagePriority(current: 0, pageCount: 10), [0, 1, 2])
        XCTAssertEqual(khStreamingPagePriority(current: 4, pageCount: 10), [4, 5, 6, 3])
        XCTAssertEqual(khStreamingPagePriority(current: 9, pageCount: 10), [9, 8])
        XCTAssertEqual(khStreamingPagePriority(current: 0, pageCount: 1), [0])
        XCTAssertEqual(khStreamingPagePriority(current: 0, pageCount: 0), [])
    }

    // MARK: - End-to-end KHStreamingPDFSource + PDFKit tests

    func testStreamingSourceRendersFirstPageAndCompletesCache() async throws {
        let colors: [UIColor] = [.red, .green, .blue, .yellow]
        let pdfData = makeColoredPDF(colors: colors)
        let totalSize = Int64(pdfData.count)
        let chunkSize = 4096
        let lastIdx = Int((totalSize - 1) / Int64(chunkSize))

        // Build a real skeleton with header chunk(s) and tail/xref chunk(s).
        // (For small synthetic PDFs, include chunk 0 and last 2 chunks.)
        var skelIndices = Set<Int>([0, max(0, lastIdx - 1), lastIdx])
        // Also ensure PDF catalog/page tree objects are readable during CGPDFDocument init:
        // include first and last 2 chunks; if PDF is tiny (< 4 chunks), include all but middle.
        let sortedIndices = skelIndices.sorted()
        let skelPayload = makeSkeletonPayload(
            from: pdfData,
            chunkSize: chunkSize,
            chunkIndices: sortedIndices,
            pages: colors.count
        )
        let skeleton = try XCTUnwrap(KHSkeleton.parse(data: skelPayload, defaultSize: totalSize))

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kh-stream-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let dest = tmpDir.appendingPathComponent("book.pdf")
        let sidecar = tmpDir.appendingPathComponent("book.json")
        let part = tmpDir.appendingPathComponent("book.part")

        let fetchLock = NSLock()
        var fetchedRequests = 0
        let source = try XCTUnwrap(KHStreamingPDFSource(
            rev: "abc123456789",
            origSize: totalSize,
            skeleton: skeleton,
            cacheDest: dest,
            cacheSidecar: sidecar,
            cachePart: part,
            backgroundWorkers: 3,
            backgroundChunkSize: 8192
        ) { start, endInclusive in
            fetchLock.lock()
            fetchedRequests += 1
            fetchLock.unlock()
            let s = Int(start)
            let e = min(pdfData.count, Int(endInclusive) + 1)
            guard s < e else { return .incomplete }
            return .ok(pdfData.subdata(in: s..<e))
        })

        // 1. Metadata & page count are known immediately with 0 network calls!
        XCTAssertEqual(source.pageCount, colors.count)
        fetchLock.lock()
        let initialCalls = fetchedRequests
        fetchLock.unlock()
        XCTAssertEqual(initialCalls, 0)

        // 2. Prepare page 0 renders accurately (red center pixel).
        let rendered = await source.prepareInitialPage(index: 0)
        XCTAssertTrue(rendered)
        let page0Img = try XCTUnwrap(source.cachedPageImage(at: 0))
        let rgb = centerPixelRGB(of: page0Img)
        XCTAssertGreaterThan(rgb.r, 200)
        XCTAssertLessThan(rgb.g, 50)
        XCTAssertLessThan(rgb.b, 50)

        // 3. PDFDocument + PDFView integration works cleanly on MainActor.
        await MainActor.run {
            let doc = source.makeDocument()
            XCTAssertEqual(doc.pageCount, colors.count)
            let pdfView = PDFView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            pdfView.document = doc
            if let first = doc.page(at: 0) {
                pdfView.go(to: first)
            }
            XCTAssertNotNil(pdfView.currentPage)
        }

        // 4. Background download finishes, promotes .part -> .pdf, writes sidecar.
        let completeExp = expectation(description: "Background cache completes")
        if source.isFileComplete {
            completeExp.fulfill()
        } else {
            source.onFileComplete = { _ in completeExp.fulfill() }
            source.startBackgroundDownload(prioritizingPage: 0)
        }
        await fulfillment(of: [completeExp], timeout: 10.0)

        XCTAssertTrue(source.isFileComplete)
        let cachedData = try Data(contentsOf: dest)
        XCTAssertEqual(cachedData, pdfData)
        let sideData = try Data(contentsOf: sidecar)
        let sideObj = try XCTUnwrap(JSONSerialization.jsonObject(with: sideData) as? [String: Any])
        XCTAssertEqual(sideObj["rev"] as? String, "abc123456789")
        XCTAssertEqual((sideObj["size"] as? NSNumber)?.int64Value, totalSize)
        XCTAssertEqual(PDFDocument(url: dest)?.pageCount, colors.count)
    }

    func testCancelCleansUpPartFile() throws {
        let pdfData = makeColoredPDF(colors: [.red, .blue, .green])
        let totalSize = Int64(pdfData.count)
        let chunkSize = 4096
        let lastIdx = Int((totalSize - 1) / Int64(chunkSize))
        // Ensure at least one chunk is missing so it doesn't immediately promote in init
        let indices = lastIdx >= 2 ? [0, lastIdx] : [0]
        let payload = makeSkeletonPayload(from: pdfData, chunkSize: chunkSize, chunkIndices: indices, pages: 3)
        let skeleton = try XCTUnwrap(KHSkeleton.parse(data: payload, defaultSize: totalSize))

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kh-stream-cancel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let dest = tmpDir.appendingPathComponent("book.pdf")
        let sidecar = tmpDir.appendingPathComponent("book.json")
        let part = tmpDir.appendingPathComponent("book.part")

        if let source = KHStreamingPDFSource(
            rev: "rev999999999",
            origSize: totalSize,
            skeleton: skeleton,
            cacheDest: dest,
            cacheSidecar: sidecar,
            cachePart: part
        ) { _, _ in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            return .cancelled
        } {
            source.startBackgroundDownload(prioritizingPage: 0)
            source.cancel()
            XCTAssertTrue(source.isCancelled)
            if !source.isFileComplete {
                XCTAssertFalse(FileManager.default.fileExists(atPath: part.path))
            }
        }
    }
}
