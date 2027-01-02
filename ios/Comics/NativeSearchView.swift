import ImageIO
import SwiftUI
import UIKit

// MARK: - Search scene (build 27)
//
// Search is a toolbar item, not a tab: the tabs' toolbar Search
// button presents this scene as a full-screen cover. The scene
// pairs the search web view (the result layer — result pages stay
// web, opened through window.__khNativeOpen) with the native
// search form. Its own NavigationStack toolbar carries Back (live
// while the result layer is up; the web view's back chain ends at
// the form) and Close, so the scene is always escapable with
// system components — build 26 trapped Noah here (keyboard up,
// tab bar hidden behind it, tap-outside dead). Back chain: web
// canGoBack -> goBack; else pop back to the native form (wired in
// the search web view's controller + AppRouter.goBackOnSearch).

struct SearchSceneView: View {
    var embeddedInTab: Bool = false
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        NavigationStack {
            ZStack {
                ComicsWebView(tab: .search)
                if !router.searchWebVisible {
                    NativeSearchView {
                        router.setSearchWebVisible(true)
                    }
                    .transition(.opacity)
                }
            }
            // The scene is opaque, always (build 29 defect fix):
            // its background is a real system background, so the
            // tab content underneath can never show through around
            // floating toolbar buttons.
            .background(Color(.systemBackground))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if router.searchWebVisible {
                        Button {
                            router.goBackOnSearch()
                        } label: {
                            Image(systemName: "chevron.backward")
                        }
                        .accessibilityLabel("Back")
                    }
                }
                if !embeddedInTab {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        router.dismissSearch()
                    } label: {
                        // Match the 38pt Library and Explore tab pills.
                        KHFAIcon(def: KHFA.xmark, height: 16)
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(Color(white: 0.13), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                .khSearchHideToolbarGlass()
                }
            }
            // The reader rule applies here too: while the result
            // layer is on /read, the scene's toolbar hides and the
            // reader gets the full screen (its own header holds
            // its exit).
            .toolbar(router.searchOnReader ? .hidden : .visible, for: .navigationBar)
            // Screen title, styled by the shared header like Library and Explore.
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .khCompactScreenHeader(contentInset: 0)
        }
        .onAppear {
            // Belt and braces with presentSearch's reset: however
            // the scene came up, it opens on the form.
            router.searchSceneAppeared()
            router.registerSearchRootShower {
                AppRouter.shared.setSearchWebVisible(false)
            }
        }
    }
}

private extension ToolbarContent {
    @ToolbarContentBuilder
    func khSearchHideToolbarGlass() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

// MARK: - Cover image loading (small shared cache; covers are shared
// data, fetched with the store's session)

final class KHImageLoader {
    static let shared = KHImageLoader()
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 64 * 1024 * 1024
        c.countLimit = 250
        return c
    }()

    /// Downsample and eagerly decompress off the main thread so full-resolution
    /// hero artwork and covers never stall Core Animation or blow memory limits.
    private static func decodeImage(_ data: Data, maxPixelSize: Int) -> UIImage? {
        guard maxPixelSize > 0,
              let src = CGImageSourceCreateWithData(data as CFData, nil) else {
            return UIImage(data: data)
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) {
            return UIImage(cgImage: cg)
        }
        return UIImage(data: data)
    }

    private static func imageCost(_ image: UIImage) -> Int {
        if let cg = image.cgImage {
            return max(1, cg.bytesPerRow * cg.height)
        }
        return max(1, Int(image.size.width * image.size.height * image.scale * image.scale * 4))
    }

    // Item N.3: a DISK tier under the memory cache. Noah
    // asked for the hero art + logo to ride inside the
    // edition JSON; measured, the two heroes' art+logos
    // total 1,274,578 B (FF Incursions art alone is
    // 687,458 B) — base64 would take the 73,963 B edition
    // to ~1.77 MB, bigger than the discover payload the
    // edition exists to avoid. The equivalent outcome —
    // hero paints complete with no network — comes from
    // persisting the images: the hero URLs are immutable
    // (versioned /api/hero?v=), so a disk copy never goes
    // stale. First-ever launch fetches them once; every
    // later launch paints from disk. Cap ~150 MB, oldest
    // evicted first.
    private static let diskDir: URL? = {
        guard let base = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = base.appendingPathComponent("KHImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private let diskQueue = DispatchQueue(label: "kh.image.disk", qos: .userInitiated)

    private static func diskFile(_ urlString: String) -> URL? {
        guard let dir = diskDir else { return nil }
        var h: UInt64 = 0xcbf29ce484222325
        for b in urlString.utf8 {
            h = (h ^ UInt64(b)) &* 0x100000001b3
        }
        return dir.appendingPathComponent(String(format: "%016llx.img", h))
    }

    private func diskRead(_ urlString: String, key: NSString, maxPixelSize: Int,
                          completion: @escaping (UIImage?) -> Void) {
        guard let file = Self.diskFile(urlString) else { completion(nil); return }
        diskQueue.async { [weak self] in
            var img: UIImage? = nil
            if let data = try? Data(contentsOf: file),
               let ui = Self.decodeImage(data, maxPixelSize: maxPixelSize) {
                img = ui
                self?.cache.setObject(ui, forKey: key, cost: Self.imageCost(ui))
                // Touch for LRU freshness.
                try? FileManager.default.setAttributes(
                    [.modificationDate: Date()], ofItemAtPath: file.path)
            }
            DispatchQueue.main.async { completion(img) }
        }
    }

    private func diskWrite(_ urlString: String, data: Data) {
        guard let file = Self.diskFile(urlString) else { return }
        diskQueue.async {
            try? data.write(to: file, options: .atomic)
            Self.evictDiskIfNeeded()
        }
    }

    private static func evictDiskIfNeeded() {
        guard let dir = diskDir else { return }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
        else { return }
        var total = 0
        var sized: [(url: URL, size: Int, mod: Date)] = []
        for u in items {
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let s = v?.fileSize ?? 0
            total += s
            sized.append((u, s, v?.contentModificationDate ?? .distantPast))
        }
        let cap = 150 * 1024 * 1024
        if total <= cap { return }
        for entry in sized.sorted(by: { $0.mod < $1.mod }) {
            if total <= cap { break }
            try? fm.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    func load(_ urlString: String, maxPixelSize: Int = 600, completion: @escaping (UIImage?) -> Void) {
        let key = "\(urlString)#\(maxPixelSize)" as NSString
        if let hit = cache.object(forKey: key) {
            completion(hit)
            return
        }
        if urlString.hasPrefix("http") {
            diskRead(urlString, key: key, maxPixelSize: maxPixelSize) { [weak self] img in
                if let img {
                    completion(img)
                    return
                }
                self?.fetchNetwork(urlString, key: key, maxPixelSize: maxPixelSize, completion: completion)
            }
            return
        }
        fetchNetwork(urlString, key: key, maxPixelSize: maxPixelSize, completion: completion)
    }

    private func fetchNetwork(_ urlString: String, key: NSString, maxPixelSize: Int,
                              completion: @escaping (UIImage?) -> Void) {
        // Local files (a download's Spotlight thumbnail) read
        // straight from disk — URLSession does not fetch file://.
        if urlString.hasPrefix("file://"), let url = URL(string: urlString) {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var img: UIImage? = nil
                if let data = try? Data(contentsOf: url),
                   let ui = Self.decodeImage(data, maxPixelSize: maxPixelSize) {
                    img = ui
                    self?.cache.setObject(ui, forKey: key, cost: Self.imageCost(ui))
                }
                DispatchQueue.main.async { completion(img) }
            }
            return
        }
        guard let req = NativeSearchStore.shared.imageRequest(urlString) else {
            completion(nil)
            return
        }
        attempt(req, key: key, maxPixelSize: maxPixelSize, triesLeft: 2, completion: completion)
    }

    /// One cover fetch, with bounded retries on failure
    /// (Item F/G, Dec 30): /api/cover rides the same backend
    /// that intermittently 500s under D1 overload, and the old
    /// single attempt left a tile blank for the life of the
    /// view even when the backend recovered seconds later.
    /// Failures are never cached, so a later appearance also
    /// retries from scratch.
    private func attempt(_ req: URLRequest, key: NSString, maxPixelSize: Int, triesLeft: Int,
                         completion: @escaping (UIImage?) -> Void) {
        NativeSearchStore.shared.imageSession.dataTask(with: req) { [weak self] data, resp, _ in
            let ok = (resp as? HTTPURLResponse).map { $0.statusCode == 200 } ?? false
            if ok, let data, let ui = Self.decodeImage(data, maxPixelSize: maxPixelSize) {
                self?.cache.setObject(ui, forKey: key, cost: Self.imageCost(ui))
                if let urlString = req.url?.absoluteString, urlString.hasPrefix("http") {
                    self?.diskWrite(urlString, data: data)
                }
                DispatchQueue.main.async { completion(ui) }
                return
            }
            if triesLeft > 0 {
                let delay = triesLeft == 2 ? 1.5 : 4.0
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
                    self?.attempt(req, key: key, maxPixelSize: maxPixelSize, triesLeft: triesLeft - 1, completion: completion)
                }
            } else {
                DispatchQueue.main.async { completion(nil) }
            }
        }.resume()
    }
}

struct KHRemoteImage: View {
    let urlString: String?
    /// .fill everywhere except the hero logos (build 99,
    /// Item 1): a logo must render .fit so the WHOLE mark
    /// scales inside its box — .fill let a wide logo's
    /// aspect width run past the hero card and clip.
    var contentMode: ContentMode = .fill
    /// Showcase artwork: cover every point of the container.
    var fillsContainer: Bool = false
    /// Max decoded pixel dimension (longest edge) to cap memory and decode time.
    var maxPixelSize: Int = 600
    var focalY: Double = 0.5
    @State private var image: UIImage? = nil

    var body: some View {
        Group {
            if let image {
                if fillsContainer && contentMode == .fill && focalY != 0.5 {
                    Color.clear
                        .overlay {
                            GeometryReader { proxy in
                                let size = proxy.size
                                let iw = max(image.size.width, 1)
                                let ih = max(image.size.height, 1)
                                let scale = max(size.width / iw, size.height / ih)
                                let w = iw * scale
                                let h = ih * scale
                                let f = CGFloat(focalY.isFinite ? min(1, max(0, focalY)) : 0.5)
                                Image(uiImage: image)
                                    .resizable()
                                    .frame(width: w, height: h)
                                    .position(x: size.width / 2,
                                              y: h / 2 - max(0, h - size.height) * f)
                            }
                        }
                        .clipped()
                } else if fillsContainer && contentMode == .fill {
                    Color.clear
                        .overlay {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        }
                        .clipped()
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                }
            } else {
                Rectangle().fill(Color.secondary.opacity(0.15))
            }
        }
        // Item J: a failed load used to be FINAL for the
        // life of the view — during a backend overload
        // window the hero logo (and covers) stayed blank
        // forever, even after the backend recovered. The
        // task retries on a slow backoff (+6s, +15s) and
        // cancels when the view leaves the screen, so
        // grids don't accumulate timers.
        .task(id: urlString) {
            image = nil
            guard let urlString else { return }
            let delays: [UInt64] = [0, 6_000_000_000, 15_000_000_000]
            for d in delays {
                if d > 0 {
                    try? await Task.sleep(nanoseconds: d)
                    if Task.isCancelled { return }
                }
                if let img = await Self.fetch(urlString, maxPixelSize: maxPixelSize) {
                    image = img
                    return
                }
            }
        }
    }

    private static func fetch(_ urlString: String, maxPixelSize: Int) async -> UIImage? {
        await withCheckedContinuation { cont in
            KHImageLoader.shared.load(urlString, maxPixelSize: maxPixelSize) { cont.resume(returning: $0) }
        }
    }
}

// MARK: - Filter selection <-> engine filters

extension SearchFilterSelection {
    /// The pure selection the sheet edits, from the engine's
    /// committed filter value.
    init(selectionFor f: KHSearchFilters) {
        self.init(
            format: f.type == "comics" ? .comics : f.type == "mags" ? .magazines : .all,
            publisher: f.pub,
            hasFirstIssue: f.one,
            notStarted: f.unread
        )
    }
}

extension KHSearchFilters {
    /// The engine's filter value for a committed sheet selection.
    init(selection s: SearchFilterSelection) {
        self.init(
            type: s.format == .comics ? "comics" : s.format == .magazines ? "mags" : "all",
            pub: s.publisher,
            one: s.hasFirstIssue,
            unread: s.notStarted
        )
    }
}

// MARK: - The native search form
//
// Build 27 (Noah's spec): the form carries NO filters at all — on
// open it is just the search field and the recent searches, shown
// instantly; the library data loads silently in the background and
// the form is never gated on it (no loading screen, ever). A
// search runs across EVERYTHING in the library. All narrowing is
// post-search: the Filter button (shown once there is a query)
// opens the filter sheet, and nothing filters until Apply.

struct NativeSearchView: View {
    /// Called when a result opens the web layer.
    var onOpenWeb: () -> Void

    @ObservedObject private var store = NativeSearchStore.shared
    @State private var engine: KHSearchEngine? = nil
    @State private var query = ""
    /// The filters committed from the filter sheet — the only
    /// filters a search ever runs with, and only after Apply.
    @State private var appliedFilters = KHSearchFilters()
    @State private var output = KHSearchOutput()
    @State private var filterSheetPresented = false
    @State private var debounceTask: Task<Void, Never>? = nil
    @FocusState private var fieldFocused: Bool

    private static let runQueue = DispatchQueue(label: "kh.nativeSearch.run")

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var appliedSelection: SearchFilterSelection {
        SearchFilterSelection(selectionFor: appliedFilters)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            content
        }
        // Full-bleed and opaque: the form covers the result layer
        // completely whenever it is the scene's visible layer.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        // Tapping blank space drops the keyboard — the standard
        // escape Noah found missing in build 26. (Dragging a list
        // dismisses it too: scrollDismissesKeyboard below.)
        .onTapGesture {
            if fieldFocused { fieldFocused = false }
        }
        .onAppear {
            store.start()
            if engine == nil { engine = KHSearchEngine(store: store) }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotSearch"), query.isEmpty {
                query = "Amazing Spider-Man"
            }
            #endif
            recompute()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                let router = AppRouter.shared
                if router.searchPresented || router.selectedTab == .search {
                    fieldFocused = true
                }
            }
        }
        .onChange(of: query) { _, _ in scheduleRun() }
        .onChange(of: appliedFilters) { _, _ in recompute() }
        .onChange(of: store.generation) { _, _ in
            scheduleRun(delay: 0.05)
        }
        .sheet(isPresented: $filterSheetPresented) {
            KHFilterSheet(
                initial: appliedSelection,
                publishers: engine?.topPublishers() ?? []
            ) { selection in
                appliedFilters = KHSearchFilters(selection: selection)
            }
        }
    }

    // MARK: Search field (+ post-search Filter button)

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search", text: $query)
                    .focused($fieldFocused)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit {
                        if !trimmedQuery.isEmpty { store.addRecent(query) }
                        fieldFocused = false
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
            if !trimmedQuery.isEmpty {
                filterButton
                if appliedSelection.activeCount > 0 {
                    Button("Clear") {
                        appliedFilters = KHSearchFilters()
                    }
                    .buttonStyle(.plain)
                    .font(.subheadline)
                }
            }
        }
        .padding(.horizontal, 12)
    }

    /// Post-search only: opens the filter sheet. The badge is the
    /// number of facets currently narrowing the results, so an
    /// active filter is visible at a glance (and Clear, beside it,
    /// returns to All).
    private var filterButton: some View {
        Button {
            filterSheetPresented = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.title3)
                if appliedSelection.activeCount > 0 {
                    Text("\(appliedSelection.activeCount)")
                        .font(.caption.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor)
                        .foregroundStyle(Color.white)
                        .clipShape(Capsule())
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter results")
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            // Recents show immediately, data or no data — the form
            // is never gated on the library loading.
            recentsView
        } else if !store.coreLoaded && output.isEmpty {
            // A query typed before the data landed: it arrives in
            // the background and the generation observer re-runs
            // the search the moment it does.
            VStack(spacing: 12) {
                ProgressView()
                Text("Searching…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            resultsView
        }
    }

    private var recentsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if store.recents.isEmpty {
                    Text("Search the library for Series, Publishers, Characters, Events, Writers, Artists, and more…")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                } else {
                    Text("Recent")
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                    ForEach(store.recents, id: \.self) { recent in
                        Button {
                            query = recent
                            store.addRecent(recent)
                            fieldFocused = false
                            recompute()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundStyle(.secondary)
                                Text(recent)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var resultsView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if let header = output.seriesCountHeader {
                    Text(header)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                }
                ForEach(output.sections, id: \.title) { section in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(section.title) · \(section.count)")
                            .font(.headline)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 4)
                        ForEach(section.rows) { row in
                            rowView(row)
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                if output.isEmpty && output.seriesCountHeader == nil {
                    Text("No matches.")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private func rowView(_ row: KHSearchRow) -> some View {
        if let path = searchSingleIssue(row) {
            KHIssueListRow(path: path, title: row.title,
                           subtitle: row.subtitle.isEmpty ? nil : row.subtitle)
        } else {
        Button {
            openRow(row)
        } label: {
            HStack(spacing: 12) {
                coversView(row)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(row.title)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        // The web's read check (ckTag): a green
                        // circle with a white check after the title.
                        if isRead(row) {
                            KHReadCheckBadge()
                        }
                    }
                    if !row.subtitle.isEmpty {
                        Text(row.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let path = row.issuePath, OfflineComicStore.shared.has(path) {
                    KHFAIcon(def: KHActionIcon.downloaded.glyph, height: 12)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(KHSearchRowMenu(row: row))
        .accessibilityIdentifier((row.spec["kind"] as? String) == "series" || (row.spec["kind"] as? String) == "issue"
                                 ? "kh-menu-card" : "kh-search-row")
        }
    }

    private func searchSingleIssue(_ row: KHSearchRow) -> String? {
        if let path = row.issuePath, !path.isEmpty { return path }
        if (row.spec["kind"] as? String) == "series",
           let d = row.spec["dir"] as? String,
           let ser = store.byDir[khFullPath(d)] {
            return khSingleIssuePath(count: ser.c, first: ser.f, magazine: ser.m)
        }
        return nil
    }

    private func isRead(_ row: KHSearchRow) -> Bool {
        let dir = row.spec["dir"] as? String
        return khSearchRowIsRead(id: row.id, seriesDir: dir, issuePath: row.issuePath,
                                 seriesCount: dir.flatMap { store.byDir[$0]?.c },
                                 reads: store.readsBooks)
    }

    private func coversView(_ row: KHSearchRow) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(row.covers.prefix(3).enumerated()), id: \.offset) { _, url in
                KHRemoteImage(urlString: url)
                    .frame(width: 40, height: 60)
                    .clipped()
                    .cornerRadius(4)
            }
            if row.covers.isEmpty {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.secondary.opacity(0.15))
                    .frame(width: 40, height: 60)
            }
        }
    }

    // MARK: Running + opening

    private func scheduleRun(delay: Double = 0.3) {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            recompute()
        }
    }

    private func recompute() {
        guard let engine else { return }
        let q = query
        let f = appliedFilters
        Self.runQueue.async {
            let out = engine.run(query: q, filters: f)
            DispatchQueue.main.async {
                if self.query == q && self.appliedFilters == f {
                    self.output = out
                }
            }
        }
    }

    private func openRow(_ row: KHSearchRow) {
        if !trimmedQuery.isEmpty { store.addRecent(query) }
        fieldFocused = false
        // Downloaded issues open in the native offline reader.
        if let path = row.issuePath,
           OfflineComicStore.shared.has(path),
           AppRouter.shared.openOfflineFromSearch(path) {
            return
        }
        attemptOpen(row, tries: 0)
    }

    /// The hook lives in the search scene's web view; if that page
    /// is still loading, __khNativeOpen is missing and the call
    /// answers false — retry briefly before giving up.
    private func attemptOpen(_ row: KHSearchRow, tries: Int) {
        AppRouter.shared.openFromNativeSearch(row.spec) { ok in
            if ok {
                self.onOpenWeb()
            } else if tries < 5 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    attemptOpen(row, tries: tries + 1)
                }
            }
        }
    }
}

// MARK: - The filter sheet (build 27)
//
// Apple's sheet pattern, per the HIG: slides up from the bottom,
// medium detent by default with large available, visible grabber,
// swipe down to dismiss. Cancel (leading) discards the draft;
// Apply (trailing, the Done position) commits it and dismisses.
// Nothing filters until Apply — the sheet edits a draft copy of
// the selection, and the search form's applied value changes only
// in the Apply action. All system components: Form, Picker,
// Toggle, Button.

struct KHFilterSheet: View {
    var publishers: [(name: String, count: Int)]
    var onApply: (SearchFilterSelection) -> Void

    @State private var draft: SearchFilterSelection
    @Environment(\.dismiss) private var dismiss

    init(initial: SearchFilterSelection,
         publishers: [(name: String, count: Int)],
         onApply: @escaping (SearchFilterSelection) -> Void) {
        _draft = State(initialValue: initial)
        self.publishers = publishers
        self.onApply = onApply
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Publisher") {
                    Picker("Publisher", selection: $draft.publisher) {
                        Text("All Publishers").tag("")
                        ForEach(publishers, id: \.name) { p in
                            Text("\(p.name) · \(p.count)").tag(p.name)
                        }
                    }
                    .pickerStyle(.inline)
                }
                Section("Format") {
                    Picker("Format", selection: $draft.format) {
                        Text("Everything").tag(SearchFilterSelection.Format.all)
                        Text("Comics").tag(SearchFilterSelection.Format.comics)
                        Text("Magazines").tag(SearchFilterSelection.Format.magazines)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Toggle("Has #1", isOn: $draft.hasFirstIssue)
                    Toggle("Not Started", isOn: $draft.notStarted)
                }
                if !draft.isDefault {
                    Section {
                        Button("Clear All Filters", role: .destructive) {
                            draft = SearchFilterSelection()
                        }
                    }
                }
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(draft)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}


/// The web's .kh-ck read check: a 15pt green (#16a34a) circle
/// with a white check, shown after a read series or issue title.
struct KHReadCheckBadge: View {
    var body: some View {
        ZStack {
            Circle().fill(Color(red: 22 / 255, green: 163 / 255, blue: 74 / 255))
            KHFAIcon(def: KHFA.check, height: 8)
                .foregroundStyle(.white)
        }
        .frame(width: 15, height: 15)
        .accessibilityLabel("Read")
    }
}

/// Long-press on a Search result: series results get the web's
/// series card menu, issue results the book card menu; creator,
/// character, event and other results have no card menu on the web.
private struct KHSearchRowMenu: ViewModifier {
    let row: KHSearchRow

    func body(content: Content) -> some View {
        let kind = row.spec["kind"] as? String
        if kind == "series", let dir = row.spec["dir"] as? String {
            content.khSeriesCardMenu(dir: dir, openFrom: "search")
        } else if kind == "issue", let path = row.issuePath ?? row.spec["path"] as? String {
            content.khBookCardMenu(path: path, openFrom: "search")
        } else {
            content
        }
    }
}
