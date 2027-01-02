import SwiftUI

// MARK: - Curated reading orders (web openCuratedSheet)
//
// The web opens a curated reading order (X-Men, Spider-Man, Batman,
// Superman, Fantastic Four, Thanos) whenever a reading-order group
// with that name is opened. Natively those groups opened the old
// automatic order page ("Events & Eras"). NativeCuratedOrderView is
// the web's curated sheet: title, "N Issues · Curated Reading
// Order", intro, Start Here button, Include Side Stories, the runs
// Cover Flow, and the numbered chapters with steps.

final class KHCuratedDirectoryIndex {
    private let keys: [String]
    private var index: [String: [String]]? = nil
    init(_ keys: [String]) { self.keys = keys }
    func files(_ dir: String) -> [String] {
        if index == nil {
            var map: [String: [String]] = [:]
            for k in keys {
                var rest = k.startIndex
                while let slash = k[rest...].firstIndex(of: "/") {
                    map[String(k[..<slash]), default: []].append(k)
                    rest = k.index(after: slash)
                    if rest == k.endIndex { break }
                }
            }
            for d in Array(map.keys) { map[d]?.sort() }
            index = map
        }
        return index?[dir] ?? []
    }
}

final class KHCuratedTileCache {
    static let shared = KHCuratedTileCache()
    private var entries: [String: (key: String, paths: [String])] = [:]
    func paths(hero: String, store: NativeSearchStore) -> [String] {
        let key = "\(store.generation)|\(store.secondaryLoaded)|\(store.iss?.count ?? -1)|\(store.orders.count)"
        if let e = entries[hero], e.key == key { return e.paths }
        let paths = khResolveCurated(hero, incSide: true, store: store).items.map { $0.path }
        entries[hero] = (key, paths)
        return paths
    }
}

/// Resolve a curated order against the owned library, exactly as
/// NativeCharView.resolveCo does.
func khResolveCurated(_ hero: String, incSide: Bool, store: NativeSearchStore)
    -> (chs: [KHCoChapter], items: [KHCoRow]) {
    guard let def = store.curatedDef(for: hero), let iss = store.iss else { return ([], []) }
    let eng = KHSearchEngine(store: store)
    let lites = store.series.filter { !$0.dup }.map { khExploreLite($0, store: store) }
    let directories = KHCuratedDirectoryIndex(Array(iss.keys))
    return khCoResolve(def, xo: store.r9XO, incSide: incSide,
        owned: { iss[$0] != nil },
        dirFiles: { dir in directories.files(dir) },
        ordPaths: { ordName in
            guard let g = store.orders.first(where: { $0.n == ordName }) else { return [] }
            return eng.ordOwned(g).map { khFullPath($0) }
        },
        rxDirs: { pattern in
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
            return lites.filter { lite in
                if lite.m { return false }
                let rel = lite.d.hasPrefix(khComicsRoot) ? String(lite.d.dropFirst(khComicsRoot.count)) : lite.d
                return re.firstMatch(in: rel, range: NSRange(rel.startIndex..., in: rel)) != nil
            }.map { lite in
                lite.d.hasPrefix(khComicsRoot) ? String(lite.d.dropFirst(khComicsRoot.count)) : lite.d
            }
        },
        isDone: { store.readsDone.contains($0) })
}

/// The web's coCta for the curated sheet.
func khCuratedSheetCta(_ def: KHCuratedDef?, items: [KHCoRow], store: NativeSearchStore)
    -> (path: String, label: String)? {
    guard !items.isEmpty else { return nil }
    func started(_ p: String) -> Bool {
        return store.readsBooks[p] != nil || store.readsDone.contains(p)
    }
    let any = items.contains { started($0.path) }
    let next = items.first { !store.readsDone.contains($0.path) }
    if !any, let start = def?.start, !start.isEmpty {
        let p = khFullPath(start)
        let rel = start.hasPrefix(khComicsRoot) ? String(start.dropFirst(khComicsRoot.count)) : start
        if store.iss?[rel] != nil || store.iss?[start] != nil {
            return (p, def?.startLabel ?? ("Start Here: " + khBookName(p)))
        }
    }
    if !any { return (items[0].path, "Start Reading: " + khBookName(items[0].path)) }
    if let next { return (next.path, "Continue: " + khBookName(next.path)) }
    return (items[0].path, "Read Again: " + khBookName(items[0].path))
}

struct NativeCuratedOrderView: View {
    let hero: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var sideStories = false
    @State private var collapsed: Set<String> = []
    @State private var shownInChapter: [String: Int] = [:]
    @State private var scrollTarget: String? = nil
    @State private var base: (chs: [KHCoChapter], items: [KHCoRow])? = nil
    @State private var side: (chs: [KHCoChapter], items: [KHCoRow])? = nil

    private var res: (chs: [KHCoChapter], items: [KHCoRow]) {
        (sideStories ? side : base) ?? ([], [])
    }

    private var intro: String? {
        if let h = store.notesCh[hero]?.h, !h.isEmpty { return h }
        return store.charIntros[hero]
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(hero).font(.title2.bold()).foregroundStyle(.white)
                    if base == nil {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white).controlSize(.small)
                            Text("Loading reading order…").font(.caption).foregroundStyle(.white.opacity(0.6))
                        }
                    } else {
                        Text(khIssueCountLabel(res.items.count) + " \u{00B7} Curated Reading Order")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.65))
                            .accessibilityIdentifier("curated-order-count")
                        if let intro {
                            Text(intro).font(.body).foregroundStyle(.white.opacity(0.85))
                        }
                        ctaButton
                        sideToggle
                        runsFlow
                        Text("Reading Order").font(.title3.bold()).foregroundStyle(.white)
                            .padding(.top, 4)
                        ForEach(Array(res.chs.enumerated()), id: \.element.id) { ci, ch in
                            KHCuratedChapterView(ch: ch, index: ci,
                                                 collapsed: $collapsed,
                                                 shownInChapter: $shownInChapter) { p in openBook(p) }
                        }
                        if let src = store.curatedDef(for: hero)?.src {
                            Text(src).font(.caption).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: scrollTarget) { _, t in
                guard let t else { return }
                withAnimation { proxy.scrollTo(t, anchor: .top) }
                scrollTarget = nil
            }
        }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(hero)|\(store.generation)|\(store.secondaryLoaded)|\(store.readsDone.count)") {
            guard store.iss != nil, store.curatedDef(for: hero) != nil else { return }
            base = khResolveCurated(hero, incSide: false, store: store)
            side = khResolveCurated(hero, incSide: true, store: store)
        }
    }

    @ViewBuilder private var ctaButton: some View {
        if let cta = khCuratedSheetCta(store.curatedDef(for: hero), items: res.items, store: store) {
            Button { openBook(cta.path) } label: {
                Text(cta.label)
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
            .accessibilityIdentifier("curated-order-cta")
        }
    }

    private var sideToggle: some View {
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
        .accessibilityAddTraits(sideStories ? [.isSelected] : [])
    }

    private var runsFlow: some View {
        let chs = res.chs
        let items = chs.map { ch in
            KHCharCoverFlowItem(id: ch.id, title: ch.t, years: ch.y, total: ch.items.count,
                                coverURL: ch.cover.flatMap { store.coverCardURL(path: $0) ?? store.coverURL(path: $0) })
        }
        let start = chs.firstIndex { !$0.done } ?? 0
        return Group {
            if !items.isEmpty {
                KHRunsCoverFlow(items: items, startIndex: start) { item in
                    collapsed.remove(item.id)
                    scrollTarget = item.id
                }
            }
        }
    }

    private func openBook(_ p: String) {
        let paths = ((side?.items ?? res.items)).map { $0.path }
        if paths.isEmpty {
            khOpenIssue(p, router: router) {}
        } else {
            khOpenIssueFromOrder(p, groupName: hero, paths: paths, router: router)
        }
    }
}

/// One numbered curated chapter, the web's li.tch: expanded by
/// default, collapsed by tapping the number, eyebrow or title.
struct KHCuratedChapterView: View {
    let ch: KHCoChapter
    let index: Int
    @Binding var collapsed: Set<String>
    @Binding var shownInChapter: [String: Int]
    let openBook: (String) -> Void
    @ObservedObject private var store = NativeSearchStore.shared

    var body: some View {
        let open = !collapsed.contains(ch.id)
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
                if open { collapsed.insert(ch.id) } else { collapsed.remove(ch.id) }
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
                            rowView(row)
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

    private func rowView(_ row: KHCoRow) -> some View {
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
}
