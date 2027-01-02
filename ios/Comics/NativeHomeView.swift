
func khActiveWindowWidth() -> Double {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
    if let window, window.bounds.width > 0 {
        return Double(window.bounds.width)
    }
    return Double(UIScreen.main.bounds.width)
}

import SwiftUI
import UIKit

// MARK: - Native Home (Phase 1, Dec 30 2026)
//
// The Home tab's root is now the native Home surface; the tab's
// retained web view stays in the hierarchy underneath as the
// result layer (the Search scene's pattern): opens that don't have
// a native surface yet go through window.__khNativeOpen in that
// web view and bring the layer forward, and the layer's Back
// chain ends back here. Composition — hero pick, Three Picks,
// Continue Reading, the rotating rows — is HomeModel.swift's port
// of the web Home's own logic over the same data, so the native
// Home deals what the web Home deals.
//
// Dec 30 parity build: the full web Home catalog is ported —
// showcase hero first, Continue, Downloaded, My List (Saved),
// the New Series Trio pinned above the Frank Miller Tribute,
// Milestones, the rotating generators (seasonal rows first,
// Because after them, then the shuffled generator list incl.
// connecting variants, one-shots, decades, storylines,
// writer/interior/cover-artist spotlights, franchise events,
// This Year in Comics, locations, hidden gems, historical /
// time travel / multiverse, villain spotlights), the Marvel
// drops rows spliced into the rotation, the second showcase,
// and the More tail (Followed Issues, Eisner Winner,
// Character Spotlights, theme sections). Two Saved-row pieces
// have no native or server source and stay web-only: the
// individually saved BOOKS and the saved upcoming releases
// (both live only in the web layer's localStorage).

struct HomeTabRootView: View {
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        ZStack {
            Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255)
                .ignoresSafeArea()
            ComicsWebView(tab: .home)
                .ignoresSafeArea()
            if !router.homeWebVisible {
                NativeHomeView()
                    .transition(.opacity)
            }
        }
        .onAppear {
            router.registerHomeRootShower {
                AppRouter.shared.setHomeWebVisible(false)
            }
            NativeSearchStore.shared.start()
        }
    }
}

// MARK: - Snapshot

/// Everything the native Home renders for one data generation,
/// computed once per generation (the hero walk is a 120-day
/// simulation — cheap, but not per-body-pass cheap).
struct KHHomeSnapshot {
    var edition: KHEdition
    var hero: KHPitch?
    var hero2: KHPitch?
    var three: [KHPitch]
    var threeN: Int
    var continueItems: [KHContinueItem]
    var rows: [KHHomeRow]
    var newSeries: [KHPitch]
    var downloads: [OfflineComicStore.Entry]
    var byDir: [String: KHSeriesLite]
    var eventNames: Set<String>
    // Full-parity sections (Dec 30), in web order.
    var savedRow: KHHomeRow?
    var newSeriesRow: KHHomeRow?
    var millerRow: KHHomeRow?
    var milestonesRow: KHHomeRow?
    var dropsRows: [KHHomeRow]
    var followedRow: KHHomeRow?
    var eisnerEntry: KHEisnerEntry?
    var eisnerSeries: KHSeriesLite?
    var spotlightRows: [KHHomeRow]
    var themeRows: [KHHomeRow]
    /// Item K: the rotation block as a rendered feed
    /// (rows + Three Picks + drops + hero2 splices),
    /// already run through the wide-row spacing pass.
    var feed: [KHFeedItem] = []
}

private struct KHHomeViewportSizeKey: EnvironmentKey {
    static let defaultValue: CGSize = .zero
}

extension EnvironmentValues {
    var khHomeViewportSize: CGSize {
        get { self[KHHomeViewportSizeKey.self] }
        set { self[KHHomeViewportSizeKey.self] = newValue }
    }
}

/// Two-column showcase when the laid-out Home viewport is wider than it is tall.
/// Uses the view's own size, which SwiftUI updates on rotation and fold changes.
/// UIScreen.main.bounds is not layout state and can stay portrait-shaped.
func khHeroUsesColumns(_ size: CGSize) -> Bool {
    size.width > size.height && size.width >= 600
}

struct NativeHomeView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @State private var homeViewport: CGSize = .zero
    @ObservedObject private var router = AppRouter.shared
    @State private var snapshot: KHHomeSnapshot? = nil
    @State private var snapshotGeneration = -1
    @State private var snapshotTask: Task<Void, Never>? = nil
    /// Item A: which Three Picks deal the edition's reroll
    /// button is showing (0 = the edition's own picks).
    @State private var picksDeal = 0

    var body: some View {
        VStack(spacing: 0) {
        Group {
            // Item A (Noah, Dec 30): when the precomputed Home
            // Edition is available — from the disk cache on a
            // repeat launch, or one small fetch on a cold one —
            // Home renders from it immediately: hero included,
            // no discover/pitches gate at all. Personal rows
            // merge in from the snapshot as it builds.
            if let ed = store.homeEdition {
                editionContent(ed, snapshot: snapshot)
            } else if let snapshot, store.homeReady, store.homeEditionUnavailable {
                // Item 21/40 gate for the locally-assembled
                // Home (no edition published yet): homeReady —
                // the Home-critical datasets only, pitches
                // included.
                content(snapshot)
            } else if store.loadFailed {
                errorView
            } else {
                homeEditionPlaceholderView
            }
        }
        }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .onGeometryChange(for: CGSize.self) { proxy in proxy.size } action: { size in
            if size.width > 0, size.height > 0, size != homeViewport {
                homeViewport = size
            }
        }
        .environment(\.khHomeViewportSize, homeViewport)
        .khHomeProbe()
        .onAppear { rebuildIfNeeded(); consumeContinueShortcut() }
        .onChange(of: store.generation) { _, _ in rebuildIfNeeded() }
        .onChange(of: router.continueShortcutToken) { _, _ in consumeContinueShortcut() }
    }

    /// The Home Screen Continue Reading Quick Action: open the
    /// top Continue Reading item (the offline reader when the
    /// issue is downloaded, else the native issue page). The
    /// token stays unconsumed until a snapshot exists, so a
    /// cold-launch tap is honored once data lands.
    @State private var consumedContinueToken = 0
    private func consumeContinueShortcut() {
        let token = router.continueShortcutToken
        guard token != consumedContinueToken, let snap = snapshot else { return }
        consumedContinueToken = token
        guard let item = snap.continueItems.first else { return }
        if OfflineComicStore.shared.has(item.path), router.openOfflineFromHome(item.path) {
            return
        }
        if !router.presentNativeIssue(item.path) {
            router.openFromNativeHome(["kind": "issue", "path": item.path]) { _ in }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            // Item 22 (Noah, Dec 30): the app icon belongs on
            // the loading screen, above the wordmark — the same
            // composition as the web-VC launch overlay.
            if let icon = khBundledAppIcon() {
                Image(uiImage: icon)
                    .resizable()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
            }
            Text("Comics")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
            ProgressView()
                .tint(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var homeEditionPlaceholderView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                Text(khEdition(at: Date()).label)
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.trailing, 44)
                    .padding(.top, 8)
                homeBanners
                KHHeroPlaceholder()
            }
        }
    }

    private var errorView: some View {
        VStack(spacing: 12) {
            Text("Couldn't load your library")
                .font(.headline)
                .foregroundStyle(.white)
            Text("Check your connection and try again.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
            Button("Retry") { store.retry() }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Content

    /// Item H #9: the web's two Home banners, both MISSING
    /// natively — the offline banner (offlineBannerHtml)
    /// and the followed-issue banner (bannerHtml: "<Title>
    /// #N is out. Read Now." for one, "N followed issues
    /// are out. Open Library." for several, with a dismiss
    /// persisted per device like the web's kh:bn).
    @AppStorage("kh.bn") private var dismissedBannerIds = ""
    @ViewBuilder private var homeBanners: some View {
        if !store.isOnline {
            Text("Offline Mode · Showing Downloaded Comics")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 16)
        }
        let dismissed = Set(dismissedBannerIds.split(separator: ",").map(String.init))
        let out = store.follows.filter {
            store.followAvail[$0.id] != nil && !dismissed.contains($0.id)
        }
        if !out.isEmpty {
            HStack(spacing: 10) {
                Button {
                    if out.count == 1, let path = store.followAvail[out[0].id] {
                        if !(OfflineComicStore.shared.has(path)
                             && router.openOfflineFromHome(path)) {
                            router.openFromNativeHome(["kind": "issue", "path": path]) { _ in }
                        }
                    } else {
                        router.selectTab(.library)
                    }
                } label: {
                    Group {
                        if out.count == 1 {
                            Text("\(out[0].t) \(out[0].no) is out. ").bold()
                            + Text("Read Now.").underline()
                        } else {
                            Text("\(out.count) followed issues are out. ").bold()
                            + Text("Open Library.").underline()
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    var d = dismissed
                    for f in out { d.insert(f.id) }
                    dismissedBannerIds = d.sorted().joined(separator: ",")
                } label: {
                    KHFAIcon(def: KHFA.xmark, height: 13)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.8))
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 12)
            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 16)
        }
    }

    private func content(_ snap: KHHomeSnapshot) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                Text(snap.edition.label)
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.trailing, 44)
                    .padding(.top, 8)

                homeBanners

                // Never show a locally chosen showcase that the
                // published edition would then replace.
                KHHeroPlaceholder()

                if !snap.continueItems.isEmpty {
                    continueRow(snap)
                }

                if !snap.downloads.isEmpty {
                    downloadsRow(snap)
                }

                if let saved = snap.savedRow {
                    seriesRow(saved, snapshot: snap)
                }

                // The pinned block (through Jan 5): New Series
                // directly above the Frank Miller Tribute.
                if let nr = snap.newSeriesRow {
                    seriesRow(nr, snapshot: snap)
                }
                if let miller = snap.millerRow {
                    seriesRow(miller, snapshot: snap)
                }

                if let milestones = snap.milestonesRow {
                    seriesRow(milestones, snapshot: snap)
                }

                // The rotation block, rendered from the
                // snapshot's feed (Item K): the web's
                // splices (Three Picks after the 1st row,
                // drops after the 2nd, hero2 after the
                // 3rd) with the wide-row spacing pass
                // already applied at assembly.
                ForEach(Array(snap.feed.enumerated()), id: \.offset) { _, item in
                    switch item {
                    case .row(let row):
                        seriesRow(row, snapshot: snap)
                    case .three:
                        threeRow(snap)
                    case .drops(let drows):
                        ForEach(Array(drows.enumerated()), id: \.offset) { _, drow in
                            seriesRow(drow, snapshot: snap)
                        }
                    case .hero2:
                        EmptyView()
                    }
                }

                // The More tail, in the web's setupMore order:
                // Followed Issues, the remaining rotating rows,
                // Eisner Winner, Character Spotlights, themes.
                if let followed = snap.followedRow {
                    seriesRow(followed, snapshot: snap)
                }
                ForEach(Array(snap.rows.dropFirst(4).enumerated()), id: \.offset) { _, row in
                    seriesRow(row, snapshot: snap)
                }
                if snap.eisnerEntry != nil, snap.eisnerSeries != nil {
                    eisnerRow(snap)
                }
                ForEach(Array(snap.spotlightRows.enumerated()), id: \.offset) { _, row in
                    seriesRow(row, snapshot: snap)
                }
                ForEach(Array(snap.themeRows.enumerated()), id: \.offset) { _, row in
                    seriesRow(row, snapshot: snap)
                }
            }
            .padding(.bottom, 32)
        }
    }

    // MARK: Edition content (Item A)

    /// Home rendered from the precomputed edition: the hero
    /// and every shared row come from the edition file;
    /// personal rows (Continue Reading, Downloaded, My List,
    /// Followed) merge in from the snapshot when it exists —
    /// they are per-user and never part of the shared edition.
    private func editionContent(_ ed: KHHomeEdition, snapshot snap: KHHomeSnapshot?) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                Text(ed.label)
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.trailing, 44)
                    .padding(.top, 8)

                homeBanners

                if let hero = ed.hero {
                    // Build 105, Item 21: full-bleed, as
                    // the local hero (see above).
                    EditionHeroView(pitch: hero, art: ed.heroArt, logo: ed.heroLogo, focalY: ed.heroFocalY ?? hero.focalY ?? 0.5).khHeroProbePrimary()
                }

                if let snap {
                    if !snap.continueItems.isEmpty {
                        continueRow(snap)
                    }
                    if !snap.downloads.isEmpty {
                        downloadsRow(snap)
                    }
                    if let saved = snap.savedRow {
                        seriesRow(saved, snapshot: snap)
                    }
                }

                ForEach(Array(ed.rows.enumerated()), id: \.offset) { idx, row in
                    editionRow(row, edition: ed)
                    if idx == 2, let h2 = ed.hero2 {
                        EditionHeroView(pitch: h2, art: ed.hero2Art, logo: ed.hero2Logo, focalY: ed.hero2FocalY ?? h2.focalY ?? 0.5)
                    }
                }

                if let snap, let followed = snap.followedRow {
                    seriesRow(followed, snapshot: snap)
                }
            }
            .padding(.bottom, 32)
        }
    }

    private func editionRow(_ row: KHEditionRow, edition ed: KHHomeEdition) -> some View {
        let isPicks = row.kind == "picks" && !ed.picksAlt.isEmpty
        let cards = (isPicks && picksDeal > 0) ? ed.picksAlt[picksDeal - 1] : row.cards
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.title)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Spacer()
                if isPicks {
                    Button {
                        picksDeal = (picksDeal + 1) % (ed.picksAlt.count + 1)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Reroll These Picks")
                }
            }
            .padding(.horizontal, 16)
            .padding(.trailing, 44)
            if row.title == "New Series" {
                KHNewSeriesScroller {
                    ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
                        EditionCardView(card: card, edition: ed, newSeriesRow: true)
                            .frame(width: CGFloat(KHNewSeriesLayout.cardWidth))
                            .accessibilityIdentifier("home-new-series-card")
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(Array(cards.enumerated()), id: \.offset) { _, card in
                            EditionCardView(card: card, edition: ed, dropsRow: row.title)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private func eisnerRow(_ snap: KHHomeSnapshot) -> some View {
        let entry = snap.eisnerEntry!
        let s = snap.eisnerSeries!
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Eisner Winner")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text(entry.award)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 16)
            HStack(alignment: .top, spacing: 14) {
                SeriesCardView(card: KHHomeCard(
                    seriesDir: s.d, title: s.n, subtitle: khCountText(s), badge: nil,
                    coverKey: s.k, coverVersion: s.v, hasLargeCover: s.lg,
                    done: khDirDone(s, reads: store.readsBooks)))
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.n)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(entry.text + " won the " + entry.award + ".")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                    Text(khCountText(s))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                    if let src = entry.src, let url = URL(string: src) {
                        // Build 99, Item 11: links are white
                        // + underlined like the web's — no
                        // blue links anywhere.
                        Link(destination: url) {
                            Text("Source").underline()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                    }
                    Button {
                        if !router.presentNativeSeries(s.d) {
                            router.openFromNativeHome(["kind": "series", "dir": s.d]) { _ in }
                        }
                    } label: {
                        Text("Open Series")
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
        }
    }

    private func continueRow(_ snap: KHHomeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Continue Reading")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(snap.continueItems, id: \.path) { item in
                        ContinueCardView(item: item)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func downloadsRow(_ snap: KHHomeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Downloaded")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(snap.downloads, id: \.path) { entry in
                        Button {
                            _ = router.openOfflineFromHome(entry.path)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                KHRemoteImage(urlString: store.downloadCoverURL(for: entry))
                                    .frame(width: 108, height: 162)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                Text(entry.title.isEmpty ? (entry.path as NSString).lastPathComponent : entry.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .frame(width: 108, alignment: .leading)
                                Text(entry.series.isEmpty ? "Saved on this device" : entry.series)
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.6))
                                    .lineLimit(1)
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

    private func threeRow(_ snap: KHHomeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(snap.edition.slot == "am" ? "3 For Today" : "3 For Tonight")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                    Text("Short reads, one sitting each")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Button {
                    rerollThree()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Reroll These Picks")
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(snap.three, id: \.id) { p in
                        if let s = snap.byDir[p.dir] {
                            // The web's Three Picks row uses
                            // pitchCard — the WIDE tile (item 31).
                            WidePitchCardView(pitch: p, series: s)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func pitchRow(title: String, subtitle: String, pitches: [KHPitch], snapshot snap: KHHomeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(pitches, id: \.id) { p in
                        if let s = snap.byDir[p.dir] {
                            SeriesCardView(card: KHHomeCard(
                                seriesDir: s.d, title: p.name, subtitle: p.head, badge: nil,
                                coverKey: s.k, coverVersion: s.v, hasLargeCover: s.lg,
                                done: khDirDone(s, reads: store.readsBooks)))
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func seriesRow(_ row: KHHomeRow, snapshot snap: KHHomeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.title)
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                    if let count = row.countLabel {
                        Text(count)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                if !row.subtitle.isEmpty {
                    Text(row.subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 16)
            // Item 32: row header text keeps clear of the
            // right rail.
            .padding(.trailing, 44)
            if row.title == "New Series" && !row.pitchIds.isEmpty
                && row.pitchIds.count == row.cards.count {
                KHNewSeriesScroller {
                    ForEach(row.pitchIds, id: \.self) { pid in
                        if let p = store.pitchesFull.first(where: { $0.id == pid }),
                           let series = snap.byDir[p.dir] {
                            WidePitchCardView(pitch: p, series: series, fullWidth: true)
                                .frame(width: CGFloat(KHNewSeriesLayout.cardWidth))
                                .accessibilityIdentifier("home-new-series-card")
                        }
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        if !row.pitchIds.isEmpty && row.pitchIds.count == row.cards.count {
                            // A full pitch row (New Series, Pitches
                            // We Think You'll Like, Creator
                            // Spotlight): the web renders these as
                            // pitchCard WIDE tiles (item 31).
                            ForEach(row.pitchIds, id: \.self) { pid in
                                if let p = store.pitchesFull.first(where: { $0.id == pid }),
                                   let s = snap.byDir[p.dir] {
                                    WidePitchCardView(pitch: p, series: s)
                                }
                            }
                        } else {
                            ForEach(Array(row.cards.enumerated()), id: \.offset) { _, card in
                                HomeCardView(card: card, siblings: row.cards)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    // MARK: Snapshot building

    private func rebuildIfNeeded() {
        guard store.coreLoaded, snapshotGeneration != store.generation else { return }
        let gen = store.generation
        snapshotGeneration = gen
        let editionOnly = store.homeEdition != nil
        snapshotTask?.cancel()
        snapshotTask = Task.detached(priority: .userInitiated) { [self] in
            let built: KHHomeSnapshot
            if editionOnly {
                built = await MainActor.run { self.buildPersonalSnapshot() }
            } else {
                built = self.buildSnapshot()
            }
            if Task.isCancelled { return }
            await MainActor.run {
                if self.snapshotGeneration == gen {
                    self.snapshot = built
                }
            }
        }
    }

    /// Fast snapshot when the precomputed Home Edition is active:
    /// editionContent only renders personal rows (Continue, Downloads,
    /// My List, Followed) from the snapshot, so we skip copying 20k+
    /// issues, KHRatingsEngine, the 120-day hero walk, and the 25+
    /// rotating row generators.
    private func buildPersonalSnapshot() -> KHHomeSnapshot {
        let edition = khEdition(at: Date())
        let downloads = OfflineComicStore.shared.entries().sorted { $0.savedAt > $1.savedAt }

        // CB-169: personal rows start from the reader's own
        // lists (follows, My List, recents) and look up only
        // the series those lists name. No copy of the whole
        // series list or by-dir map is made here.
        let followedRow = khPersonalFollowedRow(
            follows: store.follows,
            ownedIndex: store.follows.isEmpty ? [:] : store.followOwnedIndex())

        var savedRow: KHHomeRow? = nil
        if !store.savedList.isEmpty {
            var upsMap = Dictionary(uniqueKeysWithValues:
                (store.dropsLatest + store.dropsSoon).flatMap { w in
                    w.issues.map { (id: $0.id, hit: (issue: $0, fri: w.fri)) }
                }.map { ($0.id, $0.hit) })
            for entry in store.savedList where entry.hasPrefix("up:") {
                let key = String(entry.dropFirst(3))
                if let n = Int(key), upsMap[n] == nil,
                   let m = store.upMeta(id: key) {
                    upsMap[n] = (issue: KHDropIssue(
                        id: n, t: m.t, y: nil, no: m.no, print: "",
                        avail: "", img: m.img, readable: nil,
                        available: nil, inLibrary: nil,
                        hasPathKey: false, pathEmpty: true),
                                 fri: m.fri)
                }
            }
            savedRow = khPersonalSavedRow(
                savedList: store.savedList,
                seriesForDir: { [self] dir in store.byDir[dir].map { lite($0) } },
                reads: store.readsBooks,
                ups: upsMap)
        }

        return KHHomeSnapshot(
            edition: edition, hero: nil, hero2: nil, three: [], threeN: 0,
            continueItems: KHContinue.items(recent: store.lastItems, last: store.lastSingle),
            rows: [], newSeries: [], downloads: downloads, byDir: [:],
            eventNames: [],
            savedRow: savedRow,
            newSeriesRow: nil, millerRow: nil, milestonesRow: nil,
            dropsRows: [], followedRow: followedRow,
            eisnerEntry: nil, eisnerSeries: nil,
            spotlightRows: [], themeRows: [], feed: [])
    }

    private func lite(_ row: KHSeriesRow) -> KHSeriesLite {
        KHSeriesLite(d: row.d, n: row.n, p: row.p, c: row.c, k: row.k, v: row.v,
                     lg: row.lg, f: row.f, m: row.m, one: row.one, ni: row.ni, nb: row.nb,
                     dup: row.dup, deep: row.deep,
                     hasCover: store.covers[row.k] != nil || (row.v != nil && row.v != "0"))
    }

    private func buildSnapshot() -> KHHomeSnapshot {
        let edition = khEdition(at: Date())
        let liteSeries = store.series.map { lite($0) }
        var byDir: [String: KHSeriesLite] = [:]
        for row in store.byDir.values { byDir[row.d] = lite(row) }
        let credits: [String: KHIssueCredits] = (store.iss ?? [:]).mapValues {
            KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover)
        }
        let engine = KHRatingsEngine(
            ratings: store.ratingsRaw,
            series: liteSeries,
            chars: store.kdChars.map { (name: $0.name, rx: $0.rx) },
            events: store.kdEvents.map { (name: $0.name, rx: $0.rx) },
            issues: credits)
        let pitches = store.pitchesFull
        let pool = KHHero.pool(pitches: pitches, byDir: byDir, reads: store.readsBooks, ratings: engine)
        let pitchById = Dictionary(pitches.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // Hero (heroPitch): AM new-series rule first, then the
        // per-edition lock, then the deterministic walk.
        var hero: KHPitch? = nil
        let newAct = KHHero.newActive(pitches: pitches, edition: edition)
        if edition.slot == "am", !newAct.isEmpty {
            var r = KHRNG(seed: "kh-new-" + edition.day)
            hero = newAct[Int(r.next() * Double(newAct.count))]
        }
        if hero == nil {
            let lockKey = "kh.nativeHero." + edition.key
            if let locked = UserDefaults.standard.string(forKey: lockKey), let p = pitchById[locked] {
                hero = p
            } else {
                let hs = KHHero.heroes(pool: pool, series: liteSeries, dayNumber: edition.dayNumber,
                                       ratings: engine, byDir: byDir)
                hero = edition.slot == "am" ? hs.am : hs.pm
                if let hero { UserDefaults.standard.set(hero.id, forKey: lockKey) }
            }
        }

        // Second showcase (heroPick2), locked per edition.
        var hero2: KHPitch? = nil
        let lock2Key = "kh.nativeHero2." + edition.key
        if let locked = UserDefaults.standard.string(forKey: lock2Key),
           let p = pitchById[locked], p.id != hero?.id {
            hero2 = p
        } else {
            hero2 = KHHero.pick2(pool: pool, skipId: hero?.id, byDir: byDir, edition: edition)
            if let hero2 { UserDefaults.standard.set(hero2.id, forKey: lock2Key) }
        }

        // Three Picks, with the web's persisted-per-edition state.
        var three: [KHPitch] = []
        var threeN = 0
        if let raw = UserDefaults.standard.dictionary(forKey: "kh.nativeThree"),
           let ed = raw["ed"] as? String, ed == edition.key,
           let ids = raw["ids"] as? [String] {
            let resolved = ids.compactMap { pitchById[$0] }
            if resolved.count == ids.count {
                three = resolved
                threeN = (raw["n"] as? NSNumber)?.intValue ?? 0
            }
        }
        if three.isEmpty {
            three = KHThreePicks.compute(n: threeN, heroId: hero?.id, avoid: nil,
                                         pool: pool, byDir: byDir, ratings: engine, edition: edition)
            if !three.isEmpty {
                UserDefaults.standard.set(
                    ["ed": edition.key, "n": threeN, "ids": three.map { $0.id }],
                    forKey: "kh.nativeThree")
            }
        }

        // Rows.
        var nbr: [String: String] = [:]
        for e in store.kdChars + store.kdEvents where nbr[e.rx] == nil { nbr[e.rx] = e.name }
        let issuePaths = Set(credits.keys)
        let coverPaths = Set(credits.keys.filter {
            store.coverCardURL(path: $0) != nil || store.coverURL(path: $0) != nil
        })
        let engine2 = KHSearchEngine(store: store)
        var eventOwned: [String: [String]] = [:]
        for ev in store.events {
            eventOwned[ev.id] = ev.o.compactMap { engine2.evPartPath($0) }
        }
        let composer = KHHomeComposer(
            series: liteSeries, byDir: byDir, reads: store.readsBooks, pitches: pitches,
            chars: store.kdChars.map { (name: $0.name, rx: $0.rx) },
            creators: store.kdCreators,
            eventsNamed: store.kdEvents.map { (name: $0.name, rx: $0.rx) },
            ratings: engine, edition: edition, heroDir: hero?.dir, nameByRegex: nbr,
            iss: credits, eisner: store.r9Eisner, r9CharNames: store.r9CharNames,
            charIntros: store.charIntros,
            creatorIndex: store.creatorIndex(),
            issuePaths: issuePaths, coverPaths: coverPaths,
            yrs: store.yrs ?? [:], events: store.events,
            eventOwned: eventOwned, locations: store.r9Locations)
        var rows = composer.rotatingRows()
        // Because You Liked/Loved deals right after the
        // seasonal rows, before the shuffled generators.
        if let because = composer.becauseRow(), rows.count < KHHomeComposer.homeCap {
            rows.insert(because, at: min(composer.seasonalRowCount, rows.count))
        }
        // ratingsHome post-pass (the web runs it over the built
        // rows once ratings exist): weak rows drop, weak cards
        // are pruned, cards sort by affinity tier. The separate
        // saved/milestones/drops/spotlight sections are the
        // web's skipped kinds by construction.
        let cardFactor: (KHHomeCard) -> Double = { card in
            let d = !card.seriesDir.isEmpty ? card.seriesDir
                : khDirOf(card.issuePath ?? "")
            return engine.seriesFactor(byDir[d])
        }
        rows = khRatingsHome(rows, hasRatings: !store.ratingsRaw.isEmpty,
                             factor: cardFactor)

        // Fixed + More-tail sections.
        let pinned = khMillerPinned(day: edition.day)
        let newSeriesRow = composer.newSeriesRow()
        var millerRow: KHHomeRow? = nil
        if pinned, let millerTheme = khThemes.first(where: { $0.id == "miller" }) {
            millerRow = composer.themeRow(millerTheme)
        }
        var moreR = KHRNG(seed: "kh-more-" + edition.day + edition.slot)
        let eisner = composer.eisnerPick(using: &moreR)
        let spotlights = composer.spotlightRows(using: &moreR)
        var themeR = KHRNG(seed: "kh-themes-" + edition.day)
        var rotIds = khThemeRotation
        if !pinned { rotIds.append("miller") }
        var themeRows: [KHHomeRow] = []
        for id in khShuffle(rotIds, using: &themeR) {
            if !pinned, id == "miller", let nr = newSeriesRow {
                themeRows.append(nr)
            }
            guard let th = khThemes.first(where: { $0.id == id }) else { continue }
            if let row = composer.themeRow(th) { themeRows.append(row) }
        }
        // CB-169: Followed Issues from the follows list and the
        // lazy follow-name index, not a scan of every series.
        var followedRow: KHHomeRow? = khPersonalFollowedRow(
            follows: store.follows,
            ownedIndex: store.follows.isEmpty ? [:] : store.followOwnedIndex())

        themeRows = khRatingsHome(themeRows, hasRatings: !store.ratingsRaw.isEmpty,
                                  factor: cardFactor)
        if let fr = followedRow {
            followedRow = khRatingsHome([fr], hasRatings: !store.ratingsRaw.isEmpty,
                                        factor: cardFactor).first
        }

        // enforceHome (HOMECAP): cap the feed at 12 units and
        // dedupe cards across units, in render order — pinned
        // New Series + Miller, Milestones, the rotating rows
        // with the drops rows spliced after the 2nd, then the
        // More tail (Followed, Eisner, Spotlights, themes).
        // Continue/Saved/Downloads/Three/heroes are not units.
        var newSeriesPinned = pinned ? newSeriesRow : nil
        var milestonesRow = composer.milestonesRow()
        var dropsRows = composer.dropsRows(latest: store.dropsLatest, soon: store.dropsSoon)
        var eisnerEntry = eisner?.entry
        var eisnerSeries = eisner?.series
        var spotlightRows = spotlights
        var units: [(id: Int, row: KHHomeRow)] = []
        var nextId = 0
        func addUnit(_ row: KHHomeRow?) -> Int? {
            guard let row else { return nil }
            let i = nextId
            nextId += 1
            units.append((id: i, row: row))
            return i
        }
        let idNew = addUnit(newSeriesPinned)
        let idMiller = addUnit(millerRow)
        let idMile = addUnit(milestonesRow)
        var rowIds: [Int] = []
        var dropIds: [Int] = []
        for (i, r) in rows.enumerated() {
            if let u = addUnit(r) { rowIds.append(u) }
            if i == 1 {
                for d in dropsRows {
                    if let u = addUnit(d) { dropIds.append(u) }
                }
            }
        }
        if rows.count <= 1 {
            for d in dropsRows {
                if let u = addUnit(d) { dropIds.append(u) }
            }
        }
        let idFollowed = addUnit(followedRow)
        var idEisner: Int? = nil
        if let eisner {
            idEisner = addUnit(KHHomeRow(
                title: "Eisner Winner", subtitle: eisner.entry.award,
                cards: [KHHomeCard(seriesDir: eisner.series.d,
                                   title: eisner.series.n, subtitle: "",
                                   badge: nil, coverKey: eisner.series.k,
                                   coverVersion: eisner.series.v,
                                   hasLargeCover: false, done: false)]))
        }
        var spotIds: [Int] = []
        for s in spotlightRows {
            if let u = addUnit(s) { spotIds.append(u) }
        }
        var themeIds: [Int] = []
        for t in themeRows {
            if let u = addUnit(t) { themeIds.append(u) }
        }
        let keptById = Dictionary(
            uniqueKeysWithValues: khEnforceHome(units: units, heroDir: hero?.dir)
                .map { ($0.id, $0.row) })
        newSeriesPinned = idNew.flatMap { keptById[$0] }
        millerRow = idMiller.flatMap { keptById[$0] }
        milestonesRow = idMile.flatMap { keptById[$0] }
        rows = rowIds.compactMap { keptById[$0] }
        dropsRows = dropIds.compactMap { keptById[$0] }
        followedRow = idFollowed.flatMap { keptById[$0] }
        if let idEisner, keptById[idEisner] == nil {
            eisnerEntry = nil
            eisnerSeries = nil
        }
        spotlightRows = spotIds.compactMap { keptById[$0] }
        themeRows = themeIds.compactMap { keptById[$0] }

        let downloads = OfflineComicStore.shared.entries().sorted { $0.savedAt > $1.savedAt }
        // Item K: assemble the rotation block in the
        // view's render order (Three Picks after the 1st
        // row, drops after the 2nd, hero2 after the 3rd,
        // with the short-list fallbacks), then run the
        // wide-row spacing pass over it.
        var feed: [KHFeedItem] = []
        if rows.isEmpty {
            if !three.isEmpty { feed.append(.three) }
            if !dropsRows.isEmpty { feed.append(.drops(dropsRows)) }
            if hero2 != nil { feed.append(.hero2) }
        } else {
            var sawDrops = false, sawHero2 = false
            for (i, r) in rows.prefix(4).enumerated() {
                feed.append(.row(r))
                if i == 0, !three.isEmpty { feed.append(.three) }
                if i == 1, !dropsRows.isEmpty {
                    feed.append(.drops(dropsRows)); sawDrops = true
                }
                if i == 2, hero2 != nil {
                    feed.append(.hero2); sawHero2 = true
                }
            }
            if !sawDrops, !dropsRows.isEmpty { feed.append(.drops(dropsRows)) }
            if !sawHero2, hero2 != nil { feed.append(.hero2) }
        }
        feed = khSpaceFeed(feed)
        return KHHomeSnapshot(
            edition: edition, hero: hero, hero2: hero2, three: three, threeN: threeN,
            continueItems: KHContinue.items(recent: store.lastItems, last: store.lastSingle),
            rows: rows, newSeries: newAct, downloads: downloads, byDir: byDir,
            eventNames: Set(store.kdEvents.map { $0.name.lowercased() }),
            savedRow: composer.savedRow(
                savedList: store.savedList,
                ups: {
                    var map = Dictionary(uniqueKeysWithValues:
                        (store.dropsLatest + store.dropsSoon).flatMap { w in
                            w.issues.map { (id: $0.id, hit: (issue: $0, fri: w.fri)) }
                        }.map { ($0.id, $0.hit) })
                    // Save-time metadata for entries whose
                    // week rolled off the feed (kh:upmeta).
                    for entry in store.savedList where entry.hasPrefix("up:") {
                        let key = String(entry.dropFirst(3))
                        if let n = Int(key), map[n] == nil,
                           let m = store.upMeta(id: key) {
                            map[n] = (issue: KHDropIssue(
                                id: n, t: m.t, y: nil, no: m.no, print: "",
                                avail: "", img: m.img, readable: nil,
                                available: nil, inLibrary: nil,
                                hasPathKey: false, pathEmpty: true),
                                      fri: m.fri)
                        }
                    }
                    return map
                }()),
            newSeriesRow: newSeriesPinned,
            millerRow: millerRow,
            milestonesRow: milestonesRow,
            dropsRows: dropsRows,
            followedRow: followedRow,
            eisnerEntry: eisnerEntry, eisnerSeries: eisnerSeries,
            spotlightRows: spotlightRows, themeRows: themeRows,
            feed: feed)
    }

    private func rerollThree() {
        guard var snap = snapshot else { return }
        let edition = snap.edition
        let byDir = snap.byDir
        let credits: [String: KHIssueCredits] = (store.iss ?? [:]).mapValues {
            KHIssueCredits(w: $0.w, a: $0.a, c: $0.cover)
        }
        let engine = KHRatingsEngine(
            ratings: store.ratingsRaw, series: store.series.map { lite($0) },
            chars: store.kdChars.map { (name: $0.name, rx: $0.rx) },
            events: store.kdEvents.map { (name: $0.name, rx: $0.rx) },
            issues: credits)
        let pool = KHHero.pool(pitches: store.pitchesFull, byDir: byDir,
                               reads: store.readsBooks, ratings: engine)
        let n = snap.threeN + 1
        let picks = KHThreePicks.compute(n: n, heroId: snap.hero?.id,
                                         avoid: snap.three.map { $0.id },
                                         pool: pool, byDir: byDir, ratings: engine, edition: edition)
        if picks.isEmpty { return }
        UserDefaults.standard.set(
            ["ed": edition.key, "n": n, "ids": picks.map { $0.id }],
            forKey: "kh.nativeThree")
        snap.three = picks
        snap.threeN = n
        snapshot = snap
    }
}

// MARK: - Cards

struct SeriesCardView: View {
    let card: KHHomeCard
    @ObservedObject private var store = NativeSearchStore.shared

    var body: some View {
        Button {
            AppRouter.shared.openFromNativeHome(["kind": "series", "dir": card.seriesDir]) { _ in }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    KHRemoteImage(urlString: store.cardCoverURL(k: card.coverKey, v: card.coverVersion))
                        .frame(width: 108, height: 162)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    if let badge = card.badge {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.65), in: Capsule())
                            .padding(5)
                    }
                }
                HStack(spacing: 4) {
                    Text(card.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if card.done {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                .frame(width: 108, alignment: .leading)
                Text(card.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .frame(width: 108, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}

struct ContinueCardView: View {
    let item: KHContinueItem
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        Button {
            if OfflineComicStore.shared.has(item.path), router.openOfflineFromHome(item.path) {
                return
            }
            router.openFromNativeHome(["kind": "issue", "path": item.path]) { _ in }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottom) {
                    KHRemoteImage(urlString: store.coverCardURL(path: item.path) ?? store.savedCoverURL(path: item.path))
                        .frame(width: 108, height: 162)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    KHReadBar(path: item.path, height: 5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                Text(item.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .frame(width: 108, alignment: .leading)
                Text(item.pageText)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 108, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            KHBookMenuItems(path: item.path, inContinue: true) {
                if !(OfflineComicStore.shared.has(item.path)
                     && router.openOfflineFromHome(item.path)) {
                    router.openFromNativeHome(["kind": "issue", "path": item.path]) { _ in }
                }
            }
        }
    }
}

/// Neutral showcase shown until the current published edition loads.
private struct KHHeroPlaceholder: View {
    @ObservedObject private var store = NativeSearchStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(height: 300)
            VStack(alignment: .leading, spacing: 12) {
                RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08))
                    .frame(width: 180, height: 14)
                RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08))
                    .frame(maxWidth: .infinity).frame(height: 28)
                RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08))
                    .frame(maxWidth: .infinity).frame(height: 16)
                if store.homeEditionUnavailable {
                    Button("Try Again") { store.retryHomeEdition() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.07))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0,
                                          bottomLeadingRadius: 16,
                                          bottomTrailingRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Loading Showcase")
        .accessibilityIdentifier("hero-placeholder")
    }
}

struct HeroCardView: View {
    let pitch: KHPitch
    let snapshot: KHHomeSnapshot
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var expanded = false
    @State private var hookExpanded = false
    @State private var downloadStarted = false
    @State private var releasedText = ""
    @State private var pagesText = ""
    /// Build 101: the card's measured width (for the text
    /// column), captured by onGeometryChange on the card.
    @State private var cardWidth: Double = 0
    /// Distance from the hero card's trailing edge to the
    /// window's trailing edge (0 when the card is full-bleed).
    @State private var cardTrailingGap: Double = 0
    @State private var trailingSafeInset: Double = 0

    /// heroCta's inputs: the series' books from the issue
    /// index (quickBooks) and the /api/last recent list.
    private var books: [String]? {
        khQuickBooks(dir: pitch.dir, issKeys: Array((store.iss ?? [:]).keys),
                     lite: snapshot.byDir[pitch.dir])
    }
    private var cta: (path: String, label: String) {
        let recent = store.lastItems.map { $0.path }
            + (store.lastSingle.map { [$0.path] } ?? [])
        return khHeroCta(
            pitch: pitch,
            evParts: pitch.evparts.map(khFullPath),
            books: books, recent: recent, reads: store.readsBooks,
            pagesOf: { path in
                let rel = path.hasPrefix(khComicsRoot)
                    ? String(path.dropFirst(khComicsRoot.count)) : path
                return store.readsBooks[path]?.pages ?? store.iss?[rel]?.pg ?? 0
            })
    }
    private var ctaDownloaded: Bool {
        OfflineComicStore.shared.has(cta.path)
    }

    /// The fan's books: the CTA book centered, flanked by
    /// its series neighbours (the web's fanImg picks the
    /// hero book and the books around it in the series).
    private var fanBookPaths: [String] {
        guard let books, books.count > 1 else { return [] }
        if let ci = books.firstIndex(of: cta.path) {
            var out: [String] = []
            if ci > 0 { out.append(books[ci - 1]) }
            out.append(books[ci])
            if ci + 1 < books.count { out.append(books[ci + 1]) }
            return out.count > 1 ? out : []
        }
        return Array(books.prefix(3))
    }
    private var fanCenter: Int {
        fanBookPaths.firstIndex(of: cta.path) ?? (fanBookPaths.count > 1 ? 1 : 0)
    }

    private var isCustom: Bool { khHeroCustomIds.contains(pitch.id) }

    /// Names for credit linking (KD creators + the
    /// store's cached credit index).
    private var heroCreatorNames: [String] {
        store.heroCreatorPageNames(for: heroCreditText)
    }

    /// Item N: the hero's release label (shared
    /// formatter): the series' books, or the event's
    /// parts for an event hero.
    /// Books the showcase credit and release describe:
    /// an event's parts (pitch evparts, else the r10 event's
    /// explicit paths), or the series' own books.
    private var heroCreditPaths: [String] {
        let preindexed = books ?? (pitch.ev ? nil : store.issuePaths(forDir: pitch.dir))
        return khHeroShowcasePaths(
            pitch: pitch,
            events: store.events,
            iss: store.iss ?? [:],
            seriesBooks: preindexed)
    }

    private var heroCreditText: String {
        khHeroCreditSource(cr: pitch.cr, paths: heroCreditPaths, iss: store.iss ?? [:])
    }

    /// Item N: the hero's release label. An issue / one-shot
    /// shows its month and year; a series or event shows the
    /// years it ran.
    private var heroRelease: (label: String, year: Int)? {
        khHeroShowcaseRelease(
            isEvent: pitch.ev,
            oneShot: pitch.oneShot,
            years: pitch.years,
            paths: heroCreditPaths,
            iss: store.iss ?? [:])
    }

    private var artURL: String? {
        if isCustom {
            return khSiteOrigin + "/api/hero?id=" + pitch.id + "&k=art&v=21"
        }
        guard let s = snapshot.byDir[pitch.dir] else { return nil }
        let row = store.byDir[s.d]
        return row.map { store.heroCoverURL($0) } ?? store.cardCoverURL(k: s.k, v: s.v)
    }

    private var logoURL: String? {
        isCustom ? khSiteOrigin + "/api/hero?id=" + pitch.id + "&k=logo&v=20" : nil
    }

    /// The hero badge: the web's showcasePill (item 20) —
    /// the franchise label + kind, e.g. "Fantastic Four
    /// Series" for the FF one-shot.
    private var pill: String {
        let s = snapshot.byDir[pitch.dir] ?? khShowcaseLibrarySeries(pitch, byDir: snapshot.byDir)
        return khShowcasePill(pitch, seriesName: s?.n, seriesCount: s?.c ?? 0,
                              seriesFile: s?.f, eventNames: snapshot.eventNames)
    }

    /// The tag line's trailing text (web heroHtml): the
    /// One-Shot badge (when the kicker doesn't already carry
    /// it) + the kicker meta — the shared khHeroMetaText
    /// (build 105, Item 24: the edition hero uses it too).
    private var metaText: String {
        khHeroMetaText(pitch, series: snapshot.byDir[pitch.dir])
    }

    /// Build 101, Item 19 (Noah, Dec 30 2026): the hero
    /// is WEB'S STRUCTURE — an art block standing on its
    /// own with NOTHING overlaid on the art or the logo,
    /// then the text block below it on the card's
    /// background. ("The thing about the web is that
    /// there is no text on top of the logo or bg image.")
    /// Builds ≤100 overlaid the whole text block on the
    /// art behind a shade gradient; the gradient is gone
    /// and the text sits in the flow under the art, like
    /// web's .hero-body under .hero-artwrap/.hero-fan.
    private var focalY: Double {
        var f = pitch.focalY ?? 0.5
        if let ed = store.homeEdition {
            if ed.heroPid == pitch.id, let ef = ed.heroFocalY { f = ef }
            else if ed.hero2Pid == pitch.id, let ef = ed.hero2FocalY { f = ef }
            else if let ef = ed.pitches[pitch.id]?.focalY { f = ef }
        }
        return khHeroFocalOverride(id: pitch.id, fallback: f)
    }

    @Environment(\.khHomeViewportSize) private var homeViewportSize
    private var wideHero: Bool {
        if homeViewportSize.width > 0, homeViewportSize.height > 0 {
            return khHeroUsesColumns(homeViewportSize)
        }
        // Before the first layout pass, fall back to the window's laid-out bounds.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
        let size = window?.bounds.size ?? .zero
        return khHeroUsesColumns(size)
    }

    var body: some View {
        Group {
            if wideHero {
                VStack(spacing: 0) {
                    HStack(alignment: .center, spacing: 0) {
                        heroArtBlock.khHeroProbe("art")
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                        heroTextBlock.khHeroProbe("text")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .frame(minHeight: 360)
                    if expanded {
                        heroMore
                    }
                }
            } else {
                VStack(spacing: 0) {
                    heroArtBlock.khHeroProbe("art")
                    heroTextBlock.khHeroProbe("text")
                    if expanded {
                        heroMore
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.07))
        // Build 105, Item 21: full-bleed — the art reaches
        // the screen's edges, so the card's TOP corners are
        // square; only the bottom corners keep the radius.
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0,
                                          bottomLeadingRadius: 20,
                                          bottomTrailingRadius: 20,
                                          topTrailingRadius: 0))
        .task(id: pitch.id) {
            await store.ensureHeroCreditData(needsEvents: pitch.ev && pitch.evparts.isEmpty)
        }
        .onGeometryChange(for: Double.self) { proxy in
            Double(proxy.size.width)
        } action: { newWidth in
            if newWidth > 0, abs(newWidth - cardWidth) > 0.5 {
                cardWidth = newWidth
            }
        }
        .onGeometryChange(for: Double.self) { proxy in
            let frame = proxy.frame(in: .global)
            let windowWidth = Double(UIScreen.main.bounds.width)
            return max(0, windowWidth - Double(frame.maxX))
        } action: { gap in
            if abs(gap - cardTrailingGap) > 0.5 {
                cardTrailingGap = gap
            }
        }
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { trailingSafeInset = Double(proxy.safeAreaInsets.trailing) }
                    .onChange(of: proxy.safeAreaInsets.trailing) { _, newValue in
                        trailingSafeInset = Double(newValue)
                    }
            }
        )
    }

    /// The art block's height: the art stands alone now,
    /// so it no longer shares the old 470pt overlay card
    /// with the text.
    private static let artHeight: CGFloat = 300

    /// The card width: the measured width once
    /// onGeometryChange lands; until then the window
    /// width itself — build 105 (Item 21) made the card
    /// full-bleed, so there is no inset to subtract.
    private var measuredCardWidth: Double {
        khHeroConstrainedWidth(measured: cardWidth, windowWidth: Double(UIScreen.main.bounds.width))
    }

    /// The text area inside the card: the text block
    /// keeps a 12pt inset on each side of the full-bleed
    /// card (the art alone goes edge-to-edge), so the
    /// column is computed from the card width minus that
    /// inset — the same numbers the inset card produced.
    private var textAreaWidth: Double { max(0, (wideHero ? measuredCardWidth * 0.5 : measuredCardWidth) - 24) }

    /// Build 99, Items 1+2: the hero text column — a hard
    /// width + rail-aware insets (khHeroTextColumn), from
    /// the text-area width and the shell's real bar
    /// reading. Build 101: the column frames the text
    /// block BELOW the art instead of the overlay stack.
    private var column: (leading: Double, trailing: Double, width: Double) {
        // Equal insets on both sides. The right rail sits outside the
        // showcase, so the text and credits bar must not reserve a gutter.
        let leading = 16.0
        let trailing = 16.0
        return (leading, trailing, max(0, textAreaWidth - leading - trailing))
    }

    /// The hero's open action (web's data-hseries on the
    /// artwrap/fan and the title): the event page for an
    /// event hero, the series page otherwise. The art
    /// block and the title carry it; the old card-wide
    /// tap went away with the overlay.
    private func openHero() {
        if pitch.ev, let evid = pitch.evid {
            router.openFromNativeHome(["kind": "event", "id": evid]) { _ in }
        } else {
            router.openFromNativeHome(["kind": "series", "dir": pitch.dir]) { _ in }
        }
    }

    /// The art block: the background art with the logo
    /// inside it — and no text anywhere on it. Custom
    /// heroes: the full-bleed art, with the logo in the
    /// block's bottom-leading corner at web's artwrap
    /// rule (.hero-logoimg: width min(54%, 340pt), at
    /// most 48% of the block tall, .fit, drop shadow) —
    /// the whole mark inside the block, Item 1's no-clip
    /// rule applied to the art block. Non-custom heroes:
    /// the 3-cover fan over the blurred wash (Item H
    /// #12: fanImg/fillFan — center = the CTA book, sides
    /// = the series' next books), centered in the block;
    /// a lone book shows its art full-bleed instead.
    private var heroArtBlock: some View {
        let logoW = min(CGFloat(measuredCardWidth) * 0.54, 340)
        return Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Self.artHeight)
            .overlay {
                if isCustom {
                    KHRemoteImage(urlString: artURL, fillsContainer: true, maxPixelSize: 1200, focalY: khHeroFocalOverride(id: pitch.id, fallback: focalY))
                } else {
                    ZStack {
                        KHRemoteImage(urlString: artURL, fillsContainer: true, maxPixelSize: 900)
                            .blur(radius: 28)
                            .opacity(0.55)
                        let fanPaths = fanBookPaths
                        if fanPaths.count > 1 {
                            HStack(spacing: -22) {
                                ForEach(Array(fanPaths.enumerated()), id: \.offset) { i, p in
                                    KHRemoteImage(urlString: store.coverCardURL(path: p) ?? store.coverURL(path: p),
                                                  maxPixelSize: 600)
                                        .frame(width: i == fanCenter ? 118 : 100,
                                               height: i == fanCenter ? 177 : 150)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .rotationEffect(.degrees(Double(i - fanCenter) * 9))
                                        .zIndex(i == fanCenter ? 2 : 1)
                                        .shadow(color: .black.opacity(0.5), radius: 8, x: 0, y: 4)
                                }
                            }
                        } else {
                            KHRemoteImage(urlString: artURL, fillsContainer: true, maxPixelSize: 1200, focalY: khHeroFocalOverride(id: pitch.id, fallback: focalY))
                        }
                    }
                }
            }
            .overlay(alignment: khHeroLogoPlacement(for: pitch.id).alignment) {
                if isCustom, let logoURL {
                    let place = khHeroLogoPlacement(for: pitch.id)
                    KHRemoteImage(urlString: logoURL, contentMode: .fit, maxPixelSize: 900)
                        .frame(width: logoW * place.scale,
                               height: Self.artHeight * 0.48 * place.scale,
                               alignment: place.alignment)
                        .shadow(color: .black.opacity(0.65), radius: 14, x: 0, y: 4)
                        .padding(12)
                }
            }
            .overlay(alignment: KHHeroLogoPlacement.parse(khHeroLogo2Codes[pitch.id]).alignment) {
                if let code = khHeroLogo2Codes[pitch.id] {
                    let place = KHHeroLogoPlacement.parse(code)
                    KHRemoteImage(urlString: khSiteOrigin + "/api/hero?id=" + pitch.id + "&k=logo2&v=21", contentMode: .fit, maxPixelSize: 900)
                        .frame(width: logoW * place.scale,
                               height: Self.artHeight * 0.48 * place.scale,
                               alignment: place.alignment)
                        .shadow(color: .black.opacity(0.65), radius: 14, x: 0, y: 4)
                        .padding(12)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityIdentifier("hero-art-block")
            .onTapGesture { openHero() }
    }

    /// The text block: below the art, on the card's
    /// background (web's .hero-body — a normal-flow block
    /// under the art, never over it). Order (web
    /// heroHtml, minus the head — Item 17): tag row,
    /// title, hook, buttons, credit.
    private var heroTextBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(pill)
                            .textCase(.uppercase)
                            .font(.caption2.weight(.bold))
                            // Item N: the pill is ONE line,
                            // always — sized to its text, never
                            // wrapping (it wrapped to two lines
                            // in the loading state).
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.2), in: Capsule())
                        // The web tag line: publisher, then the
                        // One-Shot badge and meta (items 19/20).
                        // One inline span, as on the web: "Disney · 3 Parts".
                        Text([pitch.pub, metaText].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                            .textCase(.uppercase)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(pill)
                            .textCase(.uppercase)
                            .font(.caption2.weight(.bold))
                            // Item N: the pill is ONE line,
                            // always — sized to its text, never
                            // wrapping (it wrapped to two lines
                            // in the loading state).
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.2), in: Capsule())
                        // The web tag line: publisher, then the
                        // One-Shot badge and meta (items 19/20).
                        // One inline span, as on the web: "Disney · 3 Parts".
                        Text([pitch.pub, metaText].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                            .textCase(.uppercase)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if false, wideHero, let logoURL {
                    let place = khHeroLogoPlacement(for: pitch.id)
                    KHRemoteImage(urlString: logoURL, contentMode: .fit, maxPixelSize: 900)
                        .frame(width: min(CGFloat(textAreaWidth) * 0.72, 280) * place.scale,
                               height: 92 * place.scale,
                               alignment: .leading)
                        .shadow(color: .black.opacity(0.65), radius: 10, x: 0, y: 3)
                        .accessibilityIdentifier("hero-logo-text-column")
                }
                Text(khHeroTitle(pitch, seriesName: snapshot.byDir[pitch.dir]?.n))
                    // Build 99, Item 2 (Noah): "Make the
                    // font smaller. Text shouldn't go off
                    // screen." largeTitle (34) -> title (28),
                    // still wrapping to two lines inside the
                    // hard column, with a scale floor so a
                    // long name shrinks rather than clips.
                    .font(.title.bold())
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    // Web: the title is a series tap target
                    // (heroHtml's h1 carries data-hseries).
                    .contentShape(Rectangle())
                    .onTapGesture { openHero() }
                // Build 101, Item 17 (Noah, Dec 30 2026):
                // the pitch's head line ("The FF That
                // Gamma Built") is NOT rendered in the
                // hero anymore — "Remove the The FF that
                // Gamma made line." Owner-directed
                // divergence from web (heroHtml still
                // prints p.head as .hl); the wide pitch
                // cards keep theirs — they are not heroes.
                if !pitch.hook.isEmpty {
                    // Item N: tapping the description
                    // expands the full text IN PLACE (tap
                    // again collapses) — it does not open
                    // the series page (the hero's own tap
                    // target is the art, not this text).
                    Text(pitch.hook)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(hookExpanded ? nil : 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .accessibilityIdentifier("hero-description")
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                hookExpanded.toggle()
                                expanded = hookExpanded
                            }
                            if expanded { Task { await fillMore() } }
                        }
                }
                HStack(spacing: 10) {
                    Button {
                        router.openFromNativeHome(["kind": "issue", "path": cta.path]) { _ in }
                    } label: {
                        // Items 17 + 33: one line, and the same
                        // 40pt height as the round buttons beside
                        // it (the web's .btns row is one height).
                        Text(cta.label)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(height: 40)
                            .padding(.horizontal, 14)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.black)
                    // The hero's ring buttons (web heroHtml),
                    // with the web's Font Awesome glyphs
                    // (item 18): My List = plus / check (the
                    // web's data-save button — PLUSI/CHECKI),
                    // Download = fa-arrow-down (never an
                    // arrow-in-circle), Info = fa-info.
                    if cta.label != "Read Again" {
                        // Item H #12: the web's hero save
                        // saves the series DIR (heroHtml's
                        // data-save is the pitch's dir) — the
                        // local hero saved the CTA BOOK (bk:)
                        // while the edition hero saved the
                        // dir, so the two heroes disagreed
                        // about what the button meant.
                        Button {
                            store.toggleSaved(dir: pitch.dir)
                        } label: {
                            KHFAIcon(def: store.savedDirs.contains(pitch.dir)
                                     ? KHActionIcon.saved.glyph : KHActionIcon.add.glyph, height: 15)
                                .frame(width: 40, height: 40)
                                .background(Color.white.opacity(0.18), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .accessibilityLabel(store.savedDirs.contains(pitch.dir)
                                            ? "Remove from My List" : "Add to My List")
                    }
                    Button {
                        if !ctaDownloaded && !downloadStarted {
                            downloadStarted = true
                            BackgroundDownloadManager.shared.start(
                                BackgroundDownloadManager.Request(
                                    path: cta.path, title: khBookName(cta.path),
                                    series: snapshot.byDir[pitch.dir]?.n ?? pitch.name,
                                    seriesDir: pitch.dir,
                                    issueNum: khIssLabel(cta.path),
                                    coverUrl: store.coverURL(path: cta.path) ?? "",
                                    smart: false,
                                    pages: store.iss?[cta.path.hasPrefix(khComicsRoot)
                                        ? String(cta.path.dropFirst(khComicsRoot.count))
                                        : cta.path]?.pg))
                        }
                    } label: {
                        // Item H #13: a check means DOWNLOADED
                        // — never "download started". While
                        // the fetch is in flight the button
                        // shows a spinner ring instead (the
                        // web's dlRingBtn carries ring + %;
                        // the % text is a named remainder).
                        Group {
                            if ctaDownloaded {
                                KHFAIcon(def: KHActionIcon.downloaded.glyph, height: 16)
                            } else if downloadStarted {
                                ProgressView()
                                    .tint(.white)
                                    .controlSize(.small)
                            } else {
                                KHFAIcon(def: KHActionIcon.download.glyph, height: 16)
                            }
                        }
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.18), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .accessibilityLabel(ctaDownloaded ? "Downloaded" : "Download")
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            hookExpanded.toggle()
                            expanded = hookExpanded
                        }
                        if expanded { Task { await fillMore() } }
                    } label: {
                        KHFAIcon(def: KHActionIcon.details.glyph, height: 16)
                            .frame(width: 40, height: 40)
                            .background(Color.white.opacity(hookExpanded ? 0.32 : 0.18), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .accessibilityLabel(hookExpanded ? "Hide info" : "Info")
                    .accessibilityIdentifier("hero-info-button")
                }
                // Item H #12: the web's credit line sits
                // BELOW the buttons row (heroHtml order:
                // buttons, then the credit), not above it.
                // Item N format: labeled credits ("Written
                // By: \u{2026}. Drawn By: \u{2026}.") with linked
                // names. Build 101, Item 18 (Noah): the
                // Released segment is no longer its own row
                // under the credits — it flows inline right
                // after them, "just a continuation of the
                // sentence" (khHeroCreditSegments), wrapping
                // as one paragraph; inside it only the year
                // digits link to Explore Years (Item 3),
                // white + underlined like the web's links
                // (Item 11).
                if hookExpanded {
                    let credSegs = khHeroCreditSegments(
                        cr: heroCreditText, names: heroCreatorNames,
                        release: heroRelease)
                    if !credSegs.isEmpty {
                        KHHeroCreditText(segments: credSegs, alwaysExpanded: true)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .transition(.opacity)
                    }
                }
        }
        // Build 99, Items 1+2: the text block is a HARD
        // frame of exactly the column width (a padded
        // proposal could be defeated by fixed-size
        // children — khHeroTextColumn), with the
        // rail-aware insets around it. Build 101: the
        // column frames the block BELOW the art; the art
        // block above it bleeds the card's full width.
        // Build 105, Item 21: the block keeps a 12pt inset
        // on each side of the full-bleed card — the column
        // is computed from the text area inside it.
        // Stacked (open Duo portrait, closed phones): fill the card.
        // A fixed column width could stay at the side-by-side half
        // width, which left the description at about half the screen.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, column.leading)
        .padding(.trailing, column.trailing)
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// heroMore's async fills (toggleHero): the Released row
    /// from firstRelease, the Pages row summing the series'
    /// books (issue-index page counts, read states, then the
    /// CTA book's /api/book-info pages).
    private func fillMore() async {
        if releasedText.isEmpty {
            let iso = khFirstRelease(dir: pitch.dir, yrs: store.yrs,
                                     iss: store.iss ?? [:],
                                     lite: snapshot.byDir[pitch.dir])
            if !iso.isEmpty { releasedText = khFmtMonth(iso) }
        }
        if pagesText.isEmpty, let books {
            var sum = 0, known = 0
            var firstPages = 0
            if let info = await store.fetchBookInfo(path: cta.path) {
                firstPages = info.pages
            }
            for b in books {
                let rel = b.hasPrefix(khComicsRoot)
                    ? String(b.dropFirst(khComicsRoot.count)) : b
                let pg = store.iss?[rel]?.pg ?? store.readsBooks[b]?.pages
                    ?? (b == cta.path && firstPages > 0 ? firstPages : 0)
                if pg > 0 { sum += pg; known += 1 }
            }
            if known > 0 {
                pagesText = "\(sum.formatted()) pages"
                    + (known < books.count ? " in \(known) of \(books.count) books" : "")
            }
        }
    }

    /// The hero-more rows (heroMore): Creators / Year /
    /// Released / Parts / Issues / Books / Pages, shown when
    /// the Info ring opens the hero.
    private var heroMore: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !pitch.cr.isEmpty { moreRow("Creators", pitch.cr) }
            if !pitch.years.isEmpty { moreRow("Year", pitch.years) }
            if !pitch.ev && !releasedText.isEmpty { moreRow("Released", releasedText) }
            if pitch.ev && pitch.n > 0 { moreRow("Parts", "\(pitch.n) in reading order") }
            if !pitch.ev, let s = snapshot.byDir[pitch.dir], s.c > 0 {
                let ni = s.m ? s.c : (s.ni ?? 0)
                let nb = s.m ? 0 : (s.nb ?? max(0, s.c - ni))
                if ni > 0 { moreRow("Issues", "\(ni)") }
                if nb > 0 { moreRow("Books", "\(nb)") }
            }
            if !pitch.ev && !pagesText.isEmpty { moreRow("Pages", pagesText) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Build 105, Item 21: 28 = the full-bleed card's
        // text inset (12) + this block's own 16, so the
        // More rows stay aligned with the text block.
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
    }

    private func moreRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.9))
        }
    }
}

// MARK: - Card long-press menus (home.js openCardMenu)

/// The rating row of a card menu (RATE_BTNS): Dislike / Like /
/// Love in one horizontal row, using the shared action icons.
struct KHRateMenuItems: View {
    let ratingKey: String
    @ObservedObject private var store = NativeSearchStore.shared

    private func option(_ value: Int, _ name: String, _ icon: KHActionIcon) -> some View {
        let selected = (store.ratingsRaw[ratingKey]?.value ?? 0) == value
        let image = KHRatingImage.make(icon, selected: selected)
        return Button {
            let current = store.ratingsRaw[ratingKey]?.value ?? 0
            let next = khNextRating(current: current, tapped: value)
            Task { await store.setRating(key: ratingKey, value: next) }
        } label: {
            Label {
                Text(name)
            } icon: {
                Image(uiImage: image)
            }
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("rating-\(value)")
        .menuActionDismissBehavior(.disabled)
    }

    var body: some View {
        Menu {
            ControlGroup {
                option(-1, "Dislike", .dislike)
                option(1, "Like", .like)
                option(2, "Love", .love)
            }
        } label: {
            KHMenuLabel("Rate", .rate)
        }
    }
}

/// The book entries of a card menu: Open, Mark as Read, Mark
/// as Unread, the Continue row's Remove, and the rating row.
struct KHBookMenuItems: View {
    let path: String
    var inContinue: Bool = false
    var onOpen: () -> Void
    @ObservedObject private var store = NativeSearchStore.shared

    var body: some View {
        Button {
            onOpen()
        } label: {
            KHMenuLabel("Open", .read)
        }
        Button {
            Task { await store.setReads(paths: [path], read: true) }
        } label: {
            KHMenuLabel("Mark as Read", .markRead)
        }
        Button {
            Task { await store.setReads(paths: [path], read: false) }
        } label: {
            KHMenuLabel("Mark as Unread", .markUnread)
        }
        if inContinue {
            Button(role: .destructive) {
                store.hideRecent(path: path)
            } label: {
                KHMenuLabel("Remove", .remove)
            }
        }
        KHRateMenuItems(ratingKey: khRkIssue(path))
    }
}

// MARK: - Row card dispatch

/// One card in a Home row, dispatched by what the card opens:
/// event cards to the native event page, issue cards to the
/// issue (offline reader when downloaded), drops cards to
/// their follow toggle / detail behavior, everything else to
/// the series page.
struct HomeCardView: View {
    let card: KHHomeCard
    var siblings: [KHHomeCard] = []
    @State private var showFlow = false
    @State private var confirmMarkAllUnread = false
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var seriesRow: KHSeriesRow? { store.byDir[card.seriesDir] }
    private var multiBook: Bool { (seriesRow?.c ?? 0) > 1 }

    var body: some View {
        Group {
            if card.eventId != nil {
                EventCardView(card: card)
            } else if card.dropId != nil || card.follow != nil {
                DropCardView(card: card)
            } else if card.issuePath != nil {
                IssueCardView(card: card, onOpen: card.opensCoverFlow ? { showFlow = true } : nil)
            } else {
                SeriesCardView(card: card)
            }
        }
        .contextMenu {
            if card.eventId == nil && card.dropId == nil && card.follow == nil {
                if let path = card.issuePath {
                    KHBookMenuItems(path: path) {
                        if card.opensCoverFlow {
                            showFlow = true
                        } else if !router.presentNativeIssue(path) {
                            router.openFromNativeHome(["kind": "issue", "path": path]) { _ in }
                        }
                    }
                } else if !card.seriesDir.isEmpty {
                    seriesMenuItems
                }
            }
        }
        .confirmationDialog(
            seriesRow.map { "Mark all \($0.c) books in \($0.n) as unread?" } ?? "",
            isPresented: $confirmMarkAllUnread, titleVisibility: .visible
        ) {
            Button("Mark All as Unread", role: .destructive) {
                markAll(read: false)
            }
            Button("Cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showFlow) {
            let flowCards = siblings.filter { $0.issuePath != nil }
            KHCoverFlowView(
                items: flowCards.map {
                    KHCoverFlowItem(path: $0.issuePath ?? "", title: $0.title, imageURL: $0.imageURL)
                },
                startIndex: flowCards.firstIndex { $0.issuePath == card.issuePath } ?? 0
            ) { item in
                showFlow = false
                if !router.presentNativeIssue(item.path) {
                    router.openFromNativeHome(["kind": "issue", "path": item.path]) { _ in }
                }
            }
        }
    }

    /// The series entries of a card menu (openCardMenu's
    /// data-series branch): Open, Mark All as Read (direct),
    /// Mark All as Unread (a confirmation swap when the series
    /// has more than one book), and the rating row.
    @ViewBuilder
    private var seriesMenuItems: some View {
        Button {
            if !router.presentNativeSeries(card.seriesDir) {
                router.openFromNativeHome(["kind": "series", "dir": card.seriesDir]) { _ in }
            }
        } label: {
            KHMenuLabel("Open", .read)
        }
        Button {
            markAll(read: true)
        } label: {
            KHMenuLabel(multiBook ? "Mark All as Read" : "Mark as Read", .markRead)
        }
        Button {
            if multiBook {
                confirmMarkAllUnread = true
            } else {
                markAll(read: false)
            }
        } label: {
            KHMenuLabel(multiBook ? "Mark All as Unread" : "Mark as Unread", .markUnread)
        }
        KHRateMenuItems(ratingKey: khRkSeries(card.seriesDir))
    }

    /// markSeries: every book of the series via booksOf, then
    /// the shared setReads write.
    private func markAll(read: Bool) {
        let dir = card.seriesDir
        Task {
            if let books = await store.loadBooks(dir: dir) {
                await store.setReads(paths: books.map { $0.path }, read: read)
            }
        }
    }
}

struct IssueCardView: View {
    let card: KHHomeCard
    var onOpen: (() -> Void)? = nil
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        Button {
            if let onOpen { onOpen(); return }
            guard let path = card.issuePath else { return }
            if OfflineComicStore.shared.has(path), router.openOfflineFromHome(path) {
                return
            }
            if !router.presentNativeIssue(path) {
                router.openFromNativeHome(["kind": "issue", "path": path]) { _ in }
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    KHRemoteImage(urlString: card.imageURL
                        ?? (card.issuePath.flatMap { store.coverCardURL(path: $0) ?? store.coverURL(path: $0) }))
                        .frame(width: 108, height: 162)
                        .overlay(alignment: .bottom) {
                            if let path = card.issuePath { KHReadBar(path: path, height: 5) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    if let badge = card.badge {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.65), in: Capsule())
                            .padding(5)
                    }
                }
                HStack(spacing: 4) {
                    Text(card.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                .frame(width: 108, alignment: .leading)
                if !card.subtitle.isEmpty {
                    Text(card.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .frame(width: 108, alignment: .leading)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct EventCardView: View {
    let card: KHHomeCard
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        Button {
            guard let id = card.eventId else { return }
            if !router.presentNativeEvent(id) {
                router.openFromNativeHome(["kind": "event", "id": id]) { _ in }
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                KHRemoteImage(urlString: card.imageURL
                    ?? (card.issuePath.flatMap { store.coverCardURL(path: $0) ?? store.coverURL(path: $0) }))
                    .frame(width: 108, height: 162)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                Text(card.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .frame(width: 108, alignment: .leading)
                if !card.subtitle.isEmpty {
                    Text(card.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .frame(width: 108, alignment: .leading)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// A Marvel-drops card (Latest Comics / Coming Soon / Followed
/// Issues). Coming Soon and Followed cards carry the web
/// upCard's follow bell (44pt), writing the same shared
/// follows doc the Library's Following section reads.
struct DropCardView: View {
    let card: KHHomeCard
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var localDropSheet: KHDropSheetInfo? = nil


    private func ownedDropIssuePath() -> String? {
        guard !card.dropUpcoming, !card.seriesDir.isEmpty, let id = card.dropId else { return nil }
        let weeks = store.dropsLatest + store.dropsSoon
        for w in weeks {
            if let issue = w.issues.first(where: { $0.id == id }) {
                return khDropIssuePath(seriesDir: card.seriesDir, issueNo: issue.no,
                                       paths: store.issuePaths(forDir: card.seriesDir))
            }
        }
        return nil
    }

    private var followed: Bool {
        guard let f = card.follow else { return false }
        return store.follows.contains { $0.id == f.id }
    }

    private var savedUp: Bool {
        guard let id = card.dropId else { return false }
        return store.savedList.contains("up:\(id)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                KHRemoteImage(urlString: card.imageURL)
                    .frame(width: 108, height: 162)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    // Item 15: the web's .up cover is dimmed
                    // (brightness .5) so it reads as not yet
                    // available.
                    .brightness(card.dropUpcoming ? -0.25 : 0)
                    .opacity(card.dropUpcoming ? 0.55 : 1)
                if card.dropUpcoming, let badge = card.badge {
                    // The web's .cd label: "In N days" centered
                    // over the dimmed cover — never overlapping
                    // a corner button.
                    Text(badge)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.7), radius: 6)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 6)
                        .frame(width: 108, height: 162)
                } else if let badge = card.badge {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.65), in: Capsule())
                        .padding(5)
                }
            }
            // Item 15: the web's upCard button bar sits UNDER
            // the cover (bell | divider | plus), 40pt tall —
            // the bell no longer overlaps the cover or the
            // "In N days" label.
            if card.dropUpcoming, let f = card.follow {
                HStack(spacing: 0) {
                    Button {
                        var next = store.follows
                        if followed {
                            next.removeAll { $0.id == f.id }
                        } else {
                            next.append(f)
                        }
                        Task { await store.setFollows(next) }
                    } label: {
                        KHFAIcon(def: KHActionIcon.follow.glyph, height: 22)
                            .foregroundStyle(followed ? Color.yellow : Color.white)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(followed ? "Unfollow \(card.title)" : "Follow \(card.title)")
                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 1, height: 20)
                    Button {
                        if let id = card.dropId {
                            // Record the save-time metadata
                            // (kh:upmeta) so the entry survives
                            // its week rolling off the feed.
                            store.toggleSavedUp(id: id, t: f.t, no: f.no,
                                                fri: f.fri, img: f.img)
                        }
                    } label: {
                        KHFAIcon(def: KHActionIcon.add.glyph, height: 22)
                            .foregroundStyle(savedUp ? Color.yellow : Color.white)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(savedUp ? "Remove \(card.title) from My List" : "Add \(card.title) to My List")
                }
                .frame(width: 108)
                .background(Color.white.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(card.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if !card.subtitle.isEmpty {
                    Text(card.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            .frame(width: 108, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            // Owned cards open the issue. Upcoming cards that are
            // not in the library open the web's about sheet.
            if let path = card.issuePath ?? ownedDropIssuePath(), !path.isEmpty {
                if !router.presentNativeIssue(path) {
                    router.openFromNativeHome(["kind": "issue", "path": path]) { _ in }
                }
            } else if !card.dropUpcoming, !card.seriesDir.isEmpty {
                if !router.presentNativeSeries(card.seriesDir) {
                    router.openFromNativeHome(["kind": "series", "dir": card.seriesDir]) { _ in }
                }
            } else if card.dropUpcoming, let id = card.dropId {
                let weeks = store.dropsLatest + store.dropsSoon
                for w in weeks {
                    if let issue = w.issues.first(where: { $0.id == id }) {
                        localDropSheet = KHDropSheetInfo(issue: issue, fri: w.fri, owned: false)
                        break
                    }
                }
            }
        }
        .sheet(item: $localDropSheet) { info in
            KHDropAboutSheet(info: info)
        }
    }
}

/// The bundled app icon image (item 22). The icon PNG is
/// ALSO bundled as a plain image asset (LaunchIcon) because
/// the CFBundleIcons lookup is not reliable for a
/// CI-generated icon set; try it first, then CFBundleIcons,
/// then "AppIcon".
func khBundledAppIcon() -> UIImage? {
    if let img = UIImage(named: "LaunchIcon") { return img }
    if let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
       let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
       let files = primary["CFBundleIconFiles"] as? [String],
       let last = files.last,
       let img = UIImage(named: last) {
        return img
    }
    return UIImage(named: "AppIcon")
}

/// The web's pitchCard (item 31): a WIDE tile — cover on the
/// left (92×138), and on the right the pitch's headline, the
/// series name + publisher, and the hook (4 lines). Used by
/// the New Series row, Three Picks, Pitches We Think You'll
/// Like and Creator Spotlight — everywhere the web uses
/// pitchCard. 280×158 like the web's .pc card.
struct WidePitchCardView: View {
    let pitch: KHPitch
    let series: KHSeriesLite
    var fullWidth: Bool = false
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var done: Bool {
        khDirDone(series, reads: store.readsBooks)
    }

    var body: some View {
        Button {
            if !router.presentNativeSeries(series.d) {
                router.openFromNativeHome(["kind": "series", "dir": series.d]) { _ in }
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                KHRemoteImage(urlString: store.cardCoverURL(k: series.k, v: series.v))
                    .frame(width: 92, height: 138)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 5) {
                        Text(pitch.head)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(3)
                        if done {
                            KHFAIcon(def: KHFA.check, height: 11)
                                .foregroundStyle(.green)
                        }
                    }
                    Text((pitch.name.isEmpty ? series.n : pitch.name) + " · " + pitch.pub)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .padding(.top, 2)
                    if !pitch.hook.isEmpty {
                        Text(pitch.hook)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(4)
                            .padding(.top, 5)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(KHNewSeriesTextClearance(enabled: fullWidth))
            }
            .padding(10)
            .frame(minWidth: fullWidth ? nil : 280, maxWidth: fullWidth ? .infinity : 280,
                   minHeight: 158, maxHeight: fullWidth ? nil : 158)
            .background(fullWidth ? Color(red: 28/255, green: 28/255, blue: 30/255)
                                  : Color.white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        // Pitch cards are the web's .card[data-series] (pitchCard).
        .khSeriesCardMenu(dir: series.d, openFrom: "home")
        .accessibilityIdentifier("kh-menu-card")
    }
}

// MARK: - Edition views (Item A)

/// Edition image URLs are absolute when the generator
/// captured them from the live page; cover URLs captured
/// root-relative are resolved against the site origin.
func khEditionAbsURL(_ s: String?) -> String? {
    guard let s, !s.isEmpty else { return nil }
    if s.hasPrefix("/") { return khSiteOrigin + s }
    return s
}

/// The edition's showcase hero: the web hero's layout
/// (Build 101, Item 19: the art block with the logo
/// inside it stands alone, then the text block below
/// it — title → hook → buttons → credit; Item 17: no
/// head line), fed entirely by the edition — no pitches
/// dataset, no discover. The primary button opens the
/// series page (where the native Start Reading lives);
/// in the locally-assembled Home the hero CTA targets the
/// exact issue instead — the one behavioral difference of
/// edition mode, forced by the edition carrying no book
/// lists.
struct EditionHeroView: View {
    let pitch: KHPitch
    let art: String?
    let logo: String?
    var focalY: Double = 0.5
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var hookExpanded = false
    @State private var downloadStarted = false
    /// Build 101: the card's measured width (for the text
    /// column), captured by onGeometryChange on the card.
    @State private var cardWidth: Double = 0
    /// Distance from the hero card's trailing edge to the
    /// window's trailing edge (0 when the card is full-bleed).
    @State private var cardTrailingGap: Double = 0
    @State private var trailingSafeInset: Double = 0

    private var artURL: String? {
        if khHeroCustomIds.contains(pitch.id) {
            return khSiteOrigin + "/api/hero?id=" + pitch.id + "&v=21"
        }
        if let u = khEditionAbsURL(art) { return u }
        return nil
    }
    private var logoURL: String? {
        if let u = khEditionAbsURL(logo) { return u }
        if khHeroCustomIds.contains(pitch.id) {
            return khSiteOrigin + "/api/hero?id=" + pitch.id + "&k=logo&v=20"
        }
        return nil
    }
    private var isSaved: Bool { store.savedDirs.contains(pitch.dir) }

    private var heroCreatorNames: [String] {
        store.heroCreatorPageNames(for: heroCreditText)
    }

    private var heroCreditPaths: [String] {
        let preindexed = pitch.ev ? nil : store.issuePaths(forDir: pitch.dir)
        return khHeroShowcasePaths(
            pitch: pitch,
            events: store.events,
            iss: store.iss ?? [:],
            seriesBooks: preindexed)
    }

    private var heroCreditText: String {
        khHeroCreditSource(cr: pitch.cr, paths: heroCreditPaths, iss: store.iss ?? [:])
    }

    private var heroRelease: (label: String, year: Int)? {
        khHeroShowcaseRelease(
            isEvent: pitch.ev,
            oneShot: pitch.oneShot,
            years: pitch.years,
            paths: heroCreditPaths,
            iss: store.iss ?? [:])
    }

    /// Build 101, Item 19: same restructure as
    /// HeroCardView — the art block (with the logo inside
    /// it) stands alone with nothing overlaid on it, and
    /// the text block sits below it on the card's
    /// background.
    @Environment(\.khHomeViewportSize) private var homeViewportSize
    private var wideHero: Bool {
        if homeViewportSize.width > 0, homeViewportSize.height > 0 {
            return khHeroUsesColumns(homeViewportSize)
        }
        // Before the first layout pass, fall back to the window's laid-out bounds.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
        let size = window?.bounds.size ?? .zero
        return khHeroUsesColumns(size)
    }

    var body: some View {
        Group {
            if wideHero {
                HStack(alignment: .center, spacing: 0) {
                    heroArtBlock.khHeroProbe("art")
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    heroTextBlock.khHeroProbe("text")
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(minHeight: 360)
            } else {
                VStack(spacing: 0) {
                    heroArtBlock.khHeroProbe("art")
                    heroTextBlock.khHeroProbe("text")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.07))
        // Build 105, Item 21: full-bleed like the local
        // hero — square top corners, radius only at the
        // bottom.
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0,
                                          bottomLeadingRadius: 16,
                                          bottomTrailingRadius: 16,
                                          topTrailingRadius: 0))
        .task(id: pitch.id) {
            await store.ensureHeroCreditData(needsEvents: pitch.ev && pitch.evparts.isEmpty)
        }
        .onGeometryChange(for: Double.self) { proxy in
            Double(proxy.size.width)
        } action: { newWidth in
            if newWidth > 0, abs(newWidth - cardWidth) > 0.5 {
                cardWidth = newWidth
            }
        }
        .onGeometryChange(for: Double.self) { proxy in
            let frame = proxy.frame(in: .global)
            let windowWidth = Double(UIScreen.main.bounds.width)
            return max(0, windowWidth - Double(frame.maxX))
        } action: { gap in
            if abs(gap - cardTrailingGap) > 0.5 {
                cardTrailingGap = gap
            }
        }
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { trailingSafeInset = Double(proxy.safeAreaInsets.trailing) }
                    .onChange(of: proxy.safeAreaInsets.trailing) { _, newValue in
                        trailingSafeInset = Double(newValue)
                    }
            }
        )
    }

    /// The art block's height (see HeroCardView).
    private static let artHeight: CGFloat = 300

    private var measuredCardWidth: Double {
        khHeroConstrainedWidth(measured: cardWidth, windowWidth: Double(UIScreen.main.bounds.width))
    }

    /// The text area inside the full-bleed card (see
    /// HeroCardView): card width minus the text block's
    /// 12pt side insets.
    private var textAreaWidth: Double { max(0, (wideHero ? measuredCardWidth * 0.5 : measuredCardWidth) - 24) }

    /// Build 99, Items 1+2: same hard text column as the
    /// local hero (khHeroTextColumn), now framing the
    /// text block below the art.
    private var column: (leading: Double, trailing: Double, width: Double) {
        // Equal insets on both sides. The right rail sits outside the
        // showcase, so the text and credits bar must not reserve a gutter.
        let leading = 16.0
        let trailing = 16.0
        return (leading, trailing, max(0, textAreaWidth - leading - trailing))
    }

    /// Build 105, Item 24 (Noah: "The word one shot is
    /// missing from this one shot"): the tag line's format
    /// text — the shared khHeroMetaText. This hero never
    /// rendered any meta text before build 105, so the
    /// pitch's format (present in the edition payload:
    /// kicker "Marvel · One-Shot · New Series", oneShot)
    /// never reached the tag line. Edition pitches carry
    /// no series counts, so series: nil.
    private var metaText: String { khHeroMetaText(pitch, series: nil) }

    /// Use the published label, falling back to the library and the
    /// edition pitch's own count for editions published before that label.
    private var editionPill: String {
        let needsLibrary = (pitch.showcaseTag ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (pitch.showcasePill ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let s = needsLibrary ? khShowcaseLibrarySeries(pitch, byDir: store.byDir) : nil
        return khShowcasePill(pitch, seriesName: s?.n, seriesCount: s?.c ?? 0,
                              seriesFile: s?.f,
                              eventNames: needsLibrary && !store.kdEvents.isEmpty
                                ? Set(store.kdEvents.map { $0.name.lowercased() }) : [])
    }

    /// The hero's open action: the native series page,
    /// web-layer fallback (the Start button's route).
    private func openHero() {
        if !router.presentNativeSeries(pitch.dir) {
            router.openFromNativeHome(["kind": "series", "dir": pitch.dir]) { _ in }
        }
    }

    /// The art block: the edition's art full-bleed, with
    /// the logo inside the block's bottom-leading corner
    /// at web's artwrap rule (width min(54%, 340pt), at
    /// most 48% of the block tall, .fit — Item 1's
    /// no-clip rule applied to the art block). No text
    /// anywhere on the art.
    private var heroArtBlock: some View {
        let logoW = min(CGFloat(measuredCardWidth) * 0.54, 340)
        return Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Self.artHeight)
            .overlay {
                KHRemoteImage(urlString: artURL, fillsContainer: true, maxPixelSize: 1200, focalY: khHeroFocalOverride(id: pitch.id, fallback: focalY))
            }
            .overlay(alignment: khHeroLogoPlacement(for: pitch.id).alignment) {
                if let logoURL {
                    let place = khHeroLogoPlacement(for: pitch.id)
                    KHRemoteImage(urlString: logoURL, contentMode: .fit, maxPixelSize: 900)
                        .frame(width: logoW * place.scale,
                               height: Self.artHeight * 0.48 * place.scale,
                               alignment: place.alignment)
                        .shadow(color: .black.opacity(0.65), radius: 14, x: 0, y: 4)
                        .padding(12)
                }
            }
            .overlay(alignment: KHHeroLogoPlacement.parse(khHeroLogo2Codes[pitch.id]).alignment) {
                if let code = khHeroLogo2Codes[pitch.id] {
                    let place = KHHeroLogoPlacement.parse(code)
                    KHRemoteImage(urlString: khSiteOrigin + "/api/hero?id=" + pitch.id + "&k=logo2&v=21", contentMode: .fit, maxPixelSize: 900)
                        .frame(width: logoW * place.scale,
                               height: Self.artHeight * 0.48 * place.scale,
                               alignment: place.alignment)
                        .shadow(color: .black.opacity(0.65), radius: 14, x: 0, y: 4)
                        .padding(12)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityIdentifier("hero-art-block")
            .onTapGesture { openHero() }
    }

    /// The text block: below the art, on the card's
    /// background — tag row, title, hook, buttons,
    /// credit (Item 17: no head; Item 18: the credit
    /// flows with Released inline).
    private var heroTextBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            Text(editionPill)
                                .textCase(.uppercase)
                                .font(.caption2.weight(.bold))
                                // Item N: one line, always.
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.2), in: Capsule())
                            // Build 105, Item 24: the format
                            // (khHeroMetaText) — the local
                            // hero's tag line has always had
                            // it; this one never rendered it.
                            // One inline span, as on the web: "Disney · 3 Parts".
                            Text([pitch.pub, metaText].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                                .textCase(.uppercase)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(editionPill)
                                .textCase(.uppercase)
                                .font(.caption2.weight(.bold))
                                // Item N: one line, always.
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.2), in: Capsule())
                            // Build 105, Item 24: the format
                            // (khHeroMetaText) — the local
                            // hero's tag line has always had
                            // it; this one never rendered it.
                            // One inline span, as on the web: "Disney · 3 Parts".
                            Text([pitch.pub, metaText].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                                .textCase(.uppercase)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                if false, wideHero, let logoURL {
                    let place = khHeroLogoPlacement(for: pitch.id)
                    KHRemoteImage(urlString: logoURL, contentMode: .fit, maxPixelSize: 900)
                        .frame(width: min(CGFloat(textAreaWidth) * 0.72, 280) * place.scale,
                               height: 92 * place.scale,
                               alignment: .leading)
                        .shadow(color: .black.opacity(0.65), radius: 10, x: 0, y: 3)
                        .accessibilityIdentifier("hero-logo-text-column")
                }
                    Text(khHeroTitle(pitch, seriesName: store.byDir[pitch.dir]?.n))
                        .accessibilityIdentifier("hero-title")
                        // Build 99, Item 2: smaller title
                        // (title, not largeTitle), wrapping
                        // inside the hard column, scale floor
                        // instead of clipping.
                        .font(.title.bold())
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        // Web: the title is a series tap
                        // target (data-hseries).
                        .contentShape(Rectangle())
                        .onTapGesture { openHero() }
                    // Build 101, Item 17: no head line in
                    // the hero (see HeroCardView).
                    if !pitch.hook.isEmpty {
                        // Item N: tap expands in place.
                        Text(pitch.hook)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(hookExpanded ? nil : 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .accessibilityIdentifier("hero-description")
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    hookExpanded.toggle()
                                }
                            }
                    }
                    HStack(spacing: 10) {
                        Button {
                            if !router.presentNativeSeries(pitch.dir) {
                                router.openFromNativeHome(["kind": "series", "dir": pitch.dir]) { _ in }
                            }
                        } label: {
                            // Build 101, Item 20: the
                            // showcase's not-started label
                            // is exactly "Start Reading"
                            // (khHeroLabel strips the issue
                            // number from the edition's cta;
                            // Continue/Read Again pass
                            // through unchanged).
                            Text(pitch.cta.isEmpty ? "Start Reading" : khHeroLabel(pitch.cta))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(height: 40)
                                .padding(.horizontal, 14)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.black)
                        Button {
                            store.toggleSaved(dir: pitch.dir)
                        } label: {
                            KHFAIcon(def: isSaved ? KHActionIcon.saved.glyph : KHActionIcon.add.glyph, height: 15)
                                .frame(width: 40, height: 40)
                                .background(Color.white.opacity(0.18), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .accessibilityLabel(isSaved ? "On My List" : "Add to My List")
                        Button {
                            if !OfflineComicStore.shared.has(pitch.path) && !downloadStarted {
                                downloadStarted = true
                                BackgroundDownloadManager.shared.start(
                                    BackgroundDownloadManager.Request(
                                        path: pitch.path, title: khBookName(pitch.path),
                                        series: pitch.name,
                                        seriesDir: pitch.dir,
                                        issueNum: khIssLabel(pitch.path),
                                        coverUrl: store.coverURL(path: pitch.path) ?? "",
                                        smart: false,
                                        pages: store.iss?[pitch.path.hasPrefix(khComicsRoot)
                                            ? String(pitch.path.dropFirst(khComicsRoot.count))
                                            : pitch.path]?.pg))
                            }
                        } label: {
                            Group {
                                if OfflineComicStore.shared.has(pitch.path) {
                                    KHFAIcon(def: KHActionIcon.downloaded.glyph, height: 16)
                                } else if downloadStarted {
                                    ProgressView()
                                        .tint(.white)
                                        .controlSize(.small)
                                } else {
                                    KHFAIcon(def: KHActionIcon.download.glyph, height: 16)
                                }
                            }
                            .frame(width: 40, height: 40)
                            .foregroundStyle(OfflineComicStore.shared.has(pitch.path) ? Color(red: 52/255, green: 199/255, blue: 89/255) : .white)
                            .background(Color.white.opacity(0.18), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(OfflineComicStore.shared.has(pitch.path) ? "Downloaded" : "Download")
                        .accessibilityIdentifier("hero-download-button")
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                hookExpanded.toggle()
                            }
                        } label: {
                            KHFAIcon(def: KHActionIcon.details.glyph, height: 16)
                                .frame(width: 40, height: 40)
                                .background(Color.white.opacity(hookExpanded ? 0.32 : 0.18), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .accessibilityLabel(hookExpanded ? "Hide info" : "Info")
                        .accessibilityIdentifier("hero-info-button")
                    }
                    if hookExpanded {
                        let credSegs = khHeroCreditSegments(
                            cr: heroCreditText, names: heroCreatorNames,
                            release: heroRelease)
                        if !credSegs.isEmpty {
                            KHHeroCreditText(segments: credSegs, alwaysExpanded: true)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                                .transition(.opacity)
                        }
                    }
        }
        // Build 99, Items 1+2: hard column frame +
        // rail-aware insets (see HeroCardView) —
        // supersedes the Item J padding reserve. Build
        // 101: the column frames the block below the art.
        // Build 105, Item 21: the 12pt side inset of the
        // full-bleed card (the column is computed from
        // the text area inside it).
        // Stacked (open Duo portrait, closed phones): fill the card.
        // A fixed column width could stay at the side-by-side half
        // width, which left the description at about half the screen.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, column.leading)
        .padding(.trailing, column.trailing)
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One edition card. Wide pitch cards (pid set) render the
/// web's pitchCard composition from the edition's embedded
/// pitch object; standard cards render cover + title +
/// meta from the render-ready fields. Taps route exactly
/// like the locally-assembled cards.
struct EditionCardView: View {
    let card: KHEditionCard
    let edition: KHHomeEdition
    var newSeriesRow: Bool = false
    var dropsRow: String = ""
    @State private var dropSheet: KHDropSheetInfo? = nil
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var newSeriesPitch: KHPitch? {
        if let pid = card.pid {
            if let p = edition.pitches[pid] ?? store.pitchesFull.first(where: { $0.id == pid }) {
                return p
            }
        }
        let dir = card.series.map(khFullPath)
        let path = card.path.map(khFullPath)
        let candidates = (store.pitchesFull + edition.pitches.values.filter { _ in true })
            .filter { p in
                if let dir { return khFullPath(p.dir) == dir }
                if let path { return khFullPath(p.path) == path }
                return false
            }
        return candidates.first(where: {
            $0.head.caseInsensitiveCompare(card.t) == .orderedSame && !$0.hook.isEmpty
        }) ?? candidates.first(where: { !$0.hook.isEmpty }) ?? candidates.first
    }


    private var comingSoonUpcoming: Bool {
        dropsRow == "Coming Soon" && ownedDropSeries == nil
    }

    private var editionDropCard: some View {
        let upcoming = comingSoonUpcoming
        let badge: String? = {
            if upcoming, let fri = matchedDrop?.fri { return khInDays(fri: fri) }
            return nil
        }()
        return VStack(alignment: .leading, spacing: 6) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack {
                        KHRemoteImage(urlString: khEditionAbsURL(card.img))
                            .frame(width: 108, height: 162)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .brightness(upcoming ? -0.25 : 0)
                            .opacity(upcoming ? 0.55 : 1)
                        if let badge {
                            Text(badge)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.7), radius: 6)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 6)
                                .frame(width: 108, height: 162)
                        }
                    }
                    Text(card.t)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .frame(width: 108, alignment: .leading)
                    if let mt = card.mt, !mt.isEmpty {
                        Text(ownedDropSeries != nil && dropsRow == "Coming Soon" ? "In your library" : mt)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                            .frame(width: 108, alignment: .leading)
                    }
                }
            }
            .buttonStyle(.plain)
            if upcoming, let drop = matchedDrop?.issue {
                KHDropFollowBar(issue: drop, fri: matchedDrop?.fri ?? "")
            }
        }
    }

    private var isDropsRow: Bool {
        dropsRow == "Latest Comics" || dropsRow == "Coming Soon"
    }

    private var matchedDrop: (issue: KHDropIssue, fri: String)? {
        guard isDropsRow else { return nil }
        let weeks = store.dropsLatest + store.dropsSoon
        return khMatchDropCard(title: card.t, subtitle: card.mt, image: card.img, weeks: weeks)
    }

    private var ownedDropSeries: KHSeriesLite? {
        guard let drop = matchedDrop?.issue else { return nil }
        let lites = store.series.filter { !$0.dup }.map { row in
            KHSeriesLite(d: row.d, n: row.n, p: row.p, c: row.c, k: row.k, v: row.v,
                         lg: row.lg, f: row.f, m: row.m, one: row.one, ni: row.ni,
                         nb: row.nb, dup: row.dup, deep: row.deep,
                         hasCover: false)
        }
        return khOwnedMarvel(lites, t: drop.t, y: drop.y)
    }

    private func ownedDropPath() -> String? {
        guard let drop = matchedDrop?.issue, let own = ownedDropSeries else { return nil }
        return khDropIssuePath(seriesDir: own.d, issueNo: drop.no, paths: store.issuePaths(forDir: own.d))
    }

    private func openIssue(_ path: String) {
        if !router.presentNativeIssue(path) {
            router.openFromNativeHome(["kind": "issue", "path": path]) { _ in }
        }
    }

    private func open() {
        if isDropsRow {
            if let path = ownedDropPath() {
                openIssue(path)
                return
            }
            if let own = ownedDropSeries {
                // The series is in the library but the issue path is not indexed yet.
                if !router.presentNativeSeries(own.d) {
                    router.openFromNativeHome(["kind": "series", "dir": own.d]) { _ in }
                }
                return
            }
            if let drop = matchedDrop {
                dropSheet = KHDropSheetInfo(issue: drop.issue, fri: drop.fri, owned: false)
                return
            }
            return
        }
        if let dir = card.series ?? (card.pid != nil ? edition.pitches[card.pid ?? ""]?.dir : nil) {
            if !router.presentNativeSeries(dir) {
                router.openFromNativeHome(["kind": "series", "dir": dir]) { _ in }
            }
            return
        }
        if let path = card.path {
            if !router.presentNativeIssue(path) {
                router.openFromNativeHome(["kind": "issue", "path": path]) { _ in }
            }
            return
        }
        if let evid = card.evid {
            if !router.presentNativeEvent(evid) {
                router.openFromNativeHome(["kind": "event", "id": evid]) { _ in }
            }
            return
        }
        if let name = card.charName {
            var spec: [String: Any] = ["kind": "char", "name": name]
            if let rx = store.kdChars.first(where: { $0.name == name })?.rx {
                spec["rx"] = rx
            }
            router.openFromNativeHome(spec) { _ in }
            return
        }
        if let name = card.creator {
            if !router.presentNativeCreator(name) {
                router.openFromNativeHome(["kind": "creator", "name": name]) { _ in }
            }
            return
        }
        if let loc = card.loc {
            router.openFromNativeHome(["kind": "loc", "id": loc]) { _ in }
            return
        }
    }

    /// The series or book this edition card stands for, if any
    /// (event, character, creator and place cards have no card menu).
    private var menuSeriesDir: String? {
        if let dir = card.series ?? (card.pid != nil ? edition.pitches[card.pid ?? ""]?.dir : nil) {
            return dir
        }
        return nil
    }

    var body: some View {
        Group {
        if newSeriesRow {
            let pitch = newSeriesPitch
            let desc = pitch?.hook.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            Button(action: open) {
                KHNewSeriesCardContent(
                    imageURL: khEditionAbsURL(card.img),
                    title: card.t.isEmpty ? (pitch?.head ?? "") : card.t,
                    subtitle: card.mt ?? "",
                    description: desc,
                    issueBlurbPath: pitch?.path ?? card.path ?? card.series.flatMap { store.byDir[$0]?.f })
            }
            .buttonStyle(.plain)
        } else if let pid = card.pid, let pitch = edition.pitches[pid] {
            Button(action: open) {
                HStack(alignment: .top, spacing: 10) {
                    KHRemoteImage(urlString: khEditionAbsURL(card.img))
                        .frame(width: 92, height: 138)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(pitch.head.isEmpty ? card.t : pitch.head)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(3)
                        Text(pitch.name + " · " + pitch.pub)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                            .padding(.top, 2)
                        if !pitch.hook.isEmpty {
                            Text(pitch.hook)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.75))
                                .lineLimit(4)
                                .padding(.top, 4)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: 280, alignment: .leading)
            }
            .buttonStyle(.plain)
        } else if isDropsRow {
            editionDropCard
        } else {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    KHRemoteImage(urlString: khEditionAbsURL(card.img))
                        .frame(width: 108, height: 162)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Text(card.t)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .frame(width: 108, alignment: .leading)
                    if let mt = card.mt, !mt.isEmpty {
                        Text(mt)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                            .frame(width: 108, alignment: .leading)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        }
        .sheet(item: $dropSheet) { info in
            KHDropAboutSheet(info: info)
        }
        .accessibilityIdentifier("kh-menu-card")
        .modifier(KHEditionCardMenu(seriesDir: menuSeriesDir,
                                    path: menuSeriesDir == nil && card.evid == nil && card.charName == nil
                                        && card.creator == nil && card.loc == nil ? card.path : nil))
    }
}

private struct KHEditionCardMenu: ViewModifier {
    let seriesDir: String?
    let path: String?

    func body(content: Content) -> some View {
        if let dir = seriesDir {
            content.khSeriesCardMenu(dir: dir, openFrom: "home")
        } else if let path {
            content.khBookCardMenu(path: path, openFrom: "home")
        } else {
            content
        }
    }
}

private struct KHNewSeriesCardContent: View {
    let imageURL: String?
    let title: String
    let subtitle: String
    let description: String
    let issueBlurbPath: String?
    @ObservedObject private var store = NativeSearchStore.shared

    private var text: String {
        if !description.isEmpty { return description }
        guard let path = issueBlurbPath else { return "" }
        let rel = path.hasPrefix(khComicsRoot) ? String(path.dropFirst(khComicsRoot.count)) : path
        return ((store.iss ?? [:])[rel] ?? (store.iss ?? [:])[path])?.blurb?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            KHRemoteImage(urlString: imageURL)
                .frame(width: 92, height: 138)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(2)
                        .padding(.top, 2)
                }
                if !text.isEmpty {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(4)
                        .padding(.top, 5)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(KHNewSeriesTextClearance())
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 158, alignment: .topLeading)
        .background(Color(red: 28/255, green: 28/255, blue: 30/255),
                    in: RoundedRectangle(cornerRadius: 14))
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}


// MARK: - Shared card long-press menus

/// The web's series card menu (openCardMenu's data-series
/// branch) for series cards outside Home: Open, Mark All as
/// Read / Mark as Read, Mark All as Unread / Mark as Unread
/// (confirmed when the series has more than one book), Rate.
struct KHSeriesMenuItems: View {
    let dir: String
    @Binding var confirmUnread: Bool
    var openFrom: String = "library"
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var multiBook: Bool { (store.byDir[dir]?.c ?? 0) > 1 }

    var body: some View {
        Button {
            if !router.presentNativeSeries(dir) {
                let spec: [String: Any] = ["kind": "series", "dir": dir]
                switch openFrom {
                case "search": router.openFromNativeSearch(spec) { _ in }
                case "explore": router.openFromNativeExplore(spec) { _ in }
                case "home": router.openFromNativeHome(spec) { _ in }
                default: router.openFromNativeLibrary(spec) { _ in }
                }
            }
        } label: {
            KHMenuLabel("Open", .read)
        }
        Button {
            markAll(read: true)
        } label: {
            KHMenuLabel(multiBook ? "Mark All as Read" : "Mark as Read", .markRead)
        }
        Button {
            if multiBook { confirmUnread = true } else { markAll(read: false) }
        } label: {
            KHMenuLabel(multiBook ? "Mark All as Unread" : "Mark as Unread", .markUnread)
        }
        KHRateMenuItems(ratingKey: khRkSeries(dir))
    }

    private func markAll(read: Bool) {
        let dir = dir
        Task {
            if let books = await store.loadBooks(dir: dir) {
                await store.setReads(paths: books.map { $0.path }, read: read)
            }
        }
    }
}

private struct KHSeriesCardMenu: ViewModifier {
    let dir: String
    let openFrom: String
    @State private var confirmUnread = false
    @ObservedObject private var store = NativeSearchStore.shared

    func body(content: Content) -> some View {
        content
            .contextMenu {
                KHSeriesMenuItems(dir: dir, confirmUnread: $confirmUnread, openFrom: openFrom)
            }
            .confirmationDialog(
                store.byDir[dir].map { "Mark all \($0.c) books in \($0.n) as unread?" } ?? "",
                isPresented: $confirmUnread, titleVisibility: .visible
            ) {
                Button("Mark All as Unread", role: .destructive) {
                    let dir = dir
                    Task {
                        if let books = await store.loadBooks(dir: dir) {
                            await store.setReads(paths: books.map { $0.path }, read: false)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
    }
}

private struct KHBookCardMenu: ViewModifier {
    let path: String
    let openFrom: String
    @ObservedObject private var router = AppRouter.shared

    func body(content: Content) -> some View {
        content.contextMenu {
            KHBookMenuItems(path: path) {
                if !router.presentNativeIssue(path) {
                    let spec: [String: Any] = ["kind": "issue", "path": path]
                    switch openFrom {
                    case "search": router.openFromNativeSearch(spec) { _ in }
                    case "explore": router.openFromNativeExplore(spec) { _ in }
                    case "home": router.openFromNativeHome(spec) { _ in }
                    default: router.openFromNativeLibrary(spec) { _ in }
                    }
                }
            }
        }
    }
}

extension View {
    /// Long-press menu matching the web's series card menu.
    func khSeriesCardMenu(dir: String, openFrom: String = "library") -> some View {
        modifier(KHSeriesCardMenu(dir: dir, openFrom: openFrom))
    }

    /// Long-press menu matching the web's book card menu.
    func khBookCardMenu(path: String, openFrom: String = "library") -> some View {
        modifier(KHBookCardMenu(path: path, openFrom: openFrom))
    }
}

// MARK: - Home New Series row

/// The web homepage's New Series row: 280pt cards, 12pt apart,
/// snapping to the start of each card, 16pt from the left.
private struct KHNewSeriesScroller<Content: View>: View {
    @ObservedObject private var router = AppRouter.shared
    @State private var trailingInset: CGFloat = 0
    @ViewBuilder var content: Content

    private var rail: CGFloat {
        let reading = router.systemBarReading
        let strip = reading?.side == .trailing ? (reading?.occupiedStrip ?? 0) : 0
        return max(strip, trailingInset)
    }

    var body: some View {
        let inset = CGFloat(KHNewSeriesLayout.inset)
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: CGFloat(KHNewSeriesLayout.spacing)) {
                content
            }
            .scrollTargetLayout()
        }
        .contentMargins(.leading, inset, for: .scrollContent)
        .contentMargins(.trailing, inset + rail, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { trailingInset = proxy.safeAreaInsets.trailing }
                    .onChange(of: proxy.safeAreaInsets.trailing) { _, value in
                        if value > 0 { trailingInset = value }
                    }
            }
        }
        .ignoresSafeArea(.container, edges: .trailing)
    }
}

/// The row can extend to the right edge of a closed Duo, but card
/// text stops before the right rail.
private struct KHNewSeriesTextClearance: ViewModifier {
    var enabled: Bool = true
    @ObservedObject private var router = AppRouter.shared

    func body(content: Content) -> some View {
        let reading = router.systemBarReading
        let strip = enabled && reading?.side == .trailing ? (reading?.occupiedStrip ?? 0) : 0
        if strip > 0 {
            content.mask {
                GeometryReader { proxy in
                    let frame = proxy.frame(in: .global)
                    let width = KHNewSeriesLayout.visibleTextWidth(
                        textMinX: Double(frame.minX),
                        textWidth: Double(proxy.size.width),
                        windowWidth: khActiveWindowWidth(),
                        rail: Double(strip))
                    Rectangle()
                        .frame(width: CGFloat(width), height: proxy.size.height)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            content
        }
    }
}

struct KHDropSheetInfo: Identifiable {
    var id: Int { issue.id }
    var issue: KHDropIssue
    var fri: String
    var owned: Bool
}

/// Bell and plus under an upcoming Coming Soon cover, matching the web's .ub bar.
private struct KHDropFollowBar: View {
    let issue: KHDropIssue
    let fri: String
    @ObservedObject private var store = NativeSearchStore.shared

    private var follow: KHPrefFollow {
        KHPrefFollow(id: String(issue.id), t: khFixCase(issue.t),
                     y: issue.y.map { String($0) } ?? "",
                     no: issue.no, fri: fri, img: issue.img)
    }
    private var followed: Bool {
        store.follows.contains { $0.id == follow.id }
    }
    private var savedUp: Bool {
        store.savedList.contains("up:\(issue.id)")
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                var next = store.follows
                if followed {
                    next.removeAll { $0.id == follow.id }
                } else {
                    next.append(follow)
                }
                Task { await store.setFollows(next) }
            } label: {
                KHFAIcon(def: KHActionIcon.follow.glyph, height: 22)
                    .foregroundStyle(followed ? Color.yellow : Color.white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(followed ? "Unfollow \(issue.t)" : "Follow \(issue.t)")
            Rectangle()
                .fill(Color.white.opacity(0.18))
                .frame(width: 1, height: 20)
            Button {
                store.toggleSavedUp(id: issue.id, t: follow.t, no: follow.no,
                                    fri: follow.fri, img: follow.img)
            } label: {
                KHFAIcon(def: KHActionIcon.add.glyph, height: 22)
                    .foregroundStyle(savedUp ? Color.yellow : Color.white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(savedUp ? "Remove \(issue.t) from My List" : "Add \(issue.t) to My List")
        }
        .frame(width: 108)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

private extension ToolbarContent {
    @ToolbarContentBuilder
    func khDropHideToolbarGlass() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

private struct KHDropAboutCloseButton: View {
    let action: () -> Void
    @ObservedObject private var router = AppRouter.shared
    @State private var clearance: CGFloat = 0

    var body: some View {
        Button(action: action) {
            KHFAIcon(def: KHActionIcon.cancel.glyph, height: 17)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { update(proxy.frame(in: .global)) }
                    .onChange(of: proxy.frame(in: .global)) { _, frame in update(frame) }
            }
        }
        .padding(.trailing, clearance)
    }

    // Keep the close button inside the sheet's safe area and clear of the
    // closed Duo rail, which may extend farther than the system safe area.
    private func update(_ frame: CGRect) {
        guard frame.width > 0, let window = KHSearchNavigation.currentWindow() else { return }
        var limit = window.bounds.maxX - window.safeAreaInsets.right
        if let reading = router.systemBarReading, reading.form == .sidebar, reading.side == .trailing {
            limit = min(limit, window.bounds.maxX - reading.occupiedStrip)
        }
        let next = max(0, frame.maxX + clearance - limit)
        if abs(next - clearance) > 0.5 { clearance = next }
    }
}

#if DEBUG && targetEnvironment(simulator)
struct KHDropCloseScreenshotModifier: ViewModifier {
    @State private var info: KHDropSheetInfo?

    func body(content: Content) -> some View {
        content
            .sheet(item: $info) { value in
                KHDropAboutSheet(info: value).preferredColorScheme(.dark)
            }
            .onAppear {
                let args = ProcessInfo.processInfo.arguments
                guard args.contains("-ComicsDropCloseScreenshot") else { return }
                let long = args.contains("-ComicsDropCloseLongTitle")
                let issue = KHDropIssue(
                    id: 205,
                    t: long ? "Spider-Man '94 Annual with a Very Long Comic Title for Layout Testing" : "Spider-Man '94 Annual",
                    y: 2026, no: "#1", print: "2026-12-09", avail: "2027-01-08",
                    img: "https://dcp-ops-phinf.pstatic.net/20261125/1435/17a83cc0-d38f-412f-9762-eacd4a41f0fc.jpg?type=f540_810_webp",
                    readable: false, available: nil, inLibrary: false, hasPathKey: false, pathEmpty: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    info = KHDropSheetInfo(issue: issue, fri: "2027-01-08", owned: false)
                }
            }
    }
}
#endif

/// The web's drop about sheet for a release that is not in the library.
private struct KHDropAboutSheet: View {
    let info: KHDropSheetInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    KHRemoteImage(urlString: info.issue.img)
                        .frame(width: 92, height: 138)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(info.issue.t + " " + info.issue.no)
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                        Text("Marvel" + (info.issue.y.map { " · \($0)" } ?? ""))
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.7))
                        Text("Not readable yet — it is not in your library.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    sheetRow("Series", info.issue.t + (info.issue.y.map { " (\($0))" } ?? ""))
                    sheetRow("Issue", info.issue.no)
                    sheetRow("Publisher", "Marvel")
                    if !info.issue.print.isEmpty {
                        sheetRow("Print Date", khFmtFri(info.issue.print))
                    }
                    if !info.fri.isEmpty {
                        sheetRow("Available", khFmtFri(info.fri))
                    }
                    sheetRow("Status", "Not in your library yet")
                }
                Spacer()
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(red: 11/255, green: 11/255, blue: 15/255))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    KHDropAboutCloseButton { dismiss() }
                }
                .khDropHideToolbarGlass()
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sheetRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.62))
                .frame(width: 96, alignment: .leading)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.white)
        }
    }
}
