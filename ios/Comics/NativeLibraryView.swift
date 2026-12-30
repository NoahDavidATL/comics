import SwiftUI

// MARK: - Native Library (Phase 4, Dec 30 2026)
//
// The Library tab's root is the native Library; the tab's
// retained web view stays underneath as the result layer (the
// Home pattern). Sub-tabs mirror the web Library shipped Dec 29:
// A–Z first and default, Publishers with the All / Comics /
// Magazines toggle (default Comics), My List, Following,
// Downloads — same data and state as the web.

struct LibraryTabRootView: View {
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        ZStack {
            Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255)
                .ignoresSafeArea()
            ComicsWebView(tab: .library)
                .ignoresSafeArea()
            if !router.libraryWebVisible {
                NativeLibraryView()
                    .transition(.opacity)
            }
        }
        .onAppear {
            router.registerLibraryRootShower {
                AppRouter.shared.setLibraryWebVisible(false)
            }
            NativeSearchStore.shared.start()
        }
    }
}

private func khLiteOf(_ row: KHSeriesRow, store: NativeSearchStore) -> KHSeriesLite {
    khLiteOfRow(row, covers: store.covers)
}

enum KHLibraryTab: String, CaseIterable {
    case az = "A–Z"
    case publishers = "Publishers"
    case myList = "My List"
    case following = "Following"
    case downloads = "Downloads"
}

struct NativeLibraryView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var tab: KHLibraryTab = .az

    /// The web builds the tab strip conditionally: My List
    /// appears only when the saved list is non-empty.
    private var tabs: [KHLibraryTab] {
        KHLibraryTab.allCases.filter { $0 != .myList || !store.savedList.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Library Section", selection: $tab) {
                ForEach(tabs, id: \.self) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Group {
                switch tab {
                case .az: LibraryAZView()
                case .publishers: LibraryPublishersView()
                case .myList: LibraryMyListView()
                case .following: LibraryFollowingView()
                case .downloads: LibraryDownloadsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // The web Library's footer link. The Classic
            // Library itself stays a web surface (see the §3
            // note in the batch report): the link hands over
            // to this tab's web layer, whose Library page
            // carries the same link into Classic.
            Button {
                router.setLibraryWebVisible(true)
            } label: {
                Text("Go to Classic Library")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .onChange(of: store.savedList) { _, next in
            if next.isEmpty && tab == .myList { tab = .az }
        }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.inline)
        // The Home Screen Downloads Quick Action lands here.
        .onChange(of: router.downloadsShortcutToken) { _, _ in
            tab = .downloads
        }
        .onAppear {
            if router.downloadsShortcutToken > 0 { tab = .downloads }
        }
    }
}

/// The List / Cover view-mode toggle (Noah, Dec 30): a
/// standard segmented control bound to the persisted mode —
/// the same @AppStorage key in every series listing, so the
/// choice sticks across launches and across sections. Default
/// is Cover, the presentation Noah said he liked.
private struct KHLibraryModePicker: View {
    @Binding var modeRaw: String

    var body: some View {
        Picker("View Mode", selection: $modeRaw) {
            Text("List").tag(KHLibraryViewMode.list.rawValue)
            Text("Cover").tag(KHLibraryViewMode.cover.rawValue)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

/// The persisted-mode accessor every series listing shares:
/// hosts declare
///     @AppStorage(KHLibraryViewMode.defaultsKey)
///     var modeRaw: String = KHLibraryViewMode.cover.rawValue
/// and read the decoded mode (Cover when unset/unrecognized).
private protocol KHLibraryModeHost {
    var modeRaw: String { get }
}

extension KHLibraryModeHost {
    var mode: KHLibraryViewMode {
        KHLibraryViewMode(rawValue: modeRaw) ?? .cover
    }
}

/// One cover tile in Cover mode: the series cover with its
/// name and count under it, tapping through to the same
/// series page as List mode.
private struct KHLibraryCoverTile: View {
    let lite: KHSeriesLite
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        Button {
            if !router.presentNativeSeries(lite.d) {
                router.openFromNativeLibrary(["kind": "series", "dir": lite.d]) { _ in }
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                KHRemoteImage(urlString: store.cardCoverURL(k: lite.k, v: lite.v))
                    .aspectRatio(2.0 / 3.0, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Text(lite.n)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(khCountText(lite))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A cover grid over A–Z sections: same section data as the
/// indexed list, covers side by side, several per row.
private struct KHLibraryCoverGrid: View {
    let sections: [KHAZSection]

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(sections, id: \.letter) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(section.letter)
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                            ForEach(section.rows, id: \.d) { lite in
                                KHLibraryCoverTile(lite: lite)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }
}

/// A cover grid over one flat series list (Publishers, My
/// List): same items, same order as the list presentation.
private struct KHLibraryFlatCoverGrid: View {
    let series: [KHSeriesLite]

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(series, id: \.d) { lite in
                    KHLibraryCoverTile(lite: lite)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }
}

private struct LibrarySeriesRowView: View {
    let lite: KHSeriesLite
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        Button {
            if !router.presentNativeSeries(lite.d) {
                router.openFromNativeLibrary(["kind": "series", "dir": lite.d]) { _ in }
            }
        } label: {
            HStack(spacing: 12) {
                KHRemoteImage(urlString: store.cardCoverURL(k: lite.k, v: lite.v))
                    .frame(width: 44, height: 66)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 3) {
                    Text(lite.n)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(lite.p + " · " + khCountText(lite))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                if khDirDone(lite, reads: store.readsBooks) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct LibraryAZView: View, KHLibraryModeHost {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @AppStorage(KHLibraryViewMode.defaultsKey) var modeRaw: String = KHLibraryViewMode.cover.rawValue
    /// The web's persisted A–Z format filter (kh:fmt).
    @AppStorage("kh.fmt") private var fmt = "all"

    var body: some View {
        if !store.coreLoaded {
            ProgressView().tint(.white.opacity(0.75))
        } else {
            // azBody lists comics only, visible under the
            // format filter (fmtOf classification); a letter
            // with nothing visible simply has no section (the
            // web greys the chip out — the native section
            // index has no disabled state, so the letter is
            // absent instead).
            let sections = khAZSections(store.series
                .filter { !$0.dup && !$0.m }
                .map { khLiteOf($0, store: store) }
                .filter { khFmtVisible($0, fmt: fmt) })
            VStack(spacing: 0) {
                Picker("Format", selection: $fmt) {
                    Text("All").tag("all")
                    Text("Books").tag("books")
                    Text("Issues").tag("issues")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                KHLibraryModePicker(modeRaw: $modeRaw)
                if mode == .cover {
                    KHLibraryCoverGrid(sections: sections)
                } else {
                    // A section index is a UITableView affordance —
                    // SwiftUI's List has no API for one — so the A–Z
                    // list is a genuine UITableView (the standard
                    // component for an indexed list) hosted in the
                    // SwiftUI hierarchy.
                    KHIndexedSeriesList(sections: sections) { dir in
                        if !router.presentNativeSeries(dir) {
                            router.openFromNativeLibrary(["kind": "series", "dir": dir]) { _ in }
                        }
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
            }
        }
    }
}

/// UITableView with a section index (the standard indexed-list
/// component), fed with A–Z sections of series. Rows use
/// UIListContentConfiguration — the system's standard cell
/// content — with cover thumbnails from the shared image loader.
private struct KHIndexedSeriesList: UIViewRepresentable {
    let sections: [KHAZSection]
    let onSelect: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(sections: sections, onSelect: onSelect)
    }

    func makeUIView(context: Context) -> UITableView {
        let table = UITableView(frame: .zero, style: .plain)
        table.backgroundColor = UIColor(red: 11 / 255, green: 11 / 255, blue: 15 / 255, alpha: 1)
        table.sectionIndexColor = .white
        table.sectionIndexBackgroundColor = .clear
        table.separatorColor = UIColor.white.withAlphaComponent(0.12)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.register(UITableViewCell.self, forCellReuseIdentifier: "series")
        context.coordinator.table = table
        return table
    }

    func updateUIView(_ table: UITableView, context: Context) {
        if context.coordinator.sections.map({ $0.letter }) != sections.map({ $0.letter })
            || context.coordinator.sections.map({ $0.rows.count }) != sections.map({ $0.rows.count }) {
            context.coordinator.sections = sections
            table.reloadData()
        }
    }

    final class Coordinator: NSObject, UITableViewDataSource, UITableViewDelegate {
        var sections: [KHAZSection]
        let onSelect: (String) -> Void
        weak var table: UITableView?
        private var images: [String: UIImage] = [:]

        init(sections: [KHAZSection], onSelect: @escaping (String) -> Void) {
            self.sections = sections
            self.onSelect = onSelect
        }

        func numberOfSections(in tableView: UITableView) -> Int { sections.count }

        func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
            sections[section].rows.count
        }

        func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
            sections[section].letter
        }

        func sectionIndexTitles(for tableView: UITableView) -> [String]? {
            sections.map { $0.letter }
        }

        func tableView(_ tableView: UITableView, sectionForSectionIndexTitle title: String, at index: Int) -> Int {
            index
        }

        func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
            let cell = tableView.dequeueReusableCell(withIdentifier: "series", for: indexPath)
            let lite = sections[indexPath.section].rows[indexPath.row]
            var config = UIListContentConfiguration.subtitleCell()
            config.text = lite.n
            config.secondaryText = lite.p + " · " + khCountText(lite)
            config.textProperties.color = .white
            config.secondaryTextProperties.color = UIColor.white.withAlphaComponent(0.6)
            config.imageProperties.maximumSize = CGSize(width: 44, height: 66)
            config.imageProperties.cornerRadius = 5
            if let img = images[lite.d] {
                config.image = img
            } else if let url = NativeSearchStore.shared.cardCoverURL(k: lite.k, v: lite.v) {
                let dir = lite.d
                KHImageLoader.shared.load(url) { [weak self] img in
                    guard let self, let img else { return }
                    self.images[dir] = img
                    if let table = self.table,
                       let visible = table.indexPathsForVisibleRows,
                       visible.contains(indexPath) {
                        table.reloadRows(at: [indexPath], with: .none)
                    }
                }
            }
            cell.contentConfiguration = config
            cell.backgroundColor = .clear
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
            tableView.deselectRow(at: indexPath, animated: true)
            onSelect(sections[indexPath.section].rows[indexPath.row].d)
        }
    }
}

private struct LibraryPublishersView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var format: KHLibraryFormat = .comics

    var body: some View {
        VStack(spacing: 0) {
            Picker("Format", selection: $format) {
                ForEach(KHLibraryFormat.allCases, id: \.self) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            let rows = khPublisherRows(store.series.filter { !$0.dup }.map { khLiteOf($0, store: store) },
                                       format: format)
            List {
                ForEach(rows, id: \.name) { row in
                    if let magDir = row.magDir {
                        // A magazine title is its own row and
                        // opens its own series page (the web's
                        // openMagazine).
                        Button {
                            if !router.presentNativeSeries(magDir) {
                                router.openFromNativeLibrary(["kind": "series", "dir": magDir]) { _ in }
                            }
                        } label: {
                            publisherRowLabel(row)
                        }
                        .buttonStyle(.plain)
                    } else {
                        NavigationLink {
                            PublisherSeriesView(group: KHPublisherGroup(name: row.name, series: row.series))
                        } label: {
                            publisherRowLabel(row)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    /// The web's prow: a 3-cover fan, the name, and the
    /// "N series · N books · N issues" counts.
    private func publisherRowLabel(_ row: KHPublisherRow) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: -14) {
                ForEach(Array(row.fanDirs.enumerated()), id: \.offset) { _, dir in
                    KHRemoteImage(urlString: store.byDir[dir].flatMap {
                        store.cardCoverURL(k: $0.k, v: $0.v)
                    })
                    .frame(width: 34, height: 51)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.black.opacity(0.35), lineWidth: 1))
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(row.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(khPublisherCountsText(row))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}

struct PublisherSeriesView: View, KHLibraryModeHost {
    let group: KHPublisherGroup
    @AppStorage(KHLibraryViewMode.defaultsKey) var modeRaw: String = KHLibraryViewMode.cover.rawValue

    var body: some View {
        VStack(spacing: 0) {
            KHLibraryModePicker(modeRaw: $modeRaw)
                .padding(.top, 8)
            if mode == .cover {
                KHLibraryFlatCoverGrid(series: group.series)
            } else {
                List {
                    ForEach(group.series, id: \.d) { lite in
                        LibrarySeriesRowView(lite: lite)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LibraryMyListView: View, KHLibraryModeHost {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @AppStorage(KHLibraryViewMode.defaultsKey) var modeRaw: String = KHLibraryViewMode.cover.rawValue

    /// The bk: entries, as full paths, in list order.
    private var savedBooks: [String] {
        store.savedList.filter { $0.hasPrefix("bk:") }.map { String($0.dropFirst(3)) }
    }
    /// The up: entries' drop issues, resolved against the
    /// drops payload (the web's savedUps via DROPMAP).
    private var savedUps: [(id: String, issue: KHDropIssue, fri: String)] {
        let weeks = store.dropsLatest + store.dropsSoon
        return store.savedList.filter { $0.hasPrefix("up:") }.compactMap { entry in
            let id = String(entry.dropFirst(3))
            for w in weeks {
                if let i = w.issues.first(where: { String($0.id) == id }) {
                    return (id: id, issue: i, fri: w.fri)
                }
            }
            return nil
        }
    }

    var body: some View {
        if store.savedList.isEmpty {
            ContentUnavailableView("Nothing Saved Yet",
                                   systemImage: "bookmark",
                                   description: Text("Series and books you add to My List will show up here."))
                .foregroundStyle(.white)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if !savedBooks.isEmpty {
                        Text("My List")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)],
                                  alignment: .leading, spacing: 16) {
                            ForEach(savedBooks, id: \.self) { path in
                                Button {
                                    if !router.presentNativeIssue(path) {
                                        router.openFromNativeLibrary(["kind": "issue", "path": path]) { _ in }
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        KHRemoteImage(urlString: store.coverCardURL(path: path)
                                                      ?? store.coverURL(path: path))
                                            .frame(maxWidth: .infinity)
                                            .aspectRatio(2 / 3, contentMode: .fit)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                        Text(khBookName(path))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                    }
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        store.toggleSavedBook(path: path)
                                    } label: {
                                        Label("Remove from My List", systemImage: "bookmark.slash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    if !store.savedDirs.isEmpty {
                        VStack(spacing: 0) {
                            KHLibraryModePicker(modeRaw: $modeRaw)
                            if mode == .cover {
                                KHLibraryFlatCoverGrid(series: store.savedDirs.compactMap { dir in
                                    store.byDir[dir].map { khLiteOf($0, store: store) }
                                })
                            } else {
                                ForEach(store.savedDirs, id: \.self) { dir in
                                    if let row = store.byDir[dir] {
                                        LibrarySeriesRowView(lite: khLiteOf(row, store: store))
                                    }
                                }
                            }
                        }
                    }
                    if !savedUps.isEmpty {
                        Text("Coming Soon")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                        LazyVStack(spacing: 10) {
                            ForEach(savedUps, id: \.id) { up in
                                HStack(spacing: 12) {
                                    KHRemoteImage(urlString: up.issue.img.isEmpty ? nil : up.issue.img)
                                        .frame(width: 44, height: 66)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(up.issue.t + (up.issue.y.map { " (\($0))" } ?? "") + " " + up.issue.no)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                        Text("Available " + khFmtFri(up.fri, stripWeekday: true))
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.6))
                                    }
                                    Spacer()
                                    Button {
                                        store.toggleSavedEntry("up:" + up.id)
                                    } label: {
                                        Image(systemName: "bookmark.fill")
                                            .frame(width: 40, height: 40)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.white.opacity(0.85))
                                    .accessibilityLabel("Remove from My List")
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}

private struct LibraryFollowingView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var watchedCount: Int {
        store.watchedCreators.count + store.watchedChars.count
            + store.watchedLocs.count + store.watchedSeries.count
    }

    var body: some View {
        if store.follows.isEmpty && watchedCount == 0 {
            ContentUnavailableView("No Follows Yet",
                                   systemImage: "bell",
                                   description: Text("Follow upcoming issues, series, creators, characters and places, and they will show up here."))
                .foregroundStyle(.white)
        } else {
            List {
                // The watched entities (followedHtml's wf
                // groups): series by dir (label = series name),
                // creators and characters by name, locations
                // by id (label = the location's name).
                if watchedCount > 0 {
                    Section {
                        ForEach(store.watchedSeries, id: \.self) { dir in
                            watchedRow(kind: "s", name: dir,
                                       label: store.byDir[dir]?.n
                                           ?? (dir as NSString).lastPathComponent)
                        }
                        ForEach(store.watchedCreators, id: \.self) { name in
                            watchedRow(kind: "p", name: name, label: name)
                        }
                        ForEach(store.watchedChars, id: \.self) { name in
                            watchedRow(kind: "c", name: name, label: name)
                        }
                        ForEach(store.watchedLocs, id: \.self) { id in
                            watchedRow(kind: "l", name: id,
                                       label: store.r9Locations.first { $0.id == id }?.n ?? id)
                        }
                    } header: {
                        Text("Following")
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                if !store.follows.isEmpty {
                    Section {
                        ForEach(store.follows, id: \.id) { f in
                            followRow(f)
                        }
                        .onDelete { idx in
                            let next = store.follows.enumerated()
                                .filter { !idx.contains($0.offset) }
                                .map { $0.element }
                            Task { await store.setFollows(next) }
                        }
                    } header: {
                        Text("Upcoming Issues")
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .task {
                await store.refreshFollowAvail()
            }
        }
    }

    private func watchedRow(kind: String, name: String, label: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "bell.fill")
                .foregroundStyle(.white.opacity(0.7))
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer()
            Button("Unfollow") {
                store.toggleWatch(kind: kind, name: name)
            }
            .font(.subheadline)
            .buttonStyle(.bordered)
            .tint(.white.opacity(0.25))
            .foregroundStyle(.white)
        }
    }

    /// followedHtml's issue row: cover, name, the availability
    /// status ("Available now" with a Read Now action when the
    /// issue is in the library, else the due / available
    /// dates), and swipe-to-unfollow on the section.
    private func followRow(_ f: KHPrefFollow) -> some View {
        let availPath = store.followAvail[f.id]
        return HStack(spacing: 12) {
            KHRemoteImage(urlString: f.img.isEmpty ? nil : f.img)
                .frame(width: 44, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                Text(f.t + (f.y.isEmpty ? "" : " (\(f.y))") + (f.no.isEmpty ? "" : " " + f.no))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(availPath != nil ? "Available now"
                     : khFollowStatus(owned: false, fri: f.fri, today: Date()))
                    .font(.caption)
                    .foregroundStyle(availPath != nil ? .green : .white.opacity(0.6))
            }
            Spacer()
            if let availPath {
                Button("Read Now") {
                    if !router.presentNativeIssue(availPath) {
                        router.openFromNativeLibrary(["kind": "issue", "path": availPath]) { _ in }
                    }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
            }
        }
    }
}

/// One Downloads-screen item: a saved entry (state "done") or
/// an in-flight / failed job, unified for the list + detail
/// pages (offline.js manifest items).
private struct DLItem: Identifiable {
    var id: String { path }
    var path: String
    var title: String
    var series: String
    var seriesDir: String
    var issueNum: String
    var coverUrl: String
    var size: Int64
    var smart: Bool
    var pages: Int?
    var state: String   // done | downloading | waiting | failed
    var pct: Int
    var entry: OfflineComicStore.Entry? = nil
    var job: OfflineComicStore.Job? = nil
}

private func khDLItems(store: NativeSearchStore) -> [DLItem] {
    let live = BackgroundDownloadManager.shared.liveStates()
    var items: [DLItem] = []
    var seen = Set<String>()
    for e in OfflineComicStore.shared.entries() {
        seen.insert(e.path)
        items.append(DLItem(path: e.path, title: e.title, series: e.series,
                            seriesDir: e.seriesDir, issueNum: e.issueNum,
                            coverUrl: e.coverUrl, size: e.size, smart: e.smart,
                            pages: e.pages, state: "done", pct: 100, entry: e))
    }
    for j in OfflineComicStore.shared.jobs() where !seen.contains(j.path) {
        let st = live[j.path]
        items.append(DLItem(path: j.path, title: j.title, series: j.series,
                            seriesDir: j.seriesDir, issueNum: j.issueNum,
                            coverUrl: j.coverUrl, size: j.size, smart: j.smart,
                            pages: j.pages, state: st?.state ?? "waiting",
                            pct: st?.pct ?? 0, job: j))
    }
    return items
}

private struct DLGroup {
    var seriesDir: String
    var series: String
    var items: [DLItem]
    var totalSize: Int64 { items.map { $0.size }.reduce(0, +) }
    var pending: String? { khGroupPendingState(items.map { $0.state }) }
    var pendingPct: Int {
        items.first { $0.state == "downloading" }?.pct ?? 0
    }
}

private func khDLGroups(_ items: [DLItem]) -> [DLGroup] {
    var byDir: [String: DLGroup] = [:]
    var latest: [String: Double] = [:]
    for it in items {
        var g = byDir[it.seriesDir] ?? DLGroup(
            seriesDir: it.seriesDir,
            series: it.series.isEmpty
                ? (it.seriesDir as NSString).lastPathComponent : it.series,
            items: [])
        g.items.append(it)
        if g.series.isEmpty { g.series = it.series }
        byDir[it.seriesDir] = g
        let t = it.entry?.savedAt ?? it.job?.startedAt ?? 0
        latest[it.seriesDir] = max(latest[it.seriesDir] ?? 0, t)
    }
    return byDir.values.sorted {
        (latest[$0.seriesDir] ?? 0) > (latest[$1.seriesDir] ?? 0)
    }
}

private struct LibraryDownloadsView: View {
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var store = NativeSearchStore.shared
    @State private var items: [DLItem] = []
    @State private var editing = false
    @State private var deleteTarget: DLItem? = nil
    @State private var deleteGroup: DLGroup? = nil
    @State private var optionsItem: DLItem? = nil
    // The web's Smart Downloads settings (offline.js DEFAULT_SMART
    // + setSmartPrefs clamping): enabled, keepNext 1...3,
    // autoRemove, limitGb 0.5...10 in 0.5 steps.
    @AppStorage("kh.smartEnabled") private var smartOn = true
    @AppStorage("kh.smartKeepNext") private var smartKeepNext = 2
    @AppStorage("kh.smartAutoRemove") private var smartAutoRemove = true
    @AppStorage("kh.smartLimitGb") private var smartLimitGb = 1.5

    private var smartPrefs: KHSmartPrefs {
        KHSmartPrefs.clamped(enabled: smartOn, keepNext: smartKeepNext,
                             autoRemove: smartAutoRemove, limitGb: smartLimitGb)
    }
    private var groups: [DLGroup] { khDLGroups(items) }
    private var totalSize: Int64 {
        items.filter { $0.state == "done" }.map { $0.size }.reduce(0, +)
    }
    private var smartCardText: String {
        smartOn
            ? "On \u{00B7} Next \(smartPrefs.keepNext) Unread \u{00B7} "
                + (smartLimitGb == smartLimitGb.rounded()
                   ? String(format: "%.0f", smartLimitGb) : String(format: "%.1f", smartLimitGb))
                + " GB Limit"
            : "Off \u{00B7} Automatically Saves Next Unread Issues"
    }

    var body: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView("No Downloads",
                                       systemImage: "arrow.down.circle",
                                       description: Text("Comics you download from a series page will show up here for offline reading."))
                    .foregroundStyle(.white)
            } else {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Smart Downloads")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text(smartCardText)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                        HStack {
                            Text("On This Device")
                                .foregroundStyle(.white)
                            Spacer()
                            Text(khByteText(totalSize))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    ForEach(groups, id: \.seriesDir) { group in
                        Section {
                            if group.items.count == 1, let item = group.items.first {
                                dlRow(item, in: group)
                            } else {
                                NavigationLink {
                                    DownloadSeriesDetailView(seriesDir: group.seriesDir,
                                                             series: group.series)
                                } label: {
                                    groupRow(group)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button("Delete", role: .destructive) {
                                        deleteGroup = group
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        Toggle("Smart Downloads", isOn: $smartOn)
                        if smartOn {
                            Picker("Keep Next Unread Issues", selection: $smartKeepNext) {
                                ForEach(1...3, id: \.self) { n in
                                    Text("\(n)").tag(n)
                                }
                            }
                            .pickerStyle(.segmented)
                            Toggle("Auto-Remove Finished Issues", isOn: $smartAutoRemove)
                            HStack {
                                Text("Limit")
                                Spacer()
                                Button {
                                    smartLimitGb = KHSmartPrefs.clamped(
                                        enabled: true, keepNext: 2, autoRemove: true,
                                        limitGb: smartLimitGb - 0.5).limitGb
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Decrease Limit")
                                Text(String(format: smartLimitGb == smartLimitGb.rounded() ? "%.0f GB" : "%.1f GB", smartLimitGb))
                                    .font(.subheadline.weight(.semibold))
                                    .frame(minWidth: 52)
                                Button {
                                    smartLimitGb = KHSmartPrefs.clamped(
                                        enabled: true, keepNext: 2, autoRemove: true,
                                        limitGb: smartLimitGb + 0.5).limitGb
                                } label: {
                                    Image(systemName: "plus.circle")
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Increase Limit")
                            }
                        }
                    } header: {
                        Text("Smart Downloads")
                    } footer: {
                        Text(smartOn ? smartPrefs.approxNote
                                     : "Automatically Saves Next Unread Issues")
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .toolbar {
            if !items.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editing ? "Done" : "Edit") { editing.toggle() }
                }
            }
        }
        .confirmationDialog(
            deleteTarget.map { "Delete \($0.title) from this device?" } ?? "",
            isPresented: Binding(get: { deleteTarget != nil },
                                 set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Download", role: .destructive) {
                if let t = deleteTarget {
                    performDelete(t)
                }
                deleteTarget = nil
            }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        }
        .confirmationDialog(
            deleteGroup.map { "Delete all downloads of \($0.series) from this device?" } ?? "",
            isPresented: Binding(get: { deleteGroup != nil },
                                 set: { if !$0 { deleteGroup = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Download", role: .destructive) {
                if let g = deleteGroup {
                    for it in g.items { performDelete(it) }
                }
                deleteGroup = nil
            }
            Button("Cancel", role: .cancel) { deleteGroup = nil }
        }
        .confirmationDialog(
            optionsItem?.title ?? "",
            isPresented: Binding(get: { optionsItem != nil },
                                 set: { if !$0 { optionsItem = nil } }),
            titleVisibility: .visible
        ) {
            if let it = optionsItem {
                switch it.state {
                case "done":
                    Button("Read") { openReader(it) }
                    Button("Delete Download", role: .destructive) {
                        optionsItem = nil
                        deleteTarget = it
                    }
                case "failed":
                    Button("Retry Download") { retry(it) }
                    Button("Remove", role: .destructive) {
                        BackgroundDownloadManager.shared.dismissFailed(path: it.path)
                        refresh()
                    }
                default:
                    Button("Cancel Download", role: .destructive) {
                        BackgroundDownloadManager.shared.cancel(path: it.path)
                        refresh()
                    }
                }
            }
            Button("Cancel", role: .cancel) { optionsItem = nil }
        }
        .task {
            refresh(enforce: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                refresh()
            }
        }
    }

    private func refresh(enforce: Bool = false) {
        if enforce { BackgroundDownloadManager.shared.enforceSmartCap() }
        items = khDLItems(store: store)
    }

    private func performDelete(_ item: DLItem) {
        if item.state == "failed" {
            BackgroundDownloadManager.shared.dismissFailed(path: item.path)
        } else if item.state == "done" {
            BackgroundDownloadManager.shared.delete(path: item.path)
        } else {
            BackgroundDownloadManager.shared.cancel(path: item.path)
            BackgroundDownloadManager.shared.delete(path: item.path)
        }
        refresh()
    }

    private func retry(_ item: DLItem) {
        guard let j = item.job else { return }
        BackgroundDownloadManager.shared.start(
            BackgroundDownloadManager.Request(
                path: j.path, title: j.title, series: j.series,
                seriesDir: j.seriesDir, issueNum: j.issueNum,
                coverUrl: j.coverUrl, smart: j.smart, pages: j.pages))
        refresh()
    }

    private func openReader(_ item: DLItem) {
        if !router.presentNativeIssue(item.path) {
            _ = router.openOfflineFromLibrary(item.path)
        }
    }

    private func coverURL(_ item: DLItem) -> String? {
        if let e = item.entry { return store.downloadCoverURL(for: e) }
        return item.coverUrl.isEmpty ? nil : item.coverUrl
    }

    private func readText(_ item: DLItem) -> String {
        let st = store.readsBooks[item.path]
        return khNdReadingText(done: st?.done ?? false,
                               page: st?.page ?? 0,
                               pages: (st?.pages ?? 0) > 0 ? st?.pages : nil,
                               smart: item.smart)
    }

    @ViewBuilder
    private func pendingIcon(_ group: DLGroup) -> some View {
        switch group.pending {
        case "downloading":
            HStack(spacing: 4) {
                ProgressView().controlSize(.small)
                Text("\(group.pendingPct)%")
                    .font(.caption2).foregroundStyle(.white.opacity(0.65))
            }
        case "waiting":
            Image(systemName: "clock")
                .foregroundStyle(.white.opacity(0.65))
        case "failed":
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        default:
            EmptyView()
        }
    }

    private func groupRow(_ group: DLGroup) -> some View {
        HStack(spacing: 12) {
            KHRemoteImage(urlString: group.items.first.flatMap { coverURL($0) })
                .frame(width: 44, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                Text(group.series)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text("\(group.items.count) Issues \u{00B7} \(khByteText(group.totalSize))")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            pendingIcon(group)
            if editing {
                Button {
                    deleteGroup = group
                } label: {
                    Image(systemName: "trash").foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete All Downloads")
            }
        }
        .contentShape(Rectangle())
    }

    private func dlRow(_ item: DLItem, in group: DLGroup) -> some View {
        HStack(spacing: 0) {
            Button {
                if item.state == "done" { openReader(item) }
                else { optionsItem = item }
            } label: {
                HStack(spacing: 12) {
                    KHRemoteImage(urlString: coverURL(item))
                        .frame(width: 44, height: 66)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title.isEmpty ? khBookName(item.path) : item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if item.state == "done" {
                            Text(khByteText(item.size))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                            Text(readText(item))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                        } else {
                            Text(khNdStateText(state: item.state, pct: item.pct))
                                .font(.caption)
                                .foregroundStyle(item.state == "failed" ? .orange : .white.opacity(0.6))
                            if item.size > 0 {
                                Text(khByteText(item.size))
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if editing {
                Button {
                    deleteTarget = item
                } label: {
                    Image(systemName: "trash").foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete Download")
            }
        }
        .swipeActions(edge: .trailing) {
            if item.state == "done" {
                Button("Delete", role: .destructive) { deleteTarget = item }
            } else if item.state == "failed" {
                Button("Remove", role: .destructive) {
                    BackgroundDownloadManager.shared.dismissFailed(path: item.path)
                    refresh()
                }
            } else {
                Button("Cancel", role: .destructive) {
                    BackgroundDownloadManager.shared.cancel(path: item.path)
                    refresh()
                }
            }
        }
        .contextMenu {
            if item.state == "done" {
                Button("Read") { openReader(item) }
                Button("Delete Download", role: .destructive) { deleteTarget = item }
            } else if item.state == "failed" {
                Button("Retry Download") { retry(item) }
                Button("Remove", role: .destructive) {
                    BackgroundDownloadManager.shared.dismissFailed(path: item.path)
                    refresh()
                }
            } else {
                Button("Cancel Download", role: .destructive) {
                    BackgroundDownloadManager.shared.cancel(path: item.path)
                    refresh()
                }
            }
        }
    }
}

// MARK: - Downloads series detail (§14, ndDetailHtml)

private struct DownloadSeriesDetailView: View {
    let seriesDir: String
    let series: String
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var store = NativeSearchStore.shared
    @State private var items: [DLItem] = []
    @State private var editing = false
    @State private var deleteTarget: DLItem? = nil
    @State private var optionsItem: DLItem? = nil

    private var sortedItems: [DLItem] {
        items.filter { $0.seriesDir == seriesDir }.sorted {
            khCompareDownloadIssues(
                (issueNum: $0.issueNum, title: $0.title, path: $0.path),
                (issueNum: $1.issueNum, title: $1.title, path: $1.path))
        }
    }
    private var totalSize: Int64 { sortedItems.map { $0.size }.reduce(0, +) }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("\(sortedItems.count) \(sortedItems.count == 1 ? "Issue" : "Issues") \u{00B7} \(khByteText(totalSize))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Issue order")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            Section {
                ForEach(sortedItems) { item in
                    detailRow(item)
                }
            }
            if store.byDir[seriesDir] != nil {
                Section {
                    Button("View More Issues") {
                        if !router.presentNativeSeries(seriesDir) {
                            router.openFromNativeLibrary(["kind": "series", "dir": seriesDir]) { _ in }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle(series)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(editing ? "Done" : "Edit") { editing.toggle() }
            }
        }
        .confirmationDialog(
            deleteTarget.map { "Delete \($0.title) from this device?" } ?? "",
            isPresented: Binding(get: { deleteTarget != nil },
                                 set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Download", role: .destructive) {
                if let t = deleteTarget {
                    if t.state == "failed" {
                        BackgroundDownloadManager.shared.dismissFailed(path: t.path)
                    } else {
                        BackgroundDownloadManager.shared.delete(path: t.path)
                    }
                }
                deleteTarget = nil
                refresh()
            }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        }
        .confirmationDialog(
            optionsItem?.title ?? "",
            isPresented: Binding(get: { optionsItem != nil },
                                 set: { if !$0 { optionsItem = nil } }),
            titleVisibility: .visible
        ) {
            if let it = optionsItem {
                switch it.state {
                case "done":
                    Button("Read") { openReader(it) }
                    Button("Delete Download", role: .destructive) {
                        optionsItem = nil
                        deleteTarget = it
                    }
                case "failed":
                    Button("Retry Download") { retry(it) }
                    Button("Remove", role: .destructive) {
                        BackgroundDownloadManager.shared.dismissFailed(path: it.path)
                        refresh()
                    }
                default:
                    Button("Cancel Download", role: .destructive) {
                        BackgroundDownloadManager.shared.cancel(path: it.path)
                        refresh()
                    }
                }
            }
            Button("Cancel", role: .cancel) { optionsItem = nil }
        }
        .task {
            refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                refresh()
            }
        }
    }

    private func refresh() {
        items = khDLItems(store: store)
    }

    private func retry(_ item: DLItem) {
        guard let j = item.job else { return }
        BackgroundDownloadManager.shared.start(
            BackgroundDownloadManager.Request(
                path: j.path, title: j.title, series: j.series,
                seriesDir: j.seriesDir, issueNum: j.issueNum,
                coverUrl: j.coverUrl, smart: j.smart, pages: j.pages))
        refresh()
    }

    private func openReader(_ item: DLItem) {
        if !router.presentNativeIssue(item.path) {
            _ = router.openOfflineFromLibrary(item.path)
        }
    }

    private func detailRow(_ item: DLItem) -> some View {
        let st = store.readsBooks[item.path]
        return HStack(spacing: 0) {
            Button {
                if item.state == "done" { openReader(item) }
                else { optionsItem = item }
            } label: {
                HStack(spacing: 12) {
                    KHRemoteImage(urlString: item.entry.flatMap { store.downloadCoverURL(for: $0) }
                                  ?? (item.coverUrl.isEmpty ? nil : item.coverUrl))
                        .frame(width: 44, height: 66)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title.isEmpty ? khBookName(item.path) : item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if item.state == "done" {
                            Text(khByteText(item.size))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                            Text(khNdReadingText(done: st?.done ?? false,
                                                  page: st?.page ?? 0,
                                                  pages: (st?.pages ?? 0) > 0 ? st?.pages : nil,
                                                  smart: item.smart))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                            if let st, !st.done, st.page > 1, st.pages > 0 {
                                ProgressView(value: Double(st.page) / Double(st.pages))
                            }
                        } else {
                            Text(khNdStateText(state: item.state, pct: item.pct))
                                .font(.caption)
                                .foregroundStyle(item.state == "failed" ? .orange : .white.opacity(0.6))
                            if item.state == "downloading" {
                                ProgressView(value: Double(item.pct) / 100.0)
                            }
                            if item.size > 0 {
                                Text(khByteText(item.size))
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if editing {
                Button {
                    deleteTarget = item
                } label: {
                    Image(systemName: "trash").foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete Download")
            }
        }
        .swipeActions(edge: .trailing) {
            if item.state == "done" {
                Button("Delete", role: .destructive) { deleteTarget = item }
            } else if item.state == "failed" {
                Button("Remove", role: .destructive) {
                    BackgroundDownloadManager.shared.dismissFailed(path: item.path)
                    refresh()
                }
            } else {
                Button("Cancel", role: .destructive) {
                    BackgroundDownloadManager.shared.cancel(path: item.path)
                    refresh()
                }
            }
        }
    }
}
