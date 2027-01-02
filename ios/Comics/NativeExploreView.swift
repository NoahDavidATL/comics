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
    @State private var tab = "Events"
    @State private var gsQuery = ""
    @AppStorage("kh.gsYear") private var gsYear = 0
    /// Item N: a tab request from elsewhere in the app
    /// (the Released-date link lands on Years).
    @AppStorage("kh.gsTab") private var gsTab = ""

    private var gsActive: Bool {
        !gsQuery.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            // Item 9: the web's .seg chip row — taller,
            // horizontally scrollable, full labels, never
            // truncated (the segmented Picker squeezed them
            // into "Chara…" / "Locati…").
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(khExploreTabs, id: \.self) { t in
                        Button {
                            tab = t
                        } label: {
                            Text(t)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                // Build 99, Item 4 (Noah):
                                // more breathing room inside
                                // the tab chips — horizontal
                                // padding 14 -> 18 (the web's
                                // .seg is 0 14px; Noah asked
                                // for more, owner-directed).
                                // Item 5: the height is the ONE
                                // shared chip height, exact.
                                .padding(.horizontal, 18)
                                .frame(height: khExploreChipHeight)
                                .background(tab == t ? Color.white : Color.clear,
                                            in: Capsule())
                                .overlay {
                                    Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1)
                                }
                                .foregroundStyle(tab == t ? .black : .white)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t)
                        .accessibilityAddTraits(tab == t ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }

            // ONE search field for all of Explore:
            // typing switches to the Explore global search
            // (§13, the web's KH_GS), whose results come
            // from ALL tabs with the current tab's group
            // first (khGsGroupOrder). Item L (Noah,
            // supersedes item 8's static placeholder):
            // the field sits UNDER the tab chips and its
            // placeholder names the current tab.
            // Item B: styled as the web's search field
            // (.sbox input in home.css): 46pt tall, 12pt
            // radius, solid #2c2c2e, 14pt horizontal padding,
            // the magnifier at the RIGHT.
            HStack(spacing: 8) {
                TextField("Filter \(tab)\u{2026}", text: $gsQuery)
                    .foregroundStyle(.white)
                    .font(.system(size: 16))
                    .autocorrectionDisabled()
                if gsActive {
                    Button {
                        gsQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .accessibilityLabel("Clear Search")
                }
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17))
                    .foregroundStyle(Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(Color(red: 44 / 255, green: 44 / 255, blue: 46 / 255),
                        in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 12)
            // Breathing room between the category chips and the
            // filter/search bar (Noah, Dec 30 2026).
            .padding(.top, 12)
            .padding(.bottom, 16)

            Group {
                if gsActive {
                    KHExploreGlobalSearchView(query: gsQuery, activeTab: tab) { y in
                        gsYear = y
                        tab = "Years"
                        gsQuery = ""
                    }
                } else {
                    switch tab {
                    case "Characters": ExploreCharactersView()
                    case "Locations": ExploreLocationsView()
                    case "Creators": ExploreCreatorsView()
                    case "Reading Orders": ExploreOrdersView()
                    case "Years": ExploreYearsView()
                    default: ExploreEventsView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(khBG)
        .navigationTitle("Explore")
        .navigationBarTitleDisplayMode(.inline)
        .khCompactScreenHeader(contentInset: 4)
        .onChange(of: gsTab) { _, t in
            if !t.isEmpty {
                tab = t
                gsTab = ""
            }
        }
        .onAppear {
            if !gsTab.isEmpty {
                tab = gsTab
                gsTab = ""
            }
        }
    }
}

// MARK: - Explore global search (§13, KH_GS + explore-tools gsHtml)

struct KHExploreGlobalSearchView: View {
    let query: String
    let activeTab: String
    let onOpenYear: (Int) -> Void
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var filter = "all"
    @State private var shown: [String: Int] = [:]
    @State private var res: [String: [KHGsRow]] = [:]

    private var order: [String] {
        khGsGroupOrder(activeTab: activeTab)
    }
    private var visibleGroups: [String] {
        order.filter { !(res[$0] ?? []).isEmpty }
    }

    var body: some View {
        let groups = visibleGroups
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if groups.isEmpty {
                    Text(store.iss == nil ? "Searching\u{2026}" : "No Results")
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.top, 24)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip("all", "All", active: filter == "all" || !groups.contains(filter)) {
                                filter = "all"
                            }
                            ForEach(groups, id: \.self) { g in
                                chip(g, khGsGroups.first { $0.id == g }?.label ?? g,
                                     active: filter == g) {
                                    filter = g
                                }
                            }
                        }
                    }
                    let activeFilter = groups.contains(filter) ? filter : "all"
                    ForEach(order, id: \.self) { g in
                        let list = res[g] ?? []
                        if !list.isEmpty && (activeFilter == "all" || activeFilter == g) {
                            let lim = activeFilter == "all" ? 2 : (shown[g] ?? 40)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("\(khGsGroups.first { $0.id == g }?.label ?? g) (\(list.count))")
                                        .font(.headline).foregroundStyle(.white)
                                    Spacer()
                                    if activeFilter == "all" && list.count > 2 {
                                        Button("See All") { filter = g }
                                            .font(.subheadline.bold())
                                    }
                                }
                                ForEach(Array(list.prefix(lim).enumerated()), id: \.offset) { _, row in
                                    gsRowView(g, row)
                                }
                                if activeFilter != "all" && list.count > lim {
                                    Button("Show More") {
                                        shown[g] = (shown[g] ?? 40) + 40
                                    }
                                    .font(.subheadline.bold())
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .task(id: query) {
            res = KHSearchEngine(store: store).gsQuery(query)
        }
    }

    private func chip(_ id: String, _ label: String, active: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(active ? Color.blue : Color.white.opacity(0.12), in: Capsule())
            .foregroundStyle(.white)
    }

    @ViewBuilder
    private func gsRowView(_ kind: String, _ row: KHGsRow) -> some View {
        switch kind {
        case "chars", "teams":
            NavigationLink {
                NativeCharView(name: row.charName ?? row.title, rx: row.charRx ?? "")
            } label: { gsRowLabel(row, portrait: true) }
            .buttonStyle(.plain)
        case "events":
            if let eid = row.eventId {
                NavigationLink {
                    NativeEventView(id: eid)
                } label: { gsRowLabel(row, portrait: false) }
                .buttonStyle(.plain)
            } else {
                NavigationLink {
                    NativeTopicView(name: row.topicName ?? row.title, rx: row.topicRx ?? "")
                } label: { gsRowLabel(row, portrait: false) }
                .buttonStyle(.plain)
            }
        case "series":
            Button {
                if let d = row.seriesDir, !router.presentNativeSeries(d) {
                    router.openFromNativeExplore(["kind": "series", "dir": d]) { _ in }
                }
            } label: {
                HStack(spacing: 12) {
                    gsThumb(row, portrait: false)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(row.title).font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white).lineLimit(2)
                            if let d = row.seriesDir, seriesDone(d) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green).font(.caption)
                            }
                        }
                        Text(row.sub).font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.white.opacity(0.4)).font(.caption)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        case "orders":
            if let idx = row.ordIndex, store.orders.indices.contains(idx) {
                NavigationLink {
                    NativeOrderView(group: store.orders[idx])
                } label: { gsRowLabel(row, portrait: false) }
                .buttonStyle(.plain)
            }
        case "creators":
            NavigationLink {
                NativeCreatorView(name: row.creatorName ?? row.title)
            } label: { gsRowLabel(row, portrait: false) }
            .buttonStyle(.plain)
        case "locs":
            if let loc = store.r9Locations.first(where: { $0.id == row.locId }) {
                NavigationLink {
                    NativeLocView(loc: loc)
                } label: { gsRowLabel(row, portrait: true) }
                .buttonStyle(.plain)
            }
        case "pubs":
            if let g = publisherGroup(row.pubName ?? row.title) {
                NavigationLink {
                    PublisherSeriesView(group: g)
                } label: { gsRowLabel(row, portrait: false) }
                .buttonStyle(.plain)
            }
        case "years":
            Button {
                if let y = row.year { onOpenYear(y) }
            } label: { gsRowLabel(row, portrait: false) }
            .buttonStyle(.plain)
        default:
            gsRowLabel(row, portrait: false)
        }
    }

    private func seriesDone(_ dir: String) -> Bool {
        guard let iss = store.iss else { return false }
        let books = iss.keys.filter { $0.hasPrefix(dir + "/") || khDirOf(khFullPath($0)) == dir }
        return !books.isEmpty && books.allSatisfy { store.readsDone.contains(khFullPath($0)) }
    }

    private func publisherGroup(_ name: String) -> KHPublisherGroup? {
        let lites = store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
        return khPublisherGroups(lites, format: .comics).first { $0.name == name }
            ?? khPublisherGroups(lites, format: .all).first { $0.name == name }
    }

    private func gsThumb(_ row: KHGsRow, portrait: Bool) -> some View {
        Group {
            if !row.fanPaths.isEmpty {
                HStack(spacing: -14) {
                    ForEach(Array(row.fanPaths.prefix(3).enumerated()), id: \.offset) { _, p in
                        KHRemoteImage(urlString: store.coverCardURL(path: p) ?? store.coverURL(path: p))
                            .frame(width: 34, height: 51)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            } else if let url = row.imgURL {
                KHRemoteImage(urlString: url)
                    .frame(width: portrait ? 44 : 40, height: portrait ? 58 : 60)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            } else if let p = row.imgPath {
                KHRemoteImage(urlString: store.coverCardURL(path: p) ?? store.coverURL(path: p))
                    .frame(width: portrait ? 44 : 40, height: portrait ? 58 : 60)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            } else {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 40, height: 60)
            }
        }
    }

    private func gsRowLabel(_ row: KHGsRow, portrait: Bool) -> some View {
        HStack(spacing: 12) {
            gsThumb(row, portrait: portrait)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if !row.tag.isEmpty {
                        Text(row.tag).font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.blue.opacity(0.35), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    Text(row.title).font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white).lineLimit(2)
                }
                Text(row.sub).font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundStyle(.white.opacity(0.4)).font(.caption)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Big tiles (the web Explore's tile look)

func khExploreLite(_ row: KHSeriesRow, store: NativeSearchStore) -> KHSeriesLite {
    KHSeriesLite(d: row.d, n: row.n, p: row.p, c: row.c, k: row.k, v: row.v,
                 lg: row.lg, f: row.f, m: row.m, one: row.one, ni: row.ni, nb: row.nb,
                 dup: row.dup, deep: row.deep,
                 hasCover: store.covers[row.k] != nil || (row.v != nil && row.v != "0"))
}

private let khTileColumns = [GridItem(.adaptive(minimum: 158), spacing: 16)]
/// Events grid columns: cards are top-aligned so a shorter card is
/// never pushed down beside a neighbour with a longer title
/// (Noah, Dec 30 2026).
private let khEventTileColumns = [GridItem(.adaptive(minimum: 158), spacing: 16, alignment: .top)]

/// One big Explore tile: a fan of up to three covers (or one
/// curated image), the name in bold, and its count line —
/// dimmed when nothing in it is owned, as the web dims.
private struct KHExploreTile: View {
    let title: String
    let detail: String
    let imageURL: String?
    let fanURLs: [String]
    let dimmed: Bool
    /// The web's evBadges chips (ev.b) under the detail line
    /// (Item H #8); empty for non-event tiles.
    var badges: [String] = []
    @ObservedObject private var store = NativeSearchStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Color.white.opacity(0.05)
                if let imageURL {
                    KHRemoteImage(urlString: imageURL)
                } else {
                    fan
                }
            }
            // Build 99, Item 6: ONE box height for every
            // tile in the grid (khTileBoxHeight) — build
            // 98's 168pt box let each fan's height read
            // differently by cover count.
            .frame(height: khTileBoxHeight)
            .frame(maxWidth: .infinity)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !badges.isEmpty {
                // .evb: a wrapping row of small bordered chips.
                KHFlowLayout(spacing: 4) {
                    ForEach(badges, id: \.self) { b in
                        Text(b)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .overlay {
                                Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                            }
                    }
                }
            }
        }
        .opacity(dimmed ? 0.55 : 1)
        .contentShape(Rectangle())
    }

    private var fan: some View {
        // Item L geometry kept: covers overlapped by 20pt,
        // flat, the middle cover on top, the fan centered
        // inside its own tile so nothing bleeds into the
        // neighbouring tile. Build 99, Items 6–8: the
        // heights come from khTileFanCoverHeights — the
        // center cover at the web's two-cover size (capped
        // so the box keeps exactly khTileBoxVPadding above
        // and below it), the side covers at
        // khTileSideRatio of the center so the middle comic
        // stands out (the web's round-8 fan rule).
        GeometryReader { geo in
            let urls = Array(fanURLs.prefix(3))
            let n = urls.count
            let hs = khTileFanCoverHeights(tileWidth: Double(geo.size.width))
            HStack(spacing: -20) {
                ForEach(Array(urls.enumerated()), id: \.offset) { i, url in
                    let h = (n >= 3 && i != 1) ? hs.side : hs.center
                    KHRemoteImage(urlString: url)
                        .frame(width: h * 2 / 3, height: h)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .zIndex(i == min(1, n - 1) ? 2 : 1)
                        .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 2)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// MARK: - Events tab

private struct ExploreEventsView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @State private var progress: [String: KHEventProgress] = [:]
    @State private var leads: [String: [String]] = [:]
    // Item 34 (Noah, Dec 30): the events tab renders in
    // pages — building a thousand-plus tiles (and resolving
    // every event's parts) up front is what made tab
    // switches lag. 60 events render initially; Show More
    // extends the page, and part resolution runs chunked
    // for the rendered range only.
    @State private var evLimit = 60
    // §7 EVF state (home.js EVF): sort + character multi-select
    // + decade, applied live; the sheet edits the same state.
    @State private var evfSort: KHEventSort = .newest
    @State private var evfChars: [String] = []
    @State private var evfDec: String = ""
    @State private var showEvfSheet = false

    private var evfFiltered: Bool { !evfChars.isEmpty || !evfDec.isEmpty }
    private var evfActive: Bool { evfFiltered || evfSort != .newest }

    /// Owned-part counts per event, computed once per data
    /// change in a chunked detached task (Item H #8): the
    /// web's evVisible rule hides events with nothing owned
    /// once the issues index has landed — the tab previously
    /// listed every r10 event, owned or not, and counted ALL
    /// parts on the tile. Nil until computed (the web shows
    /// everything until IIX lands, too).
    @State private var ownCounts: [String: Int]? = nil
    private var ownCountsKey: String {
        "\(store.events.count)|\(store.iixRaw != nil)|\(store.series.count)|\(store.generation)"
    }

    private var visibleEvents: [KHEvent] {
        guard let ownCounts else { return store.events }
        return store.events.filter { (ownCounts[$0.id] ?? 0) > 0 }
    }

    private var shown: [KHEvent] {
        // Item 8: no second search field here — the root
        // Explore search is the only one.
        khEvfSorted(khEvfFilter(visibleEvents, chars: evfChars, dec: evfDec),
                    sort: evfSort)
    }

    /// Tile detail count: owned parts once known (the web's
    /// evCount), the resolved page progress mid-flight, the
    /// raw part count only before any resolution.
    private func tileCount(_ ev: KHEvent) -> Int {
        if let ownCounts { return ownCounts[ev.id] ?? 0 }
        if let p = progress[ev.id] { return p.owned }
        return ev.o.count
    }

    private var pagedShown: [KHEvent] {
        Array(shown.prefix(evLimit))
    }

    /// More Events topics that actually match series
    /// (evfOther) — computed ONCE per data generation in a
    /// chunked task (item 34), never per body pass.
    @State private var moreMatched: [(name: String, rx: String, count: Int, fans: [(k: String, v: String?)])] = []

    /// KD event topics with no r10 namesake — the web's
    /// "More Events" section.
    private var moreTopics: [(name: String, rx: String)] {
        let r10 = Set(store.events.map { khNk($0.n) })
        return store.kdEvents
            .filter { !r10.contains(khNk($0.name)) }
            .map { (name: $0.name, rx: $0.rx) }
    }

    private var lites: [KHSeriesLite] {
        store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                // evFilterBar: Sort / Character / Year pills
                // (+ Clear when anything is non-default).
                HStack(spacing: 8) {
                    evfPill(title: evfSort == .newest ? "Newest"
                            : evfSort == .oldest ? "Oldest" : "A–Z",
                            icon: "arrow.up.arrow.down",
                            active: evfSort != .newest) { showEvfSheet = true }
                    evfPill(title: evfChars.isEmpty ? "Character"
                            : evfChars.count == 1 ? evfChars[0]
                            : "\(evfChars.count) characters",
                            icon: evfChars.isEmpty ? nil : "checkmark",
                            active: !evfChars.isEmpty,
                            clear: evfChars.isEmpty ? nil : { evfChars = [] }) {
                        showEvfSheet = true
                    }
                    evfPill(title: evfDec.isEmpty ? "Year" : evfDec,
                            icon: evfDec.isEmpty ? nil : "checkmark",
                            active: !evfDec.isEmpty,
                            clear: evfDec.isEmpty ? nil : { evfDec = "" }) {
                        showEvfSheet = true
                    }
                    if evfActive {
                        // The web's .fclr: borderless, system
                        // blue, no capsule.
                        Button {
                            evfSort = .newest; evfChars = []; evfDec = ""
                        } label: {
                            Text("Clear")
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 6)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255))
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)

                if evfSort == .az {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("A–Z (\(shown.count + (evfFiltered ? 0 : moreMatched.count)) \(shown.count + (evfFiltered ? 0 : moreMatched.count) == 1 ? "Event" : "Events"))")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                        LazyVGrid(columns: khEventTileColumns, alignment: .leading, spacing: 28) {
                            ForEach(pagedShown, id: \.id) { ev in
                                eventTile(ev)
                            }
                            if !evfFiltered {
                                ForEach(moreMatched, id: \.name) { topic in
                                    moreTile(topic)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                // Decade groups are built from the FULL
                // filtered list (Item H #8: the header counts
                // used to count only the 60-tile page, so a
                // decade with 80 events claimed 60 or fewer);
                // the render budget still pages the TILES:
                // sections render in order until the budget is
                // spent.
                let decadeGroups = evfSort == .az ? [] : khEvfGroups(shown)
                let budget = evLimit
                ForEach(Array(decadeGroups.enumerated()), id: \.offset) { gi, section in
                    let before = decadeGroups.prefix(gi).reduce(0) { $0 + $1.events.count }
                    if before < budget {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(section.decade) (\(section.events.count) \(section.events.count == 1 ? "Event" : "Events"))")
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                            LazyVGrid(columns: khEventTileColumns, alignment: .leading, spacing: 28) {
                                ForEach(Array(section.events.prefix(max(0, budget - before))), id: \.id) { ev in
                                    NavigationLink {
                                        NativeEventView(id: ev.id)
                                    } label: {
                                        KHExploreTile(
                                            title: khEvName(ev),
                                            detail: ev.pub + " · " + khEventYearsText(ev) + " · \(tileCount(ev)) Issues",
                                            imageURL: nil,
                                            fanURLs: (leads[ev.id] ?? []).compactMap {
                                                store.coverCardURL(path: $0) ?? store.coverURL(path: $0)
                                            },
                                            dimmed: (progress[ev.id]?.owned ?? 0) == 0 && !progress.isEmpty,
                                            badges: ev.b)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }

                if !evfFiltered && evfSort != .az && !moreMatched.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("More Events")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                        LazyVGrid(columns: khEventTileColumns, alignment: .leading, spacing: 28) {
                            ForEach(moreMatched, id: \.name) { topic in
                                NavigationLink {
                                    NativeTopicView(name: topic.name, rx: topic.rx)
                                } label: {
                                    KHExploreTile(
                                        title: topic.name,
                                        detail: "\(topic.count) Series",
                                        imageURL: nil,
                                        fanURLs: topic.fans.map { f in
                                            store.cardCoverURL(k: f.k, v: f.v) ?? ""
                                        },
                                        dimmed: false)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                if shown.isEmpty && evfFiltered {
                    // evf-empty: nothing matches the filters.
                    VStack(spacing: 10) {
                        Text("No events match")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("Nothing for \(evfWhatText).")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.65))
                        Button {
                            evfSort = .newest; evfChars = []; evfDec = ""
                        } label: {
                            Text("Clear filters")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                }
                if shown.count > evLimit {
                    // Item 34: page the events in as the
                    // user asks for more instead of building
                    // the whole list up front.
                    Button {
                        evLimit += 60
                    } label: {
                        Text("Show More Events (\(shown.count - evLimit))")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 8)
        }
        .sheet(isPresented: $showEvfSheet) {
            KHEventFilterSheet(events: visibleEvents,
                               otherCount: moreMatched.count,
                               sort: $evfSort, chars: $evfChars, dec: $evfDec)
        }
        .task(id: ownCountsKey) {
            // Item H #8: owned counts for every event,
            // chunked with yields (the engine caches per
            // generation, so a re-run after new data is
            // mostly cache hits). Published once, complete —
            // the tab shows everything until then (the web's
            // pre-IIX behaviour).
            guard !store.events.isEmpty else { return }
            let engine = KHSearchEngine(store: store)
            var out: [String: Int] = [:]
            var n = 0
            for ev in store.events {
                if Task.isCancelled { return }
                out[ev.id] = engine.evState(ev).own.count
                n += 1
                if n % 16 == 0 { await Task.yield() }
            }
            if !Task.isCancelled { ownCounts = out }
        }
        .task(id: evLimit) {
            // Item 34: resolve parts ONLY for the rendered
            // page of events, in small chunks with yields so
            // the tab switch never blocks on it.
            let want = pagedShown
            if want.allSatisfy({ progress[$0.id] != nil }) { return }
            let engine = KHSearchEngine(store: store)
            var p = progress
            var l = leads
            var n = 0
            for event in want where p[event.id] == nil {
                let resolved = event.o.map { engine.evPartPath($0) }
                p[event.id] = khEventProgress(resolved: resolved, reads: store.readsBooks)
                l[event.id] = resolved.compactMap { $0 }
                n += 1
                if n % 8 == 0 {
                    progress = p
                    leads = l
                    await Task.yield()
                }
            }
            progress = p
            leads = l
        }
        .onChange(of: evfSort) { _, _ in evLimit = 60 }
        .onChange(of: evfChars) { _, _ in evLimit = 60 }
        .onChange(of: evfDec) { _, _ in evLimit = 60 }
        .task(id: store.generation) {
            // The More Events match counts: one matchAll per
            // topic over the whole library — chunked with
            // yields so it never blocks a tab switch.
            if !moreMatched.isEmpty { return }
            let topics = moreTopics
            let nbr = nameByRegex
            let ls = lites
            var out: [(name: String, rx: String, count: Int, fans: [(k: String, v: String?)])] = []
            var n = 0
            for t in topics {
                let m = KHNameMatch.matchAll(rx: t.rx, nameByRegex: nbr, series: ls)
                if !m.isEmpty {
                    out.append((name: t.name, rx: t.rx, count: m.count,
                                fans: m.prefix(3).map { (k: $0.k, v: $0.v) }))
                }
                n += 1
                if n % 10 == 0 { await Task.yield() }
            }
            moreMatched = out
        }
    }

    private var nameByRegex: [String: String] {
        var nbr: [String: String] = [:]
        for e in store.kdChars + store.kdEvents where nbr[e.rx] == nil { nbr[e.rx] = e.name }
        return nbr
    }

    /// The empty state's "Nothing for X in the Y" phrase.
    private var evfWhatText: String {
        let what = [evfChars.isEmpty ? "" : evfChars.joined(separator: " or "),
                    evfDec.isEmpty ? ""
                        : (evfDec == "Before 1990" ? "before 1990" : "the " + evfDec)]
            .filter { !$0.isEmpty }
        return what.joined(separator: " in ")
    }

    /// Item B: the web's .fp filter pill (home.css): 12pt
    /// horizontal padding, 14pt semibold, 1pt white-16%
    /// border on white-6% when idle, solid white with
    /// black text when active. Build 99, Item 5: the
    /// capsule is exactly khExploreChipHeight (the tab
    /// chips' height); the hit area reaches 44pt via clear
    /// vertical padding OUTSIDE the capsule.
    private func evfPill(title: String, icon: String?, active: Bool,
                         clear: (() -> Void)? = nil,
                         action: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 5) {
                    if let icon {
                        Image(systemName: icon == "checkmark" ? "checkmark" : icon)
                            .font(.system(size: 12, weight: .bold))
                    }
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    if clear == nil {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .opacity(0.8)
                    }
                }
                .padding(.leading, 12)
                .padding(.trailing, clear == nil ? 12 : 4)
                // Build 99, Item 5: the capsule is EXACTLY
                // the shared chip height — build 98 put
                // +5pt of hit padding INSIDE the capsule
                // background, rendering the pills 48pt
                // against the tab chips' 38. The hit area
                // now lives OUTSIDE the capsule (below).
                .frame(height: khExploreChipHeight)
                .contentShape(Rectangle())
            }
            if let clear {
                Button(action: clear) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 26, height: khExploreChipHeight)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Clear \(title)")
            }
        }
        .background(active ? Color.white : Color.white.opacity(0.06), in: Capsule())
        .overlay {
            if !active {
                Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1)
            }
        }
        .foregroundStyle(active ? Color.black : Color.white)
        // Hit area 44pt total, OUTSIDE the capsule — the
        // visible pill stays exactly khExploreChipHeight.
        .padding(.vertical, 3)
        .buttonStyle(.plain)
    }

    private func eventTile(_ ev: KHEvent) -> some View {
        NavigationLink {
            NativeEventView(id: ev.id)
        } label: {
            KHExploreTile(
                title: khEvName(ev),
                detail: ev.pub + " · " + khEventYearsText(ev) + " · \(tileCount(ev)) Issues",
                imageURL: nil,
                fanURLs: (leads[ev.id] ?? []).compactMap {
                    store.coverCardURL(path: $0) ?? store.coverURL(path: $0)
                },
                dimmed: (progress[ev.id]?.owned ?? 0) == 0 && !progress.isEmpty,
                badges: ev.b)
        }
        .buttonStyle(.plain)
    }

    private func moreTile(_ topic: (name: String, rx: String, count: Int, fans: [(k: String, v: String?)])) -> some View {
        // Fans and count come from the cached moreMatched
        // computation (item 34) — no matchAll in the body.
        NavigationLink {
            NativeTopicView(name: topic.name, rx: topic.rx)
        } label: {
            KHExploreTile(
                title: topic.name,
                detail: "\(topic.count) Series",
                imageURL: nil,
                fanURLs: topic.fans.map { f in
                    store.cardCoverURL(k: f.k, v: f.v) ?? ""
                },
                dimmed: false)
        }
        .buttonStyle(.plain)
    }
}

/// §7: the EVF filter sheet (evfSheetHtml) — Sort by / Year
/// (by start year) / Character (multi-select with counts and
/// search), live-applied like the web's evfApply, with Reset,
/// Clear all, and the "Show N Events" apply button.
private struct KHEventFilterSheet: View {
    let events: [KHEvent]
    let otherCount: Int
    @Binding var sort: KHEventSort
    @Binding var chars: [String]
    @Binding var dec: String
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var more = false

    private var active: Bool { !chars.isEmpty || !dec.isEmpty || sort != .newest }
    private var showCount: Int {
        khEvfCount(events, chars: chars, dec: dec, otherCount: otherCount)
    }
    private var charCounts: [(name: String, count: Int)] {
        khEvfCharCounts(events, dec: dec, selected: chars)
    }
    private var shownChars: [(name: String, count: Int)] {
        let all = charCounts
        if !q.isEmpty {
            let needle = q.trimmingCharacters(in: .whitespaces).lowercased()
            return all.filter { $0.name.lowercased().contains(needle) }
        }
        if !more && all.count > 6 {
            var top = Array(all.prefix(5))
            for c in chars where !top.contains(where: { $0.name == c }) {
                if let f = all.first(where: { $0.name == c }) { top.append(f) }
            }
            return top
        }
        return all
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Sort by", selection: $sort) {
                        Text("Newest first").tag(KHEventSort.newest)
                        Text("Oldest first").tag(KHEventSort.oldest)
                        Text("Title A–Z").tag(KHEventSort.az)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Sort by")
                }
                Section {
                    KHFlowLayout(spacing: 8) {
                        decChip("", label: "All years")
                        ForEach(khEvDecades, id: \.self) { d in
                            decChip(d, label: "\(d) \(khEvfFilter(events, chars: chars, dec: d).count)")
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                } header: {
                    Text("Year · by start year")
                }
                Section {
                    // Item B: the web's .sinp search field
                    // (38pt, 11pt radius, white 9% fill, 11pt
                    // padding, magnifier at the left in the
                    // sheet's gray).
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15))
                            .foregroundStyle(Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255))
                        TextField("Search characters", text: $q)
                            .foregroundStyle(.white)
                            .font(.system(size: 16))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .padding(.horizontal, 11)
                    .frame(minHeight: 38)
                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 11))
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                    .listRowBackground(Color.clear)
                    if shownChars.isEmpty {
                        Text("No characters match \u{201C}\(q.trimmingCharacters(in: .whitespaces))\u{201D}")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        KHFlowLayout(spacing: 8) {
                            ForEach(shownChars, id: \.name) { c in
                                charChip(c.name, count: c.count)
                            }
                            if q.isEmpty && charCounts.count > 6 {
                                Button {
                                    more.toggle()
                                } label: {
                                    Text(more ? "Less" : "More…")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .padding(.horizontal, 12)
                                        .frame(height: 32)
                                        .background(Color.white.opacity(0.07), in: Capsule())
                                        .overlay {
                                            Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1)
                                        }
                                        .foregroundStyle(.white)
                                        .padding(.vertical, 6)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                    }
                } header: {
                    Text("Character · tap to pick more than one")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(khBG)
            .navigationTitle("Filter & Sort")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        sort = .newest; chars = []; dec = ""; q = ""
                    }
                    .disabled(!active)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(showCount == 0 ? "No Matching Events"
                             : "Show \(showCount) \(showCount == 1 ? "Event" : "Events")")
                            .fontWeight(.semibold)
                    }
                    .disabled(showCount == 0)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Clear all") {
                        sort = .newest; chars = []; dec = ""; q = ""
                    }
                    .disabled(!active)
                }
            }
        }
        .presentationDetents([.large])
    }

    /// Item B: the web's .ch chip (home.css): 32pt tall,
    /// 12pt horizontal padding, 13.5pt semibold, 1pt white-14%
    /// border on white-7% idle, solid white with black text
    /// when on. The hit area reaches 44pt via clear vertical
    /// padding around the capsule.
    private func decChip(_ d: String, label: String) -> some View {
        let on = dec == d
        return Button {
            dec = d
        } label: {
            HStack(spacing: 5) {
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                Text(label).font(.system(size: 13.5, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(on ? Color.white : Color.white.opacity(0.07), in: Capsule())
            .overlay {
                if !on { Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1) }
            }
            .foregroundStyle(on ? Color.black : Color.white)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func charChip(_ name: String, count: Int) -> some View {
        let on = chars.contains(name)
        return Button {
            if on { chars.removeAll { $0 == name } } else { chars.append(name) }
        } label: {
            HStack(spacing: 5) {
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                Text(name).font(.system(size: 13.5, weight: .semibold))
                Text("\(count)").font(.system(size: 13.5, weight: .medium)).opacity(0.55)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(on ? Color.white : Color.white.opacity(0.07), in: Capsule())
            .overlay {
                if !on { Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1) }
            }
            .foregroundStyle(on ? Color.black : Color.white)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Characters tab

private struct ExploreCharactersView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    /// The tiles, computed off the main actor, chunked, and
    /// keyed on the inputs the computation actually reads.
    ///
    /// Bug 1 (Dec 30, build 86 on device): this tab showed
    /// nothing, indefinitely. Two compounding defects:
    /// (1) kdChars comes ONLY from the pitches dataset, and
    /// when that fetch failed (the D1-overload window) the
    /// old store pipeline skipped secondaries entirely, so
    /// kdChars stayed empty for the life of the process —
    /// and this view had no empty/error state at all, just
    /// an empty grid forever. (2) The compute was keyed on
    /// store.generation, which bumps on EVERY dataset load,
    /// so the synchronous main-actor compute (ratings engine
    /// + a matchAll per character over the whole library)
    /// restarted on every bump during startup. The fix:
    /// inputs-keyed detached compute with yields and
    /// cancellation checks, a loading state, and a real
    /// error + Retry state when the character data genuinely
    /// failed (the store now also retries pitches with
    /// backoff and once more after the load, so the tab
    /// recovers on its own when the backend clears).
    @State private var entries: [(name: String, rx: String, matches: [KHSeriesLite])] = []
    @State private var computing = false
    /// Item H #2: set when a compute overruns its budget —
    /// the error state must be reachable even when kdChars
    /// is non-empty (the old branch required kdChars empty,
    /// so a starved series list or a stuck compute spun
    /// forever with no way out).
    @State private var computeFailed = false
    /// Cached ratings factors across compute attempts
    /// (Item H #2): rebuilding the ratings engine (rMaps
    /// over the whole library) was the most expensive part
    /// of every attempt, and attempts restart whenever any
    /// input count moves during startup. The factors depend
    /// only on ratings + issues + series, so they are cached
    /// under that key and reused when only kdChars/kdEvents
    /// changed.
    @State private var factorCache: (key: String, factors: [String: Double])? = nil

    /// The inputs the tile computation actually reads. The
    /// task restarts only when one of these changes — not on
    /// every generation bump.
    private var inputsKey: String {
        "\(store.kdChars.count)|\(store.kdEvents.count)|\(store.series.count)|\(store.iss?.count ?? -1)|\(store.ratingsRaw.count)"
    }
    private var factorKey: String {
        "\(store.ratingsRaw.count)|\(store.iss?.count ?? -1)|\(store.series.count)"
    }

    var body: some View {
        Group {
            if !entries.isEmpty {
                ScrollView {
                    LazyVGrid(columns: khTileColumns, alignment: .leading, spacing: 16) {
                        ForEach(entries, id: \.name) { entry in
                            NavigationLink {
                                NativeCharView(name: entry.name, rx: entry.rx)
                            } label: {
                                KHExploreTile(
                                    title: entry.name,
                                    detail: "\(entry.matches.count) series",
                                    imageURL: store.charArtURL(name: entry.name),
                                    fanURLs: entry.matches.prefix(3).map { s in
                                        store.cardCoverURL(k: s.k, v: s.v) ?? ""
                                    },
                                    dimmed: false)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            } else if (store.kdChars.isEmpty || store.series.isEmpty || computeFailed) && store.secondaryLoaded {
                // The character data genuinely failed to load
                // (pitches), or the series list did, or the
                // compute overran. Say so, and offer the
                // retry — never an endless blank grid.
                VStack(spacing: 14) {
                    Text("Characters couldn't load.")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("The character data comes with the pitches download, which the server didn't deliver. Your other tabs are unaffected.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                    Button("Retry") { computeFailed = false; store.retry() }
                        .buttonStyle(.bordered)
                        .tint(.white)
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(.white)
                    Text("Loading characters…")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: inputsKey) {
            guard !store.kdChars.isEmpty, !store.series.isEmpty else { return }
            // Snapshot the inputs as values; the heavy work
            // runs detached from the main actor.
            let seriesRaw = store.series
            let chars = store.kdChars
            let events = store.kdEvents
            let iss = store.iss
            let ratings = store.ratingsRaw
            let covers = store.covers
            let cachedFactors = factorCache?.key == factorKey ? factorCache?.factors : nil
            let fKey = factorKey
            computing = true
            computeFailed = false
            // Item H #2: publish INCREMENTALLY — matched
            // chunks stream in and render as they land
            // (in kdChars order), then the final ordered
            // result replaces them in web tile order. A
            // 25-second budget bounds the wait: on overrun
            // the error state shows (entries stay empty)
            // instead of an endless spinner, and the
            // detached compute is cancelled.
            let stream = AsyncStream<(chunk: [(name: String, rx: String, matches: [KHSeriesLite])],
                                      final: [(name: String, rx: String, matches: [KHSeriesLite])]?,
                                      factors: [String: Double]?)> { continuation in
                let worker = Task.detached(priority: .userInitiated) {
                    let ls = seriesRaw.filter { !$0.dup }.map { row in
                        KHSeriesLite(d: row.d, n: row.n, p: row.p, c: row.c, k: row.k, v: row.v,
                                     lg: row.lg, f: row.f, m: row.m, one: row.one, ni: row.ni,
                                     nb: row.nb, dup: row.dup, deep: row.deep,
                                     hasCover: covers[row.k] != nil || (row.v != nil && row.v != "0"))
                    }
                    var nbr: [String: String] = [:]
                    for e in chars + events where nbr[e.rx] == nil { nbr[e.rx] = e.name }
                    var matched: [(name: String, rx: String, matches: [KHSeriesLite])] = []
                    matched.reserveCapacity(chars.count)
                    for (i, c) in chars.enumerated() {
                        if Task.isCancelled { continuation.finish(); return }
                        matched.append((name: c.name, rx: c.rx,
                                        matches: KHNameMatch.matchAll(rx: c.rx, nameByRegex: nbr, series: ls)))
                        if i % 16 == 15 {
                            continuation.yield((chunk: Array(matched.suffix(16)), final: nil, factors: nil))
                            await Task.yield()
                        }
                    }
                    if Task.isCancelled { continuation.finish(); return }
                    // Ratings factors: the cache when its key
                    // still matches, else a fresh engine whose
                    // factors are handed back for caching.
                    var factors = cachedFactors
                    var freshFactors: [String: Double]? = nil
                    if factors == nil {
                        let credits: [String: KHIssueCredits] = (iss ?? [:]).mapValues {
                            KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover)
                        }
                        let eng = KHRatingsEngine(
                            ratings: ratings, series: ls,
                            chars: chars.map { (name: $0.name, rx: $0.rx) },
                            events: events.map { (name: $0.name, rx: $0.rx) },
                            issues: credits)
                        var f: [String: Double] = [:]
                        for c in chars { f[c.name] = eng.charFactor(c.name) }
                        factors = f
                        freshFactors = f
                    }
                    let order = khCharTileOrder(matched.map { (name: $0.name, count: $0.matches.count) },
                                                factor: { factors?[$0] ?? 1 })
                    let byName = Dictionary(matched.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
                    continuation.yield((chunk: [], final: order.compactMap { byName[$0] }, factors: freshFactors))
                    continuation.finish()
                }
                continuation.onTermination = { _ in worker.cancel() }
            }
            // Soft budget: chunks keep publishing past it
            // (content on screen beats a hard cut-off), but
            // if NOTHING has landed 25s in, the wait is over
            // — drop the stream (its termination cancels the
            // worker) and surface the error state.
            let started = Date()
            var sawFinal = false
            for await part in stream {
                if let fresh = part.factors {
                    factorCache = (key: fKey, factors: fresh)
                }
                if let final = part.final {
                    entries = final
                    sawFinal = true
                } else if !part.chunk.isEmpty {
                    entries += part.chunk
                }
                if entries.isEmpty && Date().timeIntervalSince(started) > 25 {
                    break
                }
            }
            computing = false
            if !sawFinal && entries.isEmpty && !Task.isCancelled {
                computeFailed = true
            }
        }
    }
}

// MARK: - Locations tab

private struct ExploreLocationsView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    /// Cached per generation (item 34) — no matchAll in the
    /// body.
    @State private var matches: [String: [KHSeriesLite]] = [:]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: khTileColumns, alignment: .leading, spacing: 16) {
                ForEach(store.r9Locations, id: \.id) { loc in
                    let m = matches[loc.id] ?? []
                    NavigationLink {
                        NativeLocView(loc: loc)
                    } label: {
                        KHExploreTile(
                            title: loc.n,
                            detail: "\(m.count) Series",
                            imageURL: store.locArtURL(id: loc.id),
                            fanURLs: m.sorted { $0.c > $1.c }.prefix(3).map { s in
                                store.cardCoverURL(k: s.k, v: s.v) ?? ""
                            },
                            dimmed: m.isEmpty)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .task(id: store.generation) {
            let ls = store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
            var nbr: [String: String] = [:]
            for e in store.kdChars + store.kdEvents where nbr[e.rx] == nil { nbr[e.rx] = e.name }
            var out: [String: [KHSeriesLite]] = [:]
            for loc in store.r9Locations {
                out[loc.id] = KHNameMatch.matchAll(rx: loc.rx, nameByRegex: nbr, series: ls)
            }
            matches = out
        }
    }
}


// MARK: - Character page (§10, openChar / paintChar)

struct KHCharCfRequest: Identifiable {
    let id = UUID()
    var items: [KHCoverFlowItem]
    var start: Int = 0
}

/// Item M: the character page's derived collections,
/// computed ONCE per data generation (see computeModel on
/// NativeCharView). The page opens instantly from cheap
/// lookups; these fill in when the model lands.
struct KHCharModel {
    var matched: [KHSeriesLite]
    var debutResolved: String?
    var gi: Int
    var kidIndices: [Int]
    var evKids: [KHOrderKid]
    var cpaths: [String]
    var cev: [KHEvent]
    var tlData: [KHCharTlItem]
    var coBase: (chs: [KHCoChapter], items: [KHCoRow])
    var coSide: (chs: [KHCoChapter], items: [KHCoRow])
    var latest: String?
}

struct NativeCharView: View {
    let name: String
    let rx: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var mode: String? = nil
    @State private var sideStories = false
    @State private var showPowers = false
    @State private var lightbox = false
    @State private var cf: KHCharCfRequest? = nil
    @State private var openChapters: Set<String> = []
    @State private var shownInChapter: [String: Int] = [:]
    @State private var tlOrder = "new"
    @State private var tlEra = "All"
    @State private var tlOpen: Set<String> = []
    @State private var tlAll: Set<String> = []
    @State private var scrollTarget: String? = nil
    @State private var eventScrollRegistry = KHCharScrollRegistry()
    @State private var orderPush: Int? = nil
    /// Item M: the derived page model (nil while computing).
    @State private var model: KHCharModel? = nil
    @AppStorage("kh.fmt") private var fmt = "all"
    /// The shared List/Cover mode (Item F.6): the character
    /// page's Series list gets the same toggle + persistence
    /// as the Library's series lists.
    @AppStorage(KHLibraryViewMode.defaultsKey) private var libModeRaw: String = KHLibraryViewMode.cover.rawValue
    private var libMode: KHLibraryViewMode {
        KHLibraryViewMode(rawValue: libModeRaw) ?? .cover
    }

    private var engine: KHSearchEngine { KHSearchEngine(store: store) }
    private var lites: [KHSeriesLite] {
        store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
    }
    private var nameByRegex: [String: String] {
        var nbr: [String: String] = [:]
        for e in store.kdChars + store.kdEvents where nbr[e.rx] == nil { nbr[e.rx] = e.name }
        return nbr
    }
    private var m: [KHSeriesLite] {
        KHNameMatch.matchAll(rx: rx, nameByRegex: nameByRegex, series: lites)
    }
    private var fact: KHCharFact? { store.r9CharFacts[name] }
    private var note: KHCharNote? { store.notesCh[name] }
    private var intro: String? {
        if let h = note?.h, !h.isEmpty { return h }
        return store.charIntros[name]
    }
    private var portraitURL: String? {
        store.charArtURL(name: name) ?? store.charImages[name]
    }
    private func dirYear(_ dir: String) -> Int {
        let r = dir.range(of: "\\((19|20)\\d\\d\\)", options: .regularExpression)
        guard let r else { return 0 }
        return Int(dir[r].dropFirst().dropLast()) ?? 0
    }
    private var debut: KHDebut? { khDebutFor(name) }
    // Item M: model-backed accessors — the derivations
    // live in computeModel() now; these just read the
    // landed model (empty until it arrives).
    private var debutResolved: String? { model?.debutResolved }
    private var gi: Int { model?.gi ?? -1 }
    private var kidIndices: [Int] { model?.kidIndices ?? [] }
    private var evKids: [KHOrderKid] { model?.evKids ?? [] }
    private func seriesRel(_ dir: String) -> String {
        if let y = store.yrs?[dir] {
            let best = y.values.map { $0.a }.filter { !$0.isEmpty }.min()
            if let best { return best }
        }
        let lite = store.series.first { $0.d == dir }
        let yr = lite.map { dirYear($0.d) } ?? 0
        return yr > 0 ? "\(yr)-01-01" : "9999-01-01"
    }
    private var cpaths: [String] { model?.cpaths ?? [] }
    private var isX: Bool { store.curatedDef(for: name) != nil }
    private var coResult: (chs: [KHCoChapter], items: [KHCoRow]) {
        let result: (chs: [KHCoChapter], items: [KHCoRow]) = sideStories ? (model?.coSide ?? ([], [])) : (model?.coBase ?? ([], []))
        #if targetEnvironment(simulator) && DEBUG
        // Visual fixture only; never writes reading progress.
        if ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotProgress") {
            var chs = result.chs
            for i in chs.indices {
                chs[i].done = i == 0
                if i == 0 { chs[i].read = chs[i].items.count }
                else if i == 1 { chs[i].read = chs[i].items.count > 1 ? chs[i].items.count / 2 : 0 }
                else { chs[i].read = 0 }
            }
            return (chs, result.items)
        }
        #endif
        return result
    }
    private func resolveCo(incSide: Bool, lites: [KHSeriesLite],
                           engine eng: KHSearchEngine) -> (chs: [KHCoChapter], items: [KHCoRow]) {
        guard let def = store.curatedDef(for: name), let iss = store.iss else {
            return ([], [])
        }
        return khCoResolve(def, xo: store.r9XO, incSide: incSide,
            owned: { store.curatedOwned($0) },
            dirFiles: { dir in store.curatedDirFiles(dir) },
            ordPaths: { ordName in
                guard let g = store.curatedOrder(ordName) else { return [] }
                return eng.ordOwned(g).map { khFullPath($0) }
            },
            rxDirs: { pattern in
                guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
                return lites.filter { lite in
                    if lite.m { return false }
                    let rel = lite.d.hasPrefix(khComicsRoot)
                        ? String(lite.d.dropFirst(khComicsRoot.count)) : lite.d
                    return re.firstMatch(in: rel, range: NSRange(rel.startIndex..., in: rel)) != nil
                }.map { lite in
                    lite.d.hasPrefix(khComicsRoot)
                        ? String(lite.d.dropFirst(khComicsRoot.count)) : lite.d
                }
            },
            isDone: { store.readsDone.contains($0) })
    }
    private var cev: [KHEvent] { model?.cev ?? [] }
    private var charTlData: [KHCharTlItem] {
        var data = model?.tlData ?? []
        #if targetEnvironment(simulator) && DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotProgress") {
            for i in data.indices {
                let position = tlOrder == "new" ? data.count - 1 - i : i
                data[i].done = position == 0
                if position == 0 { data[i].read = max(1, data[i].total); data[i].total = max(1, data[i].total) }
                else if position == 1 {
                    data[i].total = max(2, data[i].total)
                    data[i].read = data[i].total / 2
                } else { data[i].read = 0 }
            }
        }
        #endif
        return data
    }

    /// Item M: compute the page model ONCE per data
    /// generation. Mirrors the old computed properties
    /// exactly, with the quadratic pieces replaced by
    /// one-pass indexes (khBooksByDir). Runs in a .task
    /// after first paint — the page is already on screen.
    private func computeModel() -> KHCharModel {
        let eng = KHSearchEngine(store: store)
        let litesNow = lites
        let matched = KHNameMatch.matchAll(rx: rx, nameByRegex: nameByRegex, series: litesNow)
        let issNow = store.iss ?? [:]
        let booksMap = khBooksByDir(Array(issNow.keys))
        var debutRes: String? = nil
        if let d = debut, store.iss != nil {
            let cands: [(dir: String, name: String, year: Int, books: [String])] =
                store.series.filter { $0.p == "Marvel" }.map { row in
                    let lite = khExploreLite(row, store: store)
                    return (dir: row.d, name: row.n, year: dirYear(row.d),
                            books: khQuickBooks(dir: row.d, booksByDir: booksMap, lite: lite) ?? [])
                }
            debutRes = khResolveDebut(d, series: cands)
        }
        let key = note?.o.isEmpty == false ? note!.o : name
        var g = -1, bestCount = -1
        for (i, gr) in store.orders.enumerated() where gr.n == key {
            if gr.p.count > bestCount { bestCount = gr.p.count; g = i }
        }
        var kids: [Int] = []
        var evk: [KHOrderKid] = []
        if g >= 0 {
            let counts = store.orders.map { eng.ordOwned($0).count }
            kids = khOrdKids(store.orders, gi: g, ownedCounts: counts)
            evk = kids.map { i in
                let gr = store.orders[i]
                return KHOrderKid(index: i, title: gr.n, blurb: gr.b ?? "",
                                  ownedPaths: eng.ordOwned(gr).map { khFullPath($0) })
            }
        }
        var cp: [String] = []
        if store.iss != nil {
            let base = g >= 0 ? eng.ordOwned(store.orders[g]).map { khFullPath($0) } : []
            var evOf: [String: Int] = [:]
            for kid in evk {
                for pth in kid.ownedPaths where evOf[pth] == nil { evOf[pth] = kid.index }
            }
            let adds: [(rel: String, year: Int, name: String, books: [String])] = matched.map { lite in
                (rel: seriesRel(lite.d), year: dirYear(lite.d), name: lite.n,
                 books: khQuickBooks(dir: lite.d, booksByDir: booksMap, lite: lite) ?? [])
            }
            cp = khCharOrderFrom(base: base, adds: adds, evOf: evOf) { pth in
                let rel = pth.hasPrefix(khComicsRoot) ? String(pth.dropFirst(khComicsRoot.count)) : pth
                if let dd = issNow[rel]?.date, !dd.isEmpty { return dd }
                let y = khCfExtractYear(pth, iss: issNow, yrs: store.yrs)
                if y > 0 { return "\(y)-01-01" }
                return seriesRel(khDirOf(pth))
            }
        }
        let cevNow = khEvsForChar(store.events, name: name, rx: rx) {
            eng.evState($0).own.count
        }
        let tl: [KHCharTlItem]
        if !cevNow.isEmpty {
            tl = khBuildCharTimelineData(cevNow,
                state: { ev in
                    let st = eng.evState(ev)
                    return (paths: st.paths, own: st.own)
                },
                isDone: { store.readsDone.contains($0) },
                leadCover: { eng.evLead($0).first })
        } else {
            tl = khBuildKidTimelineData(
                kids.map { (index: $0, group: store.orders[$0],
                            own: eng.ordOwned(store.orders[$0]).map { khFullPath($0) }) },
                isDone: { store.readsDone.contains($0) },
                extractYear: { khCfExtractYear($0, iss: issNow, yrs: store.yrs) },
                yearRange: { khCfYearRange($0, iss: issNow, yrs: store.yrs) })
        }
        let coBase = resolveCo(incSide: false, lites: litesNow, engine: eng)
        let coSide = resolveCo(incSide: true, lites: litesNow, engine: eng)
        let latestPath = khLatestPath(matched, yrsLatest: store.yrsLatest) { dirYear($0.d) }
        return KHCharModel(matched: matched, debutResolved: debutRes, gi: g,
                           kidIndices: kids, evKids: evk, cpaths: cp,
                           cev: cevNow, tlData: tl,
                           coBase: coBase, coSide: coSide, latest: latestPath)
    }
    private var hasOrder: Bool { isX || gi >= 0 || !cpaths.isEmpty }
    private var hasEv: Bool { !evKids.isEmpty || !cev.isEmpty }
    private var activeMode: String {
        let want = mode ?? (hasOrder ? "order" : "az")
        if want == "order" && !hasOrder { return "az" }
        if want == "events" && !hasEv { return hasOrder ? "order" : "az" }
        return want
    }
    private var latest: String? { model?.latest }
    private func started(_ p: String) -> Bool {
        guard let st = store.readsBooks[p] else { return false }
        return !st.done && st.page > 1
    }
    private func ctaForPaths(_ paths: [String]) -> (path: String, label: String)? {
        if let p = paths.first(where: { started($0) }) {
            return (p, khReadLabel(started: true, path: p))
        }
        if let p = paths.first(where: { !store.readsDone.contains($0) }) {
            return (p, khReadLabel(started: false, path: p))
        }
        if let p = paths.first {
            return (p, "Read Again")
        }
        return nil
    }
    private var cta: (path: String, label: String)? {
        switch activeMode {
        case "order":
            if isX { return khCoCta(store.curatedDef(for: name), items: coResult.items) { store.readsDone.contains($0) } }
            return ctaForPaths(cpaths)
        case "events":
            if isX { return khCoCta(store.curatedDef(for: name), items: coResult.items) { store.readsDone.contains($0) } }
            return ctaForPaths(cpaths)
        default:
            let first = m.sorted {
                let y0 = dirYear($0.d), y1 = dirYear($1.d)
                return y0 != y1 ? y0 < y1 : khNatCmp($0.n, $1.n)
            }.first
            guard let f = first?.f else { return nil }
            return (f, "Start Reading: " + (first?.n ?? ""))
        }
    }
    private var roRecord: (name: String, paths: [String])? {
        if isX {
            let paths = (model?.coSide.items ?? []).map { $0.path }
            return paths.isEmpty ? nil : (name, paths)
        }
        return cpaths.isEmpty ? nil : (name, cpaths)
    }
    private func openBook(_ p: String) {
        if let rec = roRecord {
            khOpenIssueFromOrder(p, groupName: rec.name, paths: rec.paths, router: router)
        } else {
            khOpenIssue(p, router: router) {}
        }
    }

    /// Build 99, Item 9: the Start button's visible label —
    /// the web's readLabel for the CTA's book ("Start
    /// Reading #30" / "Continue Reading #30"), or "Read
    /// Again" when the CTA says so. The model's long label
    /// ("Start Reading: <series>") is NOT what the button
    /// shows; it stays as the accessibility name.
    private var ctaButtonLabel: String {
        guard let cta else { return "" }
        if cta.label == "Read Again" { return "Read Again" }
        return khReadLabel(started: khPartRead(store.readsBooks[cta.path]),
                           path: cta.path)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if showPowers {
                        powersBox
                    }
                    if let cta {
                        // Build 99, Item 9 (Noah): the Start
                        // button is the web's .b-pri — a
                        // white pill, black text, ONE line:
                        // "Start Reading #30" (the web's
                        // readLabel), never the two-line
                        // "Start Here: <series> #30" blue
                        // block. The long label stays as the
                        // accessibility name.
                        Button { openBook(cta.path) } label: {
                            Text(ctaButtonLabel)
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(.horizontal, 22)
                                .frame(height: 44)
                                .background(Color.white, in: Capsule())
                                .foregroundStyle(.black)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(cta.label)
                    }
                    if let intro {
                        Text(intro).font(.body).foregroundStyle(.white.opacity(0.85))
                    }
                    facts
                    // Item M: the model-backed sections
                    // fill in when the model lands — the
                    // page itself opened instantly.
                    if model == nil {
                        HStack(spacing: 8) {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                            Text("Loading series, reading order and events…")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    } else {
                        appearances
                        modeTabs
                        modeBody
                        teamSections
                    }
                    placesChips
                }
                .padding(16)
            }
            .onChange(of: scrollTarget) { _, t in
                scrollToTarget(proxy, t)
            }
            #if targetEnvironment(simulator) && DEBUG
            .task {
                let args = ProcessInfo.processInfo.arguments
                guard args.contains("-ComicsScreenshotProgress") else { return }
                for _ in 0..<40 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if Task.isCancelled { return }
                    guard model != nil else { continue }
                    let order = args.contains("-ComicsScreenshotProgressOrder")
                    mode = order ? "order" : "events"
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    proxy.scrollTo("kh-progress-screenshot-anchor", anchor: .top)
                }
            }
            #endif
        }
        .background(khBG)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $lightbox) {
            ZStack {
                Color.black.ignoresSafeArea()
                KHRemoteImage(urlString: portraitURL)
                    .aspectRatio(contentMode: .fit)
                    .onTapGesture { lightbox = false }
            }
        }
        .sheet(item: $cf) { req in
            KHCoverFlowView(items: req.items, startIndex: req.start) { item in
                cf = nil
                if let eid = item.eventId {
                    // Item 29: the appearances Cover Flow's
                    // onSelect, as on the web — switch to
                    // Events mode and scroll to that event's
                    // card (not off to a separate page).
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        selectEventCover(eid)
                    }
                } else if let gi2 = item.orderGroupIndex {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        orderPush = gi2
                    }
                } else if let chId = item.chapterId {
                    openChapters.remove(chId)
                    scrollTarget = chId
                } else if !item.path.isEmpty {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openBook(item.path)
                    }
                }
            }
        }
        .navigationDestination(item: $orderPush) { idx in
            NativeOrderView(group: store.orders[idx])
        }
        // Item M: compute the model AFTER first paint,
        // once per data generation (the task re-runs as
        // datasets land, replacing the model with a fuller
        // one — it never blocks presentation).
        .task(id: "\(name)|\(store.generation)") {
            model = computeModel()
        }
    }

    private func selectEventCover(_ id: String) {
        mode = "events"
        tlEra = "All"
        let target = "char-event-" + id
        if scrollTarget == target {
            scrollTarget = nil
            DispatchQueue.main.async { scrollTarget = target }
        } else {
            scrollTarget = target
        }
    }

    /// Scroll after the Events list has been inserted. Event
    /// sections use a distinct ID so the cover in the Cover
    /// Flow cannot become the scroll destination.
    private func scrollToTarget(_ proxy: ScrollViewProxy, _ t: String?, attempt: Int = 0) {
        guard let t else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0.15 : 0.2)) {
            guard scrollTarget == t else { return }
            if t.hasPrefix("char-event-") {
                if eventScrollRegistry.scroll(to: t) { return }
                if attempt < 4 {
                    scrollToTarget(proxy, t, attempt: attempt + 1)
                    return
                }
            }
            withAnimation(.easeInOut(duration: 0.55)) {
                proxy.scrollTo(t, anchor: .top)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            // Build 99, Item 12: the portrait is the web's
            // circle crop (.chh.av: 64x64, radius 999) in
            // every branch — dedicated art, cover fallback,
            // initials tile.
            if let url = portraitURL {
                KHRemoteImage(urlString: url)
                    .frame(width: 64, height: 64)
                    .clipShape(Circle())
                    .onTapGesture { lightbox = true }
            } else if let first = m.first,
                      let url = store.cardCoverURL(k: first.k, v: first.v) {
                // Item H #18: the web falls back to a
                // cover-crop portrait when the character has
                // no dedicated art; native rendered NOTHING
                // (a hole in the header).
                KHRemoteImage(urlString: url)
                    .frame(width: 64, height: 64)
                    .clipShape(Circle())
            } else {
                // And with no art at all, the initials tile —
                // never an empty slot.
                Text(String(name.prefix(1)))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 64, height: 64)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 6) {
                // Build 99, Items 13 + 14 + 15: ONE name row,
                // one centerline — the powers button beside
                // the name, the follow bell at the row's
                // right end (the header's top right, in the
                // web's bordered circle). Both glyphs are
                // 15pt tall and the row centers them on the
                // same line.
                HStack(alignment: .center, spacing: 8) {
                    Text(name).font(.title2.bold()).foregroundStyle(.white)
                    if let pw = fact?.pw, !pw.isEmpty {
                        // Item 15 (owner-directed): the bare white
                        // FA6 bolt toggles Powers & Abilities. It
                        // sits a small gap after the name. The 44pt
                        // tap area stays, but negative padding keeps
                        // that invisible area from pushing the glyph
                        // away from the end of the text.
                        Button {
                            withAnimation { showPowers.toggle() }
                        } label: {
                            KHFAIcon(def: KHFA.bolt, height: 15)
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, -13)
                        .accessibilityLabel("Powers and Abilities")
                    }
                    Spacer()
                    // Item 13: the bell in its own bordered
                    // circle at the top right, the web's
                    // .wbell (38x38, 1.5px white-55% border);
                    // the glyph turns yellow while following
                    // (the app's established follow state).
                    Button {
                        store.toggleWatch(kind: "c", name: name)
                    } label: {
                        KHFAIcon(def: KHFA.bell, height: 15)
                            .frame(width: 38, height: 38)
                            .background(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(store.wfHas(kind: "c", name: name)
                                     ? Color.yellow : .white)
                    .accessibilityLabel("Follow")
                }
                Text(model == nil ? "Loading…" : khSeriesIssuesText(m))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.65))
                if fact == nil && !store.secondaryLoaded {
                    // Item H #3: the character facts (powers,
                    // Created By, bio) ride the R9 dataset in
                    // the second load group — while it is
                    // still in flight, say so here instead of
                    // the sections silently not existing (the
                    // build-86 device report read exactly
                    // like "not ported").
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                            .controlSize(.small)
                        Text("Loading character details…")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                } else if fact == nil && store.secondaryLoaded && store.r9CharFacts.isEmpty {
                    // The R9 dataset itself failed (not just
                    // "this character has no entry"): offer
                    // the retry rather than a permanently
                    // thinner page.
                    // Build 99, Item 11: white + underline
                    // like the web's links — no blue.
                    Button {
                        store.retry()
                    } label: {
                        Text("Character details failed to load — Retry")
                            .underline()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                }
            }
            Spacer()
        }
    }

    /// The web's .pwpop box (item 28): an inline popover
    /// under the header with the bold "Powers and Abilities"
    /// heading, the powers list, the core-members groups and
    /// the source line.
    private var powersBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Powers and Abilities")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
            if let pw = fact?.pw, !pw.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(pw, id: \.self) { p in
                        HStack(alignment: .top, spacing: 7) {
                            Text("\u{2022}")
                                .foregroundStyle(.white.opacity(0.6))
                            Text(p.prefix(1).uppercased() + p.dropFirst())
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }
                }
            }
            if let groups = store.r9Teams[name] {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.0)
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                        Text(g.1.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            if let src = fact?.src, let url = URL(string: src) {
                // Build 99, Item 11: white + underlined,
                // the web's link treatment — no blue.
                Link(destination: url) {
                    Text("Source").underline()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var facts: some View {
        let f = fact
        VStack(alignment: .leading, spacing: 8) {
            if let f, debut == nil, !f.fa.isEmpty {
                factRow("First Appearance", f.fa + (f.fd.isEmpty ? "" : " (\(f.fd))"))
            }
            if let f, !f.cr.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Created By")
                        .font(.caption.bold().smallCaps())
                        .foregroundStyle(.white.opacity(0.55))
                        .accessibilityLabel("Created By")
                    KHCredText(text: f.cr, names: khCreatedByNames(f.cr))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.16),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func factRow(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption.bold()).foregroundStyle(.white.opacity(0.55))
            Text(v).font(.subheadline).foregroundStyle(.white)
        }
    }

    /// The appearances row — the web's .apps.cf-apps layout:
    /// First Appearance tile on the left, the compact events
    /// Cover Flow in the middle, Latest Appearance tile on the
    /// right. Cover width is the web's compact measure, shared
    /// by the side tiles and the center cover.
    @ViewBuilder private var appearances: some View {
        let tl = charTlData
        if !tl.isEmpty || debut != nil || latest != nil {
            KHCharAppearancesRow(
                hasLeft: debut != nil,
                hasRight: latest != nil,
                fa: { cw in faTile(width: cw) },
                latest: { cw in latestTile(width: cw) },
                flow: { geom in
                    let apps = khCfEventsForApps(tl, debut: debut,
                                                 debutResolved: debutResolved,
                                                 latest: latest)
                    if !apps.isEmpty {
                        KHCharCompactCoverFlow(
                            items: apps.map { a in
                                KHCharCoverFlowItem(
                                    id: a.id,
                                    title: a.title,
                                    years: a.years,
                                    total: a.total,
                                    coverURL: eventCoverURL(a))
                            },
                            geom: geom
                        ) { item in
                            selectEventCover(item.id)
                        }
                        // The web lines the center cover up with
                        // the side covers, which sit under a
                        // two-line label (14pt line + 6pt gap).
                        .padding(.top, 34 - 6)
                        .overlay(alignment: .top) {
                            Text("EVENTS")
                                .font(.system(size: 11, weight: .semibold))
                                .tracking(0.22)
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14, alignment: .center)
                                .accessibilityLabel("Events")
                                .allowsHitTesting(false)
                        }
                    }
                }
            )
        }
    }

    private func eventCoverURL(_ t: KHCharTlItem) -> String? {
        func art(_ p: String) -> String? {
            store.coverCardURL(path: p) ?? store.coverURL(path: p)
        }
        if let p = t.cover, let url = art(p) { return url }
        for part in t.parts {
            if let url = art(part.path) { return url }
        }
        return nil
    }

    private func appearanceLabel(_ text: String, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(text.uppercased().components(separatedBy: " "), id: \.self) { word in
                Text(word)
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.22)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: width, height: 14, alignment: .center)
            }
        }
        .frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    @ViewBuilder private func faTile(width: CGFloat) -> some View {
        if let d = debut {
            VStack(alignment: .center, spacing: 6) {
                appearanceLabel("First Appearance", width: width)
                if let p = debutResolved {
                    Button { openBook(p) } label: {
                        VStack(alignment: .center, spacing: 6) {
                            KHRemoteImage(urlString: store.coverCardURL(path: p) ?? store.coverURL(path: p))
                                .frame(width: width, height: (width * 1.5).rounded())
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .shadow(color: .black.opacity(0.6), radius: 9, y: 6)
                            Text(khDebutLabel(title: d.title, year: d.year))
                                .font(.system(size: 11))
                                .foregroundStyle(Color(red: 161/255, green: 161/255, blue: 166/255))
                                .multilineTextAlignment(.center)
                                .frame(width: width, alignment: .center).lineLimit(2)
                        }
                    }
                    .buttonStyle(.plain)
                } else if let art = store.debutArtURL(name: name) {
                    VStack(alignment: .center, spacing: 6) {
                        KHRemoteImage(urlString: art)
                            .frame(width: width, height: (width * 1.5).rounded())
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .shadow(color: .black.opacity(0.6), radius: 9, y: 6)
                        Text(khDebutLabel(title: d.title, year: d.year))
                            .font(.system(size: 11))
                            .foregroundStyle(Color(red: 161/255, green: 161/255, blue: 166/255))
                            .multilineTextAlignment(.center)
                            .frame(width: width, alignment: .center).lineLimit(2)
                    }
                } else {
                    Text(khDebutLabel(title: d.title, year: d.year))
                        .font(.caption).foregroundStyle(.white)
                        .frame(width: width, alignment: .center)
                }
            }
        }
    }

    @ViewBuilder private func latestTile(width: CGFloat) -> some View {
        if let p = latest {
            VStack(alignment: .center, spacing: 6) {
                appearanceLabel("Latest Appearance", width: width)
                Button { openBook(p) } label: {
                    VStack(alignment: .center, spacing: 6) {
                        KHRemoteImage(urlString: store.coverCardURL(path: p) ?? store.coverURL(path: p))
                            .frame(width: width, height: (width * 1.5).rounded())
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .shadow(color: .black.opacity(0.6), radius: 9, y: 6)
                        Text(khBookName(p))
                            .font(.system(size: 11))
                            .foregroundStyle(Color(red: 161/255, green: 161/255, blue: 166/255))
                            .multilineTextAlignment(.center)
                            .frame(width: width, alignment: .center).lineLimit(2)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var modeTabs: some View {
        if hasOrder || hasEv {
            HStack(spacing: 0) {
                modeTab("A–Z", value: "az")
                if hasOrder { modeTab("Reading Order", value: "order") }
                if hasEv { modeTab("Events", value: "events") }
            }
            .padding(2)
            .background(Color(red: 36/255, green: 36/255, blue: 42/255), in: Capsule())
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Mode")
        }
    }

    private func modeTab(_ title: String, value: String) -> some View {
        Button {
            mode = value
        } label: {
            Text(title)
                .font(.system(size: 13, weight: activeMode == value ? .semibold : .regular))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(activeMode == value ? Color(white: 0.376) : Color.clear,
                            in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(activeMode == value ? [.isSelected] : [])
    }

    @ViewBuilder private var modeBody: some View {
        switch activeMode {
        case "order":
            if isX { curatedBody } else { mergedOrderBody }
        case "events":
            eventsBody
        default:
            azBody
        }
    }

    private var azBody: some View {
        let shown = m.filter { khFmtVisible($0, fmt: fmt) }
            .sorted { khNatCmp($0.n, $1.n) }
        return VStack(alignment: .leading, spacing: 10) {
            Text(store.r9Teams[name] != nil ? "\(name) Series" : "Series A–Z")
                .font(.title3.bold()).foregroundStyle(.white)
            // Item F.6 (= Item C's treatment): the compact
            // All/Books/Issues bar at its natural width with
            // the bare list-ul/grip toggle at the right end
            // of the SAME row — no full-width segmented
            // control. The toggle switches this list between
            // rows and a cover grid.
            HStack(alignment: .center, spacing: 8) {
                KHCompactOptionBar(options: [(value: "all", label: "All"),
                                             (value: "books", label: "Books"),
                                             (value: "issues", label: "Issues")],
                                   selection: $fmt)
                Spacer()
                KHLibraryModeToggle(modeRaw: $libModeRaw)
            }
            if libMode == .cover {
                KHLibraryFlatCoverGridInline(series: shown)
            } else {
                ForEach(shown, id: \.d) { lite in
                    seriesRow(lite)
                }
            }
        }
    }

    private func seriesRow(_ lite: KHSeriesLite) -> some View {
        Button {
            if !router.presentNativeSeries(lite.d) {
                router.openFromNativeExplore(["kind": "series", "dir": lite.d]) { _ in }
            }
        } label: {
            HStack(spacing: 12) {
                KHRemoteImage(urlString: store.cardCoverURL(k: lite.k, v: lite.v))
                    .frame(width: 44, height: 66)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 3) {
                    Text(lite.n).font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white).lineLimit(2)
                    Text(khYearCountText(lite))
                        .font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var mergedOrderBody: some View {
        let paths = cpaths
        let segs = khBuildOrderSegments(paths: paths, kids: evKids,
                                         reads: store.readsBooks,
                                         iss: store.iss ?? [:],
                                         yrs: store.yrs,
                                         seriesNames: Dictionary(uniqueKeysWithValues: store.series.map { ($0.d, $0.n) }))
        let rd = paths.filter { store.readsDone.contains($0) }.count
        return VStack(alignment: .leading, spacing: 12) {
            Text("Reading Order").font(.title3.bold()).foregroundStyle(.white)
            HStack(spacing: 8) {
                Text("\(rd) of \(paths.count) read")
                    .font(.caption.bold()).foregroundStyle(rd > 0 && rd < paths.count ? KHTimelineColors.goldText : Color.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(rd > 0 && rd < paths.count ? KHTimelineColors.gold.opacity(0.15) : Color.white.opacity(0.12), in: Capsule())
                if rd > 0 && rd < paths.count {
                    ProgressView(value: Double(rd) / Double(paths.count))
                        .tint(KHTimelineColors.gold)
                } else {
                    ProgressView(value: paths.isEmpty ? 0 : Double(rd) / Double(paths.count))
                }
            }
            if gi >= 0, let b = store.orders[gi].b, !b.isEmpty {
                Text(b).font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
            ForEach(Array(segs.enumerated()), id: \.offset) { _, seg in
                KHCharOrderSegmentView(seg: seg, groupName: name) { p in openBook(p) }
            }
        }
    }

    private var curatedBody: some View {
        let res = coResult
        let runs = res.chs.map { ch in
            KHCharCoverFlowItem(id: ch.id, title: ch.t, years: ch.y, total: ch.items.count,
                                coverURL: ch.cover.flatMap { store.coverCardURL(path: $0) ?? store.coverURL(path: $0) })
        }
        let runStart = res.chs.firstIndex { !$0.done } ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            // The web character page: Include Side Stories, then the
            // runs Cover Flow, then "Reading Order" and the chapters.
            Button { sideStories.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: sideStories ? "checkmark.square.fill" : "square")
                        .font(.system(size: 20))
                        .foregroundStyle(sideStories ? Color.white : Color.white.opacity(0.7))
                    Text("Include Side Stories").font(.system(size: 14)).foregroundStyle(.white)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Include Side Stories")
            .accessibilityValue(sideStories ? "On" : "Off")
            if !runs.isEmpty {
                KHRunsCoverFlow(items: runs, startIndex: runStart) { item in
                    openChapters.remove(item.id)
                    scrollTarget = item.id
                }
            }
            Text("Reading Order").font(.title3.bold()).foregroundStyle(.white)
                .id("kh-progress-screenshot-anchor")
            ForEach(Array(res.chs.enumerated()), id: \.element.id) { ci, ch in
                curatedChapter(ch, index: ci)
            }
            if let src = store.curatedDef(for: name)?.src {
                Text(src).font(.caption).foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private func curatedChapter(_ ch: KHCoChapter, index: Int) -> some View {
        let open = !openChapters.contains(ch.id)
        let shown = shownInChapter[ch.id] ?? 6
        var arcGroups: [(arc: String, rows: [KHCoRow])] = []
        for row in ch.items {
            if let i = arcGroups.firstIndex(where: { $0.arc == row.arc }) {
                arcGroups[i].rows.append(row)
            } else {
                arcGroups.append((arc: row.arc, rows: [row]))
            }
        }
        let visiblePaths = Set(ch.items.prefix(shown).map { $0.path })
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                if open { openChapters.insert(ch.id) } else { openChapters.remove(ch.id) }
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        if ch.read > 0 && !ch.done {
                            Circle().fill(KHTimelineColors.gold.opacity(0.22))
                                .frame(width: 44, height: 44)
                            Circle().fill(KHTimelineColors.dark)
                                .frame(width: 38, height: 38)
                        }
                        Circle().fill(ch.done ? KHTimelineColors.green : (ch.read > 0 ? KHTimelineColors.gold : Color.white.opacity(0.25)))
                            .frame(width: 30, height: 30)
                        Text("\(index + 1)").font(.caption.bold())
                            .foregroundStyle(KHTimelineColors.numberColor(done: ch.done, read: ch.read))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if !ch.k.isEmpty || !ch.y.isEmpty {
                            Text([ch.k, ch.y].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                                .font(.caption.bold()).foregroundStyle(.white.opacity(0.55))
                        }
                        Text(ch.t).font(.headline).foregroundStyle(.white)
                    }
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.white.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .id(ch.id)
            if !ch.b.isEmpty {
                Text(ch.b).font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
            Text(khXoProg(ch.read, ch.items.count).text)
                .font(.caption).foregroundStyle(ch.read > 0 && !ch.done ? KHTimelineColors.goldText : Color.white.opacity(0.65))
            if ch.read > 0 && !ch.done {
                ProgressView(value: Double(ch.read) / Double(max(1, ch.items.count)))
                    .tint(KHTimelineColors.gold)
            }
            if open {
                ForEach(Array(arcGroups.enumerated()), id: \.offset) { _, g in
                    if !g.arc.isEmpty && g.rows.contains(where: { visiblePaths.contains($0.path) }) {
                        Text(g.arc).font(.subheadline.bold())
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.top, 4)
                    }
                    ForEach(g.rows, id: \.path) { row in
                        if visiblePaths.contains(row.path) {
                            coRowView(row)
                        }
                    }
                }
                if ch.items.count > shown {
                    Button("Show \(ch.items.count - shown) More") {
                        shownInChapter[ch.id] = ch.items.count
                    }
                    .font(.subheadline.bold())
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private func coRowView(_ row: KHCoRow) -> some View {
        Button { openBook(row.path) } label: {
            HStack(spacing: 10) {
                KHRemoteImage(urlString: store.coverCardURL(path: row.path) ?? store.coverURL(path: row.path))
                    .frame(width: 30, height: 45)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Step \(row.n)" + (row.tie != 0 ? " \u{00B7} Side Story" : ""))
                        .font(.caption2.bold()).foregroundStyle(.white.opacity(0.55))
                    Text(store.r9CoTitles[row.path.hasPrefix(khComicsRoot) ? String(row.path.dropFirst(khComicsRoot.count)) : row.path] ?? khBookName(row.path))
                        .font(.subheadline).foregroundStyle(.white).lineLimit(2)
                    if !row.lab.isEmpty {
                        Text(row.lab).font(.caption2).foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer()
                if store.readsDone.contains(row.path) {
                    KHFAIcon(def: KHFA.check, height: 12).foregroundStyle(.green)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var eventsBody: some View {
        let data = charTlData
        let eras = ["All"] + khEvDecades.filter { d in data.contains { $0.era == d } }
        var list = data.filter {
            (tlEra == "All" || $0.era == tlEra)
        }
        if tlOrder == "new" { list.reverse() }
        var yearFlags: [String: Bool] = [:]
        var lastY = -1
        for t in list {
            yearFlags[t.id] = t.year != lastY
            lastY = t.year
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(list.count) \(list.count == 1 ? "Event" : "Events") \u{00B7} Chronological")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                Spacer()
                Picker("Sort", selection: $tlOrder) {
                    Text("Newest").tag("new")
                    Text("Oldest").tag("old")
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }
            if eras.count > 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(eras, id: \.self) { e in
                            Button(e) { tlEra = e }
                                .font(.caption.bold())
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(tlEra == e ? Color.blue : Color.white.opacity(0.12), in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
            if list.isEmpty {
                Text("No events match these filters.")
                    .foregroundStyle(.white.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, t in
                    let last = index == list.count - 1
                    VStack(alignment: .leading, spacing: 8) {
                        if yearFlags[t.id] == true {
                            // Item 23: years are plain strings,
                            // never locale-grouped ("1,992").
                            Text(khYearText(t.year)).font(.headline).foregroundStyle(.white)
                                .padding(.leading, 44)
                                // The connecting line passes the year
                                // heading without adding another marker.
                                .background(alignment: .topLeading) {
                                    if index > 0 {
                                        GeometryReader { geo in
                                            Rectangle()
                                                .fill(Color.white.opacity(0.14))
                                                .frame(width: 2, height: geo.size.height + 8)
                                                .offset(x: 15)
                                        }
                                        .allowsHitTesting(false)
                                    }
                                }
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            tlCard(t)
                        }
                        .padding(.leading, 44)
                        .padding(.bottom, last ? 0 : 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(index == 0 ? "kh-progress-screenshot-anchor" : "event-card-" + t.id)
                        .background(alignment: .topLeading) {
                            GeometryReader { geo in
                                // Web .tch::before: 2pt line from the
                                // bottom of this ring to the next ring.
                                if !last {
                                    Rectangle()
                                        .fill(Color.white.opacity(0.14))
                                        .frame(width: 2, height: max(0, geo.size.height - 32))
                                        .offset(x: 15, y: 32)
                                }
                                eventTimelineMarker(t, number: index + 1)
                            }
                        }
                    }
                    .background(KHCharScrollProbe(id: "char-event-" + t.id,
                                                  registry: eventScrollRegistry))
                    .id("char-event-" + t.id)
                }
            }
        }
    }

    // Web .tl .tdot: 32pt circle, 2pt ring, inherited 16pt
    // extra-bold number.
    private func eventTimelineMarker(_ t: KHCharTlItem, number: Int) -> some View {
        let green = Color(red: 52/255, green: 199/255, blue: 89/255)
        let dark = Color(red: 22/255, green: 22/255, blue: 24/255)
        let progress = t.read > 0 && !t.done
        return ZStack {
            if progress {
                Circle().fill(KHTimelineColors.gold.opacity(0.22)).frame(width: 46, height: 46)
                Circle().fill(dark).frame(width: 40, height: 40)
            }
            Circle()
                .fill(t.done ? green : (progress ? KHTimelineColors.gold : dark))
                .frame(width: 32, height: 32)
            if !t.done && !progress {
                Circle()
                    .strokeBorder(Color(red: 99/255, green: 99/255, blue: 102/255), lineWidth: 2)
                    .frame(width: 32, height: 32)
            }
            Text(String(number))
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(t.done
                                 ? Color(red: 6/255, green: 43/255, blue: 18/255)
                                 : (progress ? KHTimelineColors.goldNumber
                                    : Color(red: 245/255, green: 245/255, blue: 247/255)))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 28)
        }
        .frame(width: 32, height: 32)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Event \(number)")
    }

    private func tlCard(_ t: KHCharTlItem) -> some View {
        let open = tlOpen.contains(t.id)
        let all = tlAll.contains(t.id)
        let rows = all ? t.parts : Array(t.parts.prefix(8))
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                if open { tlOpen.remove(t.id) } else { tlOpen.insert(t.id) }
            } label: {
                HStack(spacing: 10) {
                    KHRemoteImage(urlString: eventCoverURL(t))
                        .frame(width: 44, height: 66)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(t.era) \u{00B7} \(t.years)")
                            .font(.system(size: 12, weight: .semibold))
                                .textCase(.uppercase)
                                .tracking(0.48)
                                .foregroundStyle(Color(red: 161/255, green: 161/255, blue: 166/255))
                        Text(t.title).font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white).lineLimit(2)
                            .accessibilityIdentifier("event-title-" + t.title)
                        if !t.hook.isEmpty {
                            Text(t.hook).font(.caption)
                                .foregroundStyle(.white.opacity(0.65)).lineLimit(2)
                        }
                        HStack(spacing: 6) {
                            Text(khIssueCountLabel(t.total))
                            if t.read > 0 {
                                Text(khReadPctLabel(t.read, t.total))
                            }
                        }
                        .font(.caption2).foregroundStyle(t.read > 0 && !t.done ? KHTimelineColors.goldText : Color.white.opacity(0.6))
                        if t.read > 0 && !t.done {
                            ProgressView(value: Double(t.read) / Double(max(1, t.total)))
                                .tint(KHTimelineColors.gold)
                        }
                    }
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.white.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                Text("Reading Order").font(.subheadline.bold()).foregroundStyle(.white)
                ForEach(rows, id: \.path) { x in
                    Button { openBook(x.path) } label: {
                        HStack(spacing: 10) {
                            Text("\(x.n)").font(.caption.bold())
                                .foregroundStyle(.white.opacity(0.6)).frame(width: 22)
                            KHRemoteImage(urlString: store.coverCardURL(path: x.path) ?? store.coverURL(path: x.path))
                                .frame(width: 30, height: 45)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x.name).font(.subheadline).foregroundStyle(.white).lineLimit(2)
                                Text("Part \(x.n) of \(t.total) \u{00B7} \(x.role)"
                                     + (x.year > 0 ? " \u{00B7} " + khYearText(x.year) : "")
                                     + (x.next && t.read > 0 ? " \u{00B7} Next Unread" : ""))
                                    .font(.caption2).foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer()
                            if x.read {
                                KHFAIcon(def: KHFA.check, height: 12).foregroundStyle(.green)
                            }
                            if x.next && !t.done {
                                // Build 99, Item 11: white +
                                // underlined, the web's link
                                // treatment — no blue.
                                Text(t.read > 0 ? "Continue" : "Read")
                                    .font(.caption.bold()).foregroundStyle(.white)
                                    .underline()
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                HStack(spacing: 10) {
                    if t.parts.count > 8 {
                        Button(all ? "Show Less" : "Show More") {
                            if all { tlAll.remove(t.id) } else { tlAll.insert(t.id) }
                        }
                        .font(.subheadline.bold())
                    }
                    if let kid = t.kid {
                        NavigationLink {
                            NativeOrderView(group: store.orders[kid])
                        } label: {
                            Text("Open Full Event Page").font(.subheadline.bold())
                        }
                    } else {
                        Button("Open Full Event Page") {
                            _ = router.presentNativeEvent(t.id)
                        }
                        .font(.subheadline.bold())
                    }
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    private struct TeamMemberBlock: Identifiable {
        var id: String { member }
        let member: String
        let rx: String
        let series: [KHSeriesLite]
    }

    private func teamMemberBlocks() -> [TeamMemberBlock] {
        guard let groups = store.r9Teams[name] else { return [] }
        var seen = Set<String>()
        var blocks: [TeamMemberBlock] = []
        let extra = store.r9TeamRx[name] ?? [:]
        for g in groups {
            for member in g.1 {
                let rx = store.kdChars.first(where: { $0.name == member })?.rx
                    ?? store.r9New.first(where: { $0.name == member })?.rx
                    ?? extra[member]
                guard let rx, !rx.isEmpty else { continue }
                let mm = KHNameMatch.matchAll(rx: rx, nameByRegex: nameByRegex, series: lites)
                    .filter { !seen.contains($0.d) }
                    .sorted { $0.n.localizedStandardCompare($1.n) == .orderedAscending }
                mm.forEach { seen.insert($0.d) }
                if !mm.isEmpty {
                    blocks.append(TeamMemberBlock(member: member, rx: rx, series: mm))
                }
            }
        }
        return blocks.sorted { $0.series.count > $1.series.count }
    }

    @ViewBuilder private var teamSections: some View {
        let blocks = teamMemberBlocks()
        if !blocks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Solo & Member Series").font(.title3.bold()).foregroundStyle(.white)
                ForEach(blocks) { block in
                    VStack(alignment: .leading, spacing: 8) {
                        NavigationLink {
                            NativeCharView(name: block.member, rx: block.rx)
                        } label: {
                            HStack(spacing: 6) {
                                Text(block.member).font(.headline)
                                    .foregroundStyle(.white)
                                    .underline()
                                Text("\(block.series.count) series")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(block.series, id: \.d) { lite in
                                    Button {
                                        if !router.presentNativeSeries(lite.d) {
                                            router.openFromNativeExplore(["kind": "series", "dir": lite.d]) { _ in }
                                        }
                                    } label: {
                                        KHRemoteImage(urlString: store.cardCoverURL(k: lite.k, v: lite.v))
                                            .frame(width: 62, height: 93)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var placesChips: some View {
        let locs = store.r9Locations.filter { $0.ch.contains(name) }
        if !locs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Places").font(.title3.bold()).foregroundStyle(.white)
                KHFlowLayout(spacing: 8) {
                    ForEach(locs, id: \.id) { loc in
                        NavigationLink {
                            NativeLocView(loc: loc)
                        } label: {
                            Text(loc.n)
                                .font(.caption.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Color.white.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// cfIssueNum: the " #N" suffix of a book name, or "".
func khCfIssueSuffix(_ name: String) -> String {
    guard let r = name.range(of: "#\\s*(\\d+(?:\\.\\d+)?)", options: .regularExpression) else {
        return ""
    }
    return " #" + name[r].dropFirst().trimmingCharacters(in: .whitespaces)
}

enum KHTimelineColors {
    static let gold = Color(red: 201/255, green: 162/255, blue: 39/255)
    static let goldText = Color(red: 212/255, green: 175/255, blue: 55/255)
    static let goldNumber = Color(red: 43/255, green: 33/255, blue: 5/255)
    static let green = Color(red: 52/255, green: 199/255, blue: 89/255)
    static let greenNumber = Color(red: 6/255, green: 43/255, blue: 18/255)
    static let dark = Color(red: 22/255, green: 22/255, blue: 24/255)

    static func numberColor(done: Bool, read: Int) -> Color {
        if done { return greenNumber }
        return read > 0 ? goldNumber : .white
    }
}

/// One segment of the merged character reading-order timeline
/// (the order page's segment card, shared shape).
struct KHCharOrderSegmentView: View {
    let seg: KHOrderSegment
    let groupName: String
    let open: (String) -> Void
    @ObservedObject private var store = NativeSearchStore.shared
    @State private var expanded = false
    @State private var showAll = false

    var body: some View {
        let rows = showAll ? seg.paths : Array(seg.paths.prefix(8))
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(seg.done ? KHTimelineColors.green : (seg.read > 0 ? KHTimelineColors.gold : Color.white.opacity(0.25)))
                            .frame(width: 14, height: 14)
                            .background {
                                if seg.read > 0 && !seg.done {
                                    ZStack {
                                        Circle().fill(KHTimelineColors.gold.opacity(0.22)).frame(width: 28, height: 28)
                                        Circle().fill(KHTimelineColors.dark).frame(width: 22, height: 22)
                                    }
                                }
                            }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text((seg.type == "event" ? "Event" : "Ongoing Run")
                             + (seg.years.isEmpty ? "" : " \u{00B7} " + seg.years))
                            .font(.caption2.bold()).foregroundStyle(.white.opacity(0.55))
                        Text(seg.title).font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white).lineLimit(2)
                        Text(khXoProg(seg.read, seg.total).text)
                            .font(.caption2).foregroundStyle(seg.read > 0 && !seg.done ? KHTimelineColors.goldText : Color.white.opacity(0.6))
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.white.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                ForEach(Array(rows.enumerated()), id: \.element) { i, p in
                    Button { open(p) } label: {
                        HStack(spacing: 10) {
                            Text("\(i + 1)").font(.caption.bold())
                                .foregroundStyle(.white.opacity(0.6)).frame(width: 22)
                            KHRemoteImage(urlString: store.coverCardURL(path: p) ?? store.coverURL(path: p))
                                .frame(width: 30, height: 45)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                            Text(khBookName(p)).font(.subheadline)
                                .foregroundStyle(.white).lineLimit(2)
                            Spacer()
                            if store.readsDone.contains(p) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if seg.paths.count > 8 {
                    Button(showAll ? "Show Less" : "Show More") { showAll.toggle() }
                        .font(.subheadline.bold())
                }
                if seg.type == "event", seg.kidIndex >= 0 {
                    NavigationLink {
                        NativeOrderView(group: store.orders[seg.kidIndex])
                    } label: {
                        Text("Open Full Event Page").font(.subheadline.bold())
                    }
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            if seg.primary { expanded = true }
        }
    }
}

// MARK: - Location page (§16, openLoc)

struct NativeLocView: View {
    let loc: KHLocation
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var cf: KHCharCfRequest? = nil
    @State private var topicPush: (name: String, rx: String)? = nil
    @AppStorage("kh.fmt") private var fmt = "all"

    private var engine: KHSearchEngine { KHSearchEngine(store: store) }
    private var lites: [KHSeriesLite] {
        store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
    }
    private var nameByRegex: [String: String] {
        var nbr: [String: String] = [:]
        for e in store.kdChars + store.kdEvents where nbr[e.rx] == nil { nbr[e.rx] = e.name }
        return nbr
    }
    private func dirYear(_ dir: String) -> Int {
        let r = dir.range(of: "\\((19|20)\\d\\d\\)", options: .regularExpression)
        guard let r else { return 0 }
        return Int(dir[r].dropFirst().dropLast()) ?? 0
    }
    private var m: [KHSeriesLite] {
        var matched = KHNameMatch.matchAll(rx: loc.rx, nameByRegex: nameByRegex, series: lites)
            .filter { !$0.m }
        if matched.isEmpty, let re = try? NSRegularExpression(pattern: loc.rx, options: [.caseInsensitive]) {
            matched = lites.filter { lite in
                !lite.m && re.firstMatch(in: lite.n, range: NSRange(lite.n.startIndex..., in: lite.n)) != nil
            }
        }
        return matched.sorted {
            let y0 = dirYear($0.d), y1 = dirYear($1.d)
            return y0 != y1 ? y0 > y1 : khNatCmp($0.n, $1.n)
        }
    }
    private var charsHere: [(entry: KHNamedRx, count: Int)] {
        loc.ch.compactMap { nm in
            guard let e = store.kdChars.first(where: { $0.name == nm }) else { return nil }
            let c = KHNameMatch.matchAll(rx: e.rx, nameByRegex: nameByRegex, series: lites).count
            return c > 0 ? (entry: e, count: c) : nil
        }
    }
    private struct LocEvItem: Identifiable {
        var id: String
        var title: String
        var years: String
        var total: Int
        var cover: String?
        var eventId: String? = nil
        var topic: (name: String, rx: String)? = nil
        var sortYear: Int
    }
    private var locEvs: [LocEvItem] {
        var items: [LocEvItem] = []
        var seenIds = Set<String>(), seenKeys = Set<String>()
        let base = store.events.filter { khEvMatchesRx($0, rx: loc.rx, share: 2) }
            .sorted { engine.evState($0).own.count > engine.evState($1).own.count }
            .prefix(40)
        for ev in base {
            seenIds.insert(ev.id); seenKeys.insert(khLocEvKey(ev.n))
            items.append(LocEvItem(id: ev.id, title: engine.evName(ev),
                                   years: engine.evYears(ev),
                                   total: engine.evState(ev).own.count,
                                   cover: engine.evCoverPath(ev),
                                   eventId: ev.id,
                                   sortYear: ev.y.first ?? 9999))
        }
        for nm in loc.ev {
            let key = khLocEvKey(nm)
            if seenKeys.contains(key) { continue }
            var found: KHEvent? = store.events.first { ev in
                (ev.app ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.contains(nm)
            }
            if found == nil {
                found = store.events.first { khLocEvKey($0.n) == key || khLocEvKey($0.sn ?? "") == key }
            }
            if found == nil {
                for part in nm.components(separatedBy: "/") {
                    let pk = khLocEvKey(part.trimmingCharacters(in: .whitespaces))
                    if let f = store.events.first(where: { khLocEvKey($0.n) == pk || khLocEvKey($0.sn ?? "") == pk }) {
                        found = f; break
                    }
                }
            }
            if let ev = found {
                if seenIds.contains(ev.id) { continue }
                seenIds.insert(ev.id); seenKeys.insert(khLocEvKey(ev.n))
                items.append(LocEvItem(id: ev.id, title: engine.evName(ev),
                                       years: engine.evYears(ev),
                                       total: engine.evState(ev).own.count,
                                       cover: engine.evCoverPath(ev),
                                       eventId: ev.id,
                                       sortYear: ev.y.first ?? 9999))
            } else if let kd = store.kdEvents.first(where: { $0.name == nm }) {
                let mm = KHNameMatch.matchAll(rx: kd.rx, nameByRegex: nameByRegex, series: lites)
                if !mm.isEmpty {
                    let best = mm.max { ($0.nb ?? max(0, $0.c - ($0.ni ?? 0))) < ($1.nb ?? max(0, $1.c - ($1.ni ?? 0))) }
                    items.append(LocEvItem(id: "topic:" + nm, title: nm,
                                           years: khCfYearRange(mm.map { $0.f ?? "" }.filter { !$0.isEmpty }, iss: store.iss ?? [:], yrs: store.yrs),
                                           total: mm.reduce(0) { $0 + ($1.ni ?? $1.c) },
                                           cover: best?.f,
                                           topic: (name: nm, rx: kd.rx),
                                           sortYear: 9999))
                }
            }
        }
        return items.sorted {
            if $0.sortYear != $1.sortYear { return $0.sortYear < $1.sortYear }
            return khNatCmp($0.title, $1.title)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    if !loc.g.isEmpty {
                        Text(loc.g.uppercased()).font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    HStack(spacing: 8) {
                        Text(loc.n).font(.title2.bold()).foregroundStyle(.white)
                        Button {
                            store.toggleWatch(kind: "l", name: loc.id)
                        } label: {
                            Image(systemName: store.wfHas(kind: "l", name: loc.id) ? "bell.fill" : "bell")
                                .foregroundStyle(.white)
                        }
                        .accessibilityLabel("Follow")
                    }
                    Text(khSeriesIssuesText(m))
                        .font(.subheadline).foregroundStyle(.white.opacity(0.65))
                    if !loc.i.isEmpty {
                        Text(loc.i).font(.body).foregroundStyle(.white.opacity(0.85))
                    }
                }
                if !charsHere.isEmpty {
                    Text("Characters Here").font(.title3.bold()).foregroundStyle(.white)
                    LazyVGrid(columns: khTileColumns, alignment: .leading, spacing: 16) {
                        ForEach(charsHere, id: \.entry.name) { item in
                            NavigationLink {
                                NativeCharView(name: item.entry.name, rx: item.entry.rx)
                            } label: {
                                KHExploreTile(
                                    title: item.entry.name,
                                    detail: "\(item.count) Series",
                                    imageURL: store.charArtURL(name: item.entry.name),
                                    fanURLs: KHNameMatch.matchAll(rx: item.entry.rx, nameByRegex: nameByRegex, series: lites)
                                        .prefix(3).map { store.cardCoverURL(k: $0.k, v: $0.v) ?? "" },
                                    dimmed: false)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !locEvs.isEmpty {
                    Text("Events Here").font(.title3.bold()).foregroundStyle(.white)
                    Button {
                        cf = KHCharCfRequest(items: locEvs.map {
                            KHCoverFlowItem(path: $0.cover ?? "", title: $0.title,
                                            eventId: $0.eventId,
                                            topicRx: $0.topic?.rx)
                        })
                    } label: {
                        HStack(spacing: 10) {
                            ForEach(locEvs.prefix(3), id: \.id) { item in
                                KHRemoteImage(urlString: item.cover.flatMap { store.coverCardURL(path: $0) ?? store.coverURL(path: $0) })
                                    .frame(width: 62, height: 93)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            Spacer()
                            Image(systemName: "rectangle.stack")
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    .buttonStyle(.plain)
                }
                Text("Series").font(.title3.bold()).foregroundStyle(.white)
                Picker("Format", selection: $fmt) {
                    Text("All").tag("all")
                    Text("Books").tag("books")
                    Text("Issues").tag("issues")
                }
                .pickerStyle(.segmented)
                ForEach(m.filter { khFmtVisible($0, fmt: fmt) }, id: \.d) { lite in
                    Button {
                        if !router.presentNativeSeries(lite.d) {
                            router.openFromNativeExplore(["kind": "series", "dir": lite.d]) { _ in }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            KHRemoteImage(urlString: store.cardCoverURL(k: lite.k, v: lite.v))
                                .frame(width: 44, height: 66)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(lite.n).font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white).lineLimit(2)
                                Text(khYearCountText(lite))
                                    .font(.caption).foregroundStyle(.white.opacity(0.6))
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(khBG)
        .navigationTitle(loc.n)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $cf) { req in
            KHCoverFlowView(items: req.items, startIndex: req.start) { item in
                cf = nil
                if let eid = item.eventId {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        _ = router.presentNativeEvent(eid)
                    }
                } else if let trx = item.topicRx {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        topicPush = (name: item.title, rx: trx)
                    }
                }
            }
        }
        .navigationDestination(item: topicBinding) { t in
            NativeTopicView(name: t.name, rx: t.rx)
        }
    }

    private var topicBinding: Binding<KHTopicRef?> {
        Binding(get: {
            topicPush.map { KHTopicRef(name: $0.name, rx: $0.rx) }
        }, set: { v in
            topicPush = v.map { (name: $0.name, rx: $0.rx) }
        })
    }
}

struct KHTopicRef: Hashable {
    var name: String
    var rx: String
}

// MARK: - Topic page (§16, openTopic / exploreSheet)

struct NativeTopicView: View {
    let name: String
    let rx: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var engine: KHSearchEngine { KHSearchEngine(store: store) }
    private var lites: [KHSeriesLite] {
        store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
    }
    private var nameByRegex: [String: String] {
        var nbr: [String: String] = [:]
        for e in store.kdChars + store.kdEvents where nbr[e.rx] == nil { nbr[e.rx] = e.name }
        return nbr
    }
    private var m: [KHSeriesLite] {
        KHNameMatch.matchAll(rx: rx, nameByRegex: nameByRegex, series: lites)
    }
    private var evMatch: KHEvent? {
        store.events.first { ev in
            (ev.app ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.contains(name)
        }
    }
    private var note: KHCharNote? { store.notesEv[name] }
    private var gi: Int {
        guard let o = note?.o, !o.isEmpty else { return -1 }
        return store.orders.firstIndex { $0.n == o } ?? -1
    }

    var body: some View {
        Group {
            if let ev = evMatch {
                NativeEventView(id: ev.id)
            } else if gi >= 0 {
                NativeOrderView(group: store.orders[gi])
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let h = note?.h, !h.isEmpty {
                            Text(h).font(.body).foregroundStyle(.white.opacity(0.85))
                        }
                        Text("\(m.count) series in your library")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.65))
                        // Item H #11: the web's topic sheet
                        // (exploreSheet) carries the standard
                        // CTA + My List row for the lead
                        // series; the native fallback branch
                        // had neither — just the list.
                        if let lead = m.sorted(by: { khNatCmp($0.n, $1.n) }).first {
                            HStack(spacing: 10) {
                                Button {
                                    if !router.presentNativeSeries(lead.d) {
                                        router.openFromNativeExplore(["kind": "series", "dir": lead.d]) { _ in }
                                    }
                                } label: {
                                    Text("Start Reading")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.white)
                                .foregroundStyle(.black)
                                Button {
                                    store.toggleSaved(dir: lead.d)
                                } label: {
                                    HStack(spacing: 6) {
                                        KHFAIcon(def: store.savedDirs.contains(lead.d)
                                                 ? KHFA.check : KHFA.plus, height: 13)
                                        Text(store.savedDirs.contains(lead.d)
                                             ? "In My List" : "My List")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                }
                                .buttonStyle(.bordered)
                                .tint(.white)
                            }
                        }
                        ForEach(m.sorted { khNatCmp($0.n, $1.n) }, id: \.d) { lite in
                                Button {
                                    if !router.presentNativeSeries(lite.d) {
                                        router.openFromNativeExplore(["kind": "series", "dir": lite.d]) { _ in }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        KHRemoteImage(urlString: store.cardCoverURL(k: lite.k, v: lite.v))
                                            .frame(width: 44, height: 66)
                                            .clipShape(RoundedRectangle(cornerRadius: 5))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(lite.n).font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.white).lineLimit(2)
                                            Text(khYearCountText(lite))
                                                .font(.caption).foregroundStyle(.white.opacity(0.6))
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .background(khBG)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Creators tab

private struct ExploreCreatorsView: View {
    @ObservedObject private var store = NativeSearchStore.shared

    private var lites: [KHSeriesLite] {
        store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
    }
    private var byDirLite: [String: KHSeriesLite] {
        var out: [String: KHSeriesLite] = [:]
        for row in store.byDir.values { out[row.d] = khExploreLite(row, store: store) }
        return out
    }
    private var creditsMap: [String: KHIssueCredits] {
        (store.iss ?? [:]).mapValues { KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover) }
    }
    private var engine: KHRatingsEngine {
        KHRatingsEngine(
            ratings: store.ratingsRaw, series: lites,
            chars: store.kdChars.map { (name: $0.name, rx: $0.rx) },
            events: store.kdEvents.map { (name: $0.name, rx: $0.rx) },
            issues: creditsMap)
    }

    /// Dynamic creators from the issue credits (not in the
    /// KD table), best first, then the variant artists, then
    /// the KD creators with pitched series by affinity tier —
    /// the web's dynCreatorsHtml + KD tiles order.
    private var tiles: [(name: String, detail: String, fanDirs: [String])] {
        computeTiles()
    }

    private func computeTiles() -> [(name: String, detail: String, fanDirs: [String])] {
        let index = khCreatorIndex(issues: creditsMap, validDirs: Set(byDirLite.keys))
        let eng = engine
        var out: [(name: String, detail: String, fanDirs: [String])] = []
        var seen = Set<String>()
        let kdNames = Set(store.kdCreators.map { $0.name })
        var dynPairs: [(name: String, credit: KHCreatorCredit)] = []
        for (k, v) in index where !kdNames.contains(k) {
            dynPairs.append((name: k, credit: v))
        }
        dynPairs.sort { a, b in
            Double(b.credit.dirs.count) * eng.creatorFactor(b.name)
                > Double(a.credit.dirs.count) * eng.creatorFactor(a.name)
        }
        for d in dynPairs.prefix(80) {
            seen.insert(d.name)
            let fan: [String] = Array(d.credit.dirs.sorted().prefix(3))
            out.append((name: d.name, detail: "\(d.credit.dirs.count) series", fanDirs: fan))
        }
        for name in store.variantArtists.keys.sorted() where !seen.contains(name) {
            seen.insert(name)
            out.append((name: name, detail: "\(store.variantArtists[name]?.count ?? 0) variant covers",
                        fanDirs: []))
        }
        let kd = store.kdCreators
            .map { c -> (name: String, dirs: [String]) in
                let dirs = store.pitchesFull
                    .filter { c.ids.contains($0.id) }
                    .map { $0.dir }
                    .filter { byDirLite[$0] != nil }
                return (name: c.name, dirs: dirs)
            }
            .filter { !$0.dirs.isEmpty }
            .sorted { eng.creatorFactor($0.name) > eng.creatorFactor($1.name) }
        for c in kd where !seen.contains(c.name) {
            seen.insert(c.name)
            out.append((name: c.name, detail: "\(c.dirs.count) series",
                        fanDirs: c.dirs.prefix(3).map { $0 }))
        }
        return out
    }

    // §8 (explore-tools buildCreators): role sections from
    // the issues credits — Artists (art or cover credit),
    // Writers (writing credit), Creators (neither) — with the
    // cycling sort (persisted) and the jump bar.
    @AppStorage("kh.crSort") private var crSortRaw = "pop"
    private var crSort: KHCrSort { KHCrSort(rawValue: crSortRaw) ?? .pop }

    private var rolesIndex: [String: KHCreatorRole] {
        khCreatorRoles(issues: creditsMap, validDirs: Set(store.byDir.keys))
    }

    private struct CrPerson {
        var name: String
        var detail: String
        var fanDirs: [String]
        var count: Int
        var roles: Set<String>
    }

    private var people: [CrPerson] {
        let roles = rolesIndex
        return tiles.map { tile in
            let role = roles[khCrNameKey(tile.name)]
            let parsed = Int(tile.detail.split(separator: " ").first ?? "") ?? 0
            return CrPerson(
                name: tile.name,
                detail: role != nil ? "\(role!.dirs.count) Series" : tile.detail,
                fanDirs: tile.fanDirs.map { $0 },
                count: role?.dirs.count ?? parsed,
                roles: role?.roles ?? ["creators"])
        }
    }

    private var crSections: [(role: String, label: String, items: [CrPerson])] {
        let all = people
        return [("artists", "Artists"), ("writers", "Writers"), ("creators", "Creators")]
            .map { (role, label) in
                let inRole = all.filter { $0.roles.contains(role) }
                let sorted = khCrSorted(inRole.map { (name: $0.name, count: $0.count) },
                                        sort: crSort)
                let byName = Dictionary(uniqueKeysWithValues: inRole.map { ($0.name, $0) })
                return (role: role, label: label,
                        items: sorted.compactMap { byName[$0.name] })
            }
            .filter { !$0.items.isEmpty }
    }

    var body: some View {
        // Item H #3: the role sections are built from the
        // issues index (iss) — when it failed, every role
        // collapsed and the tab looked empty with no signal.
        // Loading and error states, like the Characters tab.
        if store.iss == nil && !store.secondaryLoaded {
            VStack(spacing: 12) {
                ProgressView().tint(.white)
                Text("Loading creators…")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.iss == nil && store.secondaryLoaded {
            VStack(spacing: 14) {
                Text("Creators couldn't load.")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("The creator roles come from the issues index, which the server didn't deliver.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                Button("Retry") { store.retry() }
                    .buttonStyle(.bordered)
                    .tint(.white)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    // crBarHtml: the sort cycle + section jumps.
                    HStack(spacing: 8) {
                        Button {
                            crSortRaw = crSort.next.rawValue
                        } label: {
                            Label(crSort.label, systemImage: "arrow.up.arrow.down")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white.opacity(0.9))
                        .accessibilityLabel("Sort: \(crSort.label). Tap to Change")
                        Divider().frame(height: 22)
                        ForEach(crSections, id: \.role) { sec in
                            Button {
                                withAnimation { proxy.scrollTo(sec.role, anchor: .top) }
                            } label: {
                                Text(sec.label)
                                    .font(.subheadline.weight(.semibold))
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white.opacity(0.9))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)

                    ForEach(crSections, id: \.role) { sec in
                        VStack(alignment: .leading, spacing: 10) {
                            Text("\(sec.label) (\(sec.items.count))")
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .id(sec.role)
                            LazyVGrid(columns: khTileColumns, alignment: .leading, spacing: 16) {
                                ForEach(sec.items, id: \.name) { person in
                                    NavigationLink {
                                        NativeCreatorView(name: person.name)
                                    } label: {
                                        KHExploreTile(
                                            title: person.name,
                                            detail: person.detail,
                                            imageURL: nil,
                                            fanURLs: person.fanDirs.compactMap { d in
                                                byDirLite[d].flatMap { store.cardCoverURL(k: $0.k, v: $0.v) }
                                            },
                                            dimmed: false)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        }
        }
    }
}

// MARK: - Reading Orders tab

private struct ExploreOrdersView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var engine: KHSearchEngine { KHSearchEngine(store: store) }

    private func tile(_ g: KHOrderGroup) -> some View {
        let own = engine.ordOwned(g)
        let dirs = Set(own.map { khDirOf(khFullPath($0)) })
        return NavigationLink {
            // openOrder: an order whose owned books live in a
            // single series opens that series instead, unless it
            // is a curated hero's order (checked first on the web).
            if store.curatedHeroForGroup(g.n) == nil,
               dirs.count == 1, let d = dirs.first, store.byDir[d] != nil {
                NativeSeriesView(dir: d)
            } else {
                NativeOrderView(group: g)
            }
        } label: {
            KHExploreTile(
                title: g.n,
                detail: curatedTile(g)?.label ?? engine.ordCount(g, own),
                imageURL: nil,
                fanURLs: curatedTile(g).map { tile in
                    tile.paths.prefix(3).map { p in store.coverCardURL(path: p) ?? "" }
                } ?? own.prefix(3).map { p in
                    store.coverCardURL(path: khFullPath(p)) ?? ""
                },
                dimmed: false)
        }
        .buttonStyle(.plain)
    }

    /// The web's ordTile: curated tiles count the curated order,
    /// including side stories.
    private func curatedTile(_ g: KHOrderGroup) -> (label: String, paths: [String])? {
        guard store.iss != nil, let hero = store.curatedHeroForGroup(g.n) else { return nil }
        let paths = KHCuratedTileCache.shared.paths(hero: hero, store: store)
        let rd = paths.filter { store.readsDone.contains($0) }.count
        let label = paths.isEmpty ? "0 Issues"
            : rd > 0 ? "\(rd)/\(paths.count) Read" : khIssueCountLabel(paths.count)
        return (label, paths)
    }

    private var splitGroups: (main: [KHOrderGroup], arcs: [KHOrderGroup], more: [KHOrderGroup]) {
        let eng = engine
        var main: [KHOrderGroup] = []
        var arcs: [KHOrderGroup] = []
        var more: [KHOrderGroup] = []
        var inElse = false
        for g in store.orders {
            let owned = !eng.ordOwned(g).isEmpty
            if g.d == 0 {
                inElse = g.n.range(of: "everything else", options: .caseInsensitive) != nil
                if owned {
                    if inElse { more.append(g) } else { arcs.append(g) }
                }
                continue
            }
            if g.d == nil,
               g.n.range(of: "everything else", options: .caseInsensitive) == nil,
               owned {
                main.append(g)
            }
        }
        return (main, arcs, more)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                let split = splitGroups
                let main = split.main
                if !main.isEmpty {
                    LazyVGrid(columns: khTileColumns, alignment: .leading, spacing: 16) {
                        ForEach(Array(main.enumerated()), id: \.offset) { _, g in
                            tile(g)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                // Story arcs: the d == 0 groups, split at the
                // "everything else" group (the web's storyArcs).
                let arcs = split.arcs
                let more = split.more
                if !arcs.isEmpty {
                    Text("Story Arcs and Eras")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                    LazyVGrid(columns: khTileColumns, alignment: .leading, spacing: 16) {
                        ForEach(Array(arcs.enumerated()), id: \.offset) { _, g in
                            tile(g)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                if !more.isEmpty {
                    Text("More Reading Orders")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                    LazyVGrid(columns: khTileColumns, alignment: .leading, spacing: 16) {
                        ForEach(Array(more.enumerated()), id: \.offset) { _, g in
                            tile(g)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                Button {
                    router.selectTab(.library)
                    router.showNativeLibraryRoot()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Open in the Classic Library")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("The same reading orders with notes, in the classic view.")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
            }
            .padding(.vertical, 8)
        }
    }
}

struct NativeOrderView: View {
    let group: KHOrderGroup
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var openSegs: Set<Int>? = nil
    @State private var showAllSegs: Set<Int> = []
    @State private var orderFlowSeed = Int.random(in: 0..<10000)
    @State private var orderSegmentTarget: Int? = nil
    @State private var orderFallbackKid: Int? = nil


    private var engine: KHSearchEngine { KHSearchEngine(store: store) }
    private var gi: Int {
        store.orders.firstIndex { $0.n == group.n && $0.p == group.p } ?? -1
    }
    private var own: [String] { engine.ordOwned(group) }
    private var ownFull: [String] { own.map { khFullPath($0) } }
    private var note: KHCharNote? {
        let n = group.n
        let k = n.lowercased().hasPrefix("the ")
            ? String(n.dropFirst(4)) : n
        return store.notesEv[n] ?? store.notesCh[n]
            ?? store.notesEv[k] ?? store.notesCh[k]
    }
    private var kids: [KHOrderKid] {
        let counts = store.orders.map { engine.ordOwned($0).count }
        return khOrdKids(store.orders, gi: gi, ownedCounts: counts).map { i in
            let g = store.orders[i]
            return KHOrderKid(index: i, title: g.n, blurb: g.b ?? "",
                              ownedPaths: engine.ordOwned(g).map { khFullPath($0) })
        }
    }
    private var segments: [KHOrderSegment] {
        khBuildOrderSegments(
            paths: ownFull, kids: kids, reads: store.readsBooks,
            iss: store.iss ?? [:], yrs: store.yrs,
            seriesNames: Dictionary(uniqueKeysWithValues:
                store.byDir.values.map { ($0.d, $0.n) }))
    }
    private var readCount: Int {
        ownFull.filter { store.readsBooks[$0]?.done == true }.count
    }
    private var cta: (path: String, again: Bool)? {
        guard !ownFull.isEmpty else { return nil }
        if let next = ownFull.first(where: { store.readsBooks[$0]?.done != true }) {
            return (next, false)
        }
        return (ownFull[0], true)
    }
    private var seriesInOrder: [KHSeriesRow] {
        var seen = Set<String>()
        var out: [KHSeriesRow] = []
        for p in ownFull {
            let d = khDirOf(p)
            if seen.insert(d).inserted, let row = store.byDir[d] { out.append(row) }
        }
        return out
    }
    private func isOpen(_ i: Int, segs: [KHOrderSegment]) -> Bool {
        if let openSegs { return openSegs.contains(i) }
        if segs.count <= 3 {
            let firstUnfin = segs.firstIndex { !$0.done } ?? 0
            return i == firstUnfin
        }
        return false
    }

    var body: some View {
        // The web's openOrder: a reading-order group named for a
        // curated hero opens that curated reading order.
        if let hero = store.curatedHeroForGroup(group.n) {
            NativeCuratedOrderView(hero: hero)
        } else if !store.secondaryLoaded && store.r9Curated.isEmpty {
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(khBG)
                .navigationTitle(group.n)
                .navigationBarTitleDisplayMode(.inline)
        } else {
            legacyOrderBody
        }
    }

    private var legacyOrderBody: some View {
        let segs = segments
        return ScrollViewReader { proxy in
        List {
            headerSection
            if !kids.isEmpty {
                kidsSection
            }
            if ownFull.count == 1, let only = ownFull.first {
                Section {
                    Button {
                        khOpenIssueFromOrder(only, groupName: group.n,
                                             paths: ownFull, router: router)
                    } label: {
                        VStack(spacing: 8) {
                            KHRemoteImage(urlString: store.coverCardURL(path: only)
                                          ?? store.coverURL(path: only))
                                .frame(width: 132, height: 198)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(khBookName(only))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                ForEach(Array(segs.enumerated()), id: \.offset) { i, seg in
                    segmentSection(i, seg, segs: segs)
                }
            }
            if ownFull.count != 1 && !seriesInOrder.isEmpty {
                Section {
                    ForEach(seriesInOrder, id: \.d) { row in
                        NavigationLink {
                            NativeSeriesView(dir: row.d)
                        } label: {
                            HStack(spacing: 12) {
                                KHRemoteImage(urlString: store.cardCoverURL(k: row.k, v: row.v))
                                    .frame(width: 44, height: 66)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(row.n)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                    Text(row.p + " · \(row.c) books")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Series in This Order")
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(khBG)
        .navigationTitle(group.n)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: orderSegmentTarget) { _, target in
            guard let target else { return }
            DispatchQueue.main.async {
                withAnimation { proxy.scrollTo("order-segment-\(target)", anchor: .top) }
                orderSegmentTarget = nil
            }
        }
        .navigationDestination(item: $orderFallbackKid) { ki in
            if store.orders.indices.contains(ki) {
                NativeOrderView(group: store.orders[ki])
            }
        }
        }
    }

    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(khNBooksOrIssues(own).lowercased() + " in reading order")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.65))
                if let note, !note.h.isEmpty {
                    Text(note.h)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                } else if let b = group.b, !b.isEmpty {
                    Text(b)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
                if let cta {
                    HStack(spacing: 10) {
                        Button {
                            khOpenIssueFromOrder(cta.path, groupName: group.n,
                                                 paths: ownFull, router: router)
                        } label: {
                            Text(cta.again ? "Read Again"
                                 : khReadLabel(started: khPartRead(store.readsBooks[cta.path]),
                                               path: cta.path))
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white)
                        .foregroundStyle(.black)
                        if !cta.again {
                            Button {
                                store.toggleSavedBook(path: cta.path)
                            } label: {
                                Image(systemName: store.savedList.contains("bk:" + cta.path)
                                      ? "bookmark.fill" : "bookmark")
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.bordered)
                            .tint(.white)
                            .accessibilityLabel(store.savedList.contains("bk:" + cta.path)
                                                ? "Remove from My List" : "Save to My List")
                        }
                    }
                }
                if !ownFull.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(readCount > 0
                             ? khReadPctLabel(readCount, ownFull.count)
                             : khIssueCountLabel(ownFull.count))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(readCount > 0 && readCount < ownFull.count ? KHTimelineColors.goldText : Color.white.opacity(0.85))
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.2))
                                Rectangle().fill(readCount > 0 && readCount < ownFull.count ? KHTimelineColors.gold : Color.white)
                                    .frame(width: ownFull.isEmpty ? 0
                                           : geo.size.width * CGFloat(readCount)
                                             / CGFloat(ownFull.count))
                            }
                        }
                        .frame(height: 4)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        }
    }

    /// The sub-order chapters as the web's Events & Eras Cover Flow.
    /// Tapping a cover opens that event below, as on the web.
    private var kidsSection: some View {
        let currentKids = kids
        let items = currentKids.map { kid in
            KHCharCoverFlowItem(
                id: String(kid.index), title: kid.title,
                years: khCfYearRange(kid.ownedPaths, iss: store.iss ?? [:], yrs: store.yrs),
                total: kid.ownedPaths.count,
                coverURL: kid.ownedPaths.first.flatMap {
                    store.coverCardURL(path: $0) ?? store.coverURL(path: $0)
                })
        }
        let pinned = ProcessInfo.processInfo.arguments.contains("-ComicsCoverFlowStartFirst")
        return Section {
            KHRunsCoverFlow(items: items,
                            startIndex: pinned || items.isEmpty ? 0 : orderFlowSeed % items.count) { item in
                guard let ki = Int(item.id) else { return }
                let segs = segments
                if let i = segs.firstIndex(where: { $0.type == "event" && $0.kidIndex == ki }) {
                    var next = openSegs ?? Set(segs.indices.filter { isOpen($0, segs: segs) })
                    next.insert(i)
                    openSegs = next
                    orderSegmentTarget = i
                } else if store.orders.indices.contains(ki) {
                    orderFallbackKid = ki
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        } header: {
            Text("Events & Eras")
        }
    }

    private func segmentSection(_ i: Int, _ seg: KHOrderSegment,
                                segs: [KHOrderSegment]) -> some View {
        let open = isOpen(i, segs: segs)
        let showAll = showAllSegs.contains(i)
        let shown = open ? (showAll ? seg.paths : Array(seg.paths.prefix(8))) : []
        let nextP = seg.paths.first { store.readsBooks[$0]?.done != true } ?? seg.paths.first
        return Section {
            if open {
                ForEach(Array(shown.enumerated()), id: \.offset) { j, path in
                    segmentRow(seg, path: path, index: j, nextP: nextP)
                }
                if seg.paths.count > 8 {
                    Button {
                        if showAll { showAllSegs.remove(i) } else { showAllSegs.insert(i) }
                    } label: {
                        Text(showAll ? "Show Less" : "Show More")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
                if seg.type == "event", seg.kidIndex >= 0,
                   seg.kidIndex < store.orders.count {
                    NavigationLink {
                        NativeOrderView(group: store.orders[seg.kidIndex])
                    } label: {
                        Text("Open Full Event Page")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            }
        } header: {
            Button {
                var next = openSegs ?? Set(segs.indices.filter { isOpen($0, segs: segs) })
                if open { next.remove(i) } else { next.insert(i) }
                openSegs = next
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if seg.done {
                            Text(String(i + 1))
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(KHTimelineColors.greenNumber)
                                .frame(width: 18, height: 18)
                                .background(KHTimelineColors.green, in: Circle())
                        } else if seg.read > 0 {
                            Text(String(i + 1))
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(KHTimelineColors.goldNumber)
                                .frame(width: 18, height: 18)
                                .background(KHTimelineColors.gold, in: Circle())
                        }
                        Text((seg.type == "event" ? "Event" : "Ongoing Run")
                             + (seg.years.isEmpty ? "" : " · " + seg.years))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.6))
                        Spacer()
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    Text(seg.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                    if !seg.blurb.isEmpty {
                        Text(seg.blurb)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .multilineTextAlignment(.leading)
                    }
                    let prog = khXoProg(seg.read, seg.total)
                    HStack(spacing: 8) {
                        Text(prog.text)
                            .font(.caption)
                            .foregroundStyle(seg.read > 0 && !seg.done ? KHTimelineColors.goldText : Color.white.opacity(0.7))
                        if prog.pct > 0 {
                            Text("\(prog.pct)%")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(seg.read > 0 && !seg.done ? KHTimelineColors.goldText : Color.white.opacity(0.7))
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .textCase(nil)
            .id("order-segment-\(i)")
        }
    }

    private func segmentRow(_ seg: KHOrderSegment, path: String,
                            index: Int, nextP: String?) -> some View {
        let state = store.readsBooks[path]
        let done = state?.done == true
        let isNext = path == nextP && !seg.done
        return HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 22)
            KHRemoteImage(urlString: store.coverCardURL(path: path)
                          ?? store.coverURL(path: path))
                .frame(width: 40, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(khBookName(path))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if done {
                        KHFAIcon(def: KHFA.check, height: 12)
                            .foregroundStyle(.green)
                    }
                }
                HStack(spacing: 6) {
                    Text("Part \(index + 1) of \(seg.total)"
                         + (isNext && seg.read > 0 ? " · Next Unread" : ""))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                    if OfflineComicStore.shared.has(path) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                if let state, !state.done, state.page > 1, state.pages > 0 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(0.22))
                            Rectangle().fill(Color.white)
                                .frame(width: geo.size.width * CGFloat(state.page)
                                       / CGFloat(state.pages))
                        }
                    }
                    .frame(height: 3)
                }
            }
            Spacer()
            if isNext {
                Button {
                    khOpenIssueFromOrder(path, groupName: group.n,
                                         paths: ownFull, router: router)
                } label: {
                    Text(seg.read > 0 ? "Continue" : "Read")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            khOpenIssueFromOrder(path, groupName: group.n,
                                 paths: ownFull, router: router)
        }
        .contextMenu {
            let k = khShortHash(path)
            KHIssueMenuItems(book: KHBookRow(path: path, t: khBookName(path),
                                             k: k, v: store.covers[k]),
                             dir: khDirOf(path), seriesName: "")
        }
    }
}

// MARK: - Years tab

private struct ExploreYearsView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var selectedYear: Int? = nil
    @AppStorage("kh.gsYear") private var gsYear = 0
    @State private var leads: [String: String] = [:]
    @State private var showFlow = false

    private var lites: [KHSeriesLite] {
        store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
    }
    private var byYear: [Int: [KHYearEntry]] {
        khYearsIndex(series: lites, yrs: store.yrs ?? [:])
    }
    private var years: [Int] {
        byYear.filter { $0.key <= 2026 && !$0.value.isEmpty }.map { $0.key }.sorted(by: >)
    }
    private var year: Int? { selectedYear ?? years.first }
    private var yearEvents: [KHEvent] {
        guard let year else { return [] }
        // yearEvents: ev.y[0] <= y <= ev.y[1] (a range check —
        // the old contains() missed an event's middle years).
        return store.events.filter { ev in
            guard let lo = ev.y.first, let hi = ev.y.last else { return false }
            return lo <= year && year <= hi
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(years, id: \.self) { y in
                            Button {
                                selectedYear = y
                            } label: {
                                Text(khYearText(y))
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(year == y ? Color.white : Color.white.opacity(0.14),
                                                in: Capsule())
                                    .foregroundStyle(year == y ? .black : .white)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if !yearEvents.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Events (\(yearEvents.count))")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(yearEvents, id: \.id) { ev in
                                    Button {
                                        showFlow = true
                                    } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            KHRemoteImage(urlString: leads[ev.id].flatMap {
                                                store.coverCardURL(path: $0) ?? store.coverURL(path: $0)
                                            })
                                            .frame(width: 108, height: 162)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                            Text(ev.n)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(2)
                                                .frame(width: 108, alignment: .leading)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }

                if let year {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Issues (\((byYear[year] ?? []).count))")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                        LazyVGrid(columns: khTileColumns, alignment: .leading, spacing: 16) {
                            ForEach(byYear[year] ?? [], id: \.series.d) { entry in
                                // yearCard: the cover is the
                                // series' latest-dated issue
                                // inside the year (a/z in the
                                // years data are DATES, never
                                // paths); the card opens the
                                // series, like the web's.
                                let best = khYearBestIssue(iss: store.iss ?? [:],
                                                           dir: entry.series.d, year: year)
                                let cover = best.flatMap {
                                    store.coverCardURL(path: $0.path)
                                } ?? (best != nil && entry.series.f != nil
                                      && khFullPath(entry.series.f!) == best!.path
                                      ? store.cardCoverURL(k: entry.series.k, v: entry.series.v)
                                      : nil)
                                NavigationLink {
                                    NativeSeriesView(dir: entry.series.d)
                                } label: {
                                    KHExploreTile(
                                        title: entry.series.n,
                                        detail: best.map { khFmtDate($0.date) }
                                            ?? (entry.z.isEmpty
                                                ? khYearCountText(entry.series)
                                                : khFmtDate(entry.z)),
                                        imageURL: nil,
                                        fanURLs: cover.map { [$0] } ?? [],
                                        dimmed: false)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .task(id: "\(store.events.count)|\(store.iixRaw != nil)|\(store.series.count)") {
            // Item H #4: was a one-shot .task — opened before
            // the events dataset landed, the leads stayed
            // empty for the life of the view. Re-resolve when
            // the inputs land (and only fill ids not already
            // resolved, so a warm pass is cheap).
            let engine = KHSearchEngine(store: store)
            var l = leads
            var changed = false
            for event in store.events where l[event.id] == nil {
                if let first = event.o.compactMap({ engine.evPartPath($0) }).first {
                    l[event.id] = first
                    changed = true
                }
            }
            if changed { leads = l }
        }
        .onAppear {
            if gsYear > 0 {
                selectedYear = gsYear
                gsYear = 0
            }
        }
        .onChange(of: gsYear) { _, y in
            if y > 0 {
                selectedYear = y
                gsYear = 0
            }
        }
        .fullScreenCover(isPresented: $showFlow) {
            KHCoverFlowView(
                items: yearEvents.map { ev in
                    KHCoverFlowItem(path: leads[ev.id] ?? "", title: ev.n, eventId: ev.id)
                }
            ) { item in
                showFlow = false
                if let id = item.eventId, !router.presentNativeEvent(id) {
                    router.openFromNativeExplore(["kind": "event", "id": id]) { _ in }
                }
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
    @State private var showFlow = false
    /// Item 38: known creator names for the credits links,
    /// derived once per data generation (the series page's
    /// creatorNames recipe), not per body pass.
    @State private var creatorNames: [String] = []
    /// EVINC: session-only on web too (default on).
    @State private var includeTieIns = true

    private var event: KHEvent? { store.events.first { $0.id == id } }
    private var pitch: KHPitch? { store.pitchesFull.first { $0.evid == id } }
    private var keepIdx: [Int] {
        event.map { khEvKeepIndices($0, includeTieIns: includeTieIns) } ?? []
    }
    private var ownPaths: [String] {
        guard let resolved else { return [] }
        return keepIdx.compactMap { resolved[$0] }
    }
    private var readCount: Int {
        ownPaths.filter { store.readsBooks[$0]?.done == true }.count
    }
    private var cta: (path: String, again: Bool)? {
        guard !ownPaths.isEmpty else { return nil }
        if let next = ownPaths.first(where: { store.readsBooks[$0]?.done != true }) {
            return (next, false)
        }
        return (ownPaths[0], true)
    }
    private var headCoverPath: String? {
        guard let event, let resolved else { return nil }
        return khEvHeadCoverIndex(event, resolved: resolved).map { resolved[$0] ?? "" }
            .flatMap { $0.isEmpty ? nil : $0 }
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
        .navigationTitle(event.map { khEvName($0) } ?? "Event")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(id)|\(store.events.count)|\(store.iixRaw != nil)|\(store.series.count)") {
            // Item H #4: this was a one-shot .task — if the
            // events/iix datasets hadn't landed when the page
            // opened, `resolved` stayed nil and the page spun
            // forever. Re-resolve whenever the inputs land;
            // resolution is cheap once the engine's caches
            // are warm.
            if let event {
                let engine = KHSearchEngine(store: store)
                resolved = event.o.map { engine.evPartPath($0) }
            }
        }
        .task(id: store.generation) {
            var names = Set(store.kdCreators.map { $0.name })
            for n in store.variantArtistData.keys { names.insert(n) }
            let credits: [String: KHIssueCredits] = (store.iss ?? [:]).mapValues {
                KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover)
            }
            for n in khCreatorIndex(issues: credits, validDirs: Set(store.byDir.keys)).keys {
                names.insert(n)
            }
            creatorNames = Array(names)
        }
        .fullScreenCover(isPresented: $showFlow) {
            KHCoverFlowView(
                items: ownPaths.map { KHCoverFlowItem(path: $0, title: khBookName($0)) }
            ) { item in
                showFlow = false
                _ = router.presentNativeIssue(item.path)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let event {
                // Items 35–37 (web openEvent head, verified):
                // the head cover floats at the TOP-RIGHT
                // (.ev-hcv: 100px wide, 2/3, margin-left 14)
                // and the kicker, title, badges and hook flow
                // BESIDE it; the buttons row clears below.
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        // Item 36: the web's evYears — one
                        // year or an en-dash range, never
                        // "2025, 2025".
                        Text(event.pub + " Event · " + khEventYearsText(event))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.65))
                        Text(event.n)
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        if !event.b.isEmpty {
                            HStack(spacing: 6) {
                                ForEach(event.b, id: \.self) { badge in
                                    Text(badge)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.white.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.white.opacity(0.9))
                                }
                            }
                        }
                        if !event.full {
                            Text("Core issues (no full sourced order yet)")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                        let hook = !event.h.isEmpty ? event.h : (pitch?.hook ?? "")
                        if !hook.isEmpty {
                            Text(hook)
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        // Item 38: the event pitch's franchise
                        // chip (the web hero's showcase pill)
                        // and its credits line, with creator
                        // names linking to their creator pages
                        // (the web's creatorLinks) — both were
                        // missing here.
                        if let pitch {
                            Text(khShowcasePill(pitch, seriesName: nil,
                                                seriesCount: pitch.n,
                                                seriesFile: nil, eventNames: []))
                                .textCase(.uppercase)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.2), in: Capsule())
                                .foregroundStyle(.white)
                            if !pitch.cr.isEmpty {
                                KHCredText(text: pitch.cr, names: creatorNames)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let hp = headCoverPath, let url = store.coverCardURL(path: hp) {
                        Button {
                            _ = router.presentNativeIssue(hp)
                        } label: {
                            KHRemoteImage(urlString: url)
                                .frame(width: 100, height: 150)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Read " + khBookName(hp))
                    }
                }
                if let cta {
                    // The web's .btns row after the clear:
                    // .b-pri (white pill, min-height 44) +
                    // .b-sec dark "+ My List" (transparent
                    // pill, 1.5px border, min-height 44,
                    // padding 0 18) — item 37: a normal-sized
                    // button, not a giant bordered oval.
                    HStack(spacing: 10) {
                        Button {
                            khOpenIssue(cta.path, router: router) {}
                        } label: {
                            Text(cta.again ? "Read Again"
                                 : khReadLabel(started: khPartRead(store.readsBooks[cta.path]),
                                               path: cta.path))
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                                .padding(.horizontal, 22)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white, in: Capsule())
                                .foregroundStyle(.black)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        if !cta.again {
                            Button {
                                store.toggleSavedBook(path: cta.path)
                            } label: {
                                Text(store.savedList.contains("bk:" + cta.path)
                                     ? "✓ On My List" : "+ My List")
                                    .font(.subheadline.weight(.bold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 18)
                                    .frame(minHeight: 44)
                                    .background(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
                                    .foregroundStyle(.white)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(store.savedList.contains("bk:" + cta.path)
                                                ? "Remove from My List" : "Save to My List")
                        }
                    }
                }
                if resolved != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(khEvProgressText(read: readCount, owned: ownPaths.count,
                                              kept: keepIdx.count))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(readCount > 0 && readCount < ownPaths.count ? KHTimelineColors.goldText : Color.white.opacity(0.85))
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.2))
                                Rectangle().fill(readCount > 0 && readCount < ownPaths.count ? KHTimelineColors.gold : Color.white)
                                    .frame(width: ownPaths.isEmpty ? 0
                                           : geo.size.width * CGFloat(readCount) / CGFloat(ownPaths.count))
                            }
                        }
                        .frame(height: 4)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var partsList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Reading Order")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Spacer()
                if let event, event.o.contains(where: { $0.kind != "c" }) {
                    Toggle("Include Tie-Ins", isOn: $includeTieIns)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .fixedSize()
                        .tint(.white)
                }
                if ownPaths.count > 1 {
                    Button {
                        showFlow = true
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
            .padding(.bottom, 6)
            if resolved == nil {
                ProgressView().tint(.white.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else if let event {
                LazyVStack(spacing: 0) {
                    ForEach(keepIdx, id: \.self) { idx in
                        // Item 38: on the web the whole part
                        // row is a link to the issue; make the
                        // row open the native issue page.
                        if let path = resolved![idx] {
                            Button {
                                _ = router.presentNativeIssue(path)
                            } label: {
                                partRow(event.o[idx], index: idx, total: event.o.count,
                                        path: path)
                            }
                            .buttonStyle(.plain)
                        } else {
                            partRow(event.o[idx], index: idx, total: event.o.count,
                                    path: nil)
                        }
                        Divider().background(Color.white.opacity(0.12))
                            .padding(.leading, 16)
                    }
                }
            }
        }
    }

    private func partRow(_ part: KHEventPart, index: Int, total: Int, path: String?) -> some View {
        let state = path.flatMap { store.readsBooks[$0] }
        let done = state?.done == true
        let role = part.kind == "c" ? "Core" : "Tie-In"
        let yr = part.year != 0 ? " · \(part.year)" : ""
        return HStack(spacing: 10) {
            if let path, let url = store.coverCardURL(path: path) {
                KHRemoteImage(urlString: url)
                    .frame(width: 40, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 40, height: 60)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(path.map { khBookName($0) } ?? (part.label.isEmpty ? part.key : part.label))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(path == nil ? .white.opacity(0.45) : .white)
                        .lineLimit(2)
                    if done {
                        KHFAIcon(def: KHFA.check, height: 12)
                            .foregroundStyle(.green)
                    }
                }
                if let path {
                    let relDir = khDirOf(path.hasPrefix(khComicsRoot) ? String(path.dropFirst(khComicsRoot.count)) : path)
                    let chip = khBookLabel(path,
                                           siblings: (store.iss ?? [:]).keys.filter {
                                               khDirOf($0) == relDir
                                           },
                                           iss: store.iss ?? [:])
                    if !chip.isEmpty {
                        Text(chip)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                HStack(spacing: 6) {
                    Text("Part \(index + 1) of \(total) · \(role)\(yr)"
                         + (path == nil ? " · Not in Your Library" : ""))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                    if let path, OfflineComicStore.shared.has(path) {
                        KHFAIcon(def: KHFA.arrowDown, height: 12)
                            .foregroundStyle(.white.opacity(0.6))
                    }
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
            if path != nil {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture {
            if let path { _ = router.presentNativeIssue(path) }
        }
        .contextMenu {
            if let path {
                let k = khShortHash(path)
                KHIssueMenuItems(book: KHBookRow(path: path, t: khBookName(path),
                                                 k: k, v: store.covers[k]),
                                 dir: khDirOf(path), seriesName: "")
            }
        }
    }
}

// MARK: - Characters / topics shelves

struct NativeShelfRootView: View {
    let name: String
    let rx: String
    var kind: String = "topic"
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if kind == "char" {
                    NativeCharView(name: name, rx: rx)
                } else {
                    NativeTopicView(name: name, rx: rx)
                }
            }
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

// MARK: - Creators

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
    @State private var flowItems: [KHCoverFlowItem]? = nil
    @State private var flowStart = 0
    @State private var vaMode: String? = nil
    @State private var vaShown = 60
    @State private var covShown = 60
    @State private var gallery: KHCXGalleryRequest? = nil
    @State private var shareItems: [Any]? = nil

    // Item M: creditedDirs mapped the ENTIRE iss map
    // (20k entries, string building per entry) on every
    // body render — the same block-on-render disease as
    // the character page, smaller dose. It now computes
    // once per data generation into state, in a .task
    // after first paint; the header's loading state
    // covers the gap.
    @State private var creditedState: [String] = []
    @State private var pitchesState: [KHPitch] = []
    @AppStorage(KHLibraryViewMode.defaultsKey) private var libModeRaw: String = KHLibraryViewMode.cover.rawValue
    @AppStorage("kh.fmt") private var fmt = "all"
    @State private var seriesGridWidth: CGFloat = 0
    @State private var writerDirs: [String] = []
    @State private var artistDirs: [String] = []
    @State private var writerMode = KHLibraryViewMode.cover.rawValue
    @State private var artistMode = KHLibraryViewMode.cover.rawValue
    @State private var writerFmt = "all"
    @State private var artistFmt = "all"
    @State private var activeSection = "writer"
    @State private var entrySection: String? = nil
    @State private var entryApplied = false
    @State private var sectionTops: [String: CGFloat] = [:]
    private var libMode: KHLibraryViewMode {
        KHLibraryViewMode(rawValue: libModeRaw) ?? .cover
    }
    private var creditedDirs: [String] { creditedState }
    private func computeCredited() {
        pitchesState = store.pitchesFull.filter { khCreditMatch($0.cr, name: name) }
        guard let iss = store.iss else { creditedState = []; return }
        // Item 5 (verified bug): iss keys are library-RELATIVE
        // paths, but store.byDir is keyed by ABSOLUTE dirs —
        // the web's creatorSeriesOf runs fullPath(k) first.
        // Without this, every row's byDir lookup missed and
        // the Series section rendered empty.
        creditedState = khCreatorDirs(
            issues: iss.map { (path: khFullPath($0.key), w: $0.value.w, a: $0.value.a, c: $0.value.cover) },
            name: name)
        var writers = Set<String>()
        var artists = Set<String>()
        for (key, e) in iss {
            let dir = (khFullPath(key) as NSString).deletingLastPathComponent
            guard store.byDir[dir] != nil else { continue }
            if khCreditMatch(e.w, name: name) { writers.insert(dir) }
            if khCreditMatch(e.a, name: name) { artists.insert(dir) }
        }
        writerDirs = Array(writers)
        artistDirs = Array(artists)
    }
    /// Item H #3/#11: the web falls back to the creator's
    /// PITCH dirs when the credits index has nothing (or
    /// hasn't landed) — native showed an empty Series
    /// section. The header sub and the section both read
    /// this.
    private var displayDirs: [String] {
        if !creditedDirs.isEmpty { return creditedDirs }
        var seen = Set<String>()
        return pitches.map { $0.dir }.filter {
            store.byDir[$0] != nil && seen.insert($0).inserted
        }
    }
    private var pitches: [KHPitch] { pitchesState }
    private var note: KHCreatorNote? {
        store.notesCr[name]
            ?? store.notesCr.first { $0.key.lowercased() == name.lowercased() }?.value
    }
    /// galList(name): the books whose COVER credit names the
    /// artist, full paths in natural order.
    private var creditedCoverPaths: [String] {
        guard let iss = store.iss else { return [] }
        return iss.filter { khCreditMatch($0.value.cover, name: vaKey ?? name) }
            .map { khFullPath($0.key) }
            .sorted(by: khNatLess)
    }
    private var vaKey: String? {
        store.variantArtistData.keys.first { $0.lowercased() == name.lowercased() }
    }
    private var vaData: KHVariantArtistData? {
        vaKey.flatMap { store.variantArtistData[$0] }
    }
    private var vaOwned: [KHVariantOwnedIssue] {
        guard let vaData else { return [] }
        return khVAOwnedIssues(vaData, seriesDirs: Set(store.byDir.keys),
                               iixRaw: store.iixRaw)
    }
    private var vaSets: [KHVariantSetResolved] {
        guard let vaData else { return [] }
        return khVAResolvedSets(vaData, owned: vaOwned)
    }
    private var vaGallery: [KHVAGalleryEntry] {
        guard let vaData else { return [] }
        return khVAGalleryList(vaData, owned: vaOwned, galPaths: creditedCoverPaths)
    }
    private var effectiveVaMode: String {
        vaMode ?? (vaData.map { khVADefaultMode($0) } ?? "all")
    }
    private var createdChars: [String] {
        let engine = KHSearchEngine(store: store)
        return khCreatedChars(creator: name, facts: store.r9CharFacts,
                              charRx: store.kdChars,
                              fixName: { engine.fixName($0) },
                              matchCount: { engine.matchAll($0).count })
    }

    var body: some View {
        ScrollViewReader { proxy in
        List {
            headerSection
            if creatorSections.count > 1 {
                Section {
                    EmptyView()
                } header: {
                    creatorSegmentBar(proxy: proxy)
                }
            }
            if !writerDirs.isEmpty {
                roleSeriesSection(id: "writer", title: "Writer", subtitle: "Series they wrote", dirs: writerDirs, modeRaw: $writerMode, fmt: $writerFmt)
            }
            if !artistDirs.isEmpty {
                roleSeriesSection(id: "artist", title: "Artist", subtitle: "Series with interior art by them", dirs: artistDirs, modeRaw: $artistMode, fmt: $artistFmt)
            }
            if hasCoversSection {
                Section {
                    Text("Covers")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .id("covers")
                        .background(sectionMarker("covers"))
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 2, trailing: 16))
                    Text("Regular covers, variants, and connecting covers")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 6, trailing: 16))
                }
            }
            // Item 4: the web creator page has NO "Showcases"
            // pitch-text section — after Series it shows the
            // artist's connecting-cover SETS (CX) and variant
            // covers (VA). The old pitches-as-text-lines
            // section is removed; the sets and variant covers
            // below are the section, as on the web.
            KHCXSetsSection(name: name)
            if let vaData, !vaOwned.isEmpty {
                vaSection(data: vaData)
            } else if !creditedCoverPaths.isEmpty {
                coversSection
            }
            if !createdChars.isEmpty {
                Section {
                    FlowChips(names: createdChars) { ch in
                        if let entry = store.kdChars.first(where: { $0.name == ch }) {
                            if !router.presentNativeShelf(name: ch, rx: entry.rx) {
                                router.openFromNativeExplore(["kind": "char", "name": ch]) { _ in }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                } header: {
                    Text("Characters Created \(createdChars.count)")
                }
            }
            if creditedDirs.isEmpty && vaOwned.isEmpty
                && creditedCoverPaths.isEmpty && note == nil {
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
        .coordinateSpace(name: "creatorList")
        .onPreferenceChange(KHCreatorSectionTops.self) { tops in
            sectionTops = tops
            let visible = creatorSections.filter { (tops[$0] ?? 9999) <= 72 }
            if let last = visible.last, last != activeSection { activeSection = last }
        }
        .fullScreenCover(item: $gallery) { req in
            KHCXGalleryView(artist: vaKey ?? name, entries: req.entries, start: req.index)
        }
        .sheet(isPresented: Binding(get: { shareItems != nil },
                                     set: { if !$0 { shareItems = nil } })) {
            if let shareItems {
                KHShareSheet(items: shareItems)
            }
        }
        // Item M: fill the credited/pitch state after
        // first paint, once per data generation.
        .task(id: "\(name)|\(store.generation)") {
            computeCredited()
            applyEntryScroll(proxy)
        }
        .opacity(entryApplied ? 1 : 0)
        .onAppear {
            if entrySection == nil { entrySection = router.creatorEntrySection }
            router.creatorEntrySection = nil
        }
        }
    }

    private var hasCoversSection: Bool {
        !vaOwned.isEmpty || !creditedCoverPaths.isEmpty || khCXArtist(forName: name, alias: store.cxAlias) != nil
    }

    private var creatorSections: [String] {
        var out: [String] = []
        if !writerDirs.isEmpty { out.append("writer") }
        if !artistDirs.isEmpty { out.append("artist") }
        if hasCoversSection { out.append("covers") }
        return out
    }

    private func applyEntryScroll(_ proxy: ScrollViewProxy) {
        guard !entryApplied else { return }
        guard store.iss != nil else { return }
        entryApplied = true
        let wanted = entrySection
        let target: String?
        if let wanted, creatorSections.contains(wanted) {
            target = wanted
        } else {
            target = creatorSections.first
        }
        guard let target else { return }
        activeSection = target
        guard target != creatorSections.first else { return }
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { proxy.scrollTo(target, anchor: .top) }
    }

    private func creatorSegmentBar(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 4) {
            ForEach(creatorSections, id: \.self) { id in
                Button {
                    activeSection = id
                    withAnimation(.easeInOut(duration: 0.28)) {
                        proxy.scrollTo(id, anchor: .top)
                    }
                } label: {
                    Text(id == "writer" ? "Writer" : id == "artist" ? "Artist" : "Covers")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(activeSection == id ? .black : .white.opacity(0.85))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(activeSection == id ? Color.white : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.10), in: Capsule())
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(khBG)
    }

    private func sectionMarker(_ id: String) -> some View {
        GeometryReader { geo in
            Color.clear.preference(key: KHCreatorSectionTops.self, value: [id: geo.frame(in: .named("creatorList")).minY])
        }
    }

    @ViewBuilder
    private func roleSeriesSection(id: String, title: String, subtitle: String, dirs: [String], modeRaw: Binding<String>, fmt: Binding<String>) -> some View {
        let mode = KHLibraryViewMode(rawValue: modeRaw.wrappedValue) ?? .cover
        let shown = orderedRoleSeries(dirs).filter { khFmtVisible($0, fmt: fmt.wrappedValue) }
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold()).foregroundStyle(.white)
                Text(subtitle).font(.caption).foregroundStyle(.white.opacity(0.6))
            }
            .id(id)
            .background(sectionMarker(id))
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 4, trailing: 16))
            HStack(alignment: .center, spacing: 8) {
                KHCompactOptionBar(options: [(value: "all", label: "All"),
                                             (value: "books", label: "Books"),
                                             (value: "issues", label: "Issues")],
                                   selection: fmt)
                Spacer()
                Text("Oldest First")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                KHCreatorViewSwitch(modeRaw: modeRaw)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            if mode == .cover {
                creatorCoverGrid(shown)
            } else {
                ForEach(shown, id: \.d) { lite in
                    creatorSeriesRow(lite)
                }
            }
        }
    }

    private func orderedRoleSeries(_ dirs: [String]) -> [KHSeriesLite] {
        var list = dirs.compactMap { dir -> KHSeriesLite? in
            guard let row = store.byDir[dir] else { return nil }
            return khExploreLite(row, store: store)
        }
        list.sort { a, b in
            let ya = khYearOf(a.n), yb = khYearOf(b.n)
            if ya != yb { return ya < yb }
            return khPlain(a.n).localizedCaseInsensitiveCompare(khPlain(b.n)) == .orderedAscending
        }
        let engine = KHRatingsEngine(
            ratings: store.ratingsRaw,
            series: store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) },
            chars: store.kdChars.map { (name: $0.name, rx: $0.rx) },
            events: store.kdEvents.map { (name: $0.name, rx: $0.rx) },
            issues: (store.iss ?? [:]).mapValues { KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover) })
        if engine.affinity().n > 0 {
            list = list.enumerated().map { (s: $0.element, i: $0.offset, tier: khTierOf(engine.seriesFactor($0.element))) }
                .sorted { a, b in a.tier != b.tier ? a.tier > b.tier : a.i < b.i }
                .map { $0.s }
        }
        if let start = creatorStartDir, let idx = list.firstIndex(where: { $0.d == start }) {
            let item = list.remove(at: idx)
            list.insert(item, at: 0)
        }
        return list
    }


    /// Web exploreSheet creator order: oldest year first, then name;
    /// with ratings, higher affinity tiers move up; the note's
    /// starting series moves to the front.
    private var orderedSeries: [KHSeriesLite] {
        var list = displayDirs.compactMap { dir -> KHSeriesLite? in
            guard let row = store.byDir[dir] else { return nil }
            return khExploreLite(row, store: store)
        }
        list.sort { a, b in
            let ya = khYearOf(a.n), yb = khYearOf(b.n)
            if ya != yb { return ya < yb }
            return khPlain(a.n).localizedCaseInsensitiveCompare(khPlain(b.n)) == .orderedAscending
        }
        let engine = KHRatingsEngine(
            ratings: store.ratingsRaw,
            series: store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) },
            chars: store.kdChars.map { (name: $0.name, rx: $0.rx) },
            events: store.kdEvents.map { (name: $0.name, rx: $0.rx) },
            issues: (store.iss ?? [:]).mapValues { KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover) })
        if engine.affinity().n > 0 {
            list = list.enumerated().map { (s: $0.element, i: $0.offset, tier: khTierOf(engine.seriesFactor($0.element))) }
                .sorted { a, b in a.tier != b.tier ? a.tier > b.tier : a.i < b.i }
                .map { $0.s }
        }
        if let start = creatorStartDir, let idx = list.firstIndex(where: { $0.d == start }) {
            let item = list.remove(at: idx)
            list.insert(item, at: 0)
        }
        return list
    }

    private var creatorStartDir: String? {
        guard let sid = note?.s, !sid.isEmpty else { return nil }
        return store.pitchesFull.first { $0.id == sid }?.dir
    }

    private var shownSeries: [KHSeriesLite] {
        orderedSeries.filter { khFmtVisible($0, fmt: fmt) }
    }

    private func creatorSeriesRow(_ lite: KHSeriesLite) -> some View {
        Button {
            if !router.presentNativeSeries(lite.d) {
                router.openFromNativeExplore(["kind": "series", "dir": lite.d]) { _ in }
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
                    Text(lite.p + " · \(lite.c) books")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .khSeriesCardMenu(dir: lite.d, openFrom: "explore")
        .accessibilityIdentifier("kh-menu-card")
    }

    private func creatorCoverGrid(_ series: [KHSeriesLite]) -> some View {
        let width = seriesGridWidth > 1 ? seriesGridWidth : 390
        let cols = khLibraryAZColumnCount(width: width)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: cols)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            ForEach(series, id: \.d) { lite in
                KHLibraryCoverTile(lite: lite)
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: KHCreatorGridWidthKey.self, value: geo.size.width)
            }
        )
        .onPreferenceChange(KHCreatorGridWidthKey.self) { seriesGridWidth = $0 }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
    }

    /// The page header: the follow bell (the watched-creators
    /// prefs family) and the notes.json bio (hook + long bio +
    /// source link), when the creator has one.
    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    // Item 3: a normal-height Follow pill —
                    // fixed 40pt height (the bordered style +
                    // minHeight stretched it to ~100pt in the
                    // List row). The bell is the web's fa-bell
                    // (item 18).
                    Button {
                        store.toggleWatch(kind: "p", name: name)
                    } label: {
                        HStack(spacing: 7) {
                            KHFAIcon(def: KHFA.bell, height: 14)
                            Text(store.wfHas(kind: "p", name: name) ? "Following" : "Follow")
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(store.wfHas(kind: "p", name: name)
                                    ? Color.white : Color.white.opacity(0.14),
                                    in: Capsule())
                        .foregroundStyle(store.wfHas(kind: "p", name: name) ? .black : .white)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                // Item H #11: the web's creator sub —
                // "N Series in Your Library" — was missing.
                if !displayDirs.isEmpty {
                    Text("\(displayDirs.count) \(displayDirs.count == 1 ? "Series" : "Series") in Your Library")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.65))
                } else if store.iss == nil && !store.secondaryLoaded {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                            .controlSize(.small)
                        Text("Loading series…")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                if let note {
                    if !note.h.isEmpty {
                        Text(note.h)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    if !note.bio.isEmpty {
                        Text(note.bio)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    if let src = note.src, let url = URL(string: src) {
                        // Build 99, Item 11: white +
                        // underlined — no blue links.
                        Link(destination: url) {
                            Text("Source").underline()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
        }
    }

    /// renderVariantArtist: the artist's sets as headed strips
    /// (Download Connected Image when the set carries a dl id),
    /// then the filter pills and the paged covers grid (60,
    /// then +120 per Show More).
    private func vaSection(data: KHVariantArtistData) -> some View {
        let pills = khVAPills(data, owned: vaOwned)
        let filtered = khVAFilter(vaOwned, mode: effectiveVaMode)
        return Section {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(vaSets.enumerated()), id: \.offset) { _, set in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(set.name)
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text(khCXIssuesWord(set.items.count))
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.6))
                            Spacer()
                        }
                        if let dl = set.dl {
                            Button {
                                downloadConnected(id: dl, name: set.name)
                            } label: {
                                Text("Download Connected Image")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(.white)
                        }
                        if set.layout == "square" {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)],
                                      spacing: 10) {
                                ForEach(Array(set.items.enumerated()), id: \.offset) { _, item in
                                    vaStripCard(item, natural: set.layout != "square")
                                }
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 8) {
                                    ForEach(Array(set.items.enumerated()), id: \.offset) { _, item in
                                        vaStripCard(item)
                                    }
                                }
                            }
                        }
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(pills.enumerated()), id: \.offset) { _, pill in
                            Button {
                                vaMode = pill.mode
                                vaShown = 60
                            } label: {
                                Text("\(pill.label) \(pill.count)")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(effectiveVaMode == pill.mode
                                                ? Color.white : Color.white.opacity(0.14),
                                                in: Capsule())
                                    .foregroundStyle(effectiveVaMode == pill.mode
                                                     ? .black : .white.opacity(0.85))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Text(vaHeading(filtered.count))
                    .font(.headline)
                    .foregroundStyle(.white)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                    ForEach(Array(filtered.prefix(vaShown).enumerated()), id: \.offset) { _, item in
                        vaGridCard(item)
                    }
                }
                if vaShown < filtered.count {
                    Button {
                        vaShown += 120
                    } label: {
                        Text("Show More (\(filtered.count - vaShown))")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 16))
        }
    }

    private func vaHeading(_ count: Int) -> String {
        let label = effectiveVaMode == "variants" ? "Variant Covers"
            : effectiveVaMode == "cover" ? "Cover Art" : "All Covers"
        return label + " · " + khCXIssuesWord(count)
    }

    private func vaStripCard(_ item: KHVariantOwnedIssue, natural: Bool = true) -> some View {
        Button {
            openVAGallery(path: khComicsRoot + item.relPath, img: item.img)
        } label: {
            Group {
                if natural {
                    KHNaturalStripImage(urlString: item.img.isEmpty ? nil : item.img, height: 138)
                } else {
                    KHRemoteImage(urlString: item.img.isEmpty ? nil : item.img, contentMode: .fit)
                        .aspectRatio(2 / 3, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityLabel(khBookName(khComicsRoot + item.relPath) + " Cover")
        }
        .buttonStyle(.plain)
    }

    private func vaGridCard(_ item: KHVariantOwnedIssue) -> some View {
        let full = khComicsRoot + item.relPath
        return Button {
            openVAGallery(path: full, img: item.img)
        } label: {
            VStack(spacing: 4) {
                KHRemoteImage(urlString: item.img.isEmpty ? nil : item.img)
                    .frame(width: 100, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                Text(khBookName(full))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2)
                    .frame(width: 100)
            }
        }
        .buttonStyle(.plain)
    }

    private func openVAGallery(path: String, img: String) {
        let idx = khVAGalleryIndex(vaGallery, path: path, img: img)
        if idx >= 0 {
            gallery = KHCXGalleryRequest(
                entries: vaGallery.map {
                    KHCXGalleryEntry(path: $0.path, img: $0.img, variant: $0.variant)
                },
                index: idx)
        } else {
            _ = router.presentNativeIssue(path)
        }
    }

    /// The web's Download Connected Image for VA sets:
    /// GET /api/connected?id=<dl>. Native saves through the
    /// share sheet, as with the CX panoramas.
    private func downloadConnected(id: String, name: String) {
        let urlString = khSiteOrigin + "/api/connected?id="
            + (id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? id)
        Task {
            guard let req = store.imageRequest(urlString),
                  let (data, _) = try? await URLSession.shared.data(for: req),
                  let img = UIImage(data: data) else { return }
            await MainActor.run { shareItems = [img] }
        }
    }

    /// addCovers for artists without VA data: the cover-credit
    /// covers grid, paged 60 then +120, cards opening the
    /// gallery over galList.
    private var coversSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                // Item H #11: the web's explicit "View
                // Gallery" button — the gallery used to be
                // reachable only by tapping a cover, which
                // nothing on the page advertises.
                Button {
                    gallery = KHCXGalleryRequest(
                        entries: creditedCoverPaths.map {
                            KHCXGalleryEntry(path: $0, img: "", variant: false)
                        },
                        index: 0)
                } label: {
                    Text("View Gallery")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .tint(.white)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                    ForEach(Array(creditedCoverPaths.prefix(covShown).enumerated()),
                            id: \.offset) { i, path in
                        Button {
                            gallery = KHCXGalleryRequest(
                                entries: creditedCoverPaths.map {
                                    KHCXGalleryEntry(path: $0, img: "", variant: false)
                                },
                                index: i)
                        } label: {
                            VStack(spacing: 4) {
                                KHRemoteImage(urlString: store.coverCardURL(path: path)
                                              ?? store.coverURL(path: path))
                                    .frame(width: 100, height: 150)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                Text(khBookName(path))
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.7))
                                    .lineLimit(2)
                                    .frame(width: 100)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                if covShown < creditedCoverPaths.count {
                    Button {
                        covShown += 120
                    } label: {
                        Text("Show More (\(creditedCoverPaths.count - covShown))")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 16))
        } header: {
            Text("Covers \(creditedCoverPaths.count)")
        }
    }
}

/// A wrapping row of tappable chips (createdCharsHtml's
/// .xchips), laid out by a small flow Layout.
struct FlowChips: View {
    let names: [String]
    let onTap: (String) -> Void

    var body: some View {
        KHFlowLayout(spacing: 8) {
            ForEach(names, id: \.self) { n in
                Button {
                    onTap(n)
                } label: {
                    Text(n)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        .foregroundStyle(.white.opacity(0.9))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Minimal left-to-right wrapping layout (rows of subviews,
/// wrapping at the proposal width).
struct KHFlowLayout: Layout {
    var spacing: CGFloat = 8

    /// A subview is measured against the row's width, not
    /// just at its ideal size. Build 105, Item 26: the
    /// old .unspecified-only measurement placed every
    /// subview at its IDEAL width — when a hero credit's
    /// creator names matched no known names, the whole
    /// credit sentence was ONE plain segment ~500pt wide,
    /// and the layout placed it at that width inside a
    /// ~290pt hero text column, so the credit ran under
    /// the floating rail (Noah's build-104 screenshot).
    /// A subview wider than the row is now re-measured
    /// with the row's width proposed, so it wraps
    /// internally and reports its multi-line height;
    /// narrower subviews keep their ideal size, and
    /// measurement and placement always agree.
    private func flowSize(of v: LayoutSubview, maxW: CGFloat) -> CGSize {
        let ideal = v.sizeThatFits(.unspecified)
        guard maxW.isFinite, ideal.width > maxW else { return ideal }
        return v.sizeThatFits(ProposedViewSize(width: maxW, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let sz = flowSize(of: v, maxW: maxW)
            if x > 0 && x + sz.width > maxW {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
        return CGSize(width: maxW == .infinity ? x : maxW, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let sz = flowSize(of: v, maxW: bounds.width)
            if x > bounds.minX && x + sz.width > bounds.maxX {
                x = bounds.minX
                y += rowH + spacing
                rowH = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

/// Identifiable wrapper for presenting a cover flow from the
/// creator page at a chosen start index.
struct KHCreatorFlow: Identifiable {
    let items: [KHCoverFlowItem]
    let start: Int
    var id: String { items.first?.id ?? "flow" }
}

private struct KHCreatorGridWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct KHCreatorSectionTops: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

/// Two-icon grid/list switch. Both icons stay visible; the selected one is filled.
struct KHCreatorViewSwitch: View {
    @Binding var modeRaw: String
    private var mode: KHLibraryViewMode { KHLibraryViewMode(rawValue: modeRaw) ?? .cover }
    var body: some View {
        HStack(spacing: 2) {
            icon(.cover, KHFA.grip, "Cover View")
            icon(.list, KHFA.listUl, "List View")
        }
        .padding(3)
        .background(Color.white.opacity(0.10), in: Capsule())
    }
    private func icon(_ value: KHLibraryViewMode, _ def: KHFAIconDef, _ label: String) -> some View {
        Button { modeRaw = value.rawValue } label: {
            KHFAIcon(def: def, height: 14)
                .foregroundStyle(mode == value ? .black : .white)
                .frame(width: 36, height: 30)
                .background(mode == value ? Color.white : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(mode == value ? [.isSelected] : [])
    }
}
