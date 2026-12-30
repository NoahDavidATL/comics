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
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") {
                        router.dismissSearch()
                    }
                }
            }
            // The reader rule applies here too: while the result
            // layer is on /read, the scene's toolbar hides and the
            // reader gets the full screen (its own header holds
            // its exit).
            .toolbar(router.searchOnReader ? .hidden : .visible, for: .navigationBar)
        }
        .onAppear {
            // Belt and braces with presentSearch's reset: however
            // the scene came up, it opens on the form.
            router.setSearchWebVisible(false)
            router.registerSearchRootShower {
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
        // Local files (a download's Spotlight thumbnail) read
        // straight from disk — URLSession does not fetch file://.
        if urlString.hasPrefix("file://"), let url = URL(string: urlString) {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var img: UIImage? = nil
                if let data = try? Data(contentsOf: url), let ui = UIImage(data: data) {
                    img = ui
                    self?.cache.setObject(ui, forKey: key)
                }
                DispatchQueue.main.async { completion(img) }
            }
            return
        }
        guard let req = NativeSearchStore.shared.imageRequest(urlString) else {
            completion(nil)
            return
        }
        attempt(req, key: key, triesLeft: 2, completion: completion)
    }

    /// One cover fetch, with bounded retries on failure
    /// (Item F/G, Dec 30): /api/cover rides the same backend
    /// that intermittently 500s under D1 overload, and the old
    /// single attempt left a tile blank for the life of the
    /// view even when the backend recovered seconds later.
    /// Failures are never cached, so a later appearance also
    /// retries from scratch.
    private func attempt(_ req: URLRequest, key: NSString, triesLeft: Int,
                         completion: @escaping (UIImage?) -> Void) {
        NativeSearchStore.shared.imageSession.dataTask(with: req) { [weak self] data, resp, _ in
            let ok = (resp as? HTTPURLResponse).map { $0.statusCode == 200 } ?? false
            if ok, let data, let ui = UIImage(data: data) {
                self?.cache.setObject(ui, forKey: key)
                DispatchQueue.main.async { completion(ui) }
                return
            }
            if triesLeft > 0 {
                let delay = triesLeft == 2 ? 1.5 : 4.0
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
                    self?.attempt(req, key: key, triesLeft: triesLeft - 1, completion: completion)
                }
            } else {
                DispatchQueue.main.async { completion(nil) }
            }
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
            recompute()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                fieldFocused = true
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
        .padding(.top, 10)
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
