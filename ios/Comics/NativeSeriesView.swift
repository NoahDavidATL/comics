import SwiftUI

// MARK: - Native series + issue pages (Phase 2, Dec 30 2026)
//
// Presented as a full-screen modal hosting its own
// NavigationStack (AppRouter.presentSeriesModal): series page at
// the root, issue pages pushed — the Apple-standard drill-in.
// (Noah's pinned-issue-atop-series alternative stays his to
// revisit; the default separate issue page is what ships.)
//
// Data is the web's own: the series row and pitch from the shared
// store, the book list from /api/discover/books (home.js booksOf),
// read state from the shared reads document, marks written back
// through /api/reads/set (home.js setReads), ratings through
// /api/rate. My List mirrors the web's kh:saved semantics on
// device (the web keeps it in localStorage; native keeps it in
// UserDefaults — neither is server state).

struct NativeSeriesRootView: View {
    let dir: String
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            NativeSeriesView(dir: dir)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { onClose() } label: {
                            Image(systemName: "chevron.backward")
                        }
                        .accessibilityLabel("Back")
                    }
                }
        }
    }
}

/// Opening a book from inside the modal: the native reader
/// (Phase 3) gets first refusal and presents over the modal;
/// otherwise the open falls through to the web layer, and the
/// modal closes so the user lands on what they opened.
func khOpenIssue(_ path: String, router: AppRouter, closeModal: @escaping () -> Void) {
    // rememberOrder: a book opened outside a Reading Order
    // group clears the record (the order page's opens set it
    // through khOpenIssueFromOrder instead).
    khClearReadingOrder()
    if router.presentNativeIssue(path) { return }
    router.openFromNativeHome(["kind": "issue", "path": path]) { ok in
        if ok { closeModal() }
    }
}

struct NativeSeriesView: View {
    let dir: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.dismiss) private var dismiss
    @State private var books: [KHBookRow]? = nil
    @State private var loadFailed = false
    @State private var loadToken = 0
    @State private var flowStart: Int? = nil
    @State private var dlStartedFor: String? = nil
    @State private var confirmMarkAllUnread = false
    /// CB-194: the one issue row whose inline info is open.
    @State private var expandedIssuePath: String? = nil
    @State private var coverViewerBook: KHBookRow? = nil
    @State private var seriesReadHeight: CGFloat = 44
    /// Item I: the Details panel lives in the ⋮ menu as a
    /// sheet now, not as an inline expander in the body.
    @State private var showDetails = false
    /// The shared format filter (kh:fmt), the Hide Read toggle
    /// (kh:hideread) and the per-series order map (kh:bord) —
    /// the same stores the web sheet reads.
    @AppStorage("kh.fmt") private var fmt = "all"
    @AppStorage("kh.hideread") private var hideRead = false
    @AppStorage("kh.bord") private var bordJSON = "{}"

    private var bordOld: Bool {
        (try? JSONSerialization.jsonObject(with: Data(bordJSON.utf8)))
            .flatMap { ($0 as? [String: Any])?[dir] as? String } == "old"
    }
    private func setBord(old: Bool) {
        var dict = (try? JSONSerialization.jsonObject(with: Data(bordJSON.utf8)))
            .flatMap { $0 as? [String: Any] } ?? [:]
        if old { dict[dir] = "old" } else { dict.removeValue(forKey: dir) }
        if let data = try? JSONSerialization.data(withJSONObject: dict),
           let text = String(data: data, encoding: .utf8) {
            bordJSON = text
        }
    }

    private var lite: KHSeriesLite? {
        series.map { khLiteOfRow($0, covers: store.covers) }
    }
    /// The canonical book order (sortSeriesBooks +
    /// placeCollectedBooks), before the display reversal.
    private var listedBooks: [KHBookRow] {
        guard let books else { return [] }
        let byPath = Dictionary(books.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let paths = khPlaceCollectedBooks(
            khSortSeriesBooks(books.map { $0.path }), iss: store.iss ?? [:])
        return paths.compactMap { byPath[$0] }
    }
    /// The displayed books: bord direction, then the format
    /// filter (an all-opposite-format list stays whole — the
    /// web's fmtall rule), then Hide Read.
    private var displayBooks: [KHBookRow] {
        var list = bordOld ? listedBooks : Array(listedBooks.reversed())
        if fmt != "all" {
            let want = fmt == "books" ? "b" : "i"
            let matching = list.filter { khPathFmt($0.path) == want }
            if !matching.isEmpty { list = matching }
        }
        if hideRead {
            list = list.filter { store.readsBooks[$0.path]?.done != true }
        }
        return list
    }
    /// seriesCur over the canonical order — the header CTA.
    private var cur: KHSeriesCur? {
        let recent = store.lastItems.map { $0.path }
            + (store.lastSingle.map { [$0.path] } ?? [])
        return khSeriesCur(dir: dir, books: listedBooks.map { $0.path },
                           recent: recent, reads: store.readsBooks,
                           pagesOf: { store.readsBooks[$0]?.pages ?? store.issMeta(forPath: $0)?.pg ?? 0 })
    }
    private var isOngoing: Bool {
        guard let lite else { return false }
        return khSeriesIsOngoing(lite, pitch: pitch, soon: store.dropsSoon,
                                 latest: store.dropsLatest, yrs: store.yrs,
                                 iss: store.iss ?? [:], today: Date())
    }
    private var isOneShot: Bool {
        guard let lite else { return false }
        return khSeriesIsOneShotFull(lite, pitch: pitch, soon: store.dropsSoon,
                                     latest: store.dropsLatest)
    }
    /// Creator names for credit linking (KD creators + variant
    /// artists + the dynamic credit index).
    private var creatorNames: [String] {
        var names = Set(store.kdCreators.map { $0.name })
        for n in store.variantArtists.keys { names.insert(n) }
        // Item M: the credit index is built ONCE per data
        // generation in the store — this property used to
        // rebuild it from the full iss map on every access.
        for n in store.creatorIndex().keys {
            names.insert(n)
        }
        return Array(names)
    }

    private var series: KHSeriesRow? { store.byDir[dir] }
    private var pitch: KHPitch? { store.pitchesFull.first { $0.dir == dir } }
    private var progress: KHSeriesProgress {
        khSeriesProgress(books: books ?? [], reads: store.readsBooks)
    }
    private var ratingKey: String { khRkSeries(dir) }
    private var rating: Int { store.ratingsRaw[ratingKey]?.value ?? 0 }
    private var isSaved: Bool { store.savedDirs.contains(dir) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                actions
                // Item H #10: the format filter CONTROL —
                // its effect (the shared kh.fmt) was ported
                // but the only way to change it was the
                // Library page. The web's series sheet has
                // the fmtBar right above the book list.
                HStack {
                    KHCompactOptionBar(
                        options: [(value: "all", label: "All"),
                                  (value: "books", label: "Books"),
                                  (value: "issues", label: "Issues")],
                        selection: $fmt)
                    Spacer(minLength: 8)
                    seriesMenu
                }
                .padding(.horizontal, 16)
                controlsRow
                issueList
            }
            .padding(.bottom, 32)
        }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .navigationTitle(series?.n ?? pitch?.name ?? "Series")
        .navigationBarTitleDisplayMode(.inline)
        .khLandscapeDetailHeader()
        .sheet(isPresented: $showDetails) {
            KHSeriesDetailsSheet(
                title: series?.n ?? pitch?.name ?? "Series",
                hook: pitch?.hook ?? "",
                fallbackDesc: (pitch?.hook.isEmpty ?? true)
                    ? khSeriesDesc(iss: store.iss ?? [:], dir: dir, firstPath: series?.f) : "",
                credits: pitch?.cr ?? "",
                creatorNames: creatorNames,
                publisher: series?.p,
                publisherGroup: series.map { s in
                    KHPublisherGroup(
                        name: s.p,
                        series: khPublisherRows(
                            store.series.filter { !$0.dup }
                                .map { khLiteOfRow($0, covers: store.covers) },
                            format: .comics)
                            .first { $0.name == s.p }?.series ?? [])
                },
                issuesText: series.map {
                    khCountText(KHSeriesLite(d: $0.d, n: $0.n, p: $0.p, c: $0.c, k: $0.k, v: $0.v, lg: $0.lg, f: $0.f, m: $0.m, one: $0.one, ni: $0.ni, nb: $0.nb, dup: $0.dup, deep: $0.deep, hasCover: true))
                },
                release: khReleaseLabel(iss: store.iss ?? [:],
                                        paths: (books ?? []).map { $0.path }))
        }
        .confirmationDialog(
            "Mark all \((books ?? []).count) books in \(series?.n ?? pitch?.name ?? "this series") as unread?",
            isPresented: $confirmMarkAllUnread,
            titleVisibility: .visible) {
            Button("Mark All as Unread", role: .destructive) {
                Task { await store.setReads(paths: (books ?? []).map { $0.path }, read: false) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: loadToken) {
            if books == nil {
                // Item H #15: the web's quickBooks first
                // paint — when the issues index is already in
                // memory, the list renders INSTANTLY from it
                // (titles from the paths, covers via the
                // covers map) and the endpoint answer then
                // replaces it. Native used to spinner for the
                // full fetch even with the index in hand.
                var hadQuick = false
                if let iss = store.iss,
                   let quick = khQuickBooks(dir: dir, issKeys: Array(iss.keys),
                                            lite: lite), !quick.isEmpty {
                    books = quick.map { path in
                        KHBookRow(path: path, t: khBookTitle(path),
                                  k: "", v: nil)
                    }
                    hadQuick = true
                }
                // Retry with backoff before the error state: a
                // transient failure must not strand the page
                // (the Dec 29 hero-retry pattern). loadBooks
                // returns nil on fetch failure, [] for a series
                // the backend says has no books.
                var loaded: [KHBookRow]? = nil
                let delays: [UInt64] = [0, 1_000_000_000, 2_500_000_000]
                for delay in delays {
                    if delay > 0 {
                        try? await Task.sleep(nanoseconds: delay)
                        if Task.isCancelled { return }
                    }
                    loaded = await store.loadBooks(dir: dir)
                    if loaded != nil { break }
                }
                if let loaded {
                    if !loaded.isEmpty { books = loaded }
                    loadFailed = loaded.isEmpty && !hadQuick && (series?.c ?? 0) > 0
                } else {
                    // Fetch failed: quick books (if any) are
                    // the page; without them it's the error.
                    loadFailed = !hadQuick
                    if books == nil { books = [] }
                }
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { coverViewerBook != nil },
            set: { if !$0 { coverViewerBook = nil } }
        )) {
            if let b = coverViewerBook {
                KHIssueCoverViewer(book: b) { coverViewerBook = nil }
            }
        }
        .fullScreenCover(item: Binding(
            get: { flowStart.map { KHFlowRequest(start: $0) } },
            set: { flowStart = $0?.start }
        )) { req in
            KHCoverFlowView(
                items: khSeriesCoverFlow(books ?? []).map {
                    KHCoverFlowItem(path: $0.path, title: $0.title)
                },
                startIndex: req.start
            ) { item in
                flowStart = nil
                khOpenIssue(item.path, router: router) { dismiss() }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 16) {
                // Item I: tapping the header cover opens
                // the full-screen cover view (the Cover
                // Flow, with its Save Image action row),
                // starting at the current book.
                Button {
                    if let books, !books.isEmpty {
                        let flow = khSeriesCoverFlow(books)
                        flowStart = flow.firstIndex { $0.path == cur?.p } ?? 0
                    }
                } label: {
                    KHRemoteImage(urlString: cur.flatMap { store.coverCardURL(path: $0.p) }
                        ?? series.map { store.heroCoverURL($0) }
                        ?? store.cardCoverURL(k: series?.k ?? "", v: series?.v))
                        .frame(width: 132, height: 198)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(books?.isEmpty ?? true)
                .accessibilityLabel("View Cover Full Screen")
                VStack(alignment: .leading, spacing: 6) {
                    Text(series?.n ?? pitch?.name ?? "")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                    HStack(spacing: 8) {
                        if let series, !series.m {
                            NavigationLink {
                                PublisherSeriesView(group: KHPublisherGroup(
                                    name: series.p,
                                    series: khPublisherRows(
                                        store.series.filter { !$0.dup }
                                            .map { khLiteOfRow($0, covers: store.covers) },
                                        format: .comics)
                                        .first { $0.name == series.p }?.series ?? []))
                            } label: {
                                Text(series.p)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                            .buttonStyle(.plain)
                            Text("·")
                                .foregroundStyle(.white.opacity(0.5))
                        }
                        Text(series.map { khCountText(KHSeriesLite(d: $0.d, n: $0.n, p: $0.p, c: $0.c, k: $0.k, v: $0.v, lg: $0.lg, f: $0.f, m: $0.m, one: $0.one, ni: $0.ni, nb: $0.nb, dup: $0.dup, deep: $0.deep, hasCover: true)) } ?? "")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.7))
                        if isOneShot {
                            Text("One-Shot")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.2), in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                    if let pitch, !pitch.years.isEmpty {
                        Text(pitch.years)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    if let books, !books.isEmpty {
                        Text(progress.allDone
                             ? "All \(progress.total) finished"
                             : "\(progress.finished) of \(progress.total) finished")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(progress.allDone ? .green : .white.opacity(0.85))
                    }
                    if let pitch, !pitch.cr.isEmpty {
                        // Item I: the credits line links its
                        // creator names (KHCredText), like
                        // the event page — it rendered as
                        // plain text here.
                        KHCredText(text: pitch.cr, names: creatorNames)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer(minLength: 0)
            }
            if let pitch {
                if !pitch.head.isEmpty {
                    Text(pitch.head)
                        .font(.headline)
                        .foregroundStyle(.white)
                }
                if !pitch.hook.isEmpty {
                    // Item I: creator names inside the
                    // description link too (the header copy
                    // was plain text; only the old Details
                    // panel's copy linked).
                    KHCredText(text: pitch.hook, names: creatorNames)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
            } else if let iss = store.iss {
                // Item H #10: the pitch-less fallback
                // description (the web's seriesDesc) — an
                // issue blurb from this series. Pitch-less
                // series showed no description at all.
                let desc = khSeriesDesc(iss: iss, dir: dir, firstPath: series?.f)
                if !desc.isEmpty {
                    Text(desc)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var actions: some View {
        HStack(alignment: .center, spacing: 10) {
            Button {
                if let target = cur?.p ?? books?.first?.path {
                    khOpenIssue(target, router: router) { dismiss() }
                }
            } label: {
                // Draw the white pill explicitly so its appearance
                // stays readable before the books finish loading.
                Text(cur.map { khCurLabel($0) } ?? "Start Reading")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                    .background(Color.white, in: Capsule())
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if height > 0 && abs(seriesReadHeight - height) > 0.1 {
                            seriesReadHeight = height
                        }
                    }
            }
            .buttonStyle(.plain)
            .disabled(books?.isEmpty ?? true)

            Button {
                store.toggleSaved(dir: dir)
            } label: {
                KHFAIcon(def: isSaved ? KHFA.check : KHFA.plus, height: 15)
                    .modifier(KHSeriesActionRing(size: seriesReadHeight))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isSaved ? "Remove from My List" : "Add to My List")
            .accessibilityValue(isSaved ? "On My List" : "")

            if let curPath = cur?.p {
                Button {
                    if !OfflineComicStore.shared.has(curPath) {
                        dlStartedFor = curPath
                        if let b = (books ?? []).first(where: { $0.path == curPath }) {
                            BackgroundDownloadManager.shared.start(
                                BackgroundDownloadManager.Request(
                                    path: curPath, title: b.t,
                                    series: series?.n ?? pitch?.name ?? "",
                                    seriesDir: dir, issueNum: khIssLabel(curPath),
                                    coverUrl: store.cardCoverURL(k: b.k, v: b.v) ?? "",
                                    smart: false,
                                    pages: store.issMeta(forPath: curPath)?.pg))
                        }
                    }
                } label: {
                    // Items 12 + 18: the web's download glyph
                    // is fa-arrow-down — a plain down arrow,
                    // no circle around it. Item H #13: the
                    // check means DOWNLOADED — it used to
                    // appear the moment the download STARTED
                    // (dlStartedFor), claiming a state that
                    // hadn't happened; in flight shows a
                    // spinner instead.
                    Group {
                        if OfflineComicStore.shared.has(curPath) {
                            KHFAIcon(def: KHFA.check, height: 16)
                        } else if dlStartedFor == curPath {
                            ProgressView()
                                .tint(.white)
                        } else {
                            KHFAIcon(def: KHFA.arrowDown, height: 16)
                        }
                    }
                    .modifier(KHSeriesActionRing(
                        size: seriesReadHeight,
                        done: OfflineComicStore.shared.has(curPath)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(OfflineComicStore.shared.has(curPath) ? "Downloaded" : "Download")
            }
            if isOngoing {
                Button {
                    store.toggleWatch(kind: "s", name: dir)
                } label: {
                    KHFAIcon(def: KHFA.bell, height: 15)
                        .modifier(KHSeriesActionRing(
                            size: seriesReadHeight,
                            done: store.wfHas(kind: "s", name: dir)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.wfHas(kind: "s", name: dir)
                                    ? "Stop notifying me about new issues"
                                    : "Notify me about new issues")
            }
        }
        .padding(.horizontal, 16)
    }

    private var seriesMenu: some View {
        Menu {
            // Item I: Details moved out of the body
            // into this menu — it presents the same
            // information as a sheet.
            Button {
                showDetails = true
            } label: { Label("Details", systemImage: "info.circle") }
            KHRateMenuItems(ratingKey: ratingKey)
            Button {
                Task { await store.setReads(paths: (books ?? []).map { $0.path }, read: true) }
            } label: { Label("Mark All as Read", systemImage: "checkmark.circle") }
            Button(role: .destructive) {
                // Item H #15: the web confirms before
                // Mark All Unread (it wipes the series'
                // progress); native fired immediately.
                confirmMarkAllUnread = true
            } label: { Label("Mark All as Unread", systemImage: "arrow.uturn.backward.circle") }
        } label: {
            KHFAIcon(def: KHFA.ellipsisVertical, height: 20)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(.white.opacity(0.9))
        .accessibilityLabel("More Actions")
    }

/// Matches the web's .kc-ring. The diameter follows the Read button.
private struct KHSeriesActionRing: ViewModifier {
    let size: CGFloat
    var done: Bool = false

    private var color: Color {
        done ? Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255) : .white
    }

    func body(content: Content) -> some View {
        content
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(done ? color.opacity(0.1) : Color.black.opacity(0.18), in: Circle())
            .overlay {
                Circle().strokeBorder(done ? color : Color.white.opacity(0.72), lineWidth: 1.5)
            }
            .contentShape(Circle())
            .fixedSize()
    }
}

/// Item I: the series Details sheet — the old inline
/// Details expander's content (description, Publisher,
/// Issues, Credits), presented from the ⋮ menu. Item I
/// changes vs the old panel: the Publisher row LINKS to
/// the publisher page, a Release row (month + year of the
/// first issue) is added, and the "Sources: 1" line is
/// GONE (Noah: it means nothing in the UI).
struct KHSeriesDetailsSheet: View {
    let title: String
    let hook: String
    let fallbackDesc: String
    let credits: String
    let creatorNames: [String]
    let publisher: String?
    let publisherGroup: KHPublisherGroup?
    let issuesText: String?
    /// Item N format: the release label + its start
    /// year; the label LINKS to that year in Explore.
    let release: (label: String, year: Int)?
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        NavigationStack {
            List {
                if !hook.isEmpty || !fallbackDesc.isEmpty {
                    Section {
                        KHCredText(text: hook.isEmpty ? fallbackDesc : hook,
                                   names: creatorNames)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                if let publisher {
                    Section {
                        if let publisherGroup {
                            NavigationLink {
                                PublisherSeriesView(group: publisherGroup)
                            } label: {
                                detailRow("Publisher", publisher)
                            }
                        } else {
                            detailRow("Publisher", publisher)
                        }
                        if let issuesText {
                            detailRow("Issues", issuesText)
                        }
                        if let release {
                            HStack(alignment: .top, spacing: 8) {
                                Text("Released")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .frame(width: 76, alignment: .leading)
                                // Build 99, Items 3 + 11: only
                                // the year digits link, white +
                                // underlined like the web's —
                                // the rest of the label is a
                                // plain detail value.
                                let parts = khReleaseLinkParts(label: release.label, year: release.year)
                                HStack(spacing: 0) {
                                    if !parts.prefix.isEmpty {
                                        Text(parts.prefix)
                                            .font(.subheadline)
                                            .foregroundStyle(.white.opacity(0.9))
                                    }
                                    if !parts.link.isEmpty {
                                        Button {
                                            dismiss()
                                            router.openExploreYear(release.year)
                                        } label: {
                                            Text(parts.link)
                                                .font(.subheadline.weight(.semibold))
                                                .underline()
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundStyle(.white)
                                    }
                                    if !parts.suffix.isEmpty {
                                        Text(parts.suffix)
                                            .font(.subheadline)
                                            .foregroundStyle(.white.opacity(0.9))
                                    }
                                }
                            }
                        }
                    }
                }
                if !credits.isEmpty {
                    Section {
                        HStack(alignment: .top, spacing: 8) {
                            Text("Credits")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.55))
                                .frame(width: 76, alignment: .leading)
                            KHCredText(text: khCreditText(credits), names: creatorNames)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 76, alignment: .leading)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
        }
    }
}

    /// The books controls (the web sheet's .bord row + the
    /// Hide Read checkbox): order toggle with the web's state
    /// label, and the persisted Hide Read switch.
    private var controlsRow: some View {
        HStack(spacing: 14) {
            Button {
                setBord(old: !bordOld)
            } label: {
                Label(bordOld ? "Oldest First" : "Newest First",
                      systemImage: "arrow.up.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.9))
            .accessibilityLabel(bordOld ? "Show Newest First" : "Show Oldest First")
            Spacer()
            Toggle("Hide Read", isOn: $hideRead)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize()
                .tint(.white)
        }
        .padding(.horizontal, 16)
    }

    private var issueList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Issues")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Spacer()
                if let books, books.count > 1 {
                    Button {
                        flowStart = 0
                    } label: {
                        Label("Cover Flow", systemImage: "rectangle.stack")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
            .padding(.horizontal, 16)
            if books == nil {
                ProgressView().tint(.white.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else if loadFailed {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Couldn't load this series. Check your connection and try again.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                    Button("Retry") {
                        books = nil
                        loadFailed = false
                        loadToken += 1
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
                .padding(.horizontal, 16)
            } else if displayBooks.isEmpty {
                Text(hideRead && !(books ?? []).isEmpty
                     ? (fmt == "books" ? "All Books Read" : "All Issues Read")
                     : "No issues in this view.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 16)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(displayBooks, id: \.path) { book in
                        // CB-194: +, download and info buttons on each row; a row
                        // tap opens the reader instead of the separate issue page.
                        KHIssueRowBlock(book: book, dir: dir,
                                        seriesName: series?.n ?? pitch?.name ?? "",
                                        expandedPath: $expandedIssuePath,
                                        onOpen: { path in
                                            khOpenIssue(path, router: router) { dismiss() }
                                        },
                                        onCover: { b in coverViewerBook = b })
                    }
                }
            }
        }
    }

    private func issueRow(_ book: KHBookRow) -> some View {
        let state = store.readsBooks[book.path]
        let lgy = khLgyTag(book.path)
        let label = khBookLabel(book.path, siblings: (books ?? []).map { $0.path },
                                iss: store.iss ?? [:])
        return HStack(spacing: 12) {
            KHRemoteImage(urlString: store.cardCoverURL(k: book.k, v: book.v))
                .frame(width: 48, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(book.t)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if !lgy.isEmpty {
                        Text(lgy)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                if !label.isEmpty {
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                let sub = [store.issMeta(forPath: book.path)?.date, khBookStateText(state)]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty {
                    Text(sub)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                if let state, !state.done, state.page > 1, state.pages > 0 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(0.22))
                            Rectangle().fill(Color.white)
                                .frame(width: geo.size.width * CGFloat(state.page) / CGFloat(state.pages))
                        }
                    }
                    .frame(height: 3)
                }
            }
            Spacer()
            if OfflineComicStore.shared.has(book.path) {
                KHFAIcon(def: KHFA.arrowDown, height: 13)
                    .foregroundStyle(.white.opacity(0.55))
            }
            if state?.done == true {
                KHFAIcon(def: KHFA.check, height: 13)
                    .foregroundStyle(.green)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// Identifiable wrapper for presenting the cover flow at a
/// chosen start index.
struct KHFlowRequest: Identifiable {
    let start: Int
    var id: Int { start }
}

// MARK: - Issue page

struct NativeIssueView: View {
    let book: KHBookRow
    let dir: String
    let seriesName: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.dismiss) private var dismiss
    /// The series' sibling books — the Details panel's
    /// Collects computation needs them (loaded in its task);
    /// they are NOT a Cover Flow state anymore (the cover
    /// tap opens the reader now, Item H #15).
    @State private var flowBooks: [KHBookRow]? = nil

    private var meta: KHIssueMeta? { store.issMeta(forPath: book.path) }
    @State private var bookInfo: (pages: Int, size: Int64)? = nil

    private var creatorNames: [String] {
        var names = Set(store.kdCreators.map { $0.name })
        for n in store.variantArtists.keys { names.insert(n) }
        let credits: [String: KHIssueCredits] = (store.iss ?? [:]).mapValues {
            KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover)
        }
        for n in khCreatorIndex(issues: credits, validDirs: Set(store.byDir.keys)).keys {
            names.insert(n)
        }
        return Array(names)
    }
    private var state: KHReadState? { store.readsBooks[book.path] }
    private var downloaded: Bool { OfflineComicStore.shared.has(book.path) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 16) {
                    KHRemoteImage(urlString: store.coverCardURL(path: book.path)
                        ?? store.cardCoverURL(k: book.k, v: book.v))
                        .frame(width: 150, height: 225)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            // Item H #15: the web's issue
                            // cover tap opens the READER
                            // (renderHeaderForIssue) — native
                            // opened Cover Flow. The flow stays
                            // on the series page's own button.
                            khOpenIssue(book.path, router: router) { dismiss() }
                        }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(book.t)
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                        if !seriesName.isEmpty {
                            Text(seriesName)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        if let date = meta?.date, !date.isEmpty {
                            Text(date)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        let st = khBookStateText(state)
                        if !st.isEmpty {
                            Text(st)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(state?.done == true ? .green : .white.opacity(0.85))
                        }
                    }
                    Spacer(minLength: 0)
                }
                credits
                if !alsoCollects.isEmpty {
                    Text(alsoCollects)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                }
                issueDetails
                Button {
                    khOpenIssue(book.path, router: router) { dismiss() }
                } label: {
                    // Item H #15: the web's labels — "Read
                    // Issue" when unstarted, "Continue Reading"
                    // only once past page 1, "Read Again" when
                    // finished. Native said "Read" and showed
                    // Continue for any started state.
                    Text(state?.done == true ? "Read Again"
                         : (state?.page ?? 0) > 1 ? "Continue Reading" : "Read Issue")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
                HStack(spacing: 10) {
                    Button {
                        Task { await store.setReads(paths: [book.path], read: state?.done != true) }
                    } label: {
                        Label(state?.done == true ? "Mark as Unread" : "Mark as Read",
                              systemImage: state?.done == true ? "arrow.uturn.backward.circle" : "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    Spacer()
                    downloadButton
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .navigationTitle(khIssueLabel(title: book.t, seriesName: seriesName))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let w = meta?.w, !w.isEmpty {
                creditLine("Written by", w)
            }
            if let a = meta?.a, !a.isEmpty {
                creditLine("Art by", a)
            }
            if let c = meta?.cover, !c.isEmpty {
                creditLine("Cover by", c)
            }
        }
    }

    private func creditLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 76, alignment: .leading)
            KHCredText(text: value, names: creatorNames, role: khCreatorRoleLabel(label))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
        }
    }

    /// bookAlsoCollects over the series' books (needs the
    /// sibling list; loaded with the page's cover-flow fetch
    /// when the book is a collected Book).
    private var alsoCollects: String {
        guard khIsBookFile(book.path) else { return "" }
        let sibs = (flowBooks ?? []).map { $0.path }
        if sibs.isEmpty { return "" }
        return khBookAlsoCollects(book.path, siblings: sibs, iss: store.iss ?? [:])
    }

    /// The issue Details panel (fillIssueDetailsPanel): the
    /// blurb (or "No Description Available"), then Format /
    /// Collects for books, Year, Released, Publisher, Writer,
    /// Artist, Cover Artist (only when it differs), Pages and
    /// File Size from /api/book-info.
    private var issueDetails: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                if let b = meta?.blurb, !b.isEmpty {
                    Text(b)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                } else {
                    Text("No Description Available")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.55))
                }
                if khIsBookFile(book.path) {
                    detailLine("Format", "Book")
                    let sibs = (flowBooks ?? []).map { $0.path }
                    if !sibs.isEmpty {
                        let sp = khBookCollects(book.path, siblings: sibs, iss: store.iss ?? [:])
                        let mainOnly = khBookAlsoCollects(book.path, siblings: sibs,
                                                          iss: store.iss ?? [:]).isEmpty
                            ? sp.full : sp.main.joined(separator: ", ")
                        if !mainOnly.isEmpty {
                            detailLine("Collects", "Issues " + mainOnly)
                        }
                    }
                }
                if let yr = issueYear { detailLine("Year", yr) }
                if let d = meta?.date, !d.isEmpty { detailLine("Released", khFmtMonth(d)) }
                if let pub = store.byDir[dir]?.p, !pub.isEmpty { detailLine("Publisher", pub) }
                if let w = meta?.w, !w.isEmpty { detailLine("Writer", w, link: true) }
                if let a = meta?.a, !a.isEmpty { detailLine("Artist", a, link: true) }
                if let c = meta?.cover, !c.isEmpty, c != meta?.a { detailLine("Cover Artist", c, link: true) }
                if let pages = bookInfo?.pages ?? meta?.pg, pages > 0 {
                    detailLine("Pages", "\(pages)")
                }
                if let size = bookInfo?.size, size > 0 {
                    detailLine("File Size", khFormatBytes(size))
                }
            }
            .padding(.top, 10)
        } label: {
            Text("Details")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
        }
        .tint(.white.opacity(0.7))
        .task {
            if bookInfo == nil {
                bookInfo = await store.fetchBookInfo(path: book.path)
            }
            if flowBooks == nil {
                flowBooks = await store.loadBooks(dir: dir)
            }
        }
    }

    private var issueYear: String? {
        if let m = khRegexFirst(#"\((\d{4})\)"#, in: book.t) { return m }
        if let m = khRegexFirst(#"\((\d{4})"#, in: dir) { return m }
        return nil
    }

    private func detailLine(_ label: String, _ value: String, link: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 76, alignment: .leading)
            if link {
                KHCredText(text: value, names: creatorNames, role: khCreatorRoleLabel(label))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
            } else {
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
    }

    private var downloadButton: some View {
        Group {
            if downloaded {
                Button(role: .destructive) {
                    BackgroundDownloadManager.shared.delete(path: book.path)
                } label: {
                    Label("Downloaded", systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(.red)
            } else {
                Button {
                    BackgroundDownloadManager.shared.start(
                        BackgroundDownloadManager.Request(
                            path: book.path, title: book.t, series: seriesName,
                            seriesDir: dir, issueNum: khIssueLabel(title: book.t, seriesName: seriesName),
                            coverUrl: store.cardCoverURL(k: book.k, v: book.v) ?? "",
                            smart: false, pages: nil))
                } label: {
                    HStack(spacing: 6) {
                        KHFAIcon(def: KHFA.arrowDown, height: 13)
                        Text("Download").font(.subheadline.weight(.semibold))
                    }
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
        }
    }
}

// MARK: - Credit text with creator links (credLinks)

/// Renders a credit line with known creator names as links
/// into the native creator page (the web's credLinks /
/// creatorLinks rendering).
struct KHCredText: View {
    let text: String
    let names: [String]
    /// Known role of this credit line, when the label is outside the text.
    var role: String? = nil
    /// Expanded issue info: a faint underline instead of a solid one.
    var subtleUnderline: Bool = false
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        let segs = khCredSegments(text, names: names)
        // Build 99, Item 2: the credit line must WRAP. As a
        // plain HStack of segments it could never wrap —
        // its ideal width defeated the hero's proposal and
        // every hero text then laid out at that width and
        // clipped (Noah's Dec 30 screenshot). The flow
        // layout wraps segment-by-segment inside whatever
        // width the parent offers; when every segment is
        // plain text the line is one Text, so it wraps
        // word-by-word like the web's.
        if segs.allSatisfy({ $0.name == nil }) {
            Text(text)
        } else {
            KHFlowLayout(spacing: 0) {
                ForEach(Array(segs.enumerated()), id: \.offset) { _, seg in
                    if let name = seg.name {
                        Button {
                            let section = role ?? khCreatorRole(before: seg.text, in: text)
                            if !router.presentNativeCreator(name, section: section) {
                                router.openFromNativeExplore(["kind": "creatorAny", "name": name]) { _ in }
                            }
                        } label: {
                            if subtleUnderline {
                                Text(seg.text)
                                    .underline(true, color: Color.white.opacity(0.38))
                            } else {
                                Text(seg.text)
                                    .underline()
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                    } else {
                        Text(seg.text)
                    }
                }
            }
        }
    }
}

/// The hero credits are one flowing paragraph: labels stay
/// inline with their names. Two lines when collapsed; tapping
/// the box expands or collapses it. Creator and year links keep
/// their own actions and open the existing destinations.
struct KHHeroCreditText: View {
    let segments: [KHCredSegment]
    var alwaysExpanded: Bool = false
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.font) private var envFont
    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0

    private var canExpand: Bool { !alwaysExpanded && fullHeight > collapsedHeight + 1 }

    private var content: AttributedString {
        var result = AttributedString()
        let base = envFont ?? .caption
        for (index, seg) in segments.enumerated() {
            var text = seg.text
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
            if result.characters.isEmpty {
                text = String(text.drop(while: { $0.isWhitespace }))
            }
            if text.isEmpty { continue }
            var part = AttributedString(text)
            part.font = seg.smallCaps ? base.smallCaps() : base
            if seg.name != nil || seg.yearLink != nil {
                part.link = URL(string: "khhero-credit://open/\(index)")
                part.foregroundColor = .white
                part.underlineStyle = Text.LineStyle.single
            }
            result.append(part)
        }
        return result
    }

    private func toggle() {
        guard canExpand else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            expanded.toggle()
        }
    }

    private func open(_ url: URL) -> OpenURLAction.Result {
        guard url.scheme == "khhero-credit",
              let index = Int(url.lastPathComponent),
              segments.indices.contains(index) else { return .discarded }
        let seg = segments[index]
        if let name = seg.name {
            let before = segments.prefix(index).map(\.text).joined()
            let section = khCreatorRole(before: "", in: before + " ")
            if !router.presentNativeCreator(name, section: section) {
                router.openFromNativeExplore(["kind": "creatorAny", "name": name]) { _ in }
            }
        } else if let year = seg.yearLink {
            router.openExploreYear(year)
        }
        return .handled
    }

    var body: some View {
        let text = content
        HStack(alignment: .top, spacing: 6) {
            Text(text)
                .lineLimit((alwaysExpanded || expanded) ? nil : 2)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tint(.white)
                .environment(\.openURL, OpenURLAction { open($0) })
                .accessibilityIdentifier("hero-credits-text")
                .background(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        Text(text)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newHeight in
                                if abs(newHeight - fullHeight) > 0.5 {
                                    fullHeight = newHeight
                                }
                            }
                        Text(text)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { newHeight in
                                if abs(newHeight - collapsedHeight) > 0.5 {
                                    collapsedHeight = newHeight
                                }
                            }
                    }
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            if canExpand {
                Button(action: toggle) {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 20, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Collapse credits" : "Expand credits")
                .accessibilityIdentifier("hero-credits-toggle")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.16),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture { toggle() }
        .accessibilityAction(named: Text(expanded ? "Collapse credits" : "Expand credits")) {
            toggle()
        }
    }
}

// MARK: - Issue long-press menu (home.js issMore / openCardMenu)

/// The per-issue menu: Read, Download / Cancel / Remove
/// (by download state), Issue Details, Mark as Read/Unread,
/// Save to My List (the bk: entry), and the rating row.
struct KHIssueMenuItems: View {
    let book: KHBookRow
    let dir: String
    let seriesName: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.dismiss) private var dismiss

    private var downloaded: Bool { OfflineComicStore.shared.has(book.path) }
    private var state: KHReadState? { store.readsBooks[book.path] }
    private var downloadAction: KHIssueMenuDownload {
        let live = BackgroundDownloadManager.shared.liveStates()[book.path]
        return khIssueMenuDownload(downloaded: downloaded, liveState: live?.state, pct: live?.pct ?? 0)
    }

    var body: some View {
        Button {
            khOpenIssue(book.path, router: router) { dismiss() }
        } label: {
            Label("Read", systemImage: "book")
        }
        if downloaded {
            Button(role: .destructive) {
                BackgroundDownloadManager.shared.delete(path: book.path)
            } label: {
                Label("Remove Download", systemImage: "trash")
            }
        } else if case .cancel(let pct) = downloadAction {
            // The web's issue menu while a download is in flight
            // (openIssueMenuFor): "Cancel Download (N%)".
            Button {
                BackgroundDownloadManager.shared.cancel(path: book.path)
            } label: {
                Label(KHIssueMenuDownload.cancel(pct: pct).label, systemImage: "xmark")
            }
        } else {
            Button {
                BackgroundDownloadManager.shared.start(
                    BackgroundDownloadManager.Request(
                        path: book.path, title: book.t, series: seriesName,
                        seriesDir: dir,
                        issueNum: khIssueLabel(title: book.t, seriesName: seriesName),
                        coverUrl: store.cardCoverURL(k: book.k, v: book.v) ?? "",
                        smart: false, pages: store.issMeta(forPath: book.path)?.pg))
            } label: {
                HStack(spacing: 6) {
                    KHFAIcon(def: KHFA.arrowDown, height: 13)
                    Text("Download")
                }
            }
        }
        Button {
            Task { await store.setReads(paths: [book.path], read: state?.done != true) }
        } label: {
            Label(state?.done == true ? "Mark as Unread" : "Mark as Read",
                  systemImage: state?.done == true
                    ? "arrow.uturn.backward.circle" : "checkmark.circle")
        }
        Button {
            store.toggleSavedBook(path: book.path)
        } label: {
            Label(store.savedList.contains("bk:" + book.path)
                  ? "Remove from My List" : "Save to My List",
                  systemImage: store.savedList.contains("bk:" + book.path)
                    ? "bookmark.fill" : "bookmark")
        }
        KHRateMenuItems(ratingKey: khRkIssue(book.path))
    }
}

/// Opening a book from a Reading Order page: rememberOrder
/// records the group's books so the reader's Up Next follows
/// the order.
func khOpenIssueFromOrder(_ path: String, groupName: String,
                          paths: [String], router: AppRouter) {
    khSaveReadingOrder(name: groupName, paths: paths)
    if router.presentNativeIssue(path) { return }
    router.openFromNativeHome(["kind": "issue", "path": path]) { _ in }
}


/// Maps a credit label to the creator-page section it should open.
func khCreatorRoleLabel(_ label: String) -> String? {
    let l = label.lowercased()
    if l.contains("cover") { return "covers" }
    if l.contains("writ") { return "writer" }
    if l.contains("art") || l.contains("drawn") { return "artist" }
    return nil
}

/// Role implied by the credit wording immediately before a name.
func khCreatorRole(before name: String, in text: String) -> String? {
    let low = text.lowercased()
    let needle = name.lowercased()
    let idx = needle.isEmpty ? low.endIndex : (low.range(of: needle)?.lowerBound ?? low.endIndex)
    let prefix = String(low[..<idx])
    let markers: [(String, String)] = [
        ("cover artist", "covers"), ("cover by", "covers"), ("covers by", "covers"),
        ("written by", "writer"), ("writer", "writer"),
        ("art by", "artist"), ("drawn by", "artist"), ("artist", "artist"),
    ]
    var best: (Int, String)? = nil
    for (m, role) in markers {
        if let r = prefix.range(of: m, options: .backwards) {
            let pos = prefix.distance(from: prefix.startIndex, to: r.lowerBound)
            if best == nil || pos > best!.0 { best = (pos, role) }
        }
    }
    return best?.1
}
