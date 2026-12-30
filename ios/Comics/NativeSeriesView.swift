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
                issueList
            }
            .padding(.bottom, 32)
        }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .navigationTitle(series?.n ?? pitch?.name ?? "Series")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: loadToken) {
            if books == nil {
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
                books = loaded ?? []
                loadFailed = loaded == nil || (loaded!.isEmpty && (series?.c ?? 0) > 0)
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
                KHRemoteImage(urlString: series.map { store.heroCoverURL($0) }
                    ?? store.cardCoverURL(k: series?.k ?? "", v: series?.v))
                    .frame(width: 132, height: 198)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 6) {
                    Text(series?.n ?? pitch?.name ?? "")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                    Text(series.map { "\($0.p) · \(khCountText(KHSeriesLite(d: $0.d, n: $0.n, p: $0.p, c: $0.c, k: $0.k, v: $0.v, lg: $0.lg, f: $0.f, m: $0.m, one: $0.one, ni: $0.ni, nb: $0.nb, dup: $0.dup, deep: $0.deep, hasCover: true)))" } ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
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
                        Text(pitch.cr)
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
                    Text(pitch.hook)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var actions: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    if let target = progress.nextUnreadPath ?? books?.first?.path {
                        khOpenIssue(target, router: router) { dismiss() }
                    }
                } label: {
                    Text(progress.finished > 0 && !progress.allDone ? "Continue Reading" : "Start Reading")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
                .disabled(books?.isEmpty ?? true)

                Button {
                    store.toggleSaved(dir: dir)
                } label: {
                    Label(isSaved ? "In My List" : "My List",
                          systemImage: isSaved ? "bookmark.fill" : "bookmark")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
            HStack(spacing: 10) {
                ratingButton(value: 2, label: "Love", icon: "heart.fill")
                ratingButton(value: 1, label: "Like", icon: "hand.thumbsup.fill")
                ratingButton(value: -1, label: "Dislike", icon: "hand.thumbsdown.fill")
                Spacer()
                Menu {
                    Button {
                        Task { await store.setReads(paths: (books ?? []).map { $0.path }, read: true) }
                    } label: { Label("Mark All as Read", systemImage: "checkmark.circle") }
                    Button(role: .destructive) {
                        Task { await store.setReads(paths: (books ?? []).map { $0.path }, read: false) }
                    } label: { Label("Mark All as Unread", systemImage: "arrow.uturn.backward.circle") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More Actions")
            }
        }
        .padding(.horizontal, 16)
    }

    private func ratingButton(value: Int, label: String, icon: String) -> some View {
        Button {
            Task { await store.setRating(key: ratingKey, value: rating == value ? 0 : value) }
        } label: {
            Label(label, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(rating == value ? Color.white : Color.white.opacity(0.14),
                            in: Capsule())
                .foregroundStyle(rating == value ? .black : .white)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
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
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(books ?? [], id: \.path) { book in
                        NavigationLink {
                            NativeIssueView(book: book, dir: dir,
                                            seriesName: series?.n ?? pitch?.name ?? "")
                        } label: {
                            issueRow(book)
                        }
                        .buttonStyle(.plain)
                        Divider().background(Color.white.opacity(0.12))
                            .padding(.leading, 76)
                    }
                }
            }
        }
    }

    private func issueRow(_ book: KHBookRow) -> some View {
        let state = store.readsBooks[book.path]
        return HStack(spacing: 12) {
            KHRemoteImage(urlString: store.cardCoverURL(k: book.k, v: book.v))
                .frame(width: 48, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                Text(book.t)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                let sub = [store.iss?[book.path]?.date, khBookStateText(state)]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty {
                    Text(sub)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            Spacer()
            if OfflineComicStore.shared.has(book.path) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(.white.opacity(0.55))
            }
            if state?.done == true {
                Image(systemName: "checkmark.circle.fill")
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
    @State private var flowBooks: [KHBookRow]? = nil
    @State private var showFlow = false

    private var meta: KHIssueMeta? { store.iss?[book.path] }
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
                            Task {
                                if flowBooks == nil {
                                    flowBooks = await store.loadBooks(dir: dir) ?? [book]
                                }
                                showFlow = true
                            }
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
                Button {
                    khOpenIssue(book.path, router: router) { dismiss() }
                } label: {
                    Text(state?.done == true ? "Read Again" : (state != nil ? "Continue Reading" : "Read"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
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
        .fullScreenCover(isPresented: $showFlow) {
            let list = flowBooks ?? [book]
            KHCoverFlowView(
                items: khSeriesCoverFlow(list).map {
                    KHCoverFlowItem(path: $0.path, title: $0.title)
                },
                startIndex: list.firstIndex { $0.path == book.path } ?? 0
            ) { item in
                showFlow = false
                if item.path != book.path {
                    khOpenIssue(item.path, router: router) { dismiss() }
                }
            }
        }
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
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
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
                    Label("Download", systemImage: "arrow.down.circle")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
        }
    }
}
