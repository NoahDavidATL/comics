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
// Not ported in v1 (still web-only, noted in the phase report):
// the Saved row (its data is the web layer's localStorage), the
// Frank Miller tribute + New Series Trio pin block, Milestones,
// seasonal/villain/star-tier rows, connecting-variant rows, and
// the Marvel drops rows.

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
}

struct NativeHomeView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var snapshot: KHHomeSnapshot? = nil
    @State private var snapshotGeneration = -1

    var body: some View {
        Group {
            if let snapshot {
                content(snapshot)
            } else if store.loadFailed {
                errorView
            } else {
                loadingView
            }
        }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .onAppear { rebuildIfNeeded() }
        .onChange(of: store.generation) { _, _ in rebuildIfNeeded() }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            Text("Comics")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
            ProgressView()
                .tint(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private func content(_ snap: KHHomeSnapshot) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                Text(snap.edition.label)
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                if let hero = snap.hero {
                    HeroCardView(pitch: hero, snapshot: snap)
                        .padding(.horizontal, 12)
                }

                if !snap.continueItems.isEmpty {
                    continueRow(snap)
                }

                if !snap.downloads.isEmpty {
                    downloadsRow(snap)
                }

                if !snap.newSeries.isEmpty {
                    pitchRow(title: "New Series", subtitle: "Just landed in your library",
                             pitches: snap.newSeries, snapshot: snap)
                }

                ForEach(Array(snap.rows.enumerated()), id: \.offset) { idx, row in
                    seriesRow(row, snapshot: snap)
                    if idx == 0, !snap.three.isEmpty {
                        threeRow(snap)
                    }
                }
                if snap.rows.isEmpty, !snap.three.isEmpty {
                    threeRow(snap)
                }

                if let hero2 = snap.hero2 {
                    HeroCardView(pitch: hero2, snapshot: snap)
                        .padding(.horizontal, 12)
                }
            }
            .padding(.bottom, 32)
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
                                KHRemoteImage(urlString: entry.coverUrl)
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
                }
                .accessibilityLabel("Reroll These Picks")
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(snap.three, id: \.id) { p in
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
                Text(row.title)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                if !row.subtitle.isEmpty {
                    Text(row.subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(row.cards, id: \.seriesDir) { card in
                        SeriesCardView(card: card)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: Snapshot building

    private func rebuildIfNeeded() {
        guard store.coreLoaded, snapshotGeneration != store.generation else { return }
        snapshotGeneration = store.generation
        snapshot = buildSnapshot()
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
        let composer = KHHomeComposer(
            series: liteSeries, byDir: byDir, reads: store.readsBooks, pitches: pitches,
            chars: store.kdChars.map { (name: $0.name, rx: $0.rx) },
            creators: store.kdCreators,
            eventsNamed: store.kdEvents.map { (name: $0.name, rx: $0.rx) },
            ratings: engine, edition: edition, heroDir: hero?.dir, nameByRegex: nbr)
        var rows = composer.rotatingRows()
        if let because = composer.becauseRow(), rows.count < KHHomeComposer.homeCap {
            rows.insert(because, at: min(2, rows.count))
        }

        let downloads = OfflineComicStore.shared.entries().sorted { $0.savedAt > $1.savedAt }
        return KHHomeSnapshot(
            edition: edition, hero: hero, hero2: hero2, three: three, threeN: threeN,
            continueItems: KHContinue.items(recent: store.lastItems, last: store.lastSingle),
            rows: rows, newSeries: newAct, downloads: downloads, byDir: byDir,
            eventNames: Set(store.kdEvents.map { $0.name.lowercased() }))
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
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white.opacity(0.25))
                            Rectangle().fill(Color.white)
                                .frame(width: geo.size.width * CGFloat(item.pct) / 100)
                        }
                    }
                    .frame(height: 3)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 5)
                }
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
    }
}

struct HeroCardView: View {
    let pitch: KHPitch
    let snapshot: KHHomeSnapshot
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    private var isCustom: Bool { khHeroCustomIds.contains(pitch.id) }

    private var artURL: String? {
        if isCustom {
            return khSiteOrigin + "/api/hero?id=" + pitch.id + "&k=art"
        }
        guard let s = snapshot.byDir[pitch.dir] else { return nil }
        let row = store.byDir[s.d]
        return row.map { store.heroCoverURL($0) } ?? store.cardCoverURL(k: s.k, v: s.v)
    }

    private var logoURL: String? {
        isCustom ? khSiteOrigin + "/api/hero?id=" + pitch.id + "&k=logo" : nil
    }

    private var tag: String {
        let s = snapshot.byDir[pitch.dir]
        var n = (s?.n ?? pitch.name).lowercased()
        if let range = n.range(of: #"\(\d{4}[^)]*\)\s*$"#, options: .regularExpression) {
            n = String(n[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        if pitch.kicker.range(of: #"\bevent\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            || snapshot.eventNames.contains(n) {
            return "EVENT"
        }
        if pitch.oneShot { return "SERIES" }
        if (s?.c ?? 0) > 1 { return "SERIES" }
        let file = ((s?.f ?? pitch.path) as NSString).lastPathComponent
        return file.range(of: #"#\s*\d"#, options: .regularExpression) != nil ? "ISSUE" : "BOOK"
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            KHRemoteImage(urlString: artURL)
                .frame(maxWidth: .infinity)
                .frame(height: 470)
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.88)],
                           startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(tag)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.2), in: Capsule())
                    if !pitch.kicker.isEmpty {
                        Text(pitch.kicker)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                if let logoURL {
                    KHRemoteImage(urlString: logoURL)
                        .frame(height: 64)
                        .frame(maxWidth: 280, alignment: .leading)
                } else {
                    Text(pitch.name)
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                if !pitch.head.isEmpty {
                    Text(pitch.head)
                        .font(.headline)
                        .foregroundStyle(.white)
                }
                if !pitch.hook.isEmpty {
                    Text(pitch.hook)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(3)
                }
                if !pitch.cr.isEmpty {
                    Text(pitch.cr)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(2)
                }
                HStack(spacing: 10) {
                    Button {
                        router.openFromNativeHome(["kind": "issue", "path": pitch.path]) { _ in }
                    } label: {
                        Text(pitch.cta.isEmpty ? "Start Reading" : pitch.cta)
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .foregroundStyle(.black)
                    let meta = [pitch.years, pitch.n > 0 ? "\(pitch.n) parts" : ""]
                        .filter { !$0.isEmpty }.joined(separator: " · ")
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
            .padding(16)
        }
        .frame(height: 470)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture {
            if pitch.ev, let evid = pitch.evid {
                router.openFromNativeHome(["kind": "event", "id": evid]) { _ in }
            } else {
                router.openFromNativeHome(["kind": "series", "dir": pitch.dir]) { _ in }
            }
        }
    }
}
