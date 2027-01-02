import SwiftUI
import UIKit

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
    /// Item D/E state: whether the reader has picked a section
    /// themselves this visit (the stored order's first slot
    /// lands the Library only until then), the working order
    /// the pill row renders (the store's order, or a live drag
    /// permutation), and the info sheet.
    @State private var userTouchedTab = false
    @State private var dragOrder: [KHLibraryTab]? = nil
    @State private var adminReloadID = UUID()

    /// The server section key for each tab (prefs.libOrder).
    static func key(of tab: KHLibraryTab) -> String {
        switch tab {
        case .az: return "az"
        case .publishers: return "pub"
        case .myList: return "saved"
        case .following: return "following"
        case .downloads: return "downloads"
        }
    }
    static func tab(forKey key: String) -> KHLibraryTab? {
        KHLibraryTab.allCases.first { Self.key(of: $0) == key }
    }

    /// The order in force: a guest (reads settled, not signed
    /// in) always gets the default order (Item E gate); a
    /// signed-in reader gets their saved order. Until reads
    /// settle, the locally mirrored order stands.
    private var effectiveOrder: [KHLibraryTab] {
        if store.readsSettled && !store.signedIn {
            return KHLibraryTab.allCases
        }
        return khLibOrderSanitized(store.libOrder).compactMap { Self.tab(forKey: $0) }
    }

    /// The web builds the tab strip conditionally: My List
    /// appears only when the saved list is non-empty. The
    /// strip's order is the effective order (or the live drag
    /// permutation while a drag is in flight).
    private var tabs: [KHLibraryTab] {
        (dragOrder ?? effectiveOrder).filter { $0 != .myList || !store.savedList.isEmpty }
    }

    /// Guests cannot reorder: the order is account-saved
    /// (Item E). Until reads settle we don't know, so the
    /// gate follows signedIn once settled; before that the
    /// drag is allowed only when a saved order exists locally
    /// AND reads haven't proven a guest — the commit itself
    /// 403s for a guest and rolls back, but the info modal is
    /// the specified guest surface, so a settled guest's hold
    /// opens it instead (handled in the pill row).
    private var canReorder: Bool { store.signedIn }

    /// Total comics in the library (sum of every series' issue count).
    private var totalIssues: Int { store.series.reduce(0) { $0 + $1.c } }

    private func applyLanding() {
        guard !userTouchedTab else { return }
        let visible = tabs.map { Self.key(of: $0) }
        if let key = khLibLandingKey(order: effectiveOrder.map { Self.key(of: $0) },
                                     visible: visible),
           let t = Self.tab(forKey: key), t != tab {
            tab = t
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Item D: the web's Library pill row (.seg) — a
            // horizontally scrolling row of capsule pills,
            // selected pill filled, nothing ever truncates
            // (the full-width segmented control cut off
            // "Downloads" on Noah's Duo). A 0.5s hold arms a
            // drag-to-reorder for signed-in readers; a guest's
            // hold opens the info sheet instead (Item E).
            KHLibraryPillRow(
                tabs: tabs,
                selection: $tab,
                canReorder: canReorder,
                onPick: { userTouchedTab = true },
                onReorder: { newTabs in
                    dragOrder = newTabs
                },
                onCommit: { newTabs in
                    dragOrder = nil
                    userTouchedTab = true
                    Task { await store.setLibOrder(newTabs.map { Self.key(of: $0) }) }
                },
                onCancelDrag: { dragOrder = nil })

            // Guest bar (Noah, Dec 30 2026): under the tab pills,
            // a full-width dark grey rounded bar — "Viewing as Guest"
            // on the left, "Sign in with Kody" on the right. Hidden
            // once signed in. The comic count moved to the title row.
            if store.readsSettled && !store.signedIn {
                HStack(spacing: 10) {
                    Text("Viewing as Guest")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer(minLength: 8)
                    Button {
                        router.openKodySignIn()
                    } label: {
                        Text("Sign in with Kody")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sign in with Kody")
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.top, 13)
                .padding(.bottom, 12)
            }

            Group {
                switch tab {
                case .az: LibraryAZView()
                case .publishers: LibraryPublishersView()
                case .myList: LibraryMyListView()
                case .following: LibraryFollowingView()
                case .downloads: LibraryDownloadsView()
                }
            }
            .id(adminReloadID)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            // The web Library's version footer (the audit
            // flagged it missing): native shows its own
            // app version + build — the same "which build am
            // I running" job the web footer does.
        }
        .onChange(of: store.savedList) { _, next in
            if next.isEmpty && tab == .myList { tab = .az }
        }
        .onReceive(NotificationCenter.default.publisher(for: .khAdminReloaded)) { _ in
            adminReloadID = UUID()
        }
        .onChange(of: store.libOrder) { _, _ in applyLanding() }
        .onChange(of: store.signedIn) { _, _ in applyLanding() }
        .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.inline)
        .khCompactScreenHeader()
        // Comic count at the top right, vertically centered with
        // the "Library" title (Noah, Dec 30 2026). Light grey,
        // dashed underline, tap offers "Go to Classic Library"
        // (the web version). Replaces the info button.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if totalIssues > 0 {
                    Menu {
                        Button {
                            router.openClassicLibrary()
                        } label: {
                            KHMenuLabel("Go to Classic Library", .read)
                        }
                    } label: {
                        Text("\(totalIssues.formatted()) Comics")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                            .overlay(alignment: .bottom) {
                                KHDashedUnderline()
                                    .stroke(Color.white.opacity(0.55),
                                            style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1.2, 3.2]))
                                    .frame(height: 1)
                                    .offset(y: 3)
                            }
                    }
                    .accessibilityLabel("\(totalIssues.formatted()) Comics")
                    .accessibilityHint("Go to Classic Library")
                }
            }
            .khHideToolbarGlass()
        }
        // The Home Screen Downloads Quick Action lands here.
        .onChange(of: router.downloadsShortcutToken) { _, _ in
            userTouchedTab = true
            tab = .downloads
        }
        .onAppear {
            if router.downloadsShortcutToken > 0 {
                userTouchedTab = true
                tab = .downloads
            } else {
                applyLanding()
            }
        }
    }
}



private extension ToolbarContent {
    /// iOS 26 draws a glass capsule behind toolbar items. The comic
    /// count should read as plain light-grey text, as in the mockup.
    @ToolbarContentBuilder
    func khHideToolbarGlass() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

/// Dashed underline under the Library comic count, signalling it is tappable.
private struct KHDashedUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// Item D's pill row: web .seg dimensions (38pt pills, 14pt
/// horizontal padding, 6pt gaps, selected = white fill/black
/// text, idle = transparent with a hairline border), in a
/// horizontal ScrollView so no label ever truncates. The
/// visual pill is 38pt; 3pt of clear padding above and below
/// keeps the hit height at 44pt. Reorder: a 0.5s long-press
/// arms a drag (the pill lifts — scale + shadow — and the row
/// stops scrolling so the two gestures never fight); moving
/// horizontally permutes the working order live by pill
/// midpoints; release commits through the store's prefs
/// write. A normal swipe scrolls, untouched.
struct KHLibraryPillRow: View {
    let tabs: [KHLibraryTab]
    @Binding var selection: KHLibraryTab
    let canReorder: Bool
    let onPick: () -> Void
    let onReorder: ([KHLibraryTab]) -> Void
    let onCommit: ([KHLibraryTab]) -> Void
    let onCancelDrag: () -> Void

    @State private var dragging: KHLibraryTab? = nil
    @State private var dragX: CGFloat = 0
    @State private var frames: [KHLibraryTab: CGRect] = [:]

    private struct FrameKey: PreferenceKey {
        static var defaultValue: [KHLibraryTab: CGRect] = [:]
        static func reduce(value: inout [KHLibraryTab: CGRect],
                           nextValue: () -> [KHLibraryTab: CGRect]) {
            value.merge(nextValue()) { _, new in new }
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tabs, id: \.self) { t in
                    pill(t)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
        }
        .scrollDisabled(dragging != nil)
        .coordinateSpace(name: "libPills")
        .onPreferenceChange(FrameKey.self) { frames = $0 }
        .frame(height: 44)
    }

    private func pill(_ t: KHLibraryTab) -> some View {
        let isDrag = dragging == t
        return Text(t.rawValue)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(selection == t ? Color.black : Color.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .background(selection == t ? Color.white : Color.clear, in: Capsule())
            .overlay {
                if selection != t {
                    Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                }
            }
            .scaleEffect(isDrag ? 1.07 : 1)
            .shadow(color: .black.opacity(isDrag ? 0.55 : 0), radius: 8, x: 0, y: 3)
            .zIndex(isDrag ? 2 : 1)
            .background(
                GeometryReader { g in
                    Color.clear.preference(key: FrameKey.self,
                                           value: [t: g.frame(in: .named("libPills"))])
                })
            .onTapGesture {
                if dragging == nil {
                    onPick()
                    selection = t
                }
            }
            .gesture(dragGesture(for: t))
            .accessibilityAddTraits(selection == t ? [.isSelected] : [])
    }

    /// Long-press (0.5s) sequenced into a horizontal drag.
    /// SwiftUI delivers the long-press first; only then do
    /// drag movements reach us, which is what keeps a plain
    /// swipe scrolling the row instead of reordering it.
    private func dragGesture(for t: KHLibraryTab) -> some Gesture {
        LongPressGesture(minimumDuration: 0.5)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("libPills")))
            .onEnded { _ in
                if dragging == t {
                    dragging = nil
                    onCommit(tabs)
                }
            }
            .onChanged { value in
                guard canReorder else { return }
                switch value {
                case .first(true):
                    if dragging == nil {
                        dragging = t
                        dragX = frames[t]?.midX ?? 0
                    }
                case .second(true, let drag):
                    guard dragging == t, let drag else { return }
                    dragX = drag.location.x
                    reorder(toMidX: dragX, moving: t)
                default:
                    break
                }
            }
    }

    /// Live permutation: when the dragged pill's center
    /// crosses a sibling's midpoint, swap them in the
    /// working order (the parent re-renders from it).
    private func reorder(toMidX x: CGFloat, moving t: KHLibraryTab) {
        guard let from = tabs.firstIndex(of: t) else { return }
        var target = from
        for (i, sib) in tabs.enumerated() where sib != t {
            guard let f = frames[sib] else { continue }
            if x > f.midX && i > from { target = max(target, i) }
            if x < f.midX && i < from { target = min(target, i) }
        }
        if target != from {
            var next = tabs
            next.remove(at: from)
            next.insert(t, at: target)
            onReorder(next)
        }
    }
}

/// The List / Cover view-mode toggle. Build 44 shipped a
/// segmented List/Cover Picker; Item C (Noah's pick, Dec 30)
/// replaces it with ONE icon button showing the view you'll
/// switch TO: Cover view shows fa-list-ul (tap for List),
/// List view shows fa-grip (tap for Cover). Same persisted
/// @AppStorage key in every series listing, so the choice
/// sticks across launches and across sections; Cover stays
/// the default. The glyph is ~18pt inside a 44pt target.
/// Placement (Noah's correction, Dec 30 12:52): never its
/// own row — it sits at the RIGHT end of the surface's top
/// filter/control row (in A–Z, the same row as the
/// All/Books/Issues bar, which takes ~55% of the width).
struct KHLibraryModeToggle: View {
    @Binding var modeRaw: String

    private var mode: KHLibraryViewMode {
        KHLibraryViewMode(rawValue: modeRaw) ?? .cover
    }

    var body: some View {
        Button {
            modeRaw = (mode == .cover ? KHLibraryViewMode.list
                       : KHLibraryViewMode.cover).rawValue
        } label: {
            // A BARE icon (Noah, Dec 30 12:55): no pill, no
            // background fill, no border — just the glyph in
            // the standard foreground color on the screen's
            // black background. The glyph is ~18pt (aligned
            // with the All/Books/Issues bar beside it); the
            // label's clear 56x48 frame is the invisible tap
            // area (>= 44pt) and does not change the row's
            // layout (the bar's own row height is 50 with its
            // padding).
            KHFAIcon(def: mode == .cover ? KHFA.listUl : KHFA.grip, height: 18)
                .frame(width: 56, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel(mode == .cover ? "Switch to List View" : "Switch to Cover View")
    }
}

/// Item B: the web's compact option bar (.fmtf / .kindf in
/// home.css) — an inline pill container (3pt padding, 4pt
/// gaps, white 8% background) hugging its labels, NOT a
/// full-width segmented control. Buttons are 36pt tall
/// (web min-height) and at least 64pt wide (web min-width)
/// at 13pt semibold; the row adds 4pt of clear padding above
/// and below so the hit area reaches 44pt. Selected: white
/// 18% fill, white text; unselected: #d1d1d6 on clear.
struct KHCompactOptionBar<Option: Hashable>: View {
    let options: [(value: Option, label: String)]
    @Binding var selection: Option

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.value) { opt in
                Button {
                    selection = opt.value
                } label: {
                    Text(opt.label)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .frame(minWidth: 64, minHeight: 36)
                        .padding(.horizontal, 8)
                        .background(selection == opt.value
                                    ? Color.white.opacity(0.18) : Color.clear,
                                    in: Capsule())
                        .foregroundStyle(selection == opt.value
                                         ? Color.white
                                         : Color(red: 209 / 255, green: 209 / 255, blue: 214 / 255))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == opt.value ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.08), in: Capsule())
        .padding(.vertical, 4)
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
struct KHLibraryCoverTile: View {
    let lite: KHSeriesLite
    /// Set by the A–Z grid so covers of any image shape stay inside
    /// their column with the normal gaps between them.
    var fixedCoverWidth: CGFloat? = nil
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        Button {
            if !router.presentNativeSeries(lite.d) {
                router.openFromNativeLibrary(["kind": "series", "dir": lite.d]) { _ in }
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                if let w = fixedCoverWidth {
                    KHRemoteImage(urlString: store.cardCoverURL(k: lite.k, v: lite.v))
                        .frame(width: w, height: w * 1.5)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    KHRemoteImage(urlString: store.cardCoverURL(k: lite.k, v: lite.v))
                        .aspectRatio(2.0 / 3.0, contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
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
        .khSeriesCardMenu(dir: lite.d, openFrom: "library")
        .accessibilityIdentifier("kh-menu-card")
    }
}

/// A cover grid over A–Z sections: same section data as the
/// indexed list, covers side by side. Three covers per row on
/// a closed Duo / narrow width, more when the grid is wider
/// (unfolded Duo). The right-edge # A–Z rail jumps the grid
/// to a letter on tap and follows the finger while dragging.
///
/// Backed by UICollectionView: SwiftUI's ScrollViewReader
/// cannot scroll to a LazyVStack section that has not been
/// realised yet, which is why tapping a distant letter did
/// nothing. UICollectionView can scroll to any section.
struct KHLibraryCoverGrid: UIViewRepresentable {
    let sections: [KHAZSection]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> KHLibraryAZGridContainer {
        let view = KHLibraryAZGridContainer()
        context.coordinator.attach(view)
        view.apply(sections: sections)
        return view
    }

    func updateUIView(_ view: KHLibraryAZGridContainer, context: Context) {
        view.apply(sections: sections)
    }

    final class Coordinator {
        func attach(_ view: KHLibraryAZGridContainer) {}
    }
}

/// Column count for the A–Z cover grid. Narrow (closed Duo,
/// phones): 3. Wider containers add columns, never fewer than 3.
func khLibraryAZColumnCount(width: CGFloat) -> Int {
    if width < 560 { return 3 }
    let spacing: CGFloat = 12
    let minCover: CGFloat = 118
    let usable = max(0, width - 32 - 22)
    let n = Int((usable + spacing) / (minCover + spacing))
    return max(4, n)
}

private func khLibraryAZCoverWidth(_ width: CGFloat) -> CGFloat {
    let cols = CGFloat(khLibraryAZColumnCount(width: width))
    let available = width - 16 - 28 - (cols - 1) * 12
    return max(1, floor(available / cols))
}


/// A–Z list and grid sit below the Library filters. Their top must not
/// repeat the window/navigation safe area. Automatic adjustment remains
/// in charge of the bottom and the side rail.
private func khRemoveLibraryTopInset(_ scroll: UIScrollView) {
    let inheritedTop = scroll.adjustedContentInset.top - scroll.contentInset.top
    let target = -max(0, inheritedTop)
    guard abs(scroll.contentInset.top - target) > 0.25 else { return }
    let oldTop = scroll.adjustedContentInset.top
    let offset = scroll.contentOffset
    let wasAtTop = offset.y <= -oldTop + 1 && !scroll.isTracking
    scroll.contentInset.top = target
    scroll.verticalScrollIndicatorInsets.top = target
    let newTop = scroll.adjustedContentInset.top
    if wasAtTop {
        scroll.contentOffset = CGPoint(x: offset.x, y: -newTop)
    }
}

private final class KHLibraryCollectionView: UICollectionView {
    override func layoutSubviews() {
        khRemoveLibraryTopInset(self)
        super.layoutSubviews()
        khRemoveLibraryTopInset(self)
    }
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        khRemoveLibraryTopInset(self)
        setNeedsLayout()
    }
}

private final class KHLibraryTableView: UITableView {
    override func layoutSubviews() {
        khRemoveLibraryTopInset(self)
        super.layoutSubviews()
        khRemoveLibraryTopInset(self)
    }
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        khRemoveLibraryTopInset(self)
        setNeedsLayout()
    }
}

private enum KHLibraryLetter {
    static func font(_ traits: UITraitCollection) -> UIFont {
        let base = UIFont.systemFont(ofSize: 16, weight: .semibold)
        return UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: base, compatibleWith: traits)
    }
    static func headerHeight(section: Int, traits: UITraitCollection) -> CGFloat {
        // The list cell adds 8 pt above its cover.
        (section == 0 ? 0 : 8) + ceil(font(traits).lineHeight) + 8
    }
}

/// Deterministic grid: every section and every row starts at the same
/// 16pt leading inset. Loaded cover images never change cell positions.
private final class KHLibraryAZLayout: UICollectionViewLayout {
    private var items: [[UICollectionViewLayoutAttributes]] = []
    private var headers: [UICollectionViewLayoutAttributes] = []
    private var contentSize: CGSize = .zero
    private var dirty = true
    private var cachedWidth: CGFloat = -1

    override func invalidateLayout() {
        dirty = true
        super.invalidateLayout()
    }

    override func invalidateLayout(with context: UICollectionViewLayoutInvalidationContext) {
        dirty = true
        super.invalidateLayout(with: context)
    }

    override func prepare() {
        super.prepare()
        guard let cv = collectionView else { return }
        let width = cv.bounds.width
        guard dirty || width != cachedWidth || items.count != cv.numberOfSections else { return }
        dirty = false
        cachedWidth = width

        let cols = khLibraryAZColumnCount(width: width)
        let w = khLibraryAZCoverWidth(width)
        let caption = UIFont.preferredFont(forTextStyle: .caption1, compatibleWith: cv.traitCollection)
        let count = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: cv.traitCollection)
        let height = ceil(w * 1.5 + 5 + caption.lineHeight * 2 + 5 + count.lineHeight + 4)

        items = []
        headers = []
        var y: CGFloat = 0
        let title = UIFont.preferredFont(forTextStyle: .title3, compatibleWith: cv.traitCollection)
        let letterHeight = ceil(title.lineHeight)
        for section in 0..<cv.numberOfSections {
            let kind = UICollectionView.elementKindSectionHeader
            let header = UICollectionViewLayoutAttributes(
                forSupplementaryViewOfKind: kind,
                with: IndexPath(item: 0, section: section))
            header.frame = CGRect(x: 0, y: y, width: width, height: letterHeight)
            headers.append(header)
            y += letterHeight + 16

            let n = cv.numberOfItems(inSection: section)
            var row: [UICollectionViewLayoutAttributes] = []
            row.reserveCapacity(n)
            for item in 0..<n {
                let col = item % cols
                let line = item / cols
                let attr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: item, section: section))
                attr.frame = CGRect(x: 16 + CGFloat(col) * (w + 12),
                                    y: y + CGFloat(line) * (height + 14),
                                    width: w, height: height)
                row.append(attr)
            }
            items.append(row)
            let lines = (n + cols - 1) / cols
            if lines > 0 {
                y += CGFloat(lines) * height + CGFloat(lines - 1) * 14
            }
            y += 18
        }
        contentSize = CGSize(width: width, height: y)
    }

    override var collectionViewContentSize: CGSize { contentSize }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.section < items.count, indexPath.item < items[indexPath.section].count else { return nil }
        return items[indexPath.section][indexPath.item]
    }

    override func layoutAttributesForSupplementaryView(ofKind elementKind: String, at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard elementKind == UICollectionView.elementKindSectionHeader,
              indexPath.section < headers.count else { return nil }
        return headers[indexPath.section]
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        var result: [UICollectionViewLayoutAttributes] = []
        for section in items.indices {
            let header = headers[section]
            let end = section + 1 < headers.count ? headers[section + 1].frame.minY : contentSize.height
            if end < rect.minY { continue }
            if header.frame.minY > rect.maxY { break }
            if header.frame.intersects(rect) { result.append(header) }
            let row = items[section]
            guard let first = row.first else { continue }
            let cols = khLibraryAZColumnCount(width: cachedWidth)
            let stride = first.frame.height + 14
            let startLine = max(0, Int(floor((rect.minY - first.frame.minY - first.frame.height) / stride)))
            var i = startLine * cols
            while i < row.count {
                let attr = row[i]
                if attr.frame.minY > rect.maxY { break }
                if attr.frame.intersects(rect) { result.append(attr) }
                i += 1
            }
        }
        return result
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }

    override func targetContentOffset(forProposedContentOffset proposedContentOffset: CGPoint) -> CGPoint {
        CGPoint(x: 0, y: proposedContentOffset.y)
    }
}

/// UIKit container: the sectioned cover collection plus the
/// letter rail overlaid on its trailing edge.
final class KHLibraryAZGridContainer: UIView {
    private var sections: [KHAZSection] = []
    private let collection: UICollectionView
    private let rail = KHLibraryLetterRail()
    private var dataSource: UICollectionViewDiffableDataSource<String, String>!
    private var rowsByID: [String: KHSeriesLite] = [:]
    private var lastRailSection: Int?

    override init(frame: CGRect) {
        let layout = KHLibraryAZLayout()
        collection = KHLibraryCollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        backgroundColor = .clear
        collection.backgroundColor = .clear
        collection.accessibilityIdentifier = "library-cover-grid"
        clipsToBounds = true
        collection.clipsToBounds = true
        collection.alwaysBounceVertical = true
        collection.alwaysBounceHorizontal = false
        collection.showsHorizontalScrollIndicator = false
        collection.isDirectionalLockEnabled = true
        collection.contentInsetAdjustmentBehavior = .automatic
        collection.translatesAutoresizingMaskIntoConstraints = false
        rail.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collection)
        addSubview(rail)
        NSLayoutConstraint.activate([
            collection.topAnchor.constraint(equalTo: topAnchor),
            collection.bottomAnchor.constraint(equalTo: bottomAnchor),
            collection.leadingAnchor.constraint(equalTo: leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor),
            rail.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            rail.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            // The closed Duo puts navigation and status controls on the
            // right. Keep the letter index inside the content safe area.
            rail.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            rail.widthAnchor.constraint(equalToConstant: 22),
        ])
        configureDataSource()
        rail.onLetter = { [weak self] letter in
            self?.scroll(toRailLetter: letter)
        }
        rail.onBegin = { [weak self] in
            guard let self else { return }
            self.lastRailSection = nil
            if self.collection.isDecelerating {
                self.collection.setContentOffset(self.collection.contentOffset, animated: false)
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var lastWidth: CGFloat = 0
    override func layoutSubviews() {
        super.layoutSubviews()
        if abs(bounds.width - lastWidth) > 0.5 {
            lastWidth = bounds.width
            collection.collectionViewLayout.invalidateLayout()
            // Update visible tiles to the new column width (folding/unfolding).
            if dataSource != nil {
                var snap = dataSource.snapshot()
                let visible = collection.indexPathsForVisibleItems.compactMap { dataSource.itemIdentifier(for: $0) }
                snap.reconfigureItems(visible)
                dataSource.apply(snap, animatingDifferences: false)
            }
        }
    }

    func apply(sections newSections: [KHAZSection]) {
        // Tiles observe the store themselves, so an unchanged list
        // needs no reload (the Library re-renders often while loading).
        if !sections.isEmpty && newSections == sections { return }
        let same = newSections.map(\.letter) == sections.map(\.letter)
            && zip(newSections, sections).allSatisfy { $0.rows.map(\.d) == $1.rows.map(\.d) }
        sections = newSections
        lastRailSection = nil
        rail.letters = railLetters()
        rail.present = Set(newSections.map(\.letter))
        guard !same || dataSource.snapshot().numberOfSections == 0 else {
            // Still refresh cells in case covers changed.
            var snap = dataSource.snapshot()
            snap.reconfigureItems(snap.itemIdentifiers)
            dataSource.apply(snap, animatingDifferences: false)
            return
        }
        rowsByID.removeAll()
        var snap = NSDiffableDataSourceSnapshot<String, String>()
        for section in newSections {
            snap.appendSections([section.letter])
            var ids: [String] = []
            for row in section.rows {
                let id = section.letter + "|" + row.d
                rowsByID[id] = row
                ids.append(id)
            }
            snap.appendItems(ids, toSection: section.letter)
        }
        dataSource.apply(snap, animatingDifferences: false)
    }

    private func railLetters() -> [String] {
        khLibraryIndexLetters(sections.map(\.letter))
    }

    private func configureDataSource() {
        let cellReg = UICollectionView.CellRegistration<UICollectionViewCell, String> { [weak self] cell, _, id in
            guard let self, let lite = self.rowsByID[id] else { return }
            let w = khLibraryAZCoverWidth(self.collection.bounds.width)
            cell.contentConfiguration = UIHostingConfiguration {
                KHLibraryCoverTile(lite: lite, fixedCoverWidth: w)
                    .frame(width: w, alignment: .topLeading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .margins(.all, 0)
            cell.backgroundConfiguration = .clear()
            cell.clipsToBounds = true
        }
        dataSource = UICollectionViewDiffableDataSource<String, String>(collectionView: collection) { cv, indexPath, id in
            cv.dequeueConfiguredReusableCell(using: cellReg, for: indexPath, item: id)
        }
        let headerReg = UICollectionView.SupplementaryRegistration<UICollectionViewCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] cell, _, indexPath in
            let letter = self?.sections.indices.contains(indexPath.section) == true
                ? self!.sections[indexPath.section].letter : ""
            cell.contentConfiguration = UIHostingConfiguration {
                Text(letter)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 16)
            }
            .margins(.all, 0)
            cell.backgroundConfiguration = .clear()
        }
        dataSource.supplementaryViewProvider = { cv, kind, indexPath in
            cv.dequeueConfiguredReusableSupplementary(using: headerReg, for: indexPath)
        }
    }

    /// Jump so the chosen letter's section header sits at the top.
    /// A letter with no section jumps to the nearest existing section.
    private func scroll(toRailLetter letter: String) {
        guard let section = khLibraryNearestSection(to: letter, sections: sections.map(\.letter)),
              section != lastRailSection else { return }
        lastRailSection = section
        collection.layoutIfNeeded()
        let indexPath = IndexPath(item: 0, section: section)
        if let attrs = collection.collectionViewLayout.layoutAttributesForSupplementaryView(
            ofKind: UICollectionView.elementKindSectionHeader, at: indexPath) {
            let y = attrs.frame.minY - collection.adjustedContentInset.top
            let minY = -collection.adjustedContentInset.top
            let maxY = max(minY, collection.contentSize.height - collection.bounds.height + collection.adjustedContentInset.bottom)
            collection.setContentOffset(CGPoint(x: 0, y: min(max(y, minY), maxY)), animated: false)
        } else if collection.numberOfItems(inSection: section) > 0 {
            collection.scrollToItem(at: indexPath, at: .top, animated: false)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { bringSubviewToFront(rail) }
    }
}

/// Begins as soon as a finger touches the index, with no movement or
/// hold required. Unlike raw view touches, a gesture recognizer can
/// claim the drag before an enclosing SwiftUI or scroll gesture does.
private final class KHLibraryIndexGestureRecognizer: UIGestureRecognizer {
    private var trackedTouch: UITouch?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if trackedTouch == nil, let touch = touches.first {
            trackedTouch = touch
            state = .began
        } else {
            for touch in touches { ignore(touch, for: event) }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let trackedTouch, touches.contains(trackedTouch) { state = .changed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let trackedTouch, touches.contains(trackedTouch) { state = .ended }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if let trackedTouch, touches.contains(trackedTouch) { state = .cancelled }
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }
}

/// The vertical A–Z # index. A tap or a continuous drag moves the
/// grid to the letter under the finger.
final class KHLibraryLetterRail: UIView, UIGestureRecognizerDelegate {
    var letters: [String] = [] { didSet { if letters != oldValue { rebuild() } } }
    var present: Set<String> = [] { didSet { if present != oldValue { rebuild() } } }
    var onLetter: ((String) -> Void)?
    var onBegin: (() -> Void)?
    private let stack = UIStackView()
    private let feedback = UISelectionFeedbackGenerator()
    private var lastLetter: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        stack.axis = .vertical
        stack.distribution = .fillEqually
        stack.alignment = .fill
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        let scrub = KHLibraryIndexGestureRecognizer(target: self, action: #selector(handleScrub(_:)))
        scrub.cancelsTouchesInView = true
        scrub.delaysTouchesBegan = false
        scrub.delaysTouchesEnded = false
        scrub.delegate = self
        addGestureRecognizer(scrub)
        accessibilityIdentifier = "library-letter-rail"
        isAccessibilityElement = true
        accessibilityLabel = "Letter index"
        accessibilityTraits = [.adjustable]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for letter in letters {
            let label = UILabel()
            label.text = letter
            label.textAlignment = .center
            label.font = .systemFont(ofSize: 10, weight: .semibold)
            label.textColor = present.contains(letter) ? .white : UIColor.white.withAlphaComponent(0.25)
            stack.addArrangedSubview(label)
        }
    }

    private func letter(at y: CGFloat) -> String? {
        guard !letters.isEmpty, bounds.height > 0, y.isFinite else { return nil }
        let fraction = min(max(0, (y - bounds.minY) / bounds.height), 1)
        let idx = min(max(0, Int(fraction * CGFloat(letters.count))), letters.count - 1)
        return letters[idx]
    }

    /// Give the narrow index a little more touch area toward the covers.
    /// It never extends toward the navigation rail on the right.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        CGRect(x: bounds.minX - 8, y: bounds.minY,
               width: bounds.width + 8, height: bounds.height).contains(point)
    }

    @objc private func handleScrub(_ gesture: UIGestureRecognizer) {
        switch gesture.state {
        case .began:
            lastLetter = nil
            feedback.prepare()
            onBegin?()
            select(gesture.location(in: self).y, released: false)
        case .changed:
            select(gesture.location(in: self).y, released: false)
        case .ended:
            select(gesture.location(in: self).y, released: true)
            lastLetter = nil
        case .cancelled, .failed:
            lastLetter = nil
        default:
            break
        }
    }

    private func select(_ y: CGFloat, released: Bool) {
        guard let letter = letter(at: y) else { return }
        if letter != lastLetter {
            lastLetter = letter
            accessibilityValue = letter
            feedback.selectionChanged()
            feedback.prepare()
            onLetter?(letter)
        } else if released {
            // Ensure the grid rests on the letter where the finger lifted.
            onLetter?(letter)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Drags that begin on the letter index belong to it.
        !(otherGestureRecognizer is UIScreenEdgePanGestureRecognizer)
    }

    override func accessibilityIncrement() { moveAccessibilityLetter(by: 1) }
    override func accessibilityDecrement() { moveAccessibilityLetter(by: -1) }

    private func moveAccessibilityLetter(by delta: Int) {
        let available = letters.filter { present.contains($0) }
        guard !available.isEmpty else { return }
        let current = accessibilityValue.flatMap { value -> Int? in
            guard let i = khLibraryNearestSection(to: value, sections: available) else { return nil }
            return i
        }
        let next = current.map { min(max(0, $0 + delta), available.count - 1) } ?? 0
        accessibilityValue = available[next]
        onBegin?()
        onLetter?(available[next])
    }
}

/// The flat cover grid WITHOUT its own ScrollView, for
/// hosts that already scroll (the character page's Series
/// list, Item F.6).
struct KHLibraryFlatCoverGridInline: View {
    let series: [KHSeriesLite]

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            ForEach(series, id: \.d) { lite in
                KHLibraryCoverTile(lite: lite)
            }
        }
    }
}

/// A cover grid over one flat series list (Publishers, My
/// List): same items, same order as the list presentation.
struct KHLibraryFlatCoverGrid: View {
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
        KHSingleSeriesListItem(count: lite.c, first: lite.f, magazine: lite.m, compact: true) {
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
            .khSeriesCardMenu(dir: lite.d, openFrom: "library")
        }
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
                // Items B + C (Noah's correction, Dec 30
                // 12:52): ONE combined row — the web's .fmtf
                // bar (All / Books / Issues) at its natural
                // ~55% width on the left, the layout toggle
                // icon at the right end of the SAME row. No
                // separate toggle row.
                HStack(alignment: .center, spacing: 8) {
                    KHCompactOptionBar(options: [(value: "all", label: "All"),
                                                 (value: "books", label: "Books"),
                                                 (value: "issues", label: "Issues")],
                                       selection: $fmt)
                    Spacer()
                    KHLibraryModeToggle(modeRaw: $modeRaw)
                }
                .padding(.horizontal, 16)
                .padding(.top, store.readsSettled && !store.signedIn ? 0 : 9)
                .padding(.bottom, 12)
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
        let table = KHLibraryTableView(frame: .zero, style: .plain)
        // iOS adds its own padding above plain-table section headers.
        // The Library controls the distance from the filters to the
        // first letter itself.
        table.sectionHeaderTopPadding = 0
        table.sectionHeaderHeight = KHLibraryLetter.headerHeight(section: 0, traits: table.traitCollection)
        table.estimatedSectionHeaderHeight = 40
        table.backgroundColor = UIColor(red: 11 / 255, green: 11 / 255, blue: 15 / 255, alpha: 1)
        table.sectionIndexColor = .white
        table.accessibilityIdentifier = "library-indexed-list"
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

        func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
            let header = UIView()
            header.backgroundColor = UIColor(red: 11 / 255, green: 11 / 255, blue: 15 / 255, alpha: 1)
            let label = UILabel()
            label.text = sections[section].letter
            label.font = KHLibraryLetter.font(tableView.traitCollection)
            label.textColor = .secondaryLabel
            label.accessibilityTraits = .header
            label.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: header.safeAreaLayoutGuide.leadingAnchor, constant: 20),
                label.trailingAnchor.constraint(lessThanOrEqualTo: header.safeAreaLayoutGuide.trailingAnchor, constant: -20),
                label.topAnchor.constraint(equalTo: header.topAnchor, constant: section == 0 ? 0 : 8)
            ])
            return header
        }

        func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
            KHLibraryLetter.headerHeight(section: section, traits: tableView.traitCollection)
        }

        func tableView(_ tableView: UITableView, estimatedHeightForHeaderInSection section: Int) -> CGFloat {
            KHLibraryLetter.headerHeight(section: section, traits: tableView.traitCollection)
        }

        func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
            .leastNormalMagnitude
        }

        func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
            nil
        }

        func sectionIndexTitles(for tableView: UITableView) -> [String]? {
            sections.map { $0.letter }
        }

        func tableView(_ tableView: UITableView, sectionForSectionIndexTitle title: String, at index: Int) -> Int {
            khLibraryNearestSection(to: title, sections: sections.map(\.letter)) ?? NSNotFound
        }

        func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
            let cell = tableView.dequeueReusableCell(withIdentifier: "series", for: indexPath)
            let lite = sections[indexPath.section].rows[indexPath.row]
            if let path = khSingleIssuePath(count: lite.c, first: lite.f, magazine: lite.m) {
                cell.contentConfiguration = UIHostingConfiguration {
                    KHIssueListRow(path: path, subtitle: lite.p, compact: true)
                        .id(lite.d)
                }
                .margins(.top, 0).margins(.bottom, 0)
                .margins(.leading, 20).margins(.trailing, 20)
                cell.backgroundColor = .clear
                cell.accessoryType = .none
                cell.selectionStyle = .none
                return cell
            }
            cell.selectionStyle = .default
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
            // Preserve the horizontal alignment supplied by the system.
            var margins = cell.defaultContentConfiguration().directionalLayoutMargins
            margins.top = 8
            margins.bottom = 8
            config.directionalLayoutMargins = margins
            cell.contentConfiguration = config
            cell.backgroundColor = .clear
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
            tableView.deselectRow(at: indexPath, animated: true)
            let lite = sections[indexPath.section].rows[indexPath.row]
            if khSingleIssuePath(count: lite.c, first: lite.f, magazine: lite.m) != nil { return }
            onSelect(lite.d)
        }
    }
}

private struct LibraryPublishersView: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var format: KHLibraryFormat = .comics
    /// Publisher opened from a row. A second tap while that page is
    /// already being pushed is ignored, so repeated taps cannot stack
    /// the same destination.
    @State private var openedPublisher: KHPublisherGroup? = nil
    @State private var rows: [KHPublisherRow] = []
    @State private var rowsKey = ""

    private var currentRowsKey: String {
        "\(format.rawValue)|\(store.series.count)|\(store.generation)"
    }

    private func rebuildRowsIfNeeded() {
        let key = currentRowsKey
        guard key != rowsKey else { return }
        rowsKey = key
        rows = khPublisherRows(store.series.filter { !$0.dup }.map { khLiteOf($0, store: store) },
                               format: format)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Item B: the web's .kindf bar (All / Comics /
            // Magazines), compact and content-width.
            HStack {
                KHCompactOptionBar(options: KHLibraryFormat.allCases.map {
                                       (value: $0, label: $0.rawValue)
                                   },
                                   selection: $format)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, store.readsSettled && !store.signedIn ? 0 : 9)
            .padding(.bottom, 12)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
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
                            Button {
                                guard openedPublisher == nil else { return }
                                openedPublisher = KHPublisherGroup(name: row.name, series: row.series)
                            } label: {
                                HStack {
                                    publisherRowLabel(row)
                                    Image(systemName: "chevron.forward")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.35))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        if index < rows.count - 1 {
                            Divider().overlay(Color.white.opacity(0.08)).padding(.leading, 16)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .onAppear { rebuildRowsIfNeeded() }
        .onChange(of: format) { _, _ in rebuildRowsIfNeeded() }
        .onChange(of: store.generation) { _, _ in rebuildRowsIfNeeded() }
        .onChange(of: store.series.count) { _, _ in rebuildRowsIfNeeded() }
        .navigationDestination(item: $openedPublisher) { group in
            PublisherSeriesView(group: group)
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
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

struct PublisherSeriesView: View, KHLibraryModeHost {
    let group: KHPublisherGroup
    @AppStorage(KHLibraryViewMode.defaultsKey) var modeRaw: String = KHLibraryViewMode.cover.rawValue

    var body: some View {
        VStack(spacing: 0) {
            // Item C placement: the toggle at the right end
            // of the surface's first control row.
            HStack {
                Spacer()
                KHLibraryModeToggle(modeRaw: $modeRaw)
            }
            .padding(.horizontal, 16)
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
    /// The up: entries' drop issues: the current drops
    /// payload first, then the save-time metadata (the
    /// web's kh:upmeta) for entries whose week has rolled
    /// off the feed — those used to vanish silently
    /// (Item H #17).
    private var savedUps: [(id: String, issue: KHDropIssue, fri: String)] {
        let weeks = store.dropsLatest + store.dropsSoon
        return store.savedList.filter { $0.hasPrefix("up:") }.compactMap { entry in
            let id = String(entry.dropFirst(3))
            for w in weeks {
                if let i = w.issues.first(where: { String($0.id) == id }) {
                    return (id: id, issue: i, fri: w.fri)
                }
            }
            if let m = store.upMeta(id: id), let n = Int(id) {
                let issue = KHDropIssue(id: n, t: m.t, y: nil, no: m.no,
                                        print: "", avail: "", img: m.img,
                                        readable: nil, available: nil,
                                        inLibrary: nil, hasPathKey: false,
                                        pathEmpty: true)
                return (id: id, issue: issue, fri: m.fri)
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
                        if mode == .list {
                            LazyVStack(spacing: 0) {
                                ForEach(savedBooks, id: \.self) { path in
                                    KHIssueListRow(path: path)
                                }
                            }
                        } else {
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
                                    // The web's My List books are a.card[data-path]:
                                    // the book card menu.
                                    .khBookCardMenu(path: path, openFrom: "library")
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    if !savedBooks.isEmpty && store.savedDirs.isEmpty {
                        HStack {
                            Spacer()
                            KHLibraryModeToggle(modeRaw: $modeRaw)
                        }
                        .padding(.horizontal, 16)
                    }
                    if !store.savedDirs.isEmpty {
                        VStack(spacing: 0) {
                            HStack {
                                Spacer()
                                KHLibraryModeToggle(modeRaw: $modeRaw)
                            }
                            .padding(.horizontal, 16)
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
                                        KHFAIcon(def: KHActionIcon.saved.glyph, height: 15)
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
        if !store.readsSettled && store.follows.isEmpty && watchedCount == 0 {
            // Item H #17: the loading gate — the follows and
            // watches ride the reads document; before it
            // settles, "No Follows Yet" is a lie (the web's
            // followedHtml has the same settled gate).
            VStack(spacing: 12) {
                ProgressView().tint(.white)
                Text("Loading your follows…")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.follows.isEmpty && watchedCount == 0 {
            ContentUnavailableView("No Follows Yet",
                                   systemImage: "bell",
                                   description: Text("Follow upcoming issues, series, creators, characters and places, and they will show up here."))
                .foregroundStyle(.white)
        } else {
            List {
                // The web's push hint (pushPanel), shown
                // while nothing is bell-watched yet.
                if watchedCount == 0 {
                    Section {
                        Text("Tap the bell on a series, issue, creator, character or location to get notifications when it has a new issue.")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                // Item H #17: the web's order is followed
                // ISSUES first, then the watched entities —
                // native had them reversed.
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
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .task {
                await store.refreshFollowAvail()
            }
        }
    }

    /// A watched row: the row OPENS the entity's page (the
    /// audit flagged these as dead-end text — the web rows
    /// carry data-series/data-crname/etc. and navigate), and
    /// Unfollow moves to a swipe action so the row itself
    /// can be the link.
    @ViewBuilder
    private func watchedRow(kind: String, name: String, label: String) -> some View {
        Group {
            switch kind {
            case "s":
                NavigationLink {
                    NativeSeriesView(dir: name)
                } label: { watchedLabel(label, kind: kind) }
            case "p":
                NavigationLink {
                    NativeCreatorView(name: name)
                } label: { watchedLabel(label, kind: kind) }
            case "c":
                NavigationLink {
                    NativeCharView(name: name,
                                   rx: store.kdChars.first { $0.name == name }?.rx ?? "")
                } label: { watchedLabel(label, kind: kind) }
            case "l":
                if let loc = store.r9Locations.first(where: { $0.id == name }) {
                    NavigationLink {
                        NativeLocView(loc: loc)
                    } label: { watchedLabel(label, kind: kind) }
                } else {
                    watchedLabel(label, kind: kind)
                }
            default:
                watchedLabel(label, kind: kind)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                store.toggleWatch(kind: kind, name: name)
            } label: {
                KHMenuLabel("Unfollow", .follow)
            }
        }
    }

    private func watchedLabel(_ label: String, kind: String = "") -> some View {
        // The web's per-kind subtitle (followedHtml's sub
        // map): what a new issue means for this watch.
        let sub: String? = switch kind {
        case "p": "New issues they write or draw"
        case "c": "New issues featuring them"
        case "l": "New issues set there"
        case "s": "New issues in this series"
        default: nil
        }
        return HStack(spacing: 12) {
            Image(systemName: "bell.fill")
                .foregroundStyle(.white.opacity(0.7))
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let sub {
                    Text(sub)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }

    /// followedHtml's issue row: cover, name, the availability
    /// status ("Available now" with a Read Now action when the
    /// issue is in the library, else the due / available
    /// dates), and swipe-to-unfollow on the section.
    @ViewBuilder
    private func followRow(_ f: KHPrefFollow) -> some View {
        if let availPath = store.followAvail[f.id] {
            KHIssueListRow(path: availPath, subtitle: "Issue · Available now", compact: true)
        } else {
            unavailableFollowRow(f)
        }
    }

    private func unavailableFollowRow(_ f: KHPrefFollow) -> some View {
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
                // The web row's subtitle: "Issue · <status>".
                Text("Issue · " + (availPath != nil ? "Available now"
                     : khFollowStatus(owned: false, fri: f.fri, today: Date())))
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
    return byDir.values.map { g -> DLGroup in
        var g = g
        g.items.sort {
            khCompareDownloadIssues(
                (issueNum: $0.issueNum, title: $0.title, path: $0.path),
                (issueNum: $1.issueNum, title: $1.title, path: $1.path))
        }
        return g
    }.sorted {
        (latest[$0.seriesDir] ?? 0) > (latest[$1.seriesDir] ?? 0)
    }
}

/// Paths removed from the Downloads screen whose files are still
/// being deleted in the background (web CB-143: rows, counts and
/// sizes update now; files are removed in the background). Shared
/// by the series list and the series detail so both agree.
final class KHDownloadRemovals: ObservableObject {
    static let shared = KHDownloadRemovals()
    @Published private(set) var hidden: Set<String> = []
    func hide(_ paths: [String]) { hidden.formUnion(paths) }
    /// Forget paths the store has finished removing.
    func settle(present: Set<String>) {
        let gone = hidden.subtracting(present)
        if !gone.isEmpty { hidden.subtract(gone) }
    }
}

/// Which Downloads sheet is open (the web's nd-sheet).
private enum DLSheet: Identifiable {
    case options(DLItem)
    case confirmItem(DLItem)
    case confirmGroup(DLGroup)

    var id: String {
        switch self {
        case .options(let i): return "opt:" + i.path
        case .confirmItem(let i): return "del:" + i.path
        case .confirmGroup(let g): return "delg:" + g.seriesDir
        }
    }
}

private let khNdBg = Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255)
private let khNdGreen = Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255)
private let khNdRed = Color(red: 1, green: 105 / 255, blue: 97 / 255)
private let khNdDanger = Color(red: 1, green: 69 / 255, blue: 58 / 255)
private let khNdBlue = Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255)

/// The web's nd-circle edit button: a 44pt pencil circle, which
/// becomes a white "Done" pill while editing.
private struct KHNdEditButton: View {
    let editing: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                if editing {
                    Text("Done")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color(white: 0.07))
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(Color.white, in: Capsule())
                } else {
                    KHFAIcon(def: KHActionIcon.edit.glyph, height: 18)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(editing ? "Done editing" : "Edit downloads")
    }
}

/// A ringed icon (the web's .kc-ring.nd-ring).
private struct KHNdRing<Content: View>: View {
    var color: Color = .white
    var size: CGFloat = 36
    @ViewBuilder var content: () -> Content
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.3), lineWidth: 1.5)
            content()
        }
        .foregroundStyle(color)
        .frame(width: size, height: size)
    }
}

/// The status button on the right of a downloaded issue (nd-status):
/// green ring + check when downloaded, progress ring while
/// downloading, clock while waiting, alert when failed. Tapping it
/// opens the options sheet.
private struct KHNdStatusButton: View {
    let item: DLItem
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                switch item.state {
                case "done":
                    KHNdRing(color: khNdGreen) {
                        KHFAIcon(def: KHActionIcon.downloaded.glyph, height: 15)
                    }
                case "downloading":
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.18), lineWidth: 2.5)
                        Circle().trim(from: 0, to: max(0.02, CGFloat(item.pct) / 100))
                            .stroke(khNdGreen, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.white).frame(width: 8, height: 8)
                    }
                    .frame(width: 34, height: 34)
                case "failed":
                    KHNdRing(color: .orange) {
                        KHFAIcon(def: KHActionIcon.failed.glyph, height: 15)
                    }
                default:
                    KHNdRing(color: .white.opacity(0.7)) {
                        KHFAIcon(def: KHActionIcon.waiting.glyph, height: 15)
                    }
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The edit-mode trash (nd-trash): a ringed trash icon, hidden
/// until the pencil edit mode is on.
private struct KHNdTrashButton: View {
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            KHNdRing(color: khNdRed) {
                KHFAIcon(def: KHActionIcon.remove.glyph, height: 15)
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .transition(.opacity.combined(with: .scale(scale: 0.8)))
    }
}

/// The web's Downloads bottom sheet (nd-sheet): a grab handle,
/// a title, full-width action rows with the label on the left and
/// a ringed icon on the right, then Cancel.
private struct KHNdSheetView: View {
    struct Action: Identifiable {
        var id: String { title }
        var title: String
        var icon: String
        var danger: Bool = false
        var run: () -> Void
    }
    let title: String
    var subtitle: String? = nil
    let actions: [Action]
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(Color.white.opacity(0.3)).frame(width: 40, height: 5)
                .padding(.top, 8).padding(.bottom, 12)
            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
            ForEach(actions) { a in
                Button(action: a.run) {
                    HStack {
                        Text(a.title).font(.system(size: 19, weight: .medium))
                        Spacer()
                        KHNdRing(color: a.danger ? khNdRed : .white) {
                            KHFAIcon(def: KHActionIcon(rawValue: a.icon)?.glyph ?? KHActionIcon.read.glyph, height: 18)
                        }
                    }
                    .foregroundStyle(a.danger ? khNdDanger : .white)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 64)
                    .background(Color.white.opacity(0.035))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button(action: cancel) {
                KHActionLabel("Cancel", .cancel)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(khNdBlue)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .background(Color(red: 28 / 255, green: 28 / 255, blue: 32 / 255))
        .presentationDetents([.height(CGFloat(150 + 64 * actions.count))])
        .presentationDragIndicator(.hidden)
        .presentationBackground(Color(red: 28 / 255, green: 28 / 255, blue: 32 / 255))
    }
}

/// Options sheet contents for one item (ndOptionsSheet).
private func khNdOptionsActions(_ it: DLItem,
                                read: @escaping () -> Void,
                                delete: @escaping () -> Void,
                                retry: @escaping () -> Void,
                                remove: @escaping () -> Void,
                                cancelDownload: @escaping () -> Void) -> (String?, [KHNdSheetView.Action]) {
    switch it.state {
    case "done":
        return ("Downloaded \u{00B7} " + khByteText(it.size), [
            .init(title: "Read", icon: KHActionIcon.read.rawValue, run: read),
            .init(title: "Delete Download", icon: KHActionIcon.remove.rawValue, danger: true, run: delete),
        ])
    case "failed":
        return ("Failed \u{00B7} Download didn\u{2019}t finish", [
            .init(title: "Retry Download", icon: KHActionIcon.download.rawValue, run: retry),
            .init(title: "Remove", icon: KHActionIcon.remove.rawValue, danger: true, run: remove),
        ])
    default:
        return (khNdStateText(state: it.state, pct: it.pct), [
            .init(title: "Cancel Download", icon: KHActionIcon.cancel.rawValue, danger: true, run: cancelDownload),
        ])
    }
}

private func khNdItemTitle(_ it: DLItem) -> String {
    let t = it.title.replacingOccurrences(of: #"\.(pdf|cbz|cbr)$"#, with: "",
                                          options: [.regularExpression, .caseInsensitive])
    return t.isEmpty ? khBookName(it.path) : t
}

private struct LibraryDownloadsView: View {
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var removals = KHDownloadRemovals.shared
    @State private var items: [DLItem] = []
    @State private var editing = false
    @State private var sheet: DLSheet? = nil
    @State private var showSmart = false
    @State private var detailDir: String? = nil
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
    /// The web's offline banner pill (offlineBannerHtml),
    /// also missing here per the audit (§3).
    private var offlinePill: some View {
        Text("Offline Mode · Showing Downloaded Comics")
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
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

    private func isSingle(_ g: DLGroup) -> Bool {
        let s = store.byDir[g.seriesDir]
        return khNdIsSingle(itemCount: g.items.count, title: g.items.first?.title ?? "",
                            series: g.series, seriesCount: s?.c, seriesNi: s?.ni, seriesNb: s?.nb)
    }

    var body: some View {
        ZStack {
            listPanel
                .offset(x: detailDir == nil ? 0 : -60)
                .allowsHitTesting(detailDir == nil)
                .accessibilityHidden(detailDir != nil)
                .overlay(Color.black.opacity(detailDir == nil ? 0 : 0.35).allowsHitTesting(false))
            if let dir = detailDir {
                DownloadSeriesDetailView(
                    seriesDir: dir,
                    series: groups.first { $0.seriesDir == dir }?.series ?? (dir as NSString).lastPathComponent,
                    onBack: { withAnimation(.easeInOut(duration: 0.32)) { detailDir = nil } })
                    .transition(.move(edge: .trailing))
                    .zIndex(1)
            }
        }
        .clipped()
        .sheet(isPresented: $showSmart) {
            KHSmartDownloadsSheet(smartOn: $smartOn, keepNext: $smartKeepNext,
                                  autoRemove: $smartAutoRemove, limitGb: $smartLimitGb)
        }
        .sheet(item: $sheet) { s in sheetView(s) }
        .task {
            refresh(enforce: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                refresh()
            }
        }
    }

    private var listPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !store.isOnline {
                    offlinePill.padding(.bottom, 12)
                }
                // The web's nd-listhead: "Downloads" with the pencil
                // edit button (a Done pill while editing).
                HStack(spacing: 10) {
                    Text("Downloads")
                        .font(.system(size: 30, weight: .heavy))
                        .foregroundStyle(.white)
                    Spacer()
                    if !items.isEmpty {
                        KHNdEditButton(editing: editing) {
                            withAnimation(.easeInOut(duration: 0.2)) { editing.toggle() }
                        }
                    }
                }
                .frame(minHeight: 48)
                .padding(.bottom, 14)

                if items.isEmpty {
                    // Item H #6: the web's empty Downloads state
                    // LEADS with "Set Up Smart Downloads".
                    VStack(spacing: 16) {
                        ContentUnavailableView("No Downloads",
                                               systemImage: "arrow.down.circle",
                                               description: Text("Comics you download from a series page will show up here for offline reading."))
                            .foregroundStyle(.white)
                        Button {
                            showSmart = true
                        } label: {
                            Text("Set Up Smart Downloads")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(12)
                                .background(Color.white.opacity(0.16), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    // Item G: the summary block opens the Smart
                    // Downloads options sheet (openSmartDownloads).
                    Button {
                        showSmart = true
                    } label: {
                        HStack(spacing: 12) {
                            KHNdRing(color: .white, size: 40) {
                                KHFAIcon(def: KHActionIcon.smartDownloads.glyph, height: 17)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Smart Downloads")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Text(smartCardText)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.35))
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    HStack {
                        Text("On This Device")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(khByteText(totalSize) + " saved")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .padding(.top, 22)
                    .padding(.bottom, 6)

                    ForEach(groups, id: \.seriesDir) { group in
                        if isSingle(group), let item = group.items.first {
                            singleRow(item, in: group)
                        } else {
                            groupRow(group)
                        }
                        Divider().background(Color.white.opacity(0.1))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(khNdBg)
    }

    @ViewBuilder
    private func sheetView(_ s: DLSheet) -> some View {
        switch s {
        case .options(let it):
            let (sub, actions) = khNdOptionsActions(it,
                read: { sheet = nil; openReader(it) },
                delete: { sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { sheet = .confirmItem(it) } },
                retry: { sheet = nil; retry(it) },
                remove: { sheet = nil; removePending(it) },
                cancelDownload: { sheet = nil; removePending(it) })
            KHNdSheetView(title: khNdItemTitle(it), subtitle: sub, actions: actions, cancel: { sheet = nil })
        case .confirmItem(let it):
            KHNdSheetView(title: "Delete \(khNdItemTitle(it)) from this device?",
                          actions: [.init(title: "Delete Download", icon: KHActionIcon.remove.rawValue, danger: true, run: {
                              sheet = nil
                              performDelete(it)
                          })],
                          cancel: { sheet = nil })
        case .confirmGroup(let g):
            KHNdSheetView(title: "Delete all downloads of \(g.series) from this device?",
                          actions: [.init(title: "Delete Download", icon: KHActionIcon.remove.rawValue, danger: true, run: {
                              sheet = nil
                              for it in g.items { performDelete(it) }
                          })],
                          cancel: { sheet = nil })
        }
    }

    private func refresh(enforce: Bool = false) {
        if enforce { BackgroundDownloadManager.shared.enforceSmartCap() }
        let all = khDLItems(store: store)
        removals.settle(present: Set(all.map { $0.path }))
        items = all.filter { !removals.hidden.contains($0.path) }
    }

    /// Manual removal of a failed / in-flight item: the web pauses
    /// Smart Downloads and excludes the path (pauseSmartAfterDelete).
    private func removePending(_ item: DLItem) {
        BackgroundDownloadManager.excludeSmart(item.path)
        BackgroundDownloadManager.pauseSmartAfterDelete()
        if item.state == "failed" {
            BackgroundDownloadManager.shared.dismissFailed(path: item.path)
        } else {
            BackgroundDownloadManager.shared.cancel(path: item.path)
        }
        removals.hide([item.path])
        refresh()
    }

    private func performDelete(_ item: DLItem) {
        if item.state != "done" {
            removePending(item)
            return
        }
        // Hides the row now; the file cleanup runs in the background
        // (and pauses Smart Downloads for 2 minutes).
        removals.hide([item.path])
        BackgroundDownloadManager.shared.delete(path: item.path)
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
        return khDownloadCoverURL(entryCoverUrl: item.coverUrl,
                                  origin: khSiteOrigin,
                                  fallback: store.coverCardURL(path: item.path)
                                            ?? store.coverURL(path: item.path))
    }

    private func readText(_ item: DLItem) -> String {
        let st = store.readsBooks[item.path]
        return khNdReadingText(done: st?.done ?? false,
                               page: st?.page ?? 0,
                               pages: (st?.pages ?? 0) > 0 ? st?.pages : nil,
                               smart: item.smart)
    }

    private func cover(_ item: DLItem) -> some View {
        KHRemoteImage(urlString: coverURL(item))
            .frame(width: 56, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private func groupRow(_ group: DLGroup) -> some View {
        let first = group.items[0]
        let pending = group.pending
        let doneCount = group.items.filter { $0.state == "done" }.count
        return HStack(spacing: 0) {
            Button {
                if editing { return }
                withAnimation(.easeInOut(duration: 0.32)) { detailDir = group.seriesDir }
            } label: {
                HStack(spacing: 12) {
                    cover(first)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.series)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text("\(group.items.count) \(group.items.count == 1 ? "Issue" : "Issues") \u{00B7} \(khByteText(group.totalSize))")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.6))
                        if let p = group.items.first(where: { $0.state == pending }) {
                            Text((doneCount > 0 || group.items.count > 1
                                  ? khNdIssueLabel(issueNum: p.issueNum, title: p.title, path: p.path) + " \u{00B7} " : "")
                                 + khNdStateText(state: p.state, pct: p.pct))
                                .font(.subheadline)
                                .foregroundStyle(p.state == "failed" ? .orange : .white.opacity(0.6))
                        }
                    }
                    Spacer(minLength: 8)
                    if !editing {
                        if let pending {
                            pendingIcon(pending, pct: group.pendingPct)
                        }
                        Image(systemName: "chevron.forward")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.35))
                            .padding(.trailing, 6)
                    }
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if editing {
                KHNdTrashButton(label: "Delete \(group.series) (all downloads)") {
                    sheet = .confirmGroup(group)
                }
            }
        }
    }

    @ViewBuilder
    private func pendingIcon(_ state: String, pct: Int) -> some View {
        switch state {
        case "downloading":
            HStack(spacing: 4) {
                ProgressView().controlSize(.small)
                Text("\(pct)%").font(.caption2).foregroundStyle(.white.opacity(0.65))
            }
        case "waiting":
            KHFAIcon(def: KHActionIcon.waiting.glyph, height: 15).foregroundStyle(.white.opacity(0.65))
        case "failed":
            KHFAIcon(def: KHActionIcon.failed.glyph, height: 15).foregroundStyle(.orange)
        default:
            EmptyView()
        }
    }

    /// A one-book group (ndIsSingle): shown as the book itself, with
    /// its status button.
    @ViewBuilder
    private func singleRow(_ item: DLItem, in group: DLGroup) -> some View {
        if item.state == "done" && !editing {
            KHIssueListRow(path: item.path, title: khNdItemTitle(item),
                           subtitle: khByteText(item.size), compact: true,
                           onRead: { _ in openReader(item) })
        } else {
            singleDownloadRow(item, in: group)
        }
    }

    private func singleDownloadRow(_ item: DLItem, in group: DLGroup) -> some View {
        HStack(spacing: 0) {
            Button {
                if item.state == "done" { openReader(item) }
                else { sheet = .options(item) }
            } label: {
                HStack(spacing: 12) {
                    cover(item)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(khNdItemTitle(item))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if item.state == "done" {
                            Text(khByteText(item.size))
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.6))
                            Text(readText(item))
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.6))
                        } else {
                            Text(khNdStateText(state: item.state, pct: item.pct))
                                .font(.subheadline)
                                .foregroundStyle(item.state == "failed" ? .orange : .white.opacity(0.6))
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            KHNdStatusButton(item: item,
                             label: (item.state == "done" ? "Downloaded" : khNdStateText(state: item.state, pct: item.pct))
                                + ". Options for " + khNdItemTitle(item)) {
                sheet = .options(item)
            }
            if editing {
                KHNdTrashButton(label: "Delete " + khNdItemTitle(item)) {
                    sheet = .confirmItem(item)
                }
            }
        }
    }
}

// MARK: - Downloads series detail (§14, ndDetailHtml)

/// Item G: the Smart Downloads options sheet — the web's
/// openSmartDownloads panel (home.js), same option set,
/// labels and order: the master switch with its caption,
/// Keep Next Unread Issues (1–3) with its caption,
/// Auto-Remove Finished Issues with its caption, then the
/// Storage Limit stepper box and the approximate-issues
/// note, and a primary Done. Every control writes the same
/// @AppStorage keys the enforcement model (KHSmartPrefs via
/// SmartDownloadsModel) reads, so what the sheet shows is
/// what gets enforced, and the summary block re-renders from
/// the same values the moment the sheet closes.
struct KHSmartDownloadsSheet: View {
    @Binding var smartOn: Bool
    @Binding var keepNext: Int
    @Binding var autoRemove: Bool
    @Binding var limitGb: Double
    @Environment(\.dismiss) private var dismiss

    private var prefs: KHSmartPrefs {
        KHSmartPrefs.clamped(enabled: smartOn, keepNext: keepNext,
                             autoRemove: autoRemove, limitGb: limitGb)
    }
    private var limitText: String {
        (limitGb == limitGb.rounded()
         ? String(format: "%.0f", limitGb) : String(format: "%.1f", limitGb))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Runs automatically while the app is open and online.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.65))
                    optionRow(title: "Smart Downloads",
                              caption: "Quietly save upcoming unread issues from series you are reading.") {
                        Toggle("", isOn: $smartOn)
                            .labelsHidden()
                    }
                    if smartOn {
                        optionRow(title: "Keep Next Unread Issues",
                                  caption: "How many issues ahead to keep saved per active series.") {
                            Picker("Keep Next Unread Issues", selection: $keepNext) {
                                ForEach(1...3, id: \.self) { n in
                                    Text("\(n)").tag(n)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 132)
                        }
                        optionRow(title: "Auto-Remove Finished Issues",
                                  caption: "Delete smart-downloaded issues once you mark them finished.") {
                            Toggle("", isOn: $autoRemove)
                                .labelsHidden()
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Storage Limit")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            HStack(spacing: 12) {
                                KHFAIcon(def: KHActionIcon.download.glyph, height: 16)
                                    .foregroundStyle(.white.opacity(0.85))
                                Text("Smart Downloads")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Spacer()
                                Button {
                                    limitGb = KHSmartPrefs.clamped(
                                        enabled: true, keepNext: 2, autoRemove: true,
                                        limitGb: limitGb - 0.5).limitGb
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Decrease Limit")
                                HStack(alignment: .firstTextBaseline, spacing: 1) {
                                    Text(limitText)
                                        .font(.headline)
                                    Text("GB")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                                .frame(minWidth: 52)
                                Button {
                                    limitGb = KHSmartPrefs.clamped(
                                        enabled: true, keepNext: 2, autoRemove: true,
                                        limitGb: limitGb + 0.5).limitGb
                                } label: {
                                    Image(systemName: "plus.circle")
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Increase Limit")
                            }
                            .padding(12)
                            .background(Color.white.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 10))
                            Text(prefs.approxNote)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    Button {
                        dismiss()
                    } label: {
                        Text("Done")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                }
                .padding(20)
            }
            .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255))
            .navigationTitle("Smart Downloads")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }

    private func optionRow<Control: View>(title: String, caption: String,
                                          @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
            }
            Spacer()
            control()
        }
    }
}

private struct DownloadSeriesDetailView: View {
    let seriesDir: String
    let series: String
    let onBack: () -> Void
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var removals = KHDownloadRemovals.shared
    @State private var items: [DLItem] = []
    @State private var loaded = false
    @State private var editing = false
    @State private var sheet: DLSheet? = nil

    private var sortedItems: [DLItem] {
        items.filter { $0.seriesDir == seriesDir }.sorted {
            khCompareDownloadIssues(
                (issueNum: $0.issueNum, title: $0.title, path: $0.path),
                (issueNum: $1.issueNum, title: $1.title, path: $1.path))
        }
    }
    private var totalSize: Int64 { sortedItems.map { $0.size }.reduce(0, +) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The web's nd-head: back circle, series title, pencil.
                HStack(spacing: 12) {
                    Button(action: back) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.white.opacity(0.10), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to Downloads")
                    Text(series)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    KHNdEditButton(editing: editing) {
                        withAnimation(.easeInOut(duration: 0.2)) { editing.toggle() }
                    }
                }
                .padding(.bottom, 12)

                HStack {
                    Text("\(sortedItems.count) \(sortedItems.count == 1 ? "Issue" : "Issues") \u{00B7} \(khByteText(totalSize))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("Issue order")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(.bottom, 6)

                ForEach(sortedItems) { item in
                    detailRow(item)
                    Divider().background(Color.white.opacity(0.1))
                }

                if store.byDir[seriesDir] != nil {
                    Button("View More Issues") {
                        if !router.presentNativeSeries(seriesDir) {
                            router.openFromNativeLibrary(["kind": "series", "dir": seriesDir]) { _ in }
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.top, 16)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(khNdBg)
        .sheet(item: $sheet) { s in sheetView(s) }
        .task {
            refresh()
            loaded = true
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                refresh()
            }
        }
    }

    /// Back: if editing, leave edit mode first (web ndBack).
    private func back() {
        if editing {
            withAnimation(.easeInOut(duration: 0.2)) { editing = false }
            return
        }
        onBack()
    }

    @ViewBuilder
    private func sheetView(_ s: DLSheet) -> some View {
        switch s {
        case .options(let it):
            let (sub, actions) = khNdOptionsActions(it,
                read: { sheet = nil; openReader(it) },
                delete: { sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { sheet = .confirmItem(it) } },
                retry: { sheet = nil; retry(it) },
                remove: { sheet = nil; removePending(it) },
                cancelDownload: { sheet = nil; removePending(it) })
            KHNdSheetView(title: khNdItemTitle(it), subtitle: sub, actions: actions, cancel: { sheet = nil })
        case .confirmItem(let it):
            KHNdSheetView(title: "Delete \(khNdItemTitle(it)) from this device?",
                          actions: [.init(title: "Delete Download", icon: KHActionIcon.remove.rawValue, danger: true, run: {
                              sheet = nil
                              performDelete(it)
                          })],
                          cancel: { sheet = nil })
        case .confirmGroup:
            EmptyView()
        }
    }

    private func refresh() {
        let all = khDLItems(store: store)
        removals.settle(present: Set(all.map { $0.path }))
        items = all.filter { !removals.hidden.contains($0.path) }
        // CB-147: once every downloaded issue in this series is gone,
        // slide back to the Downloads series list.
        if loaded && !items.contains(where: { $0.seriesDir == seriesDir }) {
            loaded = false
            editing = false
            onBack()
        }
    }

    private func removePending(_ item: DLItem) {
        BackgroundDownloadManager.excludeSmart(item.path)
        BackgroundDownloadManager.pauseSmartAfterDelete()
        if item.state == "failed" {
            BackgroundDownloadManager.shared.dismissFailed(path: item.path)
        } else {
            BackgroundDownloadManager.shared.cancel(path: item.path)
        }
        removals.hide([item.path])
        refresh()
    }

    private func performDelete(_ item: DLItem) {
        if item.state != "done" {
            removePending(item)
            return
        }
        removals.hide([item.path])
        BackgroundDownloadManager.shared.delete(path: item.path)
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

    @ViewBuilder
    private func detailRow(_ item: DLItem) -> some View {
        if item.state == "done" && !editing {
            KHIssueListRow(path: item.path, title: khNdItemTitle(item),
                           subtitle: khByteText(item.size), compact: true,
                           onRead: { _ in openReader(item) })
        } else {
            detailDownloadRow(item)
        }
    }

    private func detailDownloadRow(_ item: DLItem) -> some View {
        let st = store.readsBooks[item.path]
        let label = khNdIssueLabel(issueNum: item.issueNum, title: item.title, path: item.path)
        return HStack(spacing: 0) {
            Button {
                if item.state == "done" { openReader(item) }
                else { sheet = .options(item) }
            } label: {
                HStack(spacing: 12) {
                    KHRemoteImage(urlString: item.entry.flatMap { store.downloadCoverURL(for: $0) }
                                  ?? khDownloadCoverURL(entryCoverUrl: item.coverUrl, origin: khSiteOrigin,
                                                        fallback: store.coverCardURL(path: item.path) ?? store.coverURL(path: item.path)))
                        .frame(width: 56, height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(label)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if item.state == "done" {
                            Text(khByteText(item.size))
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.6))
                            Text(khNdReadingText(done: st?.done ?? false,
                                                  page: st?.page ?? 0,
                                                  pages: (st?.pages ?? 0) > 0 ? st?.pages : nil,
                                                  smart: item.smart))
                                .font(.subheadline)
                                .foregroundStyle(st?.done == true ? khNdGreen : .white.opacity(0.6))
                            if let st, !st.done, st.page > 1, st.pages > 0 {
                                ProgressView(value: Double(st.page) / Double(st.pages))
                            }
                        } else {
                            Text(khNdStateText(state: item.state, pct: item.pct))
                                .font(.subheadline)
                                .foregroundStyle(item.state == "failed" ? .orange : .white.opacity(0.6))
                            if item.size > 0 {
                                Text(khByteText(item.size))
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The green downloaded check (or progress / clock /
            // alert) opens the options sheet.
            KHNdStatusButton(item: item,
                             label: (item.state == "done" ? "Downloaded" : khNdStateText(state: item.state, pct: item.pct))
                                + ". Options for " + khNdItemTitle(item)) {
                sheet = .options(item)
            }
            if editing {
                KHNdTrashButton(label: "Delete " + khNdItemTitle(item)) {
                    sheet = .confirmItem(item)
                }
            }
        }
    }
}

struct KHAdminVersionFooter: View {
    @ObservedObject private var store = NativeSearchStore.shared
    @State private var isAdmin = false
    @State private var showMenu = false
    @State private var busy = false
    @State private var status: String? = nil
    @State private var statusID = UUID()
    var onReloaded: () -> Void = {}

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        let year = Calendar.current.component(.year, from: Date())
        return "© \(year) Comics · v\(short) (\(build))"
    }

    @ViewBuilder
    private var label: some View {
        Text(status ?? version)
            .font(.caption2)
            .foregroundStyle(.white.opacity(status == nil ? 0.4 : 0.7))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 11 / 255, green: 11 / 255, blue: 15 / 255).opacity(0.92))
            .contentShape(Rectangle())
    }

    var body: some View {
        // Always listen for the long-press. The admin check can fail
        // on first appearance (for example while the index endpoint is
        // briefly unavailable), and a gesture that is only installed
        // after a successful check never comes back if that check failed.
        label
            .onLongPressGesture(minimumDuration: 0.6) {
                guard !busy else { return }
                Task { @MainActor in
                    if !isAdmin {
                        isAdmin = await store.checkFooterAdmin()
                    }
                    guard isAdmin, !busy else { return }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    showMenu = true
                }
            }
            .accessibilityAction(named: Text("Admin options")) {
                guard !busy else { return }
                Task { @MainActor in
                    if !isAdmin {
                        isAdmin = await store.checkFooterAdmin()
                    }
                    if isAdmin && !busy { showMenu = true }
                }
            }
        .confirmationDialog(version, isPresented: $showMenu, titleVisibility: .visible) {
            if isAdmin {
                Button("Reload App") { run(check: false) }
                Button("Check for New Comics") { run(check: true) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: store.signedIn) {
            isAdmin = false
            let allowed = await store.checkFooterAdmin()
            if !Task.isCancelled { isAdmin = allowed }
        }
        .zIndex(1)
    }

    private func run(check: Bool) {
        guard isAdmin, !busy else { return }
        busy = true
        statusID = UUID()
        status = check ? "Checking for new comics…" : "Refreshing App…"
        Task { @MainActor in
            let message: String
            if check {
                message = await store.checkForNewComics()
            } else {
                message = await store.reloadAppForAdmin()
                    ? "App reloaded."
                    : "Could not reload the library. Try again."
            }
            AppRouter.shared.reloadRetainedWebViews()
            onReloaded()
            NotificationCenter.default.post(name: .khAdminReloaded, object: nil)
            busy = false
            finish(message)
        }
    }

    private func finish(_ message: String) {
        let id = UUID()
        statusID = id
        status = message
        UIAccessibility.post(notification: .announcement, argument: message)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if statusID == id && !busy { status = nil }
        }
    }
}
