import SwiftUI

// MARK: - Native Explore + events + creators (Phase 5, Dec 30 2026)
//
// The Explore tab's root is the native browse surface; the tab's
// retained web view stays underneath as the result layer (the
// Home/Library pattern). Browse covers the web Explore's pools:
// events (r10-events.json, 281), characters and creators and
// events-by-name (the KD pairs), and locations (r9). Event pages
// list every part with its in-library state — resolved with the
// search engine's evPartPath, the web's own part matching — and
// its read progress. Creator pages gather the series their
// issues credit them on, their pitches, and (for cover artists)
// their variant covers from variant-artists.json.
//
// Remaining, flagged in the phase report: the Dec 29
// connecting-covers SETS (CX_SETS groupings in Todd Nauck's
// format) live only in home.js's source; the artist page ships
// the per-artist variant covers tonight, not the curated sets.

struct ExploreTabRootView: View {
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        ZStack {
            Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255)
                .ignoresSafeArea()
            ComicsWebView(tab: .explore)
                .ignoresSafeArea()
            if !router.exploreWebVisible {
                NativeExploreView()
                    .transition(.opacity)
            }
        }
        .onAppear {
            router.registerExploreRootShower {
                AppRouter.shared.setExploreWebVisible(false)
            }
            NativeSearchStore.shared.start()
        }
    }
}

private let khBG = Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255)

struct NativeExploreView: View {
    @ObservedObject private var store = NativeSearchStore.shared

    var body: some View {
        List {
            Section {
                NavigationLink {
                    EventsListView()
                } label: {
                    browseRow("Events", detail: "\(store.events.count) reading orders and events",
                              systemImage: "sparkles")
                }
                NavigationLink {
                    NamedShelfListView(title: "Characters", entries: store.kdChars)
                } label: {
                    browseRow("Characters", detail: "\(store.kdChars.count) character shelves",
                              systemImage: "person.2")
                }
                NavigationLink {
                    CreatorsListView()
                } label: {
                    browseRow("Creators", detail: "\(store.kdCreators.count) writers and artists",
                              systemImage: "pencil.and.outline")
                }
                NavigationLink {
                    NamedShelfListView(title: "Topics", entries: store.kdEvents)
                } label: {
                    browseRow("Topics", detail: "\(store.kdEvents.count) topics and themes",
                              systemImage: "tag")
                }
                NavigationLink {
                    LocationsListView()
                } label: {
                    browseRow("Locations", detail: "\(store.r9Locations.count) places",
                              systemImage: "mappin.and.ellipse")
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(khBG)
        .navigationTitle("Explore")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func browseRow(_ title: String, detail: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Events

private struct EventsListView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @State private var counts: [String: KHEventProgress] = [:]
    @State private var query = ""

    private var shown: [KHEvent] {
        if query.isEmpty { return store.events }
        let q = query.lowercased()
        return store.events.filter { $0.n.lowercased().contains(q) }
    }

    var body: some View {
        List {
            ForEach(shown, id: \.id) { event in
                NavigationLink {
                    NativeEventView(id: event.id)
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.n)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text(event.pub + " · " + event.y.map { String($0) }.joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        Spacer()
                        if let p = counts[event.id] {
                            Text("\(p.owned)/\(p.total) in library")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                        } else {
                            Text("\(event.o.count) parts")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(khBG)
        .navigationTitle("Events")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search events")
        .task {
            if counts.isEmpty {
                let engine = KHSearchEngine(store: store)
                var out: [String: KHEventProgress] = [:]
                for event in store.events {
                    out[event.id] = khEventProgress(
                        resolved: event.o.map { engine.evPartPath($0) },
                        reads: store.readsBooks)
                }
                counts = out
            }
        }
    }
}

struct NativeEventRootView: View {
    let id: String
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            NativeEventView(id: id)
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

struct NativeEventView: View {
    let id: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var resolved: [String?]? = nil

    private var event: KHEvent? { store.events.first { $0.id == id } }
    private var pitch: KHPitch? { store.pitchesFull.first { $0.evid == id } }
    private var progress: KHEventProgress? {
        resolved.map { khEventProgress(resolved: $0, reads: store.readsBooks) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                partsList
            }
            .padding(.bottom, 32)
        }
        .background(khBG)
        .navigationTitle(event?.n ?? "Event")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if resolved == nil, let event {
                let engine = KHSearchEngine(store: store)
                resolved = event.o.map { engine.evPartPath($0) }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let event {
                Text(event.pub + " event · " + event.y.map { String($0) }.joined(separator: ", "))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.65))
                if let progress {
                    Text("\(progress.owned) of \(progress.total) parts in your library"
                         + (progress.finished > 0 ? " · \(progress.finished) finished" : ""))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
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
                if !pitch.cr.isEmpty {
                    Text(pitch.cr)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var partsList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Parts")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            if resolved == nil {
                ProgressView().tint(.white.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else if let event {
                LazyVStack(spacing: 0) {
                    ForEach(Array(event.o.enumerated()), id: \.offset) { idx, part in
                        partRow(part, path: resolved![idx])
                        Divider().background(Color.white.opacity(0.12))
                            .padding(.leading, 16)
                    }
                }
            }
        }
    }

    private func partRow(_ part: KHEventPart, path: String?) -> some View {
        let done = path.map { store.readsBooks[$0]?.done == true } ?? false
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(part.label.isEmpty ? part.key : part.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(path == nil ? .white.opacity(0.45) : .white)
                HStack(spacing: 6) {
                    if part.kind == "c" {
                        Text("CORE")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.75))
                    } else if part.kind == "t" {
                        Text("TIE-IN")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    Text(path == nil ? "Not in your library" : (done ? "Finished" : "In your library"))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            Spacer()
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if path != nil {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture {
            if let path { _ = router.presentNativeIssue(path) }
        }
    }
}

// MARK: - Characters / topics shelves

private struct NamedShelfListView: View {
    let title: String
    let entries: [KHNamedRx]
    @State private var query = ""

    private var shown: [KHNamedRx] {
        if query.isEmpty { return entries }
        let q = query.lowercased()
        return entries.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        List {
            ForEach(shown, id: \.name) { entry in
                NavigationLink {
                    NativeShelfView(name: entry.name, rx: entry.rx)
                } label: {
                    Text(entry.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(khBG)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search \(title.lowercased())")
    }
}

struct NativeShelfRootView: View {
    let name: String
    let rx: String
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            NativeShelfView(name: name, rx: rx)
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

struct NativeShelfView: View {
    let name: String
    let rx: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var matching: [KHSeriesRow] {
        guard let re = try? NSRegularExpression(pattern: rx, options: [.caseInsensitive]) else {
            return []
        }
        return store.series.filter { s in
            re.firstMatch(in: s.n, range: NSRange(s.n.startIndex..., in: s.n)) != nil
        }
    }

    var body: some View {
        List {
            if let img = store.charImages[name] {
                Section {
                    KHRemoteImage(urlString: img)
                        .frame(height: 220)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(matching, id: \.d) { s in
                    Button {
                        if !router.presentNativeSeries(s.d) {
                            router.openFromNativeExplore(["kind": "series", "dir": s.d]) { _ in }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            KHRemoteImage(urlString: store.cardCoverURL(k: s.k, v: s.v))
                                .frame(width: 44, height: 66)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.n)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text(s.p + " · \(s.c) books")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("\(matching.count) series")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(khBG)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LocationsListView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        List {
            ForEach(store.r9Locations, id: \.id) { loc in
                Button {
                    if !router.presentNativeShelf(name: loc.n, rx: loc.rx) {
                        router.openFromNativeExplore(["kind": "loc", "name": loc.n]) { _ in }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc.n)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        if !loc.g.isEmpty {
                            Text(loc.g)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(khBG)
        .navigationTitle("Locations")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Creators

private struct CreatorsListView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @State private var query = ""

    private var shown: [(name: String, ids: [String])] {
        if query.isEmpty { return store.kdCreators }
        let q = query.lowercased()
        return store.kdCreators.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        List {
            ForEach(shown, id: \.name) { creator in
                NavigationLink {
                    NativeCreatorView(name: creator.name)
                } label: {
                    Text(creator.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(khBG)
        .navigationTitle("Creators")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search creators")
    }
}

struct NativeCreatorRootView: View {
    let name: String
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            NativeCreatorView(name: name)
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

struct NativeCreatorView: View {
    let name: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var creditedDirs: [String] {
        guard let iss = store.iss else { return [] }
        return khCreatorDirs(
            issues: iss.map { (path: $0.key, w: $0.value.w, a: $0.value.a, c: $0.value.cover) },
            name: name)
    }
    private var pitches: [KHPitch] {
        store.pitchesFull.filter { khCreditMatch($0.cr, name: name) }
    }
    private var variants: [KHVariantIssue] {
        store.variantArtists[name] ?? []
    }

    var body: some View {
        List {
            if !creditedDirs.isEmpty {
                Section {
                    ForEach(creditedDirs, id: \.self) { dir in
                        if let s = store.byDir[dir] {
                            Button {
                                if !router.presentNativeSeries(dir) {
                                    router.openFromNativeExplore(["kind": "series", "dir": dir]) { _ in }
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    KHRemoteImage(urlString: store.cardCoverURL(k: s.k, v: s.v))
                                        .frame(width: 44, height: 66)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(s.n)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                        Text(s.p + " · \(s.c) books")
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.6))
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Series")
                }
            }
            if !pitches.isEmpty {
                Section {
                    ForEach(pitches, id: \.id) { p in
                        Button {
                            if !router.presentNativeSeries(p.dir) {
                                router.openFromNativeExplore(["kind": "series", "dir": p.dir]) { _ in }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                if !p.head.isEmpty {
                                    Text(p.head)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.6))
                                        .lineLimit(1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Showcases")
                }
            }
            if !variants.isEmpty {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(Array(variants.enumerated()), id: \.offset) { _, v in
                            variantCell(v)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                } header: {
                    Text("Variant Covers")
                }
            }
            if creditedDirs.isEmpty && pitches.isEmpty && variants.isEmpty {
                Text("Nothing in your library credits \(name) yet.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(khBG)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func variantCell(_ v: KHVariantIssue) -> some View {
        let path = khLibraryPath(forVariantRel: v.relPath)
        let owned = store.iss?[path] != nil
        return Button {
            if owned { _ = router.presentNativeIssue(path) }
        } label: {
            VStack(spacing: 4) {
                KHRemoteImage(urlString: v.img)
                    .frame(width: 100, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Text((v.relPath as NSString).lastPathComponent
                    .replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive]))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
                    .frame(width: 100)
            }
        }
        .buttonStyle(.plain)
        .disabled(!owned)
        .opacity(owned ? 1 : 0.55)
    }
}
