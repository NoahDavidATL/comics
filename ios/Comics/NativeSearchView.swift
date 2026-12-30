import SwiftUI
import UIKit

// MARK: - Search tab root
//
// The Search tab's root is the native search screen; the tab's WKWebView
// sits underneath as a layer, shown when a result opens (the result
// pages themselves stay web — series / event / creator pages — opened
// through window.__khNativeOpen). Back chain: web canGoBack -> goBack;
// else pop back to this native root (wired in the search tab's web view
// controller + AppRouter.searchWebVisible).

struct SearchTabRootView: View {
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        ZStack {
            ComicsWebView(tab: .search)
            if !router.searchWebVisible {
                NativeSearchView {
                    router.setSearchWebVisible(true)
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            router.registerSearchRootShower {
                AppRouter.shared.setSearchWebVisible(false)
            }
            router.registerSearchReopener {
                AppRouter.shared.setSearchWebVisible(false)
            }
        }
    }
}

// MARK: - Cover image loading (small shared cache; covers are shared
// data, fetched with the store's session)

final class KHImageLoader {
    static let shared = KHImageLoader()
    private let cache = NSCache<NSString, UIImage>()

    func load(_ urlString: String, completion: @escaping (UIImage?) -> Void) {
        let key = urlString as NSString
        if let hit = cache.object(forKey: key) {
            completion(hit)
            return
        }
        guard let req = NativeSearchStore.shared.imageRequest(urlString) else {
            completion(nil)
            return
        }
        NativeSearchStore.shared.imageSession.dataTask(with: req) { [weak self] data, _, _ in
            var img: UIImage? = nil
            if let data, let ui = UIImage(data: data) {
                img = ui
                self?.cache.setObject(ui, forKey: key)
            }
            DispatchQueue.main.async { completion(img) }
        }.resume()
    }
}

struct KHRemoteImage: View {
    let urlString: String?
    @State private var image: UIImage? = nil

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(Color.secondary.opacity(0.15))
            }
        }
        .onAppear { load() }
        .onChange(of: urlString) { _, _ in
            image = nil
            load()
        }
    }

    private func load() {
        guard let urlString, image == nil else { return }
        KHImageLoader.shared.load(urlString) { img in
            if let img { self.image = img }
        }
    }
}

// MARK: - The native search screen

struct NativeSearchView: View {
    /// Called when a result opens the web layer.
    var onOpenWeb: () -> Void

    @ObservedObject private var store = NativeSearchStore.shared
    @State private var engine: KHSearchEngine? = nil
    @State private var query = ""
    @State private var filters = KHSearchFilters()
    @State private var output = KHSearchOutput()
    @State private var publishers: [(name: String, count: Int)] = []
    @State private var debounceTask: Task<Void, Never>? = nil
    @FocusState private var fieldFocused: Bool

    private static let runQueue = DispatchQueue(label: "kh.nativeSearch.run")

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var showRecents: Bool {
        trimmedQuery.isEmpty && filters.isDefault
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            filterBar
            content
        }
        .background(Color(.systemBackground))
        .onAppear {
            store.start()
            if engine == nil { engine = KHSearchEngine(store: store) }
            refreshPublishers()
            recompute()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                fieldFocused = true
            }
        }
        .onChange(of: query) { _, _ in scheduleRun() }
        .onChange(of: filters) { _, _ in recompute() }
        .onChange(of: store.generation) { _, _ in
            refreshPublishers()
            scheduleRun(delay: 0.05)
        }
    }

    // MARK: Search field

    private var searchBar: some View {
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
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }

    // MARK: Filters (SF: type / publisher / has-#1)

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? Color.accentColor : Color(.secondarySystemBackground))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .cornerRadius(16)
        }
        .buttonStyle(.plain)
    }

    private var filterBar: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("All", selected: filters.type == "all") { filters.type = "all" }
                    chip("Comics", selected: filters.type == "comics") { filters.type = "comics" }
                    chip("Magazines", selected: filters.type == "mags") { filters.type = "mags" }
                    chip("Has #1", selected: filters.one) { filters.one.toggle() }
                }
                .padding(.horizontal, 12)
            }
            if filters.type != "mags" && !publishers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Any Publisher", selected: filters.pub.isEmpty) { filters.pub = "" }
                        ForEach(Array(publishers.enumerated()), id: \.offset) { _, p in
                            chip("\(p.name) · \(p.count)", selected: filters.pub == p.name) {
                                filters.pub = filters.pub == p.name ? "" : p.name
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if !store.coreLoaded {
            VStack(spacing: 12) {
                if store.loadFailed {
                    Text("Couldn't load the library.")
                        .foregroundStyle(.secondary)
                    Button("Retry") { store.retry() }
                } else {
                    ProgressView()
                    Text("Loading library…")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if showRecents {
            recentsView
        } else {
            resultsView
        }
    }

    private var recentsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if store.recents.isEmpty {
                    Text("Search series, issues, events, creators and more.")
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
    }

    private func rowView(_ row: KHSearchRow) -> some View {
        Button {
            openRow(row)
        } label: {
            HStack(spacing: 12) {
                coversView(row)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !row.subtitle.isEmpty {
                        Text(row.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let path = row.issuePath, OfflineComicStore.shared.has(path) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        let f = filters
        Self.runQueue.async {
            let out = engine.run(query: q, filters: f)
            DispatchQueue.main.async {
                if self.query == q && self.filters == f {
                    self.output = out
                }
            }
        }
    }

    private func refreshPublishers() {
        guard let engine else { return }
        let gen = store.generation
        Self.runQueue.async {
            let pubs = engine.topPublishers()
            DispatchQueue.main.async {
                if self.store.generation == gen || self.publishers.isEmpty {
                    self.publishers = pubs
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

    /// The hook lives in the Search tab's web view; if that page is
    /// still loading, __khNativeOpen is missing and the call answers
    /// false — retry briefly before giving up.
    private func attemptOpen(_ row: KHSearchRow, tries: Int) {
        AppRouter.shared.openFromNativeSearch(row.spec) { ok in
            if ok {
                self.onOpenWeb()
            } else if tries < 2 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    attemptOpen(row, tries: tries + 1)
                }
            }
        }
    }
}
