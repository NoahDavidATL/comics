import Compression
import Foundation
import Network
import UIKit
import WebKit

// MARK: - Data models (the web search's data layer, mirrored)
//
// The native Search tab is backed by the SAME data the web search sheet
// uses (Noah, Dec 29 2026): /api/discover (+/issues), /api/covers,
// /api/orders, /api/reads, and the versioned statics issues.json,
// years.json, r10-events.json, pitches.js (KH_DATA), r9-data.js (KH_R9).
// Field letters match the payloads (and home.js) exactly.

let khSiteOrigin = "https://comics--noah.kody.run"

// The loose JSON accessors (khJStr/khJInt/khJBool/khJArr/khJDict)
// live in HomeData.swift: the model layer — and the test target,
// which compiles the model files without this store — uses them
// (khPitchFromJSON / khParseHomeEdition in HomeModel.swift).

struct KHPitchRef {
    var id: String
    var dir: String?
}

/// One variant-cover entry from variant-artists.json: the library
/// issue it belongs to (path relative to the comics root) and the
/// variant's cover image URL.
struct KHVariantIssue {
    var relPath: String
    var img: String
}

struct KHIIXEntry {
    var d: String
    var y: Int
    var n: [String: String]   // issue number -> filename
}

// MARK: - Dataset disk cache (item 40)

/// The raw startup payloads, persisted under Application
/// Support so a repeat launch renders Home from disk at once
/// and refreshes in the background (stale-while-revalidate).
/// Keys are dataset names ("api-discover", "v-pitches.js", …),
/// never URLs with queries.
enum KHDataCache {
    static var dir: URL? {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
        guard let d = base?.appendingPathComponent("ComicsDataCache", isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func read(_ key: String) -> Data? {
        guard let d = dir else { return nil }
        return try? Data(contentsOf: d.appendingPathComponent(key))
    }
    static func has(_ key: String) -> Bool {
        guard let d = dir else { return false }
        return FileManager.default.fileExists(atPath: d.appendingPathComponent(key).path)
    }
    static func write(_ key: String, _ data: Data) {
        guard let d = dir else { return }
        let url = d.appendingPathComponent(key)
        DispatchQueue.global(qos: .utility).async {
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - Store

/// Owns the search data layer: fetches with the app's session cookies,
/// keeps the parsed datasets in memory, and bumps `generation` as data
/// lands so the view can re-run the current query (the web sheet's
/// runSoon pattern).
final class NativeSearchStore: ObservableObject {
    static let shared = NativeSearchStore()

    @Published private(set) var generation = 0
    @Published private(set) var coreLoaded = false
    @Published private(set) var loadFailed = false
    /// Set once every secondary dataset has landed (or failed
    /// trying). Home's own gate is `homeReady` below (item
    /// 40); the item-21 guarantee — the showcase hero is part
    /// of Home's first paint — is carried by homeReady's
    /// pitches requirement.
    @Published private(set) var secondaryLoaded = false
    /// Item 40: Home's gate. Set once the Home-critical
    /// datasets (discover + covers + pitches + reads + last +
    /// drops + ratings) have landed — from the disk cache on
    /// a repeat launch, which is effectively immediate. The
    /// remaining datasets (issues.json, R9, notes, variant
    /// artists, CX sets, years, orders, events) stream in
    /// afterwards and flip `secondaryLoaded`; they belong to
    /// Search/Explore/Library/Creator, not Home.
    @Published private(set) var homeReady = false
    /// Item A (Dec 30): the precomputed Home Edition — hero +
    /// shared rows as ONE small JSON (/api/home-edition),
    /// generated twice daily server-side. When present, Home
    /// renders from it immediately (cache replay included)
    /// with no discover/pitches dependency; personal rows
    /// still merge in from the personal datasets.
    @Published private(set) var homeEdition: KHHomeEdition? = nil
    /// True after a network attempt finished without a current edition.
    /// Home then shows its other rows, with a placeholder in the showcase.
    @Published private(set) var homeEditionUnavailable = false
    private var homeEditionNetworkTask: Task<Void, Never>? = nil
    private var homeEditionRetryTask: Task<Void, Never>? = nil
    private var homeEditionClock: Timer? = nil
    private var homeEditionLastAttempt = Date.distantPast
    /// True while loadAll replays the disk cache (fetch calls
    /// are served from KHDataCache, no network).
    private var servingCache = false
    private var didServeCache = false
    @Published private(set) var recents: [String] = []

    private(set) var series: [KHSeriesRow] = [] {
        didSet { seriesRev += 1 }
    }
    private var seriesRev = 0
    private(set) var byDir: [String: KHSeriesRow] = [:]
    private(set) var covers: [String: String] = [:]
    private(set) var large: [String: String] = [:]
    private(set) var iixRaw: [String: [String]]? = nil
    private(set) var iss: [String: KHIssueMeta]? = nil
    private(set) var issuePathsByDir: [String: [String]] = [:]
    private(set) var yrs: [String: [String: (a: String, z: String)]]? = nil
    private(set) var events: [KHEvent] = []
    private(set) var orders: [KHOrderGroup] = []
    private(set) var kdPitches: [KHPitchRef] = []
    private(set) var kdEvents: [KHNamedRx] = []
    private(set) var kdChars: [KHNamedRx] = []
    private(set) var kdCreators: [(name: String, ids: [String])] = []
    private(set) var r9New: [KHNamedRx] = []
    private(set) var r9Locations: [KHLocation] = []
    /// R9.CO curated reading orders by hero name, R9.XO chapters
    /// by id, and R9.TEAMS rosters (character page, §10).
    private(set) var r9Curated: [String: KHCuratedDef] = [:]
    private(set) var r9XO: [String: KHCuratedChapter] = [:]
    private(set) var r9CoTitles: [String: String] = [:]
    private(set) var r9Teams: [String: [(String, [String])]] = [:]
    private(set) var r9TeamRx: [String: [String: String]] = [:]
    /// years.json "l" entries: [dir: (latest date, latest path)].
    private(set) var yrsLatest: [String: (date: String, path: String)] = [:]
    private(set) var readsDone: Set<String> = []
    private(set) var charImages: [String: String] = [:]

    // Native Home datasets (Phase 1, Dec 30 2026): the full pitch
    // records, the full reads map (page/pages/done per book), the
    // /api/last payload for Continue Reading, and the ratings
    // document for the affinity engine. All additive — Search keeps
    // using the fields it already used.
    private(set) var pitchesFull: [KHPitch] = []
    private(set) var readsBooks: [String: KHReadState] = [:]
    private(set) var lastItems: [KHContinueItem] = []
    private(set) var lastSingle: KHContinueItem? = nil
    private(set) var ratingsRaw: [String: (value: Int, atMs: Double)] = [:]
    /// My List (the web's kh:saved): server-backed in the reader's
    /// prefs (prefs.saved via /api/reads + POST /api/prefs) so web
    /// and native share one list. `savedList` is the full synced
    /// array (series dirs, "bk:<path>" books, "up:<id>" upcoming —
    /// the web's three entry kinds); `savedDirs` is the plain-dir
    /// subset the native surfaces render. UserDefaults
    /// "kh.nativeSaved" remains the on-device mirror/offline cache.
    @Published private(set) var savedList: [String] =
        UserDefaults.standard.stringArray(forKey: "kh.nativeSaved") ?? []
    @Published private(set) var savedDirs: [String] = []
    /// Connecting-cover sets (cx-sets.json): artist -> their sets,
    /// plus the web's cxArtist alias map.
    private(set) var cxArtists: [String: [KHCXSet]] = [:]
    private(set) var cxAlias: [String: String] = [:]
    /// Upcoming-release follows, from the /api/reads prefs payload
    /// (the same document the web's Following tab reads).
    @Published private(set) var follows: [KHPrefFollow] = []
    /// The Library section order (Item D): prefs.libOrder via
    /// /api/reads + POST /api/prefs, mirrored in UserDefaults
    /// "kh.libOrder" so a launch shows the account's order
    /// before the reads fetch lands. Sanitized on the way in —
    /// always a full permutation of the five section keys.
    @Published private(set) var libOrder: [String] =
        khLibOrderSanitized(UserDefaults.standard.stringArray(forKey: "kh.libOrder") ?? [])
    /// Whether this session is signed in, as proven by a
    /// successful /api/reads (per-reader routes 403 for
    /// guests). `readsSettled` flips when the first reads
    /// attempt finishes either way; until then the cached
    /// order stands. Guests get the default order and no
    /// account-saved customization (Item E gate).
    @Published private(set) var signedIn = false
    @Published private(set) var readsSettled = false
    /// The watched entities (home.js S.wf): creators/chars by
    /// name, locations by id, series by dir — the prefs family
    /// the follow bells write and the Following tab lists.
    @Published private(set) var watchedCreators: [String] = []
    @Published private(set) var watchedChars: [String] = []
    @Published private(set) var watchedLocs: [String] = []
    @Published private(set) var watchedSeries: [String] = []
    /// checkFollows' result: follow id → the owned book's path
    /// (S.avail), computed on demand by the Following tab.
    @Published private(set) var followAvail: [String: String] = [:]
    /// Variant-cover artists (variant-artists.json): artist name ->
    /// their variant issues (library-relative path + cover image).
    private(set) var variantArtists: [String: [KHVariantIssue]] = [:]
    /// The full variant-artists payload (sets, defaults, variant
    /// flags, alt paths) behind the VA artist pages.
    private(set) var variantArtistData: [String: KHVariantArtistData] = [:]
    /// R9.C character facts (first appearance / created by /
    /// powers / source) for the Character pages and the creator
    /// pages' Characters Created chips.
    private(set) var r9CharFacts: [String: KHCharFact] = [:]
    /// notes.json (KN): creator bio notes and character notes —
    /// the bio on creator pages, hooks on character pages, and
    /// the creator canon the search matcher folds in.
    private(set) var notesCr: [String: KHCreatorNote] = [:]
    private(set) var notesCh: [String: KHCharNote] = [:]
    private(set) var notesEv: [String: KHCharNote] = [:]
    /// Marvel drops (/api/marvel-drops): the raw latest/soon week
    /// buckets behind Home's Latest Comics / Coming Soon rows.
    /// khSplitDrops (HomeModel) does the web's re-bucketing.
    private(set) var dropsLatest: [KHDropWeek] = []
    private(set) var dropsSoon: [KHDropWeek] = []
    /// r9 EIS: [series rel dir, award, winner text, source URL].
    private(set) var r9Eisner: [KHEisnerEntry] = []
    /// r9 C intros (the "i" field) by character name — the
    /// Character Spotlight row's intro text.
    private(set) var charIntros: [String: String] = [:]
    private(set) var r9CharNames: Set<String> = []
    /// The xl cover versions from /api/covers (hero art source).
    private(set) var coversXL: [String: String] = [:]

    private var started = false
    private var assetVersion: String? = nil
    private var cookieHeader: String? = nil
    private let session: URLSession = {
        // Item 40(d): NOT ephemeral — the versioned statics are
        // served immutable (max-age=31536000, immutable), so a
        // persistent URL cache keeps them between launches
        // instead of re-downloading megabytes every cold start.
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024,
                                diskCapacity: 256 * 1024 * 1024)
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 60
        return URLSession(configuration: cfg)
    }()

    /// Connectivity for the web's offline banner (Item H
    /// #9): the web shows offlineBannerHtml from
    /// navigator.onLine; native had no connectivity signal
    /// at all, so neither Home nor Downloads could show it.
    @Published var isOnline = true
    private let pathMonitor = NWPathMonitor()

    private init() {
        recents = UserDefaults.standard.stringArray(forKey: "kh.nativeSearchRecents") ?? []
        savedDirs = khSavedDirs(savedList)
        // Item 40: last launch's asset version, so the cache
        // replay can build the same /v/<ver>/ URLs at once.
        assetVersion = UserDefaults.standard.string(forKey: "kh.assetVersion")
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let reconnected = online && !self.isOnline
                self.isOnline = online
                if reconnected && self.started {
                    await self.checkHomeEditionSlot()
                    await self.syncPendingProgress()
                }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "kh.pathmonitor"))
    }

    // MARK: Recents (native-only; web recents in localStorage do not
    // migrate — v1 decision, Noah Dec 29 2026)

    func addRecent(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return }
        var list = recents.filter { $0.lowercased() != q.lowercased() }
        list.insert(q, at: 0)
        recents = Array(list.prefix(5))
        UserDefaults.standard.set(recents, forKey: "kh.nativeSearchRecents")
    }

    // MARK: Loading

    func start() {
        if started { return }
        started = true
        // The current edition is small and on disk: put it on screen
        // before cookies or the rest of the startup pipeline.
        restoreCachedHomeEdition()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.homeEditionClock = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                guard UIApplication.shared.applicationState == .active else { return }
                Task { await self?.checkHomeEditionSlot() }
            }
        }
        loadRecentsFromDefaults()
        Task { await loadAll() }
        Task { await syncPendingProgress() }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { await self?.syncPendingProgress() }
            Task { await self?.checkHomeEditionSlot() }
        }
    }

    func retry() {
        loadFailed = false
        started = true
        Task { await loadAll() }
    }

    // Item M: the issue-credit index (khCreatorIndex over
    // the full 20k-entry iss map) was being REBUILT on every
    // access of the series page's creatorNames — the same
    // block-on-render disease as the character page crash.
    // Build it once per data generation and share it.
    private var creatorIndexCache: [String: KHCreatorCredit]? = nil
    private var creatorIndexGen = -1
    func creatorIndex() -> [String: KHCreatorCredit] {
        if let c = creatorIndexCache, creatorIndexGen == generation {
            return c
        }
        let credits: [String: KHIssueCredits] = (iss ?? [:]).mapValues {
            KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover)
        }
        let idx = khCreatorIndex(issues: credits,
                                 validDirs: Set(byDir.keys))
        creatorIndexCache = idx
        creatorIndexGen = generation
        return idx
    }

    private var heroCreatorPagesCache: [String: String] = [:]
    private var heroCreatorSelection: [String: [String]] = [:]
    private var heroCreatorIndexTask: Task<Void, Never>? = nil

    /// CB-169: follow name -> years of library series with that
    /// name, for the Followed Issues "owned" subtitle. Built once
    /// per series list (lazily, the first time Followed Issues
    /// needs it) instead of scanning every series per follow on
    /// every Home rebuild.
    private var followOwnedCache: [String: Set<String>]? = nil
    private var followOwnedCacheRev = -1

    func followOwnedIndex() -> [String: Set<String>] {
        if let c = followOwnedCache, followOwnedCacheRev == seriesRev { return c }
        let idx = khFollowOwnedIndex(seriesNames: series.map { $0.n })
        followOwnedCache = idx
        followOwnedCacheRev = seriesRev
        return idx
    }

    /// O(1) lookup for a series directory's issue paths from issues.json
    /// (pre-grouped off the main thread when issues.json loads).
    func issuePaths(forDir dir: String) -> [String] {
        let rel = dir.hasPrefix(khComicsRoot) ? String(dir.dropFirst(khComicsRoot.count)) : dir
        let trimmed = rel.hasSuffix("/") ? String(rel.dropLast()) : rel
        return issuePathsByDir[trimmed] ?? []
    }

    /// Rebuilds the hero creator-page lookup table off the main thread so
    /// SwiftUI body passes never scan 20,000+ issues on the main thread.
    private func scheduleHeroCreatorIndexRebuild() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let issSnapshot = self.iss ?? [:]
            let validDirs = Set(self.byDir.keys)
            let creatorNames = self.kdCreators.map(\.name)
            let varNames = Array(self.variantArtists.keys) + Array(self.variantArtistData.keys)
            let noteNames = Array(self.notesCr.keys)
            self.heroCreatorIndexTask?.cancel()
            self.heroCreatorIndexTask = Task.detached(priority: .utility) { [weak self] in
                var pages = khHeroCreatorPageIndex(iss: issSnapshot, validDirs: validDirs)
                if Task.isCancelled { return }
                func add(_ name: String) {
                    let key = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                    if key.count >= 4 && pages[key] == nil { pages[key] = name }
                }
                for name in creatorNames { add(name) }
                for name in varNames { add(name) }
                for name in noteNames { add(name) }
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.heroCreatorPagesCache = pages
                    self.heroCreatorSelection = [:]
                    self.bump()
                }
            }
        }
    }

    /// Hero links use the same library credits as the native
    /// creator page, plus the existing curated creator directory.
    /// Reads only the precomputed off-main index (never scans iss on main).
    func heroCreatorPageNames(for cr: String) -> [String] {
        guard !cr.isEmpty, !heroCreatorPagesCache.isEmpty else { return [] }
        if let cached = heroCreatorSelection[cr] { return cached }
        let selected = khHeroLinkedCreatorNames(cr: cr, pages: heroCreatorPagesCache)
        if heroCreatorSelection.count >= 20 { heroCreatorSelection = [:] }
        heroCreatorSelection[cr] = selected
        return selected
    }

    private func loadRecentsFromDefaults() {
        recents = UserDefaults.standard.stringArray(forKey: "kh.nativeSearchRecents") ?? []
    }

    private var isBatchLoading = false
    private var coalescedBumpTask: Task<Void, Never>? = nil

    private func bump(immediate: Bool = false) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if immediate || !self.isBatchLoading {
                self.coalescedBumpTask?.cancel()
                self.coalescedBumpTask = nil
                self.generation += 1
                return
            }
            if self.coalescedBumpTask != nil { return }
            self.coalescedBumpTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard let self, !Task.isCancelled else { return }
                self.coalescedBumpTask = nil
                self.generation += 1
            }
        }
    }

    private func loadAll() async {
        await MainActor.run { self.restoreCachedHomeEdition() }
        await refreshCookies()
        // If there is no current cached edition, fetch the real one now,
        // concurrently with replaying the other cached datasets.
        let needsEdition = await MainActor.run { () -> Bool in
            guard let ed = self.homeEdition else { return true }
            return khHomeEditionIsStale(ed, now: Date())
        }
        if needsEdition {
            _ = await MainActor.run { self.homeEditionNetworkFetch() }
        }
        // Item 40(a): stale-while-revalidate. If a previous
        // launch persisted the datasets, replay them from disk
        // first — Home renders from the cache as soon as the
        // pipeline below walks it — then run the same pipeline
        // against the network and let each fresh dataset
        // replace its cached copy as it lands.
        if KHDataCache.has("api-discover") {
            servingCache = true
            await runLoadPipeline(fromCache: true)
            servingCache = false
            didServeCache = coreLoaded
        }
        await runLoadPipeline(fromCache: false)
        // Last-chance pitches recovery (Bug 2): if the dataset
        // still has not landed after the network pass and its
        // backoff retries, try once more after a longer wait —
        // the overload windows measured on 2026-12-30 lasted
        // tens of seconds, longer than the in-pass backoff.
        if pitchesFull.isEmpty {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard let self, self.pitchesFull.isEmpty else { return }
                if self.assetVersion == nil { await self.resolveAssetVersion() }
                await self.loadPitches()
            }
        }
    }

    /// One pass over every dataset: version, core (discover +
    /// covers), the Home-critical secondaries, then the rest.
    /// Runs twice per launch at most — once against the disk
    /// cache, once against the network (item 40).
    private func runLoadPipeline(fromCache: Bool) async {
        // Item A: the Home Edition first — one small fetch
        // (or the disk-cache replay of it) puts the hero and
        // the shared rows on screen before anything else in
        // the pipeline lands.
        await MainActor.run { self.isBatchLoading = true }
        defer {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isBatchLoading = false
                self.bump(immediate: true)
            }
        }
        await loadHomeEdition(fromCache: fromCache)
        // Item 40(c): the asset-version scrape runs CONCURRENTLY
        // with the core fetch instead of serially before it, and
        // during the cache replay it resolves from the cached
        // /home HTML (seeded from the persisted version) with
        // no network at all. (data-manifest.json cannot supply
        // the version: static-assets.js computes it server-side
        // as an FNV hash of the asset bytes + manifest.)
        async let versionTask: Void = resolveAssetVersion()
        async let discoverData = fetchData(khSiteOrigin + "/api/discover")
        async let coversData = fetchData(khSiteOrigin + "/api/covers")
        var dData = await discoverData
        var cData = await coversData
        var ok = false
        if let dData, let obj = parseJSON(dData) as? [String: Any] {
            await applyDiscover(obj)
            ok = true
        }
        if let cData, let obj = parseJSON(cData) as? [String: Any] {
            await applyCovers(obj)
        }
        if !ok && !fromCache {
            // Bug 2 root-cause fix (Dec 30): the backend
            // intermittently 500s /api/discover (D1 overload —
            // measured 500s and a 38.9s success on 2026-12-30).
            // One bounded retry before this pass gives up on
            // the core; the old code never retried discover at
            // all, so one bad window failed the whole launch.
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            dData = await fetchData(khSiteOrigin + "/api/discover")
            cData = await fetchData(khSiteOrigin + "/api/covers")
            if let dData, let obj = parseJSON(dData) as? [String: Any] {
                await applyDiscover(obj)
                ok = true
            }
            if let cData, let obj = parseJSON(cData) as? [String: Any] {
                await applyCovers(obj)
            }
        }
        await MainActor.run {
            // A failed pass must not clobber a good earlier
            // one (item 40): the cache pass never raises the
            // failure flag (the network pass is still coming),
            // and a failed network pass keeps whatever the
            // cache served.
            if ok || (!fromCache && !self.didServeCache) { self.coreLoaded = ok }
            if !ok && !fromCache && !self.didServeCache { self.loadFailed = true }
            if ok { self.loadFailed = false }
            self.generation += 1
        }
        // Bug 2 root-cause fix (Dec 30): do NOT gate the
        // secondaries on discover. The old code returned here
        // when /api/discover failed, so loadPitches never ran
        // in that pass and Home's hero (pitches-gated) could
        // never appear for the life of the process. Pitches,
        // reads, last, drops and ratings are independent
        // datasets; they load whether or not discover did.
        _ = await versionTask
        // Home-critical secondaries first (item 40b): pitches
        // (hero/showcase), reads + last (Continue Reading,
        // read state), drops (Latest/Coming Soon), ratings
        // (row affinity). Home's gate flips when these land.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadPitches() }
            group.addTask { await self.loadReads() }
            group.addTask { await self.loadLast() }
            group.addTask { await self.loadDrops() }
            group.addTask { await self.loadRatings() }
        }
        // Home's hero, Three Picks and pitch rows all come from
        // the pitches dataset; one transient failure there left
        // build 38's Home with series rows but no showcase
        // (Noah's screenshot). The build-86 hardening retried
        // ONCE, immediately — inside the same backend-overload
        // window that caused the failure (measured: pitches
        // 500, then 200 only ~10s later, 2026-12-30). Retry
        // with backoff instead: re-resolve the version, wait,
        // and try again, up to three more attempts.
        if pitchesFull.isEmpty && !servingCache {
            for delay in [2.0, 5.0, 10.0] where pitchesFull.isEmpty {
                if assetVersion == nil { await resolveAssetVersion() }
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                await loadPitches()
            }
        }
        await MainActor.run { self.homeReady = true }
        // The rest belongs to Search/Explore/Library/Creator
        // and streams in after Home is up.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadIssuesDirs() }
            group.addTask { await self.loadOrders() }
            group.addTask { await self.loadIssuesJSON() }
            group.addTask { await self.loadYears() }
            group.addTask { await self.loadEvents() }
            group.addTask { await self.loadR9() }
            group.addTask { await self.loadVariantArtists() }
            group.addTask { await self.loadNotes() }
            group.addTask { await self.loadCXSets() }
        }
        await MainActor.run { self.secondaryLoaded = true }
        if !fromCache {
            await recoverDatasets()
        }
        // Item H #6: the Smart Downloads engine's launch
        // trigger (the web schedules runSmart once the app
        // has its data). Guarded internally on prefs, online
        // state, and read/series data being present.
        SmartDownloadEngine.shared.run(store: self)
    }

    /// Item F root-cause fix (Dec 30): every dataset loader is
    /// single-shot, so one transient failure (the backend's
    /// intermittent D1-overload 500s) permanently emptied that
    /// dataset for the life of the process — r9 facts (powers /
    /// Created By / intros), the covers map (every path-based
    /// cover), orders (Reading Order mode), events, years and
    /// issues each failed independently and silently, which is
    /// how one bad launch window produced Noah's build-86
    /// character page (no info icon, no Created By, blank
    /// covers, no mode switcher) while other screens looked
    /// fine. After the main pass, any dataset that is still
    /// empty gets retried on a backoff (4s, then 12s); pitches
    /// has its own stronger loop above and is not repeated
    /// here. The covers map is retried on the same schedule —
    /// it only rode the discover retry before, and discover
    /// succeeding did nothing for a failed covers fetch.
    private func recoverDatasets() async {
        for delay in [4.0, 12.0] {
            var pending: [() async -> Void] = []
            if covers.isEmpty { pending.append { await self.loadCoversMap() } }
            if r9CharFacts.isEmpty { pending.append { await self.loadR9() } }
            if orders.isEmpty { pending.append { await self.loadOrders() } }
            if events.isEmpty { pending.append { await self.loadEvents() } }
            if yrs == nil { pending.append { await self.loadYears() } }
            if iss == nil { pending.append { await self.loadIssuesJSON() } }
            if iixRaw?.isEmpty != false { pending.append { await self.loadIssuesDirs() } }
            if notesCh.isEmpty && notesCr.isEmpty { pending.append { await self.loadNotes() } }
            if pending.isEmpty { return }
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            for job in pending { await job() }
        }
    }

    /// /api/covers on its own, for the recovery rounds (the
    /// core pass fetches it inline beside discover).
    private func loadCoversMap() async {
        guard let data = await fetchData(khSiteOrigin + "/api/covers"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        await applyCovers(obj)
        bump()
    }

    /// The /home HTML scrape that yields the /v/<version>/
    /// prefix (the web app reads the same value from its boot
    /// payload). Persists the result for the next launch's
    /// cache replay.
    private func resolveAssetVersion() async {
        if let html = await fetchText(khSiteOrigin + "/home"),
           let m = KHRegexes.shared.groups(#"/v/([A-Za-z0-9_-]+)/"#, html),
           let ver = m[1] {
            assetVersion = ver
            UserDefaults.standard.set(ver, forKey: "kh.assetVersion")
        }
    }

    /// Restore only the current edition. An older edition is never
    /// displayed, not even briefly while the new one downloads.
    private func restoreCachedHomeEdition() {
        if let current = homeEdition, !khHomeEditionIsStale(current, now: Date()) { return }
        var restored: KHHomeEdition? = nil
        if let data = KHDataCache.read("api-home-edition"),
           let obj = parseJSON(data) as? [String: Any] {
            restored = khUsableHomeEdition(obj)
        }
        if homeEdition != restored { homeEdition = restored }
    }

    /// /api/home-edition: the precomputed Morning/Evening
    /// Edition (Item A). Small (tens of KB), persisted in
    /// KHDataCache ("api-home-edition").
    private func loadHomeEdition(fromCache: Bool) async {
        if fromCache {
            await MainActor.run { self.restoreCachedHomeEdition() }
            return
        }
        // An early fetch may already have obtained (or failed to obtain)
        // this launch's edition. Reuse it instead of fetching twice.
        let early = await MainActor.run { () -> Bool in
            if self.homeEditionEarlyFetch {
                self.homeEditionEarlyFetch = false
                return true
            }
            return false
        }
        let task = await MainActor.run { () -> Task<Void, Never>? in
            if let running = self.homeEditionNetworkTask { return running }
            if early { return nil }
            return self.startHomeEditionNetworkFetch()
        }
        await task?.value
    }

    private var homeEditionEarlyFetch = false

    @MainActor
    private func homeEditionNetworkFetch() -> Task<Void, Never> {
        homeEditionEarlyFetch = true
        return startHomeEditionNetworkFetch()
    }

    @MainActor
    private func startHomeEditionNetworkFetch() -> Task<Void, Never> {
        if let running = homeEditionNetworkTask { return running }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performHomeEditionNetworkFetch()
            self.homeEditionNetworkTask = nil
        }
        homeEditionNetworkTask = task
        return task
    }

    @MainActor
    private func performHomeEditionNetworkFetch(bypassCache: Bool = false) async {
        homeEditionLastAttempt = Date()
        var result: (Data, [String: Any])? = nil
        if var req = makeRequest(khSiteOrigin + "/api/home-edition") {
            if bypassCache || homeEdition == nil {
                req.cachePolicy = .reloadIgnoringLocalCacheData
            }
            if let (data, resp) = try? await session.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let obj = parseJSON(data) as? [String: Any] {
                result = (data, obj)
            }
        }

        if let (data, obj) = result, let ed = khUsableHomeEdition(obj) {
            KHDataCache.write("api-home-edition", data)
            homeEditionRetryTask?.cancel()
            homeEditionRetryTask = nil
            if homeEditionUnavailable { homeEditionUnavailable = false }
            if self.homeEdition?.edition != ed.edition || self.homeEdition == nil {
                self.homeEdition = ed
                self.bump(immediate: true)
            } else if var current = self.homeEdition,
                      current.heroPid == ed.heroPid, current.hero2Pid == ed.hero2Pid {
                // A published crop can change within the same edition.
                var changed = current.heroFocalY != ed.heroFocalY || current.hero2FocalY != ed.hero2FocalY
                current.heroFocalY = ed.heroFocalY
                current.hero2FocalY = ed.hero2FocalY
                for (id, pitch) in ed.pitches {
                    if let existing = current.pitches[id] {
                        if existing.focalY != pitch.focalY {
                            current.pitches[id]?.focalY = pitch.focalY
                            changed = true
                        }
                        // Labels can also be republished within the same edition.
                        if existing.showcaseTag != pitch.showcaseTag ||
                           existing.showcasePill != pitch.showcasePill ||
                           existing.seriesCount != pitch.seriesCount {
                            current.pitches[id]?.showcaseTag = pitch.showcaseTag
                            current.pitches[id]?.showcasePill = pitch.showcasePill
                            current.pitches[id]?.seriesCount = pitch.seriesCount
                            changed = true
                        }
                    }
                }
                if changed {
                    self.homeEdition = current
                    self.bump(immediate: true)
                }
            }
            return
        }

        // A failed fetch, or a server still holding the previous edition
        // just after 04:00/17:00 ET: keep a current edition if we have one.
        if let current = homeEdition, !khHomeEditionIsStale(current, now: Date()) { return }
        if homeEdition != nil { homeEdition = nil }
        homeEditionUnavailable = true
        bump(immediate: true)
        scheduleHomeEditionRetries()
    }

    @MainActor
    private func scheduleHomeEditionRetries() {
        guard homeEditionRetryTask == nil else { return }
        homeEditionRetryTask = Task { @MainActor [weak self] in
            for delay in [30.0, 60.0, 120.0, 180.0, 300.0, 300.0] {
                do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
                catch { return }
                guard let self, !Task.isCancelled else { return }
                if let ed = self.homeEdition, !khHomeEditionIsStale(ed, now: Date()) {
                    self.homeEditionRetryTask = nil
                    return
                }
                if UIApplication.shared.applicationState != .active { continue }
                let task = self.startHomeEditionNetworkFetch()
                await task.value
            }
            if !Task.isCancelled { self?.homeEditionRetryTask = nil }
        }
    }

    func retryHomeEdition() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.startHomeEditionNetworkFetch().value
        }
    }

    /// When the app returns or stays open across 04:00/17:00 ET,
    /// replace an expired edition with a placeholder and load the new one.
    @MainActor
    private func checkHomeEditionSlot() async {
        guard started else { return }
        if let ed = homeEdition, !khHomeEditionIsStale(ed, now: Date()) { return }
        if homeEditionNetworkTask != nil { return }
        restoreCachedHomeEdition()
        if homeEdition != nil {
            homeEditionUnavailable = false
            bump(immediate: true)
            return
        }
        // While waiting for a late edition, the bounded retry timer owns
        // the requests; don't add a fetch every minute as well.
        if homeEditionUnavailable && homeEditionRetryTask != nil { return }
        if homeEditionUnavailable && Date().timeIntervalSince(homeEditionLastAttempt) < 300 { return }
        await startHomeEditionNetworkFetch().value
    }

    /// /api/marvel-drops: { today, latest: [{fri, issues: [...]}],
    /// soon: [...] } — the payload home.js useDrops stores.
    private func loadDrops() async {
        guard let data = await fetchData(khSiteOrigin + "/api/marvel-drops"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        func weeks(_ raw: Any?) -> [KHDropWeek] {
            khJArr(raw).map { wraw in
                let w = khJDict(wraw)
                let issues = khJArr(w["issues"]).map { iraw -> KHDropIssue in
                    let i = khJDict(iraw)
                    return KHDropIssue(id: khJInt(i["id"]) ?? 0,
                                       t: khJStr(i["t"]) ?? "",
                                       y: khJInt(i["y"]),
                                       no: khJStr(i["no"]) ?? "",
                                       print: khJStr(i["print"]) ?? "",
                                       avail: khJStr(i["avail"]) ?? "",
                                       img: khJStr(i["img"]) ?? "",
                                       readable: i["readable"] as? Bool,
                                       available: i["available"] as? Bool,
                                       inLibrary: i["inLibrary"] as? Bool,
                                       hasPathKey: i.keys.contains("path"),
                                       pathEmpty: khJStr(i["path"])?.isEmpty ?? true)
                }
                return KHDropWeek(fri: khJStr(w["fri"]) ?? "", issues: issues)
            }
        }
        let latest = weeks(obj["latest"])
        let soon = weeks(obj["soon"])
        await MainActor.run {
            self.dropsLatest = latest
            self.dropsSoon = soon
        }
        bump()
    }

    private func loadIssuesDirs() async {
        guard let data = await fetchData(khSiteOrigin + "/api/discover/issues"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        var map: [String: [String]] = [:]
        for (k, v) in khJDict(obj["dirs"]) {
            map[k] = khJArr(v).compactMap { khJStr($0) }
        }
        await MainActor.run { self.iixRaw = map }
        bump()
    }

    private func loadOrders() async {
        guard let data = await fetchData(khSiteOrigin + "/api/orders"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        let parsed = khJArr(obj["groups"]).map { raw in
            let g = khJDict(raw)
            return KHOrderGroup(n: khJStr(g["n"]) ?? "",
                                p: khJArr(g["p"]).compactMap { khJStr($0) },
                                of: khJInt(g["of"]),
                                d: khJInt(g["d"]),
                                pt: khJStr(g["pt"]),
                                b: khJStr(g["b"]))
        }
        await MainActor.run { self.orders = parsed }
        bump()
    }

    private var heroCreditDataTask: Task<Void, Never>? = nil
    private var issuesJSONInFlight: Task<Void, Never>? = nil

    /// The edition showcase appears before the secondary datasets.
    /// Start loading its real writer/artist and release data right
    /// away rather than waiting behind discover and the other feeds.
    @MainActor
    func ensureHeroCreditData(needsEvents: Bool) async {
        if let running = heroCreditDataTask {
            await running.value
            if iss != nil && (!needsEvents || !events.isEmpty) { return }
        }
        if iss != nil && (!needsEvents || !events.isEmpty) { return }
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            for delay in [0.0, 4.0, 12.0] {
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                }
                if self.assetVersion == nil {
                    await self.resolveAssetVersion()
                }
                async let eventsLoad: Void = self.loadHeroEventsIfNeeded(needsEvents)
                let needsIss = await MainActor.run { self.iss == nil && !self.servingCache }
                if needsIss {
                    await self.loadIssuesJSON()
                }
                await eventsLoad
                let ready = await MainActor.run { self.iss != nil && (!needsEvents || !self.events.isEmpty) }
                if ready { return }
            }
        }
        heroCreditDataTask = task
        await task.value
        heroCreditDataTask = nil
    }

    private func loadHeroEventsIfNeeded(_ needed: Bool) async {
        let shouldLoad = await MainActor.run { needed && self.events.isEmpty && !self.servingCache }
        if shouldLoad {
            await loadEvents()
        }
    }

    private func loadIssuesJSON() async {
        // Deduplicate concurrent loads (e.g. ensureHeroCreditData vs runLoadPipeline).
        let existing = await MainActor.run { self.issuesJSONInFlight }
        if let existing {
            await existing.value
            return
        }
        let work = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self,
                  let data = await self.fetchVersioned("issues.json"),
                  let text = gunzipToString(data),
                  let obj = self.parseJSON(text) as? [String: Any] else { return }
            var map: [String: KHIssueMeta] = [:]
            map.reserveCapacity(obj.count)
            var byDirPaths: [String: [String]] = [:]
            for (k, v) in obj {
                let e = khJDict(v)
                map[k] = KHIssueMeta(date: khJStr(e["d"]), w: khJStr(e["w"]), a: khJStr(e["a"]),
                                     cover: khJStr(e["c"]),
                                     pg: khJInt(e["pg"]),
                                     blurb: khJStr(e["b"]),
                                     col: khJStr(e["col"]),
                                     fieldCount: e.count)
                if let slash = k.lastIndex(of: "/") {
                    let relDir = String(k[..<slash])
                    byDirPaths[relDir, default: []].append(k)
                }
            }
            for dir in byDirPaths.keys {
                byDirPaths[dir]?.sort()
            }
            await MainActor.run {
                self.iss = map
                self.issuePathsByDir = byDirPaths
            }
            self.scheduleHeroCreatorIndexRebuild()
            self.bump()
        }
        await MainActor.run { self.issuesJSONInFlight = work }
        await work.value
        await MainActor.run { self.issuesJSONInFlight = nil }
    }

    private func loadYears() async {
        guard let data = await fetchVersioned("years.json"), let text = gunzipToString(data),
              let obj = parseJSON(text) as? [String: Any] else { return }
        var map: [String: [String: (a: String, z: String)]] = [:]
        var latest: [String: (date: String, path: String)] = [:]
        for (dir, v) in obj {
            let l = khJArr(khJDict(v)["l"])
            if l.count > 1, let ld = khJStr(l[0]), let lp = khJStr(l[1]) {
                latest[dir] = (date: ld, path: lp)
            }
            let ymap = khJDict(khJDict(v)["y"])
            var inner: [String: (a: String, z: String)] = [:]
            for (year, rawEntry) in ymap {
                let entry = khJArr(rawEntry)
                inner[year] = (a: khJStr(entry.count > 0 ? entry[0] : nil) ?? "",
                               z: khJStr(entry.count > 1 ? entry[1] : nil) ?? "")
            }
            map[dir] = inner
        }
        await MainActor.run {
            self.yrs = map
            self.yrsLatest = latest
        }
        bump()
    }

    private func loadEvents() async {
        guard let data = await fetchVersioned("r10-events.json"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        let filePub = khJStr(obj["pub"])
        let parsedEvents = khJArr(obj["E"]).map { raw in
            let e = khJDict(raw)
            let parts = khJArr(e["o"]).map { praw -> KHEventPart in
                let p = khJArr(praw)
                return KHEventPart(key: khJStr(p.count > 0 ? p[0] : nil) ?? "",
                                   label: khJStr(p.count > 1 ? p[1] : nil) ?? "",
                                   volYear: khJInt(p.count > 2 ? p[2] : nil) ?? 0,
                                   issue: khJStr(p.count > 3 ? p[3] : nil) ?? "",
                                   kind: khJStr(p.count > 4 ? p[4] : nil) ?? "",
                                   year: khJInt(p.count > 5 ? p[5] : nil) ?? 0,
                                   explicit: p.count > 6 ? khJStr(p[6]) : nil)
            }
            return KHEvent(id: khJStr(e["id"]) ?? "",
                           n: khJStr(e["n"]) ?? "",
                           sn: khJStr(e["sn"]),
                           y: khJArr(e["y"]).compactMap { khJInt($0) },
                           b: khJArr(e["b"]).compactMap { khJStr($0) },
                           o: parts,
                           app: khJStr(e["app"]),
                           pub: khJStr(e["pub"]) ?? filePub ?? "Marvel",
                           h: khJStr(e["h"]) ?? "",
                           full: (e["full"] as? NSNumber)?.boolValue ?? false)
        }
        await MainActor.run { self.events = parsedEvents }
        bump()
    }

    private func loadPitches() async {
        guard let data = await fetchVersioned("pitches.js"),
              let text = String(data: data, encoding: .utf8),
              let obj = extractJSObject(text) else { return }
        let pRefs = khJArr(obj["pitches"]).map { raw in
            let p = khJDict(raw)
            return KHPitchRef(id: khJStr(p["id"]) ?? "", dir: khJStr(p["dir"]))
        }
        let pFull = khJArr(obj["pitches"]).map(khPitchFromJSON)
        let evList = khJArr(obj["events"]).compactMap { raw -> KHNamedRx? in
            let pair = khJArr(raw)
            guard let name = khJStr(pair.count > 0 ? pair[0] : nil),
                  let rx = khJStr(pair.count > 1 ? pair[1] : nil) else { return nil }
            return KHNamedRx(name: name, rx: rx)
        }
        let chList = khJArr(obj["chars"]).compactMap { raw -> KHNamedRx? in
            let pair = khJArr(raw)
            guard let name = khJStr(pair.count > 0 ? pair[0] : nil),
                  let rx = khJStr(pair.count > 1 ? pair[1] : nil) else { return nil }
            return KHNamedRx(name: name, rx: rx)
        }
        let crList = khJArr(obj["creators"]).compactMap { raw -> (name: String, ids: [String])? in
            let pair = khJArr(raw)
            guard let name = khJStr(pair.count > 0 ? pair[0] : nil) else { return nil }
            let ids = khJArr(pair.count > 1 ? pair[1] : nil).compactMap { khJStr($0) }
            return (name: name, ids: ids)
        }
        await MainActor.run {
            self.kdPitches = pRefs
            self.pitchesFull = pFull
            self.kdEvents = evList
            self.kdChars = chList
            self.kdCreators = crList
        }
        scheduleHeroCreatorIndexRebuild()
        bump()
    }

    private func loadR9() async {
        guard let data = await fetchVersioned("r9-data.js"),
              let text = String(data: data, encoding: .utf8),
              let obj = extractR9Object(text) else { return }
        r9New = khJArr(obj["NEW"]).compactMap { raw -> KHNamedRx? in
            let pair = khJArr(raw)
            guard let name = khJStr(pair.count > 0 ? pair[0] : nil),
                  let rx = khJStr(pair.count > 1 ? pair[1] : nil) else { return nil }
            return KHNamedRx(name: name, rx: rx)
        }
        r9Locations = khJArr(obj["L"]).compactMap { raw -> KHLocation? in
            let l = khJDict(raw)
            guard let id = khJStr(l["id"]), let rx = khJStr(l["rx"]) else { return nil }
            return KHLocation(id: id, n: khJStr(l["n"]) ?? "", g: khJStr(l["g"]) ?? "", rx: rx,
                              ch: khJArr(l["ch"]).compactMap { khJStr($0) },
                              ev: khJArr(l["ev"]).compactMap { khJStr($0) },
                              i: khJStr(l["i"]) ?? "",
                              src: khJStr(l["src"]))
        }
        r9Curated = Self.parseCurated(obj["CO"])
        var coTitles: [String: String] = [:]
        for (rel, value) in khJDict(obj["CO_TITLES"]) {
            if let title = khJStr(value), !title.isEmpty { coTitles[rel] = title }
        }
        r9CoTitles = coTitles
        if let xoArr = obj["XO"] as? [Any] {
            var xo: [String: KHCuratedChapter] = [:]
            for raw in xoArr {
                if let ch = Self.parseCuratedChapter(raw) { xo[ch.id] = ch }
            }
            r9XO = xo
        }
        if let teams = obj["TEAMS"] as? [String: Any] {
            var parsed: [String: [(String, [String])]] = [:]
            for (name, raw) in teams {
                let groups = khJArr(khJDict(raw)["groups"]).map { graw -> (String, [String]) in
                    let g = khJArr(graw)
                    return (khJStr(g.count > 0 ? g[0] : nil) ?? "",
                            khJArr(g.count > 1 ? g[1] : nil).compactMap { khJStr($0) })
                }
                parsed[name] = groups
            }
            r9Teams = parsed
            var rxParsed: [String: [String: String]] = [:]
            for (name, raw) in teams {
                var map: [String: String] = [:]
                if let rx = khJDict(raw)["rx"] as? [String: Any] {
                    for (mem, val) in rx {
                        if let s = khJStr(val), !s.isEmpty { map[mem] = s }
                    }
                }
                rxParsed[name] = map
            }
            r9TeamRx = rxParsed
        }
        if let c = obj["C"] as? [String: Any] {
            var imgs: [String: String] = [:]
            var intros: [String: String] = [:]
            var facts: [String: KHCharFact] = [:]
            for (k, v) in c {
                let fact = khJDict(v)
                if let url = fact["img"] as? String { imgs[k] = url }
                if let intro = khJStr(fact["i"]), !intro.isEmpty { intros[k] = intro }
                facts[k] = KHCharFact(
                    fa: khJStr(fact["fa"]) ?? "",
                    fd: khJStr(fact["fd"]) ?? "",
                    cr: khJStr(fact["cr"]) ?? "",
                    pw: khJArr(fact["pw"]).compactMap { khJStr($0) },
                    src: khJStr(fact["src"]))
            }
            charImages = imgs
            charIntros = intros
            r9CharNames = Set(c.keys)
            r9CharFacts = facts
        }
        r9Eisner = khJArr(obj["EIS"]).compactMap { raw -> KHEisnerEntry? in
            let e = khJArr(raw)
            guard let dir = khJStr(e.count > 0 ? e[0] : nil),
                  let award = khJStr(e.count > 1 ? e[1] : nil) else { return nil }
            return KHEisnerEntry(relDir: dir, award: award,
                                 text: khJStr(e.count > 2 ? e[2] : nil) ?? "",
                                 src: khJStr(e.count > 3 ? e[3] : nil))
        }
        bump()
    }

    /// The web's charImg(): the curated character portrait
    /// (/v/<version>/char-<slug>.jpg) for the names in CHAR_IMG,
    /// else nil (the caller falls back to cover art, as charCover
    /// does). Needs the asset version, so it lives here.
    func charArtURL(name: String) -> String? {
        guard let slug = khCharImageSlug(name), let ver = assetVersion else { return nil }
        return khSiteOrigin + "/v/" + ver + "/char-" + slug + ".jpg"
    }

    /// The web's locImg(): the curated location art at
    /// /v/<version>/loc-<id>.webp, nil without a version (the
    /// caller falls back to a cover fan, as the web does).
    func locArtURL(id: String) -> String? {
        guard let ver = assetVersion else { return nil }
        return khSiteOrigin + "/v/" + ver + "/loc-" + id + ".webp"
    }

    /// The web's faArt(): the debut art at
    /// /v/<version>/debut-<slug>.jpg for FA-table names.
    func debutArtURL(name: String) -> String? {
        guard let d = khDebutFor(name), let slug = d.art,
              let ver = assetVersion else { return nil }
        return khSiteOrigin + "/v/" + ver + "/debut-" + slug + ".jpg"
    }

    /// curatedHeroForGroup: the web's mapping from a reading-order
    /// group name to the curated hero it stands for (ordKey).
    func curatedHeroForGroup(_ name: String) -> String? {
        khCuratedHeroForGroup(name, heroes: Array(r9Curated.keys))
    }

    /// Web owned(): the book's series directory is in the library.
    func curatedOwned(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        return byDir[khDirOf(khFullPath(path))] != nil
    }

    /// Web coDirFiles(): prefer the live directory index from
    /// /api/discover/issues, then a single-book series, then issues.json.
    func curatedDirFiles(_ dir: String) -> [String] {
        if let files = iixRaw?[dir], !files.isEmpty {
            return files.map { f in
                if f.hasPrefix(khComicsRoot) { return String(f.dropFirst(khComicsRoot.count)) }
                return f.contains("/") ? f : dir + "/" + f
            }
        }
        let full = khFullPath(dir)
        if let series = byDir[full], series.c == 1, let first = series.f, !first.isEmpty {
            return [first.hasPrefix(khComicsRoot) ? String(first.dropFirst(khComicsRoot.count)) : first]
        }
        return issuePathsByDir[dir] ?? []
    }

    /// Web coFindOrd(): prefer a nested order with the same name.
    func curatedOrder(_ name: String) -> KHOrderGroup? {
        orders.first(where: { ($0.d ?? 0) > 0 && $0.n == name })
            ?? orders.first(where: { $0.n == name })
    }

    /// curatedOrderDef: R9.CO[hero], or the X-Men chapter list
    /// wrapped as a definition.
    func curatedDef(for hero: String) -> KHCuratedDef? {
        if let def = r9Curated[hero] { return def }
        if hero == "X-Men" && !r9XO.isEmpty {
            return KHCuratedDef(ch: r9XO.values.sorted { $0.id < $1.id })
        }
        return nil
    }

    static func parseCuratedChapter(_ raw: Any) -> KHCuratedChapter? {
        let c = khJDict(raw)
        guard let id = khJStr(c["id"]) else { return nil }
        var arcs: [KHCuratedArc] = []
        for araw in khJArr(c["arcs"]) {
            let a = khJDict(araw)
            var arc = KHCuratedArc(n: khJStr(a["n"]) ?? "")
            for iraw in khJArr(a["it"]) {
                let it = khJArr(iraw)
                guard let rel = khJStr(it.count > 0 ? it[0] : nil) else { continue }
                arc.items.append(KHCuratedItem(
                    rel: rel,
                    tie: (it.count > 1 ? khJInt(it[1]) : nil) ?? 0,
                    lab: khJStr(it.count > 2 ? it[2] : nil) ?? ""))
            }
            for rraw in khJArr(a["rules"]) {
                let r = khJDict(rraw)
                var rule = KHCuratedRule()
                rule.xo = khJStr(r["xo"])
                rule.file = khJStr(r["file"])
                rule.ord = khJStr(r["ord"])
                rule.dir = khJStr(r["dir"])
                rule.rx = khJStr(r["rx"])
                let nums = khJArr(r["nums"])
                if nums.count > 1, let n0 = khJInt(nums[0]), let n1 = khJInt(nums[1]) {
                    rule.nums = (n0, n1)
                }
                rule.fexcl = khJStr(r["fexcl"])
                rule.fmatch = khJStr(r["fmatch"])
                rule.forder = khJBool(r["forder"])
                rule.excl = khJStr(r["excl"])
                rule.tie = khJInt(r["tie"]) ?? 0
                rule.lab = khJStr(r["lab"]) ?? ""
                arc.rules.append(rule)
            }
            arcs.append(arc)
        }
        return KHCuratedChapter(id: id, k: khJStr(c["k"]) ?? "",
                                t: khJStr(c["t"]) ?? "",
                                y: khJStr(c["y"]) ?? "",
                                b: khJStr(c["b"]) ?? "",
                                track: khJStr(c["track"]) ?? "main",
                                arcs: arcs)
    }

    static func parseCurated(_ raw: Any?) -> [String: KHCuratedDef] {
        guard let raw else { return [:] }
        var out: [String: KHCuratedDef] = [:]
        for (hero, draw) in khJDict(raw) {
            let d = khJDict(draw)
            var def = KHCuratedDef()
            def.src = khJStr(d["src"])
            def.start = khJStr(d["start"])
            def.startLabel = khJStr(d["startLabel"])
            def.ch = khJArr(d["ch"]).compactMap { parseCuratedChapter($0) }
            out[hero] = def
        }
        return out
    }

    /// variant-artists.json: { artists: { name: { default,
    /// issues: [[relPath, flag, imgURL, [altPaths]], ...],
    /// sets: [...] } } } — the variant-cover data behind the
    /// artist pages, parsed whole (VariantArtistsModel) with
    /// the flat issue list kept for the older call sites.
    private func loadVariantArtists() async {
        guard let data = await fetchVersioned("variant-artists.json"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        let parsed = khParseVariantArtists(obj)
        var out: [String: [KHVariantIssue]] = [:]
        for (name, data) in parsed {
            let issues = data.issues.map {
                KHVariantIssue(relPath: $0.relPath, img: $0.img)
            }
            if !issues.isEmpty { out[name] = issues }
        }
        await MainActor.run {
            self.variantArtistData = parsed
            self.variantArtists = out
        }
        scheduleHeroCreatorIndexRebuild()
        bump()
    }

    /// notes.json: { v, ev, ch, cr } — the KH_NOTES data as
    /// served JSON (generated from explore-notes.js by
    /// tools/gen-notes.mjs). Only cr/ch are consumed natively
    /// today (event hooks ride in r10-events.json's h field).
    private func loadNotes() async {
        guard let data = await fetchVersioned("notes.json"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        var cr: [String: KHCreatorNote] = [:]
        for (name, raw) in khJDict(obj["cr"]) {
            let n = khJDict(raw)
            cr[name] = KHCreatorNote(h: khJStr(n["h"]) ?? "",
                                     s: khJStr(n["s"]),
                                     src: khJStr(n["src"]),
                                     bio: khJStr(n["bio"]) ?? "")
        }
        var ch: [String: KHCharNote] = [:]
        for (name, raw) in khJDict(obj["ch"]) {
            let n = khJDict(raw)
            ch[name] = KHCharNote(h: khJStr(n["h"]) ?? "",
                                  o: khJStr(n["o"]) ?? "",
                                  src: khJStr(n["src"]))
        }
        var ev: [String: KHCharNote] = [:]
        for (name, raw) in khJDict(obj["ev"]) {
            let n = khJDict(raw)
            ev[name] = KHCharNote(h: khJStr(n["h"]) ?? "",
                                  o: khJStr(n["o"]) ?? "",
                                  src: khJStr(n["src"]))
        }
        await MainActor.run {
            self.notesCr = cr
            self.notesCh = ch
            self.notesEv = ev
        }
        scheduleHeroCreatorIndexRebuild()
        bump()
    }

    private func loadReads() async {
        guard let data = await fetchData(khSiteOrigin + "/api/reads"),
              let obj = parseJSON(data) as? [String: Any] else {
            // Guests 403 here (per-reader route); a network
            // failure lands here too. Either way the attempt
            // has settled: no account, no account-saved state.
            if !readsSettled {
                signedIn = false
                readsSettled = true
                bump()
            }
            #if DEBUG
            khSeedScreenshotReads()
            bump()
            #endif
            return
        }
        signedIn = true
        readsSettled = true
        // The Library section order rides the same document
        // (Item D): apply + mirror locally whenever the
        // server sends one.
        let serverOrder = khJArr(obj["libOrder"]).compactMap { khJStr($0) }
        if !serverOrder.isEmpty {
            libOrder = khLibOrderSanitized(serverOrder)
            UserDefaults.standard.set(libOrder, forKey: "kh.libOrder")
        }
        var done: Set<String> = []
        var books: [String: KHReadState] = [:]
        for (path, v) in khJDict(obj["books"]) {
            let arr = khJArr(v)
            if arr.count > 2 {
                let flag = arr[2]
                let isDone = (flag as? NSNumber)?.boolValue ?? false
                if isDone { done.insert(path) }
                books[path] = KHReadState(page: khJInt(arr.count > 0 ? arr[0] : nil) ?? 0,
                                          pages: khJInt(arr.count > 1 ? arr[1] : nil) ?? 0,
                                          done: isDone)
            }
        }
        readsDone = done
        readsBooks = books
        #if DEBUG
        khSeedScreenshotReads()
        #endif
        follows = khJArr(obj["follows"]).compactMap { raw in
            let f = khJDict(raw)
            guard let id = khJStr(f["id"]) else { return nil }
            func strOrNum(_ v: Any?) -> String {
                if let s = khJStr(v) { return s }
                if let n = v as? NSNumber { return n.stringValue }
                return ""
            }
            return KHPrefFollow(id: id, t: strOrNum(f["t"]), y: strOrNum(f["y"]),
                                no: strOrNum(f["no"]), fri: strOrNum(f["fri"]),
                                img: strOrNum(f["img"]))
        }
        syncSaved(fromReads: obj)
        // The watched-entity family (wf): GET /api/reads returns
        // the prefs arrays at the top level.
        watchedCreators = khJArr(obj["creators"]).compactMap { khJStr($0) }
        watchedChars = khJArr(obj["chars"]).compactMap { khJStr($0) }
        watchedLocs = khJArr(obj["locs"]).compactMap { khJStr($0) }
        watchedSeries = khJArr(obj["series"]).compactMap { khJStr($0) }
        bump()
    }

    /// Replace the follows list (POST /api/prefs {follows}) — the
    /// write the web's saveFollows makes for the owner.
    func setFollows(_ next: [KHPrefFollow]) async {
        let before = follows
        let added = next.contains { f in !before.contains { $0.id == f.id } }
        follows = next
        bump()
        // The web's toggleFollow asks for push alerts when a follow
        // is added.
        if added { KHFollowPush.registerOnFollow() }
        let body: [String: Any] = ["follows": next.map {
            ["id": $0.id, "t": $0.t, "y": $0.y, "no": $0.no, "fri": $0.fri, "img": $0.img]
        }]
        let ok = await postJSON(khSiteOrigin + "/api/prefs", body)
        if !ok {
            follows = before
            bump()
        }
    }

    /// Replace the Library section order (POST /api/prefs
    /// {libOrder}) — the Item D write, mirroring setFollows'
    /// optimistic-with-rollback shape. The local mirror is
    /// updated first so the strip never waits on the network.
    func setLibOrder(_ next: [String]) async {
        let clean = khLibOrderSanitized(next)
        let before = libOrder
        libOrder = clean
        UserDefaults.standard.set(clean, forKey: "kh.libOrder")
        bump()
        let ok = await postJSON(khSiteOrigin + "/api/prefs", ["libOrder": clean])
        if !ok {
            libOrder = before
            UserDefaults.standard.set(before, forKey: "kh.libOrder")
            bump()
        }
    }

    /// toggleWatch (kind, name): the wf toggle behind every
    /// follow bell — kinds 'p' creators, 'c' chars, 'l' locs,
    /// 's' series. Writes the whole family back through
    /// persistWatch's POST /api/prefs {creators, chars, locs,
    /// series}.
    func toggleWatch(kind: String, name: String) {
        let wasOn = wfHas(kind: kind, name: name)
        switch kind {
        case "p": watchedCreators = khWfToggled(watchedCreators, name)
        case "c": watchedChars = khWfToggled(watchedChars, name)
        case "l": watchedLocs = khWfToggled(watchedLocs, name)
        case "s": watchedSeries = khWfToggled(watchedSeries, name)
        default: return
        }
        bump()
        let body: [String: Any] = ["creators": watchedCreators, "chars": watchedChars,
                                   "locs": watchedLocs, "series": watchedSeries]
        Task { _ = await postJSON(khSiteOrigin + "/api/prefs", body) }
        // The web's toggleWatch asks for push alerts when the bell
        // turns on.
        if !wasOn && wfHas(kind: kind, name: name) { KHFollowPush.registerOnFollow() }
    }

    func wfHas(kind: String, name: String) -> Bool {
        switch kind {
        case "p": return khWfHas(watchedCreators, name)
        case "c": return khWfHas(watchedChars, name)
        case "l": return khWfHas(watchedLocs, name)
        case "s": return khWfHas(watchedSeries, name)
        default: return false
        }
    }

    /// checkFollows: resolve every followed upcoming issue to
    /// its owned book (followBook over the series' books), the
    /// map the Following tab's "Available now" rows read.
    func refreshFollowAvail() async {
        guard !follows.isEmpty else { followAvail = [:]; return }
        let lites = series.filter { !$0.dup }.map { row in
            KHSeriesLite(d: row.d, n: row.n, p: row.p, c: row.c, k: row.k, v: row.v,
                         lg: row.lg, f: row.f, m: row.m, one: row.one, ni: row.ni,
                         nb: row.nb, dup: row.dup, deep: row.deep,
                         hasCover: covers[row.k] != nil || (row.v != nil && row.v != "0"))
        }
        var avail: [String: String] = [:]
        for f in follows {
            guard let s = khOwnedMarvel(lites, t: f.t, y: Int(f.y)),
                  let books = await loadBooks(dir: s.d),
                  let book = khFollowBook(follow: f, series: lites, books: books) else {
                continue
            }
            avail[f.id] = book.path
        }
        followAvail = avail
        bump()
    }

    /// /api/last: { recent: [{path, title, page, pages}], last: {...} }
    /// — the Continue Reading payload, same shape home.js reads.
    private func loadLast() async {
        guard let data = await fetchData(khSiteOrigin + "/api/last"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        func item(_ raw: Any) -> KHContinueItem? {
            let b = khJDict(raw)
            guard let path = khJStr(b["path"]) else { return nil }
            let title = khJStr(b["title"])
                ?? (path as NSString).lastPathComponent.replacingOccurrences(of: ".pdf", with: "",
                                                                              options: [.caseInsensitive])
            return KHContinueItem(path: path, title: title,
                                  page: khJInt(b["page"]) ?? 1,
                                  pages: khJInt(b["pages"]) ?? 0)
        }
        let recentItems = khJArr(obj["recent"]).compactMap { item($0) }
        let singleItem = obj["last"].flatMap { item($0) }
        await MainActor.run {
            self.lastItems = recentItems
            if let singleItem { self.lastSingle = singleItem }
        }
        bump()
    }

    /// /api/ratings: { r: { key: [value, savedAtMs] } } — the
    /// ratings document behind the affinity engine.
    private func loadRatings() async {
        guard let data = await fetchData(khSiteOrigin + "/api/ratings"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        var out: [String: (value: Int, atMs: Double)] = [:]
        for (k, v) in khJDict(obj["r"]) {
            let arr = khJArr(v)
            if arr.count >= 2, let value = khJInt(arr[0]),
               let ms = (arr[1] as? NSNumber)?.doubleValue {
                out[k] = (value: value, atMs: ms)
            }
        }
        await MainActor.run { self.ratingsRaw = out }
        bump()
    }

    // MARK: Series page data + writes (Phase 2)

    /// The books of one series folder, in the server's own order
    /// (/api/discover/books?d= — the call home.js booksOf makes).
    /// Returns nil when the fetch itself failed (network, non-200,
    /// undecodable payload) so the series page can retry with
    /// backoff and only then show its error state; an empty array
    /// is a genuine answer (a series with no books). The URL is
    /// built with URLComponents (khBooksURLString): the previous
    /// .urlQueryAllowed encoding left "&" raw, and since every
    /// series dir contains "Fun & Games" the server truncated the
    /// value at the first "&" and answered {"books":[]} for every
    /// series — build 38's dead Issues sections.
    func loadBooks(dir: String) async -> [KHBookRow]? {
        guard let url = khBooksURLString(origin: khSiteOrigin, dir: dir),
              let data = await fetchData(url),
              let obj = parseJSON(data) as? [String: Any] else { return nil }
        return khDecodeBooks(obj)
    }

    /// POST a JSON body with the store's cookies; true on 2xx.
    private func postJSON(_ urlString: String, _ body: [String: Any]) async -> Bool {
        guard var req = makeRequest(urlString),
              let data = try? JSONSerialization.data(withJSONObject: body) else { return false }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        do {
            let (_, resp) = try await session.data(for: req)
            return (resp as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
        } catch {
            return false
        }
    }

    /// Mark books read or unread — the web's setReads: optimistic
    /// local update in the web's exact shape, POST /api/reads/set,
    /// revert on failure. The server keys the write to this
    /// reader's identity from the session cookies (body.u omitted,
    /// which the route accepts for the same reader).
    @discardableResult
    func setReads(paths: [String], read: Bool) async -> Bool {
        guard !paths.isEmpty else { return true }
        let before = readsBooks
        readsBooks = khApplyReads(readsBooks, paths: paths, read: read)
        readsDone = Set(readsBooks.filter { $0.value.done }.map { $0.key })
        bump()
        let ok = await postJSON(khSiteOrigin + "/api/reads/set",
                                ["paths": paths, "read": read])
        if !ok {
            readsBooks = before
            readsDone = Set(before.filter { $0.value.done }.map { $0.key })
            bump()
        }
        return ok
    }

    /// Remove a book from Continue Reading (the web's
    /// hideRecent: POST /api/recent/hide {path}; progress is
    /// kept server-side). The local recent lists drop it too so
    /// the Home row updates without a reload.
    func hideRecent(path: String) {
        lastItems.removeAll { $0.path == path }
        if lastSingle?.path == path { lastSingle = nil }
        bump()
        Task { _ = await postJSON(khSiteOrigin + "/api/recent/hide", ["path": path]) }
    }

    /// Set or clear one rating (POST /api/rate {key, val}; val 0
    /// clears), mirroring the local ratings document the affinity
    /// engine reads.
    func setRating(key: String, value: Int) async {
        if value == 0 {
            ratingsRaw[key] = nil
        } else {
            ratingsRaw[key] = (value: value, atMs: Date().timeIntervalSince1970 * 1000)
        }
        bump()
        _ = await postJSON(khSiteOrigin + "/api/rate", ["key": key, "val": value])
    }

    /// cx-sets.json: { v, artists: { name: [set...] }, alias } —
    /// the connecting-cover sets for the artist pages, generated
    /// from home.js's CX_SETS by tools/gen-cx-sets.mjs.
    private func loadCXSets() async {
        guard let data = await fetchVersioned("cx-sets.json"),
              let obj = parseJSON(data) as? [String: Any] else { return }
        let parsed = khParseCXSets(obj)
        cxArtists = parsed.artists
        cxAlias = parsed.alias
        bump()
    }

    // MARK: My List sync (prefs.saved)

    private var savedSyncDirty = false
    private var savedSeedAttempted = false

    private func applySavedList(_ list: [String]) {
        savedList = Array(list.prefix(200))
        savedDirs = khSavedDirs(savedList)
        UserDefaults.standard.set(savedList, forKey: "kh.nativeSaved")
        bump()
    }

    /// The reader's doc has no saved list yet: seed it from this
    /// device's mirror so nothing already saved here is lost.
    private func seedSavedIfNeeded() {
        guard !savedSeedAttempted else { return }
        savedSeedAttempted = true
        guard !savedList.isEmpty else { return }
        let list = savedList
        Task { _ = await postJSON(khSiteOrigin + "/api/prefs", ["saved": list]) }
    }

    /// Reconcile My List with the /api/reads payload: a present
    /// array is the shared truth and replaces the mirror (unless a
    /// local change has not landed yet); JSON null means the doc
    /// has no list yet, so seed it. A missing key (older server)
    /// leaves the mirror alone.
    private func syncSaved(fromReads obj: [String: Any]) {
        guard let raw = obj["saved"] else { return }
        if raw is NSNull {
            seedSavedIfNeeded()
            return
        }
        let server = khJArr(raw).compactMap { $0 as? String }
        if savedSyncDirty {
            // A local change has not landed; re-post it rather than
            // adopting the stale server copy over it.
            let list = savedList
            Task {
                if await postJSON(khSiteOrigin + "/api/prefs", ["saved": list]) {
                    savedSyncDirty = false
                }
            }
            return
        }
        if server != savedList { applySavedList(server) }
    }

    /// Replace the shared My List (POST /api/prefs {saved}) — the
    /// write the web's writeSaved makes for the owner. Optimistic:
    /// local state updates first and stays (the mirror is the
    /// offline truth); a failed POST marks the list dirty so the
    /// next /api/reads cannot adopt a stale server copy over it.
    func setSavedList(_ next: [String]) {
        let list = Array(next.prefix(200))
        applySavedList(list)
        savedSyncDirty = true
        Task {
            if await postJSON(khSiteOrigin + "/api/prefs", ["saved": list]) {
                savedSyncDirty = false
            }
        }
    }

    /// Toggle one series dir in My List (kh:saved semantics),
    /// synced to the shared server list.
    func toggleSaved(dir: String) {
        setSavedList(khToggleSaved(savedList, dir: dir).list)
    }

    /// Toggle one book entry ("bk:<path>") — the Cover Flow's
    /// My List button, the web gallery's toggle.
    func toggleSavedBook(path: String) {
        let adding = !savedList.contains("bk:" + path)
        setSavedList(khToggleSavedEntry(savedList, entry: "bk:" + path).list)
        // The web records the cover at save time
        // (kh:savedCovers) so it survives a covers-map
        // failure later.
        if adding { rememberSavedCover(path: path) }
    }

    /// Toggle any raw saved entry (a series dir, "bk:<path>",
    /// or "up:<id>") — the My List tab's remove buttons.
    func toggleSavedEntry(_ entry: String) {
        setSavedList(khToggleSavedEntry(savedList, entry: entry).list)
    }

    // MARK: Saved-upcoming metadata (the web's kh:upmeta)
    //
    // Item H #17: the web stores an upcoming issue's
    // metadata AT SAVE TIME (toggleUpSave → kh:upmeta), so a
    // saved upcoming entry survives its week rolling off the
    // drops feed. Native resolved up: entries only against
    // the CURRENT drops weeks — entries silently vanished
    // when their week rolled off. The native store is
    // per-device UserDefaults (the web's is per-device
    // localStorage — same scope).

    private static let upMetaKey = "kh.upmetaNative"

    private func upMetaStore() -> [String: [String: String]] {
        guard let data = UserDefaults.standard.data(forKey: Self.upMetaKey),
              let obj = try? JSONSerialization.jsonObject(with: data)
                as? [String: [String: String]] else { return [:] }
        return obj
    }

    func upMeta(id: String) -> (t: String, no: String, fri: String, img: String)? {
        guard let m = upMetaStore()[id] else { return nil }
        return (t: m["t"] ?? "", no: m["no"] ?? "",
                fri: m["fri"] ?? "", img: m["img"] ?? "")
    }

    /// Toggle an up:<id> entry, recording its metadata when
    /// it is being added (and dropping the record on remove).
    func toggleSavedUp(id: Int, t: String, no: String, fri: String, img: String) {
        let key = String(id)
        let adding = !savedList.contains("up:" + key)
        var store = upMetaStore()
        if adding {
            store[key] = ["t": t, "no": no, "fri": fri, "img": img]
        } else {
            store.removeValue(forKey: key)
        }
        if let data = try? JSONSerialization.data(withJSONObject: store) {
            UserDefaults.standard.set(data, forKey: Self.upMetaKey)
        }
        toggleSavedEntry("up:" + key)
    }

    // MARK: Online reader data (Phase 3)

    struct KHBookMeta {
        var id: String
        var name: String
        var rev: String
        var size: Int64
        /// Server-cached panel steps by 1-based page (the web
        /// reader's panelCache seed: /api/meta's `panels.pages`,
        /// present only when the stored record matches this rev).
        var panels: [Int: KHPageSteps] = [:]
        /// The stored detector key for those panels, when present.
        var panelsDetector: String? = nil
        /// Hand corrections as a JSON string (the /api/meta
        /// `fixes` payload) for the detector bundle's fixedDet.
        var fixesJSON: String? = nil
    }

    /// The issue-index record for a book's FULL path (the
    /// index is keyed by root-relative path; the full-path and
    /// relative lookups both run, like the web's issEntry).
    func issMeta(forPath path: String) -> KHIssueMeta? {
        guard let iss else { return nil }
        let rel = path.hasPrefix(khComicsRoot)
            ? String(path.dropFirst(khComicsRoot.count)) : path
        return iss[rel] ?? iss[path]
    }

    /// GET /api/book-info?path= — { title, pages, size } (the
    /// web's bookInfo() call behind the hero Pages row and the
    /// issue Details panel).
    func fetchBookInfo(path: String) async -> (pages: Int, size: Int64)? {
        var comps = URLComponents(string: khSiteOrigin + "/api/book-info")
        comps?.queryItems = [URLQueryItem(name: "path", value: path)]
        guard let url = comps?.url?.absoluteString,
              let data = await fetchData(url),
              let obj = parseJSON(data) as? [String: Any] else { return nil }
        return (khJInt(obj["pages"]) ?? 0,
                khJInt(obj["size"]).map { Int64($0) } ?? 0)
    }

    /// GET /api/meta?path= — the book's id/rev/size, the same
    /// metadata the web reader opens with, including its cached
    /// panels and corrections for Guided View.
    func fetchBookMeta(path: String) async -> KHBookMeta? {
        var comps = URLComponents(string: khSiteOrigin + "/api/meta")
        comps?.queryItems = [URLQueryItem(name: "path", value: path)]
        guard let url = comps?.url?.absoluteString,
              let data = await fetchData(url),
              let obj = parseJSON(data) as? [String: Any] else { return nil }
        guard let id = khJStr(obj["id"]), let rev = khJStr(obj["rev"]) else { return nil }
        let size = (obj["size"] as? NSNumber)?.int64Value ?? 0
        var meta = KHBookMeta(id: id, name: khJStr(obj["name"]) ?? "", rev: rev, size: size)
        if let panels = obj["panels"] as? [String: Any] {
            meta.panelsDetector = khJStr(panels["detector"])
            for (k, v) in khJDict(panels["pages"]) {
                if let n = Int(k), let steps = khParsePageSteps(khJDict(v)) {
                    meta.panels[n] = steps
                }
            }
        }
        if let fixes = obj["fixes"] as? [String: Any],
           let raw = try? JSONSerialization.data(withJSONObject: fixes),
           let s = String(data: raw, encoding: .utf8) {
            meta.fixesJSON = s
        }
        return meta
    }

    /// One byte range of a book's file from /api/pdf (inclusive
    /// end, the download manager's chunk route). Accepts 200 or
    /// 206 — the route streams the requested range either way.
    struct KHPDFChunk {
        var data: Data?
        var kind: KHComicLoadKind
    }

    func fetchPDFChunkResult(path: String, rev: String, start: Int64, end: Int64) async -> KHPDFChunk {
        var comps = URLComponents(string: khSiteOrigin + "/api/pdf")
        comps?.queryItems = [
            URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "rev", value: rev),
            URLQueryItem(name: "start", value: String(start)),
            URLQueryItem(name: "end", value: String(end)),
        ]
        guard let urlString = comps?.url?.absoluteString,
              let req = makeRequest(urlString) else { return KHPDFChunk(data: nil, kind: .server) }
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 409 { return KHPDFChunk(data: nil, kind: .changed) }
            guard code == 200 || code == 206 else { return KHPDFChunk(data: nil, kind: .server) }
            if data.isEmpty { return KHPDFChunk(data: nil, kind: .incomplete) }
            return KHPDFChunk(data: data, kind: .server)
        } catch {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed].contains(ns.code) {
                return KHPDFChunk(data: nil, kind: .offline)
            }
            return KHPDFChunk(data: nil, kind: .server)
        }
    }

    enum KHSkeletonResult {
        case ok(Data)
        case changed
        case unavailable
    }

    /// GET /api/skeleton?path=&rev= — the PDF page tree + xref chunks
    /// so the native reader can open page 1 immediately without downloading
    /// the whole file first. Retries 202 (pending build) up to 12 rounds.
    func fetchSkeleton(path: String, rev: String) async -> KHSkeletonResult {
        var comps = URLComponents(string: khSiteOrigin + "/api/skeleton")
        comps?.queryItems = [
            URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "rev", value: rev),
        ]
        guard let urlString = comps?.url?.absoluteString else { return .unavailable }
        for round in 0..<12 {
            if Task.isCancelled { return .unavailable }
            guard let req = makeRequest(urlString) else { return .unavailable }
            do {
                let (data, resp) = try await session.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200, !data.isEmpty {
                    return .ok(data)
                }
                if code == 409 {
                    return .changed
                }
                if code == 202 {
                    // Server is building the skeleton; poll again shortly.
                    let delayNs: UInt64 = round < 3 ? 350_000_000 : 750_000_000
                    try? await Task.sleep(nanoseconds: delayNs)
                    continue
                }
                // 428 (needs repair) or server error -> fall back cleanly.
                return .unavailable
            } catch {
                return .unavailable
            }
        }
        return .unavailable
    }

    func fetchPDFChunk(path: String, rev: String, start: Int64, end: Int64) async -> Data? {
        var comps = URLComponents(string: khSiteOrigin + "/api/pdf")
        comps?.queryItems = [
            URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "rev", value: rev),
            URLQueryItem(name: "start", value: String(start)),
            URLQueryItem(name: "end", value: String(end)),
        ]
        guard let urlString = comps?.url?.absoluteString,
              let req = makeRequest(urlString) else { return nil }
        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 || code == 206 else { return nil }
            return data
        } catch {
            return nil
        }
    }

    /// GET /api/progress?path= — this reader's saved spot, if any.
    func fetchProgress(path: String) async -> (page: Int, pages: Int, finished: Bool, panel: Int, rect: KHPanelRect?)? {
        var comps = URLComponents(string: khSiteOrigin + "/api/progress")
        comps?.queryItems = [URLQueryItem(name: "path", value: path)]
        guard let url = comps?.url?.absoluteString,
              let data = await fetchData(url),
              let obj = parseJSON(data) as? [String: Any],
              let prog = obj["progress"] as? [String: Any] else { return nil }
        var rect: KHPanelRect? = nil
        if let r = prog["rect"] as? [String: Any],
           let x = (r["x"] as? NSNumber)?.doubleValue,
           let y = (r["y"] as? NSNumber)?.doubleValue,
           let w = (r["w"] as? NSNumber)?.doubleValue,
           let h = (r["h"] as? NSNumber)?.doubleValue {
            rect = KHPanelRect(x: x, y: y, w: w, h: h)
        }
        return (page: khJInt(prog["page"]) ?? 0,
                pages: khJInt(prog["pages"]) ?? 0,
                finished: (prog["finished"] as? NSNumber)?.boolValue ?? false,
                panel: khJInt(prog["panel"]) ?? 0,
                rect: rect)
    }

    /// The progress session stamp (the web reader's sid/seq): one
    /// sid per app run, a seq that only ever increases, so the
    /// server drops stale saves from older sessions.
    private var progressSid: String =
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)).lowercased()
    private var progressSeq = 0

    /// POST /api/progress in the web reader's shape, and mirror
    /// the save into the local reads document so badges and
    /// Continue rows agree without a refetch.
    func saveProgress(id: String, path: String, title: String,
                      pageIndex: Int, pageCount: Int) async {
        await saveProgress(id: id, path: path, title: title,
                           pageIndex: pageIndex, pageCount: pageCount,
                           panel: 0, rect: nil, mode: "page", guidedFinished: nil)
    }

    /// The Guided-aware save: same wire shape, with the step
    /// index, the step rect, the mode, and the guided finished
    /// rule (last step of the last page) the caller computed.
    func saveProgress(id: String, path: String, title: String,
                      pageIndex: Int, pageCount: Int,
                      panel: Int, rect: KHPanelRect?, mode: String,
                      guidedFinished: Bool?) async {
        progressSeq += 1
        var save = khProgressSave(id: id, path: path, title: title,
                                  pageIndex: pageIndex, pageCount: pageCount,
                                  sid: progressSid, seq: progressSeq)
        save.panel = panel
        save.rect = rect
        save.mode = mode
        if let guidedFinished { save.finished = guidedFinished }
        readsBooks[path] = KHReadState(page: save.page, pages: save.pages, done: save.finished)
        readsDone = Set(readsBooks.filter { $0.value.done }.map { $0.key })
        bump()
        // Durable outbox, like the web reader's 'pending': the save
        // is kept on disk until the server accepts it.
        let body = save.body
        let savedAt = Date().timeIntervalSince1970 * 1000
        KHProgressQueueStore.shared.update { q in
            q = khProgressQueuePut(q, body: body, at: savedAt)
        }
        let status = await postJSONStatus(khSiteOrigin + "/api/progress", body)
        if khProgressPostSettled(status: status) {
            let sent = khProgressQueuePut([:], body: body, at: savedAt)[path]
            KHProgressQueueStore.shared.update { q in
                if let sent { q = khProgressQueueRemoveExact(q, entry: sent) }
            }
        }
    }

    /// Replay progress saves that never reached the server (made
    /// offline, or while the server was failing) — the web's
    /// syncPending. Oldest first; each is checked against the
    /// server's current spot with khQueuedProgressShouldSend.
    func syncPendingProgress() async {
        if syncingProgress { return }
        let list = khProgressQueueOrdered(khProgressQueuePruned(
            KHProgressQueueStore.shared.load(), now: Date().timeIntervalSince1970 * 1000))
        guard !list.isEmpty else { return }
        syncingProgress = true
        defer { syncingProgress = false }
        await refreshCookies()
        for e in list {
            let path = e.path
            guard !path.isEmpty else { continue }
            if let server = await fetchProgressMeta(path: path),
               !khQueuedProgressShouldSend(queuedPage: e.page, queuedAt: e.at,
                                           serverPage: server.page,
                                           serverFinished: server.finished,
                                           serverUpdatedAt: server.updatedAt) {
                KHProgressQueueStore.shared.update { q in
                    q = khProgressQueueRemoveExact(q, entry: e)
                }
                continue
            }
            let status = await postJSONStatus(khSiteOrigin + "/api/progress",
                                              e.body.mapValues { $0.any })
            if status == nil { break }   // still offline; try again later
            if khProgressPostSettled(status: status) {
                KHProgressQueueStore.shared.update { q in
                    q = khProgressQueueRemoveExact(q, entry: e)
                }
            }
        }
    }

    private var syncingProgress = false

    /// GET /api/progress?path= with the record's updatedAt (ms).
    func fetchProgressMeta(path: String) async -> (page: Int, finished: Bool, updatedAt: Double?)? {
        var comps = URLComponents(string: khSiteOrigin + "/api/progress")
        comps?.queryItems = [URLQueryItem(name: "path", value: path)]
        guard let url = comps?.url?.absoluteString,
              let data = await fetchData(url),
              let obj = parseJSON(data) as? [String: Any],
              let prog = obj["progress"] as? [String: Any] else { return nil }
        var updated: Double? = nil
        if let s = prog["updatedAt"] as? String {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let d = f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
            updated = d.map { $0.timeIntervalSince1970 * 1000 }
        }
        return (page: khJInt(prog["page"]) ?? 0,
                finished: (prog["finished"] as? NSNumber)?.boolValue ?? false,
                updatedAt: updated)
    }

    /// POST JSON and return the HTTP status (nil when the request
    /// never got an answer, e.g. offline).
    func postJSONStatus(_ urlString: String, _ body: [String: Any]) async -> Int? {
        guard var req = makeRequest(urlString),
              let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        do {
            let (_, resp) = try await session.data(for: req)
            return (resp as? HTTPURLResponse)?.statusCode
        } catch {
            return nil
        }
    }

    // MARK: Panel cache writes (POST /api/panels)

    private var pendingPanels: [String: (id: String, rev: String, path: String,
                                         detector: String, pages: [Int: KHPageSteps])] = [:]

    /// Queue freshly detected pages for the shared panel cache —
    /// the web reader's queueSave: pages accumulate and flush in
    /// one POST /api/panels {id, rev, path, detector, pages}, the
    /// same merge the web's flush makes (8 pages or the explicit
    /// flush on reader close).
    func queuePanelSave(id: String, rev: String, path: String,
                        detector: String, page: Int, steps: KHPageSteps) {
        var rec = pendingPanels[path] ?? (id: id, rev: rev, path: path,
                                          detector: detector, pages: [:])
        rec.pages[page] = steps
        pendingPanels[path] = rec
        if rec.pages.count >= 8 {
            Task { await flushPanels(path: path) }
        }
    }

    func flushPanels() async {
        for path in Array(pendingPanels.keys) {
            await flushPanels(path: path)
        }
    }

    private func flushPanels(path: String) async {
        guard let rec = pendingPanels.removeValue(forKey: path) else { return }
        var pages: [String: Any] = [:]
        for (n, steps) in rec.pages {
            var p: [String: Any] = ["panels": steps.panels.map { rect in
                // Item H #7: re-emit the panel shape — the
                // POST writes into the SHARED panel cache, so
                // dropping it here poisoned the page for
                // later web reads.
                var r: [String: Any] = ["x": rect.x, "y": rect.y,
                                        "w": rect.w, "h": rect.h]
                if let s = rect.shape {
                    var sh: [String: Any] = ["v": s.v]
                    if let c = s.c { sh["c"] = c }
                    r["shape"] = sh
                }
                return r
            }]
            if let f = steps.fallback { p["fallback"] = f }
            if let g = steps.gutter { p["gutter"] = g }
            pages[String(n)] = p
        }
        let ok = await postJSON(khSiteOrigin + "/api/panels",
                                ["id": rec.id, "rev": rec.rev, "path": rec.path,
                                 "detector": rec.detector, "pages": pages])
        if !ok {
            // Keep the pages for the next flush, like the web's
            // failed-flush restore.
            var back = pendingPanels[path] ?? rec
            for (n, steps) in rec.pages where back.pages[n] == nil {
                back.pages[n] = steps
            }
            pendingPanels[path] = back
        }
    }

    /// The reader's mode/fill prefs writes — the web reader's own
    /// POST /api/prefs bodies ({mode, scope} and {fill}).
    func setReaderMode(mode: String, isMagazine: Bool) async {
        _ = await postJSON(khSiteOrigin + "/api/prefs",
                           ["mode": mode, "scope": isMagazine ? "magazine" : "comic"])
    }

    func setReaderFill(_ fill: Bool) async {
        _ = await postJSON(khSiteOrigin + "/api/prefs", ["fill": fill])
    }

    /// The Duo (spread) pref write — the web reader's
    /// toggleFacing body ({duo: facing == 'spread'}).
    func setReaderDuo(_ spread: Bool) async {
        _ = await postJSON(khSiteOrigin + "/api/prefs", ["duo": spread])
    }

    /// GET /api/next?path= (and &to= for a Reading Order step).
    func fetchNextBook(path: String, to: String? = nil) async -> KHNextBook? {
        var comps = URLComponents(string: khSiteOrigin + "/api/next")
        var items = [URLQueryItem(name: "path", value: path)]
        if let to { items.append(URLQueryItem(name: "to", value: to)) }
        comps?.queryItems = items
        guard let url = comps?.url?.absoluteString,
              let data = await fetchData(url),
              let obj = parseJSON(data) as? [String: Any] else { return nil }
        return khParseNextBook(obj)
    }

    /// fetchNextBook() port: a Reading Order record containing
    /// this book resolves the order's next unfinished book
    /// through /api/next?to= (falling back to the plain folder
    /// step); the end of an order is its own card. Races a 4 s
    /// timeout like leaveBook's.
    func fetchNextBookResolved(path: String) async -> KHNextBook? {
        await withTaskGroup(of: KHNextBook?.self) { group in
            group.addTask { await self.fetchNextBookInner(path: path) }
            group.addTask {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func fetchNextBookInner(path: String) async -> KHNextBook? {
        if let rec = khReadingOrder(), rec.paths.contains(path) {
            var ro = khOrderNext(paths: rec.paths, path: path, isDone: nil)
            if ro != nil {
                let done: (String) -> Bool = { self.readsBooks[$0]?.done == true }
                ro = khOrderNext(paths: rec.paths, path: path, isDone: done) ?? ro
                if ro!.end {
                    return KHNextBook(
                        folderName: rec.name.isEmpty
                            ? "End of the reading order"
                            : "End of the \(rec.name) reading order",
                        order: true, orderEnd: true)
                }
                if let to = ro!.to,
                   let step = await fetchNextBook(path: path, to: to),
                   step.nextPath != nil {
                    return step
                }
            }
        }
        return await fetchNextBook(path: path)
    }

    // MARK: Reading Order record (the web's sessionStorage
    // 'comics:ro', written by rememberOrder on library clicks:
    // set when a book opens from a Reading Order group, removed
    // when one opens from anywhere else).


    private var lastDiscoverFetchOK = false

    // MARK: Admin version footer

    @MainActor
    func checkFooterAdmin() async -> Bool {
        await refreshCookies()
        guard var req = makeRequest(khSiteOrigin + "/api/index-meta?admin=1") else { return false }
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 10
        do {
            let (data, response) = try await session.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let obj = parseJSON(data) as? [String: Any] else { return false }
            return obj["owner"] as? Bool == true
        } catch {
            return false
        }
    }

    /// Reload App: bypass local HTTP caches and reload every dataset from the network.
    @MainActor
    func reloadAppForAdmin() async -> Bool {
        await refreshCookies()
        UserDefaults.standard.set(Date().timeIntervalSince1970 + 11 * 60, forKey: "kh.indexFreshUntil")
        await runLoadPipeline(fromCache: false)
        bump(immediate: true)
        return lastDiscoverFetchOK
    }

    @MainActor
    func checkForNewComics() async -> String {
        await refreshCookies()
        guard var req = makeRequest(khSiteOrigin + "/api/index-meta?refresh=1&check=1") else {
            return "Could not check for new comics. Try again."
        }
        req.httpMethod = "POST"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 120
        do {
            let (data, response) = try await session.data(for: req)
            let obj = parseJSON(data) as? [String: Any]
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let obj, let message = obj["message"] as? String else {
                if status == 403 { return "Only the admin can check for new comics." }
                return "Could not check for new comics. Try again."
            }
            if let sync = obj["sync"] as? String {
                UserDefaults.standard.set(sync, forKey: "kh.indexSync")
            }
            UserDefaults.standard.set(Date().timeIntervalSince1970 + 11 * 60, forKey: "kh.indexFreshUntil")
            let refreshed = await reloadAdminLibrary()
            return refreshed ? message : message + " Could not refresh this device. Try Reload App."
        } catch {
            return "Could not check for new comics. Try again."
        }
    }

    @MainActor
    private func reloadAdminLibrary() async -> Bool {
        // Fetch discovery first so every following request sees the rebuilt index.
        guard let data = await fetchData(khSiteOrigin + "/api/discover"),
              let obj = parseJSON(data) as? [String: Any],
              obj["series"] is [Any] else { return false }
        await applyDiscover(obj)
        loadFailed = false
        coreLoaded = true
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.loadIssuesDirs() }
            group.addTask { await self.loadOrders() }
            group.addTask { await self.loadCoversMap() }
        }
        bump(immediate: true)
        return true
    }

    // MARK: Payload application

    /// useCore(): the all-caps name fix, then dispName on every name;
    /// S.series drops dup rows, S.byDir keeps them.
    private func applyDiscover(_ obj: [String: Any]) async {
        var all: [KHSeriesRow] = khJArr(obj["series"]).map { raw in
            let s = khJDict(raw)
            return KHSeriesRow(d: khJStr(s["d"]) ?? "",
                               n: khJStr(s["n"]) ?? "",
                               p: khJStr(s["p"]) ?? "",
                               c: khJInt(s["c"]) ?? 0,
                               k: khJStr(s["k"]) ?? "",
                               v: khJStr(s["v"]),
                               lg: khJBool(s["lg"]),
                               f: khJStr(s["f"]),
                               m: khJBool(s["m"]),
                               one: khJBool(s["one"]),
                               ni: khJInt(s["ni"]),
                               nb: khJInt(s["nb"]),
                               dup: khJBool(s["dup"]),
                               deep: khJBool(s["deep"]))
        }
        let rx = KHRegexes.shared
        for i in all.indices {
            let n = all[i].n
            if rx.test(#"[A-Z]{4}"#, n, caseInsensitive: false) && n == n.uppercased() {
                let lowered = n.lowercased()
                all[i].n = khTc(rx.replace(lowered, #"(^|[\s(:\-\/])([a-z])"#, caseInsensitive: false) { _, g in
                    (g[1] ?? "") + (g[2] ?? "").uppercased()
                })
            }
        }
        for i in all.indices { all[i].n = khDispName(all[i].n) }
        var byDirMap: [String: KHSeriesRow] = [:]
        for s in all where byDirMap[s.d] == nil { byDirMap[s.d] = s }
        let nonDup = all.filter { !$0.dup }
        await MainActor.run {
            self.byDir = byDirMap
            self.series = nonDup
        }
        scheduleHeroCreatorIndexRebuild()
    }

    private func applyCovers(_ obj: [String: Any]) async {
        var cov: [String: String] = [:]
        for (k, v) in khJDict(obj["covers"]) { if let s = khJStr(v) { cov[k] = s } }
        var lg: [String: String] = [:]
        for (k, v) in khJDict(obj["large"]) { if let s = khJStr(v) { lg[k] = s } }
        var xl: [String: String] = [:]
        for (k, v) in khJDict(obj["xl"]) { if let s = khJStr(v) { xl[k] = s } }
        await MainActor.run {
            self.covers = cov
            self.large = lg
            self.coversXL = xl
        }
    }

    /// The hero art URL for a series row: the xl cover when one
    /// exists (never upscaled), else the card cover.
    func heroCoverURL(_ s: KHSeriesRow) -> String? {
        if let xlv = coversXL[s.k] {
            return khSiteOrigin + "/api/cover?k=" + s.k + "&v=" + xlv + "&s=xl"
        }
        return cardCoverURL(k: s.k, v: s.v)
    }

    // MARK: Networking

    /// Cookie precedent: BackgroundDownloadManager.refreshCookies() —
    /// read the default WKWebView store and send matching cookies by hand.
    private func refreshCookies() async {
        let all: [HTTPCookie] = await withCheckedContinuation { cont in
            DispatchQueue.main.async {
                WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cont.resume(returning: $0) }
            }
        }
        guard let host = URL(string: khSiteOrigin)?.host else { return }
        let mine = all.filter { host == $0.domain || host.hasSuffix("." + $0.domain) || $0.domain.hasSuffix(host) }
        if !mine.isEmpty {
            cookieHeader = mine.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        }
    }

    private func makeRequest(_ urlString: String, staticAsset: Bool = false) -> URLRequest? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        if staticAsset {
            // The versioned statics 404 without a browser-like UA.
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        }
        if let cookieHeader { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        if let sync = UserDefaults.standard.string(forKey: "kh.indexSync") {
            req.setValue(sync, forHTTPHeaderField: "X-Comics-Index-Sync")
        }
        if !staticAsset && UserDefaults.standard.double(forKey: "kh.indexFreshUntil") > Date().timeIntervalSince1970 {
            req.cachePolicy = .reloadIgnoringLocalCacheData
        }
        req.setValue(khSiteOrigin + "/", forHTTPHeaderField: "Referer")
        return req
    }

    /// The disk-cache key for a startup dataset URL, or nil
    /// for anything on-demand (per-series books, covers, …).
    /// Versioned statics key by file name: the cache replay
    /// rebuilds the same /v/<ver>/ URL from the persisted
    /// version, and a version change simply overwrites.
    private func khCacheKey(for urlString: String) -> String? {
        guard let url = URL(string: urlString),
              url.host?.lowercased() == URL(string: khSiteOrigin)?.host?.lowercased() else { return nil }
        let path = url.path
        if path.hasPrefix("/v/") {
            return "v-" + url.lastPathComponent
        }
        if path == "/home" { return "home-html" }
        if path.hasPrefix("/api/"), url.query == nil {
            return "api-" + path.dropFirst(5).replacingOccurrences(of: "/", with: "-")
        }
        return nil
    }

    private func fetchData(_ urlString: String, staticAsset: Bool = false) async -> Data? {
        let key = khCacheKey(for: urlString)
        if servingCache, let key {
            return KHDataCache.read(key)
        }
        guard let req = makeRequest(urlString, staticAsset: staticAsset) else { return nil }
        do {
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                if urlString == khSiteOrigin + "/api/discover" { lastDiscoverFetchOK = false }
                return nil
            }
            if urlString == khSiteOrigin + "/api/discover" { lastDiscoverFetchOK = true }
            if let key { KHDataCache.write(key, data) }
            return data
        } catch {
            if urlString == khSiteOrigin + "/api/discover" { lastDiscoverFetchOK = false }
            return nil
        }
    }

    private func fetchText(_ urlString: String) async -> String? {
        guard let data = await fetchData(urlString, staticAsset: true) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func fetchVersioned(_ name: String) async -> Data? {
        if let ver = assetVersion {
            return await fetchData(khSiteOrigin + "/v/" + ver + "/" + name, staticAsset: true)
        }
        return await fetchData(khSiteOrigin + "/" + name, staticAsset: true)
    }

    private func parseJSON(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    private func parseJSON(_ text: String) -> Any? {
        guard let data = text.data(using: .utf8) else { return nil }
        return parseJSON(data)
    }

    /// Like the browser, use the last window.KH_R9 assignment when the
    /// published file contains more than one complete copy of the data.
    private func extractR9Object(_ text: String) -> [String: Any]? {
        if let obj = extractJSObject(text) { return obj }
        let bytes = Array(text.utf8)
        var start: Int? = nil
        var previousEnd: Int? = nil
        var depth = 0
        var inString = false
        var escaped = false
        var result: [String: Any]? = nil
        for i in bytes.indices {
            let b = bytes[i]
            if let s = start {
                if inString {
                    if escaped { escaped = false }
                    else if b == 92 { escaped = true }
                    else if b == 34 { inString = false }
                    continue
                }
                if b == 34 {
                    inString = true
                } else if b == 123 {
                    depth += 1
                } else if b == 125 {
                    depth -= 1
                    if depth == 0 {
                        guard let obj = parseJSON(Data(bytes[s...i])) as? [String: Any] else { return nil }
                        result = obj
                        previousEnd = i
                        start = nil
                    }
                }
            } else if b == 123 {
                if let e = previousEnd {
                    let separator = String(decoding: bytes[(e + 1)..<i], as: UTF8.self)
                        .filter { !$0.isWhitespace }
                    guard separator == ";window.KH_R9=" || separator == ";KH_R9=" else { return nil }
                }
                start = i
                depth = 1
            }
        }
        guard start == nil else { return nil }
        return result
    }

    /// window.KH_DATA = {...} / window.KH_R9 = {...}: first '{' to last '}'.
    private func extractJSObject(_ text: String) -> [String: Any]? {
        guard let first = text.firstIndex(of: "{"), let last = text.lastIndex(of: "}") else { return nil }
        return parseJSON(String(text[first...last])) as? [String: Any]
    }

    // MARK: Cover URLs (cover / cardCover / coverCard / savedCoverOf)

    /// cardCover(k, v): /api/cover?k=&v= — the large version when large[k].
    func cardCoverURL(k: String, v: String?) -> String? {
        if k.isEmpty { return nil }
        if let lgv = large[k] {
            return khSiteOrigin + "/api/cover?k=" + k + "&v=" + lgv + "&s=lg"
        }
        guard let v else { return nil }
        return khSiteOrigin + "/api/cover?k=" + k + "&v=" + v
    }

    /// cover(path) without the big flag: covers[shortHash] only.
    func coverURL(path: String) -> String? {
        let k = khShortHash(path)
        guard let v = covers[k] else { return storedCoverURL(path: path) }
        return khSiteOrigin + "/api/cover?k=" + k + "&v=" + v
    }

    /// coverCard(path): cardCover when the path has a cover or large entry.
    func coverCardURL(path: String) -> String? {
        let k = khShortHash(path)
        if covers[k] != nil || large[k] != nil {
            return cardCoverURL(k: k, v: covers[k])
        }
        return storedCoverURL(path: path)
    }

    // MARK: Stored covers (the web's kh:savedCovers)
    //
    // Item H #5: when a book is saved to My List, its cover
    // URL is remembered on device; if the /api/covers map
    // later fails to load, saved books still show their
    // covers instead of blank tiles (the web's ndSaveCover /
    // savedCoverOf pattern, which the Downloads rows also
    // use via the entry record above).

    private static let savedCoversKey = "kh.savedCoversNative"

    private func storedCoverURL(path: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: Self.savedCoversKey)
            as? [String: String])?[path]
    }

    func rememberSavedCover(path: String) {
        guard let url = coverCardURL(path: path) ?? coverURL(path: path),
              storedCoverURL(path: path) != url else { return }
        var map = (UserDefaults.standard.dictionary(forKey: Self.savedCoversKey)
            as? [String: String]) ?? [:]
        map[path] = url
        UserDefaults.standard.set(map, forKey: Self.savedCoversKey)
    }

    /// savedCoverOf(path): the offline file's cover, when downloaded.
    func savedCoverURL(path: String) -> String? {
        if let entry = OfflineComicStore.shared.entry(for: path) { return entry.coverUrl }
        return nil
    }

    /// The cover to DISPLAY for a downloaded book: the entry's
    /// stored coverUrl resolved against the site origin when it
    /// is one of the web layer's root-relative URLs (see
    /// khDownloadCoverURL), then the covers-map art for the path,
    /// then the local Spotlight thumbnail file the store keeps
    /// (a file:// URL — KHImageLoader reads those from disk).
    func downloadCoverURL(for entry: OfflineComicStore.Entry) -> String? {
        if let resolved = khDownloadCoverURL(entryCoverUrl: entry.coverUrl,
                                              origin: khSiteOrigin,
                                              fallback: coverCardURL(path: entry.path) ?? coverURL(path: entry.path)) {
            return resolved
        }
        let thumb = OfflineComicStore.shared.thumbURL(entry.path)
        if FileManager.default.fileExists(atPath: thumb.path) {
            return thumb.absoluteString
        }
        return nil
    }

    // MARK: Image loading (covers are shared data; the plain session is
    // enough, the cookie header is attached when we have it)

    func imageRequest(_ urlString: String) -> URLRequest? {
        makeRequest(urlString)
    }

    var imageSession: URLSession { session }
}

// MARK: - Gzip (issues.json / years.json arrive as raw gzip bytes with
// no Content-Encoding header)

/// Minimal gzip inflate: skip the header (incl. optional fields), raw
/// deflate via Compression, ISIZE trailer as the capacity hint.
func khGunzip(_ data: Data) -> Data? {
    guard data.count > 18, data[0] == 0x1f, data[1] == 0x8b, data[2] == 8 else { return nil }
    let flg = data[3]
    var idx = 10
    if flg & 0x04 != 0 { // FEXTRA
        guard idx + 2 <= data.count else { return nil }
        let xlen = Int(data[idx]) | (Int(data[idx + 1]) << 8)
        idx += 2 + xlen
    }
    if flg & 0x08 != 0 { // FNAME
        while idx < data.count && data[idx] != 0 { idx += 1 }
        idx += 1
    }
    if flg & 0x10 != 0 { // FCOMMENT
        while idx < data.count && data[idx] != 0 { idx += 1 }
        idx += 1
    }
    if flg & 0x02 != 0 { idx += 2 } // FHCRC
    guard idx < data.count - 8 else { return nil }
    let trailer = data.count - 8
    var isize: UInt32 = 0
    for i in 0..<4 { isize |= UInt32(data[trailer + 4 + i]) << (8 * i) }
    let capacity = max(Int(isize), 1 << 16)
    let compressed = data.subdata(in: idx..<trailer)
    var out = Data(count: capacity)
    let written = compressed.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
        out.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
            guard let srcBase = src.baseAddress, let dstBase = dst.baseAddress else { return 0 }
            return compression_decode_buffer(dstBase.assumingMemoryBound(to: UInt8.self), capacity,
                                             srcBase.assumingMemoryBound(to: UInt8.self), compressed.count,
                                             nil, COMPRESSION_ZLIB)
        }
    }
    guard written > 0 else { return nil }
    out.count = written
    return out
}

private func gunzipToString(_ data: Data) -> String? {
    // The payloads are gzip bytes; tolerate a plain-JSON response too.
    if data.count >= 2, data[0] == 0x1f, data[1] == 0x8b {
        guard let raw = khGunzip(data) else { return nil }
        return String(data: raw, encoding: .utf8)
    }
    return String(data: data, encoding: .utf8)
}

#if DEBUG
extension NativeSearchStore {
    /// Simulator screenshots only (-ComicsSeedReads): mark a few
    /// issues read so Search read checks can be captured as a guest.
    func khSeedScreenshotReads() {
        guard ProcessInfo.processInfo.arguments.contains("-ComicsSeedReads") else { return }
        let root = khComicsRoot
        for rel in ["Marvel/Amazing Spider-Man (2022)/Amazing Spider-Man (2022) #1.pdf",
                    "Marvel/Amazing Spider-Man (2022)/Amazing Spider-Man (2022) #2.pdf",
                    "Marvel/Amazing Spider-Man: Full Circle (2019)/Amazing Spider-Man: Full Circle (2019) #1.pdf",
                    "Marvel/Amazing Spider-Man: Going Big (2019)/Amazing Spider-Man: Going Big (2019) #1.pdf"] {
            readsBooks[root + rel] = KHReadState(page: 24, pages: 24, done: true)
        }
        readsDone = Set(readsBooks.filter { $0.value.done }.map { $0.key })
    }
}
#endif
