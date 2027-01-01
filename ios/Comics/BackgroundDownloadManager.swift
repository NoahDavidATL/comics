import Foundation
import WebKit

/// Downloads comics with a background URLSession so transfers keep going when
/// the app is suspended or the screen is locked. iOS relaunches the app in the
/// background to deliver finished files.
///
/// The Comics server hands out comic bytes in ranges of at most 4 MB
/// (/api/pdf?path=&rev=&start=&end=), so each comic is fetched as a chain of
/// background download tasks, each appended to a .part file. Up to 3 comics
/// transfer at the same time (tandem downloads).
final class BackgroundDownloadManager: NSObject, URLSessionDownloadDelegate {
    static let shared = BackgroundDownloadManager()
    static let sessionID = "com.kody.comics.bgdownloads"
    static let origin = "https://comics--noah.kody.run"
    static let chunkSize: Int64 = khComicChunkSize
    static let maxConcurrent = 3

    struct Request {
        var path: String
        var title: String
        var series: String
        var seriesDir: String
        var issueNum: String
        var coverUrl: String
        var smart: Bool
        var pages: Int?
    }

    /// Called on the main queue with an event dictionary for the web page.
    var onEvent: (([String: Any]) -> Void)?

    private let store = OfflineComicStore.shared
    private let state = DispatchQueue(label: "com.kody.comics.downloads")
    private var session: URLSession!
    private lazy var foreground: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 60
        return URLSession(configuration: c)
    }()

    private var waiting: [String] = []          // paths queued, not yet transferring
    private var running: Set<String> = []       // paths currently transferring
    private var cancelled: Set<String> = []
    private var progress: [String: Int64] = [:] // bytes saved so far
    private var backgroundCompletion: (() -> Void)?
    private var cookieHeader: String = ""

    private override init() {
        super.init()
    }

    func activate() {
        state.async {
            guard self.session == nil else { return }
            let config = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
            config.isDiscretionary = false
            config.sessionSendsLaunchEvents = true
            config.httpMaximumConnectionsPerHost = Self.maxConcurrent
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.allowsCellularAccess = true
            self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.reattach()
        }
    }

    func handleEvents(for identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == Self.sessionID else { completionHandler(); return }
        activate()
        state.async { self.backgroundCompletion = completionHandler }
    }

    // MARK: cookies

    /// Copies the web view's cookies (Kody sign-in) so native requests are signed in the same way.
    func refreshCookies(_ done: (() -> Void)? = nil) {
        DispatchQueue.main.async {
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                let host = URL(string: Self.origin)!.host!
                let relevant = cookies.filter { c in
                    let d = c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain
                    return host == d || host.hasSuffix("." + d)
                }
                let header = relevant.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                self.state.async {
                    self.cookieHeader = header
                    done?()
                }
            }
        }
    }

    private func authorize(_ request: inout URLRequest) {
        if !cookieHeader.isEmpty { request.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        request.setValue(Self.origin + "/", forHTTPHeaderField: "Referer")
    }

    // MARK: public API

    func start(_ req: Request) {
        activate()
        refreshCookies {
            self.state.async {
                let path = req.path
                if self.store.has(path) {
                    self.emit(["type": "complete", "path": path, "entry": self.entryDict(self.store.entry(for: path))])
                    return
                }
                if self.running.contains(path) || self.waiting.contains(path) { return }
                self.cancelled.remove(path)
                // A manual (non-smart) start clears the path's
                // smart exclusion, as on web (offline.js: a
                // manual download of a skipped path un-skips it).
                if !req.smart { Self.clearSmartSkip(path) }
                var job = self.store.jobs().first { $0.path == path }
                if job?.failedAt != nil {
                    // Retry of a failed record.
                    job?.failedAt = nil
                    job?.nextStart = 0
                    if let job { self.store.saveJob(job) }
                }
                if job == nil {
                    job = OfflineComicStore.Job(
                        path: path, rev: "", size: 0, nextStart: 0,
                        title: req.title, series: req.series, seriesDir: req.seriesDir,
                        issueNum: req.issueNum, coverUrl: req.coverUrl, smart: req.smart,
                        pages: req.pages, id: "", startedAt: Date().timeIntervalSince1970 * 1000
                    )
                    self.store.saveJob(job!)
                }
                self.waiting.append(path)
                self.emitProgress(path, phase: "queued")
                self.pump()
            }
        }
    }

    func cancel(path: String) {
        state.async {
            self.cancelled.insert(path)
            self.waiting.removeAll { $0 == path }
            self.session?.getAllTasks { tasks in
                for t in tasks where Self.path(of: t) == path { t.cancel() }
            }
            let wasRunning = self.running.contains(path)
            self.store.removeJob(path)
            try? FileManager.default.removeItem(at: self.store.partURL(path))
            self.progress[path] = nil
            if !wasRunning {
                self.emit(["type": "cancelled", "path": path])
            }
            // A running task reports its cancellation in didCompleteWithError.
        }
    }

    func delete(path: String) {
        // A manual delete excludes the path from Smart
        // Downloads and pauses smart fetching for 2 minutes
        // (offline.js excludeSmart / pauseSmartAfterDelete,
        // CB-144). Evictions call the store directly and never
        // land here.
        Self.excludeSmart(path)
        Self.pauseSmartAfterDelete()
        cancel(path: path)
        state.async {
            self.store.delete(path)
            self.emit(["type": "deleted", "path": path])
        }
    }

    func deleteAll(paths: [String]) {
        if !paths.isEmpty { Self.pauseSmartAfterDelete() }
        for p in paths {
            Self.excludeSmart(p)
            cancel(path: p)
            state.async {
                self.store.delete(p)
                self.emit(["type": "deleted", "path": p])
            }
        }
    }

    // MARK: Smart exclusion + pause (offline.js smartSkip / CB-144)

    private static let smartSkipKey = "kh.smartSkipNative"
    private static let smartPauseKey = "kh.smartPauseUntilNative"

    static func excludeSmart(_ path: String) {
        var list = UserDefaults.standard.stringArray(forKey: smartSkipKey) ?? []
        if list.contains(path) { return }
        list.append(path)
        if list.count > 500 { list.removeFirst(list.count - 500) }
        UserDefaults.standard.set(list, forKey: smartSkipKey)
    }

    static func clearSmartSkip(_ path: String) {
        var list = UserDefaults.standard.stringArray(forKey: smartSkipKey) ?? []
        if list.contains(path) {
            list.removeAll { $0 == path }
            UserDefaults.standard.set(list, forKey: smartSkipKey)
        }
    }

    static func smartExcluded(_ path: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: smartSkipKey) ?? []).contains(path)
    }

    static func pauseSmartAfterDelete() {
        UserDefaults.standard.set(Date().timeIntervalSince1970 * 1000 + 120_000,
                                  forKey: smartPauseKey)
    }

    static func smartPaused() -> Bool {
        UserDefaults.standard.double(forKey: smartPauseKey)
            > Date().timeIntervalSince1970 * 1000
    }

    // MARK: Live states for the Downloads screen

    /// A snapshot of in-flight / failed downloads for the
    /// native Downloads screen: state is "downloading",
    /// "waiting", or "failed" (offline.js item states).
    func liveStates() -> [String: KHLiveDownload] {
        state.sync {
            var out: [String: KHLiveDownload] = [:]
            for job in store.jobs() {
                if job.failedAt != nil {
                    out[job.path] = KHLiveDownload(state: "failed", pct: 0)
                } else if running.contains(job.path) {
                    let loaded = progress[job.path] ?? job.nextStart
                    let pct = job.size > 0 ? min(99, Int(loaded * 100 / job.size)) : 0
                    out[job.path] = KHLiveDownload(state: "downloading", pct: pct)
                } else {
                    out[job.path] = KHLiveDownload(state: "waiting", pct: 0)
                }
            }
            return out
        }
    }

    // MARK: Smart Downloads cap enforcement

    /// The Smart Downloads preferences the native Downloads
    /// screen edits (UserDefaults), in the web's shape and
    /// clamping (offline.js getSmartPrefs/setSmartPrefs).
    static func smartPrefs() -> KHSmartPrefs {
        let d = UserDefaults.standard
        return KHSmartPrefs.clamped(
            enabled: (d.object(forKey: "kh.smartEnabled") as? Bool) ?? true,
            keepNext: (d.object(forKey: "kh.smartKeepNext") as? Int) ?? 2,
            autoRemove: (d.object(forKey: "kh.smartAutoRemove") as? Bool) ?? true,
            limitGb: (d.object(forKey: "kh.smartLimitGb") as? Double) ?? 1.5)
    }

    /// The web's eviction pass (offline.js pickEvictions, run by
    /// runSmart before it fills): with autoRemove on, finished
    /// smart downloads go first; then, if all downloads together
    /// still exceed the limit, smart downloads are removed
    /// oldest-first until they fit. Manual downloads are never
    /// evicted. Runs after every completed download and whenever
    /// the Library's Downloads view asks.
    func enforceSmartCap() {
        activate()
        refreshCookies {
            self.state.async {
                let prefs = Self.smartPrefs()
                guard prefs.enabled else { return }
                self.fetchFinishedPaths { finished in
                    self.state.async {
                        let entries = self.store.entries().map {
                            KHSmartEntry(path: $0.path, size: $0.size,
                                         savedAt: $0.savedAt, smart: $0.smart)
                        }
                        for path in khSmartEvictions(entries: entries,
                                                     finished: finished,
                                                     prefs: prefs) {
                            if self.store.delete(path) {
                                self.emit(["type": "deleted", "path": path])
                            }
                        }
                    }
                }
            }
        }
    }

    /// The Smart engine's view of the pool (offline.js
    /// smartRoom): free concurrent slots and the paths with a
    /// live job. Item H #6.
    func smartSnapshot(_ done: @escaping (_ room: Int, _ active: Set<String>) -> Void) {
        state.async {
            done(max(0, Self.maxConcurrent - self.running.count - self.waiting.count),
                 self.running.union(self.waiting))
        }
    }

    /// The finished-path set from GET /api/reads (books map:
    /// path -> [page, pages, finished]) — the same read state the
    /// web's eviction pass consults.
    private func fetchFinishedPaths(_ done: @escaping (Set<String>) -> Void) {
        var comps = URLComponents(string: Self.origin + "/api/reads")!
        comps.queryItems = []
        var request = URLRequest(url: comps.url!)
        authorize(&request)
        foreground.dataTask(with: request) { data, response, _ in
            var finished = Set<String>()
            if let data,
               (response as? HTTPURLResponse)?.statusCode == 200,
               let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let books = obj["books"] as? [String: Any] {
                for (path, v) in books {
                    let arr = v as? [Any]
                    let flag = arr != nil && arr!.count > 2 ? arr![2] : nil
                    if (flag as? NSNumber)?.boolValue == true || (flag as? NSNumber)?.intValue == 1 {
                        finished.insert(path)
                    }
                }
            }
            done(finished)
        }.resume()
    }

    /// Snapshot for the web page: saved comics and downloads in flight.
    func snapshot(_ done: @escaping ([String: Any]) -> Void) {
        activate()
        state.async {
            let items = self.store.entries().map { self.entryDict($0) }
            var active: [[String: Any]] = []
            for job in self.store.jobs() where !self.cancelled.contains(job.path) {
                let loaded = self.progress[job.path] ?? self.store.fileSize(self.store.partURL(job.path))
                active.append([
                    "path": job.path,
                    "loaded": loaded,
                    "total": job.size,
                    "pct": job.size > 0 ? min(99, Int(loaded * 100 / job.size)) : 0,
                    "smart": job.smart,
                    "queued": self.waiting.contains(job.path),
                ])
            }
            DispatchQueue.main.async { done(["items": items, "active": active]) }
        }
    }

    /// Restarts saved jobs that have no live background task (for example after a failure or a refresh wake).
    func resumeInterruptedDownloads(_ done: @escaping () -> Void) {
        activate()
        refreshCookies {
            self.state.async {
                self.reattach {
                    self.state.async { DispatchQueue.main.async { done() } }
                }
            }
        }
    }

    // MARK: scheduling

    private func reattach(_ done: (() -> Void)? = nil) {
        guard let session else { done?(); return }
        session.getAllTasks { tasks in
            self.state.async {
                let live = Set(tasks.filter { $0.state == .running }.compactMap { Self.path(of: $0) })
                for job in self.store.jobs() {
                    if live.contains(job.path) {
                        self.running.insert(job.path)
                    } else if !self.waiting.contains(job.path) && !self.running.contains(job.path) {
                        self.waiting.append(job.path)
                    }
                }
                self.pump()
                done?()
            }
        }
    }

    private func pump() {
        while running.count < Self.maxConcurrent, !waiting.isEmpty {
            let path = waiting.removeFirst()
            guard let job = store.jobs().first(where: { $0.path == path }) else { continue }
            running.insert(path)
            if job.rev.isEmpty || job.size <= 0 {
                prepare(job)
            } else {
                startNextChunk(path)
            }
        }
    }

    private func finish(path: String) {
        running.remove(path)
        progress[path] = nil
        pump()
    }

    private func fail(path: String, message: String) {
        // Keep the job as a failed record (the web's manifest
        // keeps failed items for Retry); only the partial file
        // goes.
        if var job = store.jobs().first(where: { $0.path == path }) {
            job.failedAt = Date().timeIntervalSince1970 * 1000
            store.saveJob(job)
            // The web's smartFailed: a failed SMART download
            // is not retried by the engine this session.
            if job.smart { SmartDownloadEngine.shared.noteFailed(path) }
        }
        try? FileManager.default.removeItem(at: store.partURL(path))
        emit(["type": "failed", "path": path, "error": message])
        finish(path: path)
    }

    /// Remove a failed record without downloading (the options
    /// sheet's Remove for a failed item).
    func dismissFailed(path: String) {
        state.async {
            self.store.removeJob(path)
            try? FileManager.default.removeItem(at: self.store.partURL(path))
            self.emit(["type": "deleted", "path": path])
        }
    }

    // MARK: meta + skeleton

    private func prepare(_ job: OfflineComicStore.Job) {
        var comps = URLComponents(string: Self.origin + "/api/meta")!
        comps.queryItems = [URLQueryItem(name: "path", value: job.path)]
        var request = URLRequest(url: comps.url!)
        authorize(&request)
        foreground.dataTask(with: request) { data, response, error in
            self.state.async {
                if self.cancelled.contains(job.path) { self.finishCancelled(job.path); return }
                guard error == nil, let http = response as? HTTPURLResponse, http.statusCode == 200, let data,
                      let meta = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let rev = meta["rev"] as? String,
                      let size = (meta["size"] as? NSNumber)?.int64Value, size > 0 else {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    self.fail(path: job.path, message: code > 0 ? "Could not read comic info (HTTP \(code))" : "Could not read comic info")
                    return
                }
                try? data.write(to: self.store.metaURL(job.path), options: .atomic)
                var updated = job
                updated.rev = rev
                updated.size = size
                updated.id = (meta["id"] as? String) ?? ""
                if updated.title.isEmpty { updated.title = (meta["name"] as? String) ?? (job.path as NSString).lastPathComponent }
                self.store.saveJob(updated)
                self.fetchSkeleton(path: job.path, rev: rev, round: 0) {
                    self.state.async { self.startNextChunk(job.path) }
                }
            }
        }.resume()
    }

    private func fetchSkeleton(path: String, rev: String, round: Int, done: @escaping () -> Void) {
        var comps = URLComponents(string: Self.origin + "/api/skeleton")!
        comps.queryItems = [URLQueryItem(name: "path", value: path), URLQueryItem(name: "rev", value: rev)]
        var request = URLRequest(url: comps.url!)
        authorize(&request)
        foreground.dataTask(with: request) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 202 && round < 20 {
                DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
                    self.fetchSkeleton(path: path, rev: rev, round: round + 1, done: done)
                }
                return
            }
            if code == 200, let data, data.count >= 4 {
                try? data.write(to: self.store.skeletonURL(path), options: .atomic)
            }
            done()
        }.resume()
    }

    // MARK: chunks

    private func startNextChunk(_ path: String) {
        guard let job = store.jobs().first(where: { $0.path == path }) else { finish(path: path); return }
        if cancelled.contains(path) { finishCancelled(path); return }
        let part = store.partURL(path)
        if !FileManager.default.fileExists(atPath: part.path) {
            FileManager.default.createFile(atPath: part.path, contents: nil)
        }
        let start = store.fileSize(part)
        if start >= job.size {
            completeFile(job)
            return
        }
        let end = min(job.size - 1, start + Self.chunkSize - 1)
        var comps = URLComponents(string: Self.origin + "/api/pdf")!
        comps.queryItems = [
            URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "rev", value: job.rev),
            URLQueryItem(name: "start", value: String(start)),
            URLQueryItem(name: "end", value: String(end)),
        ]
        var request = URLRequest(url: comps.url!)
        authorize(&request)
        let task = session.downloadTask(with: request)
        task.taskDescription = Self.describe(path: path, start: start)
        progress[path] = start
        emitProgress(path, phase: "file")
        task.resume()
    }

    private func completeFile(_ job: OfflineComicStore.Job) {
        let fm = FileManager.default
        let part = store.partURL(job.path)
        let dest = store.fileURL(job.path)
        try? fm.removeItem(at: dest)
        do {
            try fm.moveItem(at: part, to: dest)
        } catch {
            fail(path: job.path, message: "Could not save the comic on this device.")
            return
        }
        var url = dest
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        let entry = OfflineComicStore.Entry(
            path: job.path,
            title: job.title,
            size: store.fileSize(dest),
            savedAt: Date().timeIntervalSince1970 * 1000,
            contentType: "application/octet-stream",
            rev: job.rev,
            id: job.id,
            series: job.series,
            seriesDir: job.seriesDir,
            issueNum: job.issueNum,
            coverUrl: job.coverUrl,
            smart: job.smart,
            pages: job.pages
        )
        store.save(entry)
        store.removeJob(job.path)
        emit(["type": "complete", "path": job.path, "entry": entryDict(entry)])
        finish(path: job.path)
        // The web runs its eviction pass whenever the smart engine
        // settles after a download; the native pipeline does the
        // same after each completion — and then the engine
        // refills the freed slot (Item H #6: runSmart's fill
        // half, previously missing natively).
        enforceSmartCap()
        SmartDownloadEngine.shared.run(store: NativeSearchStore.shared)
    }

    private func finishCancelled(_ path: String) {
        cancelled.remove(path)
        store.removeJob(path)
        try? FileManager.default.removeItem(at: store.partURL(path))
        emit(["type": "cancelled", "path": path])
        finish(path: path)
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let path = Self.path(of: downloadTask) else { return }
        state.async {
            guard !self.cancelled.contains(path) else { return }
            let base = self.store.fileSize(self.store.partURL(path))
            self.progress[path] = base + totalBytesWritten
            self.emitProgress(path, phase: "file")
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let path = Self.path(of: downloadTask), let start = Self.start(of: downloadTask) else { return }
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        // The temp file is removed when this method returns, so append it now.
        let chunk: Data? = code == 200 ? try? Data(contentsOf: location) : nil
        state.sync {
            self.finishedChunks[downloadTask.taskIdentifier] = (code: code, start: start, bytes: chunk, path: path)
        }
    }

    private var finishedChunks: [Int: (code: Int, start: Int64, bytes: Data?, path: String)] = [:]

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let path = Self.path(of: task) else { return }
        state.async {
            let finished = self.finishedChunks.removeValue(forKey: task.taskIdentifier)
            if self.cancelled.contains(path) || (error as NSError?)?.code == NSURLErrorCancelled {
                self.finishCancelled(path)
                return
            }
            guard let job = self.store.jobs().first(where: { $0.path == path }) else {
                self.finish(path: path)
                return
            }
            if let error {
                self.fail(path: path, message: "Download failed: \(error.localizedDescription)")
                return
            }
            guard let finished, finished.code == 200, let bytes = finished.bytes, !bytes.isEmpty else {
                let code = finished?.code ?? (task.response as? HTTPURLResponse)?.statusCode ?? 0
                self.fail(path: path, message: code == 409 ? "The comic file changed. Try again." : "Download failed (HTTP \(code))")
                return
            }
            let part = self.store.partURL(path)
            guard self.store.fileSize(part) == finished.start else {
                // Out of step (duplicate delivery); restart from what is on disk.
                self.startNextChunk(path)
                return
            }
            let want = min(job.size, finished.start + Self.chunkSize) - finished.start
            var data = bytes
            if Int64(data.count) > want { data = data.prefix(Int(want)) }
            do {
                let handle = try FileHandle(forWritingTo: part)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } catch {
                self.fail(path: path, message: "Could not save the comic on this device.")
                return
            }
            self.startNextChunk(path)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        state.async {
            let handler = self.backgroundCompletion
            self.backgroundCompletion = nil
            DispatchQueue.main.async { handler?() }
        }
    }

    // MARK: helpers

    private static func describe(path: String, start: Int64) -> String {
        "\(start)\n\(path)"
    }

    private static func path(of task: URLSessionTask) -> String? {
        guard let d = task.taskDescription, let nl = d.firstIndex(of: "\n") else { return nil }
        return String(d[d.index(after: nl)...])
    }

    private static func start(of task: URLSessionTask) -> Int64? {
        guard let d = task.taskDescription, let nl = d.firstIndex(of: "\n") else { return nil }
        return Int64(d[..<nl])
    }

    private func entryDict(_ e: OfflineComicStore.Entry?) -> [String: Any] {
        guard let e else { return [:] }
        var d: [String: Any] = [
            "path": e.path, "title": e.title, "size": e.size, "sizeBytes": e.size,
            "savedAt": e.savedAt, "downloadedAt": e.savedAt, "contentType": e.contentType,
            "rev": e.rev, "id": e.id, "series": e.series, "seriesDir": e.seriesDir,
            "issueNum": e.issueNum, "coverUrl": e.coverUrl, "smart": e.smart,
        ]
        if let p = e.pages { d["pages"] = p }
        return d
    }

    private func emitProgress(_ path: String, phase: String) {
        let job = store.jobs().first { $0.path == path }
        let total = job?.size ?? 0
        let loaded = progress[path] ?? 0
        emit([
            "type": "progress", "path": path, "loaded": loaded, "total": total,
            "pct": total > 0 ? min(99, Int(loaded * 100 / total)) : 0,
            "phase": phase, "smart": job?.smart ?? false,
        ])
    }

    private func emit(_ event: [String: Any]) {
        DispatchQueue.main.async { self.onEvent?(event) }
    }
}

/// One in-flight or failed download's live state for the
/// Downloads screen (offline.js item state + pct).
struct KHLiveDownload {
    var state: String   // "downloading" | "waiting" | "failed"
    var pct: Int
}
