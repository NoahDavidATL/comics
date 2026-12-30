import Foundation
import CryptoKit
import CoreSpotlight
import UniformTypeIdentifiers

/// On-disk home for comics saved by the native downloader.
///
/// Application Support/OfflineComics/
///   <sha256(path)>.bin        the comic file
///   <sha256(path)>.meta.json  /api/meta response for that comic
///   <sha256(path)>.skel       /api/skeleton bytes (page index), when available
///   index.json                list of saved comics
///   jobs.json                 downloads still in progress (so they resume)
///
/// The folder is excluded from iCloud backup.
final class OfflineComicStore {
    static let shared = OfflineComicStore()
    static let spotlightDomain = "com.kody.comics.issue"

    struct Entry: Codable {
        var path: String
        var title: String
        var size: Int64
        var savedAt: Double
        var contentType: String
        var rev: String
        var id: String
        var series: String
        var seriesDir: String
        var issueNum: String
        var coverUrl: String
        var smart: Bool
        var pages: Int?
    }

    struct Job: Codable {
        var path: String
        var rev: String
        var size: Int64
        var nextStart: Int64
        var title: String
        var series: String
        var seriesDir: String
        var issueNum: String
        var coverUrl: String
        var smart: Bool
        var pages: Int?
        var id: String
        var startedAt: Double
        /// Set when a transfer fails: the job is kept so the
        /// Downloads screen can show the failed row with Retry
        /// (the web keeps failed items in its manifest the same
        /// way). Optional so older jobs files still decode.
        var failedAt: Double? = nil
    }

    let directory: URL
    private let lock = NSLock()

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        directory = base.appendingPathComponent("OfflineComics", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var dir = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
    }

    static func key(for path: String) -> String {
        SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func fileURL(_ path: String) -> URL { directory.appendingPathComponent(Self.key(for: path) + ".bin") }
    func partURL(_ path: String) -> URL { directory.appendingPathComponent(Self.key(for: path) + ".part") }
    func metaURL(_ path: String) -> URL { directory.appendingPathComponent(Self.key(for: path) + ".meta.json") }
    func skeletonURL(_ path: String) -> URL { directory.appendingPathComponent(Self.key(for: path) + ".skel") }
    func thumbURL(_ path: String) -> URL { directory.appendingPathComponent(Self.key(for: path) + ".thumb.jpg") }
    private var indexURL: URL { directory.appendingPathComponent("index.json") }
    private var jobsURL: URL { directory.appendingPathComponent("jobs.json") }

    // MARK: index

    func entries() -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        return readIndex()
    }

    func entry(for path: String) -> Entry? {
        entries().first { $0.path == path }
    }

    func has(_ path: String) -> Bool {
        entry(for: path) != nil && FileManager.default.fileExists(atPath: fileURL(path).path)
    }

    func save(_ entry: Entry) {
        lock.lock()
        var all = readIndex().filter { $0.path != entry.path }
        all.append(entry)
        writeIndex(all)
        lock.unlock()
        indexInSpotlight(entry)
    }

    @discardableResult
    func delete(_ path: String) -> Bool {
        lock.lock()
        let fm = FileManager.default
        for url in [fileURL(path), partURL(path), metaURL(path), skeletonURL(path), thumbURL(path)] {
            try? fm.removeItem(at: url)
        }
        writeIndex(readIndex().filter { $0.path != path })
        lock.unlock()
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [path], completionHandler: nil)
        return true
    }

    func deleteAll() {
        for e in entries() { delete(e.path) }
    }

    private func readIndex() -> [Entry] {
        guard let data = try? Data(contentsOf: indexURL) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    private func writeIndex(_ entries: [Entry]) {
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    // MARK: CoreSpotlight

    func reindexAllInSpotlight() {
        for entry in entries() {
            indexInSpotlight(entry)
        }
    }

    func indexInSpotlight(_ entry: Entry) {
        let title = entry.title.isEmpty ? (entry.path as NSString).lastPathComponent : entry.title
        indexSpotlightRecord(
            path: entry.path,
            title: title,
            series: entry.series,
            issueNum: entry.issueNum,
            coverUrl: entry.coverUrl,
            subtitle: entry.series.isEmpty ? "Downloaded comic" : "\(entry.series) · Downloaded comic"
        )
    }

    func indexSpotlightItems(_ items: [[String: Any]]) {
        for item in items.prefix(50) {
            guard let path = item["path"] as? String, !path.isEmpty else { continue }
            let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayTitle = (title?.isEmpty == false) ? title! : (path as NSString).lastPathComponent
            let series = item["series"] as? String ?? ""
            let issueNum = item["issueNum"] as? String ?? ""
            let coverUrl = item["coverUrl"] as? String ?? ""
            let subtitle = series.isEmpty ? "Comics Library" : "\(series) · Comics Library"
            indexSpotlightRecord(
                path: path,
                title: displayTitle,
                series: series,
                issueNum: issueNum,
                coverUrl: coverUrl,
                subtitle: subtitle
            )
        }
    }

    private func indexSpotlightRecord(
        path: String,
        title: String,
        series: String,
        issueNum: String,
        coverUrl: String,
        subtitle: String
    ) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let thumbFile = thumbURL(path)
        let publish: (Data?) -> Void = { thumbData in
            let attrs = CSSearchableItemAttributeSet(contentType: .content)
            attrs.title = title
            attrs.contentDescription = subtitle
            attrs.keywords = [title, series, issueNum, "Comics"].filter { !$0.isEmpty }
            if let thumbData {
                attrs.thumbnailData = thumbData
            }
            let searchable = CSSearchableItem(
                uniqueIdentifier: path,
                domainIdentifier: Self.spotlightDomain,
                attributeSet: attrs
            )
            searchable.expirationDate = Date.distantFuture
            CSSearchableIndex.default().indexSearchableItems([searchable], completionHandler: nil)
        }

        if let cached = try? Data(contentsOf: thumbFile), !cached.isEmpty {
            publish(cached)
            return
        }

        // Index immediately with metadata, then enrich with cover thumbnail if available.
        publish(nil)

        guard !coverUrl.isEmpty else { return }
        let resolved: URL?
        if let abs = URL(string: coverUrl), abs.scheme?.lowercased() == "https" || abs.scheme?.lowercased() == "http" {
            resolved = abs
        } else {
            resolved = URL(string: coverUrl.hasPrefix("/") ? String(coverUrl.dropFirst()) : coverUrl, relativeTo: ComicsSite.home)?.absoluteURL
        }
        guard let url = resolved else { return }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, !data.isEmpty, data.count <= 2 * 1024 * 1024 else { return }
            try? data.write(to: thumbFile, options: .atomic)
            publish(data)
        }.resume()
    }

    // MARK: active jobs (resume across launches)

    func jobs() -> [Job] {
        lock.lock(); defer { lock.unlock() }
        return readJobs()
    }

    func saveJob(_ job: Job) {
        lock.lock(); defer { lock.unlock() }
        var all = readJobs().filter { $0.path != job.path }
        all.append(job)
        writeJobs(all)
    }

    func removeJob(_ path: String) {
        lock.lock(); defer { lock.unlock() }
        writeJobs(readJobs().filter { $0.path != path })
    }

    private func readJobs() -> [Job] {
        guard let data = try? Data(contentsOf: jobsURL) else { return [] }
        return (try? JSONDecoder().decode([Job].self, from: data)) ?? []
    }

    private func writeJobs(_ jobs: [Job]) {
        if let data = try? JSONEncoder().encode(jobs) {
            try? data.write(to: jobsURL, options: .atomic)
        }
    }

    // MARK: bytes

    func metaJSON(_ path: String) -> Any? {
        guard let data = try? Data(contentsOf: metaURL(path)) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    func skeletonData(_ path: String) -> Data? {
        try? Data(contentsOf: skeletonURL(path))
    }

    /// Bytes [begin, end) of a saved comic, like JavaScript slice semantics.
    func readRange(path: String, begin: Int64, end: Int64) -> Data? {
        guard begin >= 0, end > begin else { return nil }
        let url = fileURL(path)
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: UInt64(begin))
            let want = Int(end - begin)
            guard let data = try handle.read(upToCount: want), data.count == want else { return nil }
            return data
        } catch {
            return nil
        }
    }

    func fileSize(_ url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
