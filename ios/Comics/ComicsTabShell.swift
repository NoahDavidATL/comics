import SwiftUI
import UIKit

/// The app's tab shell (Dec 29, 2026, build 19): Noah asked for the custom
/// rail back — "I want the custom one but I want it to look and feel like
/// the iOS one" — after one evening on the stock TabView chrome (builds
/// 16–18), because the system bar is tabs-only and can never carry his Back
/// button. So the chrome is drawn by the app again (system tab bar hidden,
/// one ComicsWebView per tab as in builds 11–15), but it now faithfully
/// mimics the native iOS floating chrome:
///
/// - A glass capsule pill whose tab items are OVALS: the selected item sits
///   in a filled oval highlight, icons in Noah's order (Home, Search,
///   Explore, Library).
/// - The native press-and-hold-and-slide gesture: the finger presses, the
///   oval highlight follows it along the pill, the item under the finger
///   lifts/magnifies with a selection haptic tick as the hover changes, and
///   releasing commits that tab. Plain taps select exactly as before.
/// - Sidebar form (the right rail): a vertical capsule on the trailing
///   edge, vertically centered slightly below center. Bottom form: a
///   horizontal capsule along the bottom, which hides while the
///   keyboard is up, like the system bar. Which form appears is Noah's
///   rule, not a size-class guess: rail for the Duo closed and for
///   landscape anywhere; bottom bar only for the Duo open in portrait
///   or an iPhone in portrait (see prefersRail).
/// - Nothing of the chrome renders while the launch overlay is up
///   (gated on AppRouter.launchOverlayVisible); it fades in with the
///   overlay's dismissal, in both forms.
/// - Back and Scroll-to-Top are NOT in the pill: each is its own small
///   glass pill floating just ABOVE the nav pill in the same cluster
///   (Back above the pill, Scroll-to-Top above Back), shown only when it
///   applies — Back while the active tab can go back, Scroll-to-Top once
///   the active tab is scrolled down. Noah, Dec 29: "The back button
///   should be separated from the 4 nav icons. Just above it."
///
/// The shell also publishes the chrome it actually drew to AppRouter
/// (form + nav pill frame): each tab's page gets kh-chrome-sidebar /
/// kh-chrome-bottom on <html> from it, which the site's sheet insets key
/// on (item 12) — the reported form must describe THIS rail, not the
/// hidden system bar. The rail's footprint stays inside the 84pt the
/// site reserves for it (pill 64 wide + trailing margin).
struct ComicsTabShell: View {
    @ObservedObject private var router = AppRouter.shared
    @State private var keyboardVisible = false

    fileprivate struct TabItem {
        let tab: AppTab
        let title: String
        let icon: String
        let selectedIcon: String
    }

    /// Noah's order (Dec 29, 2026): Home, Search, Explore, Library.
    fileprivate let tabs: [TabItem] = [
        TabItem(tab: .home, title: "Home", icon: "house", selectedIcon: "house.fill"),
        TabItem(tab: .search, title: "Search", icon: "magnifyingglass", selectedIcon: "magnifyingglass"),
        TabItem(tab: .explore, title: "Explore", icon: "safari", selectedIcon: "safari.fill"),
        TabItem(tab: .library, title: "Library", icon: "books.vertical", selectedIcon: "books.vertical.fill"),
    ]

    private let accent = Color(red: 0.38, green: 0.65, blue: 1.0)

    var body: some View {
        GeometryReader { geo in
            // Which form the chrome takes is Noah's rule (Dec 29, 2026,
            // 22:40 EST), not a size-class guess: "On Duo closed the
            // navigation should always be on the right rail never on the
            // bottom of the screen. The only time the navigation should
            // be on the bottom of the screen is when Duo is open in
            // portrait mode or if you're on a regular iPhone that is not
            // a Duo. In portrait mode." See prefersRail(size:insets:) —
            // and the pages key their insets off the form the shell
            // REPORTS, so the report follows this same decision.
            let sidebarForm = Self.prefersRail(size: geo.size, insets: geo.safeAreaInsets)
            ZStack {
                TabView(selection: $router.selectedTab) {
                    ForEach(tabs, id: \.tab) { item in
                        Group {
                            if item.tab == .search {
                                // Native Search: the tab's root is the
                                // native search screen, with its web view
                                // as the result layer underneath.
                                SearchTabRootView()
                            } else {
                                ComicsWebView(tab: item.tab)
                            }
                        }
                        .toolbar(.hidden, for: .tabBar)
                        .tabItem { Label(item.title, systemImage: item.selectedIcon) }
                        .tag(item.tab)
                    }
                }
                .toolbar(.hidden, for: .tabBar)
                .ignoresSafeArea(edges: .top)

                // No chrome at all while the launch overlay is up: the
                // overlay lives inside the launch tab's web view, below
                // this layer, so an ungated cluster floats over the
                // loading screen (build 19 bug, Noah Dec 29 2026). The
                // gate is AppRouter.launchOverlayVisible, cleared by the
                // launch controller as its overlay starts fading; the
                // 0.45s easeOut below matches that fade, so the chrome
                // fades in together with the content reveal.
                if !router.launchOverlayVisible {
                    if sidebarForm {
                        sidebarCluster(in: geo)
                            .transition(.opacity)
                    } else if !keyboardVisible {
                        bottomCluster(in: geo)
                            .transition(.opacity)
                    }
                }
            }
            .animation(.easeOut(duration: 0.45), value: router.launchOverlayVisible)
            .onAppear { publishChrome(sidebarForm: sidebarForm, in: geo) }
            .onChange(of: sidebarForm) { _, form in publishChrome(sidebarForm: form, in: geo) }
            .onChange(of: geo.size) { _, _ in publishChrome(sidebarForm: sidebarForm, in: geo) }
            .onChange(of: router.activeCanGoBack) { _, _ in publishChrome(sidebarForm: sidebarForm, in: geo) }
            .onChange(of: router.activeScrolledDown) { _, _ in publishChrome(sidebarForm: sidebarForm, in: geo) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
    }

    // MARK: Chrome form decision (Noah's rule, Dec 29 2026 22:40 EST)

    /// Rail vs bottom bar. Duo-closed portrait and iPhone portrait are
    /// both compact-width portrait windows, so size classes cannot tell
    /// them apart — the decision uses the two signals the Duo itself
    /// offers, posture first, geometry as fallback:
    ///
    /// - Landscape, any device: rail (unchanged from every prior build).
    /// - Portrait with a large trailing safe-area inset: rail. On the
    ///   closed Duo the window sits on one panel and the system reports
    ///   the dead hinge-side region as a trailing inset (~165px, seen in
    ///   the item-12 inset work); no iPhone in portrait reports any
    ///   trailing inset, and the open Duo's spanned window ends at a
    ///   real screen edge (inset 0).
    /// - Portrait matching the Duo's single-panel window (412×915pt):
    ///   rail, as a geometry fallback if the inset is ever not
    ///   reported. The box (405–420 × 900–930) contains no iPhone
    ///   portrait size — the nearest, 414×896, fails the height floor.
    /// - Any other portrait window: bottom bar. That is the Duo open in
    ///   portrait (834×1112) and every iPhone in portrait.
    private static func prefersRail(size: CGSize, insets: EdgeInsets) -> Bool {
        if size.width > size.height { return true }
        if insets.trailing > 40 { return true }
        let w = size.width, h = size.height
        if w >= 405, w <= 420, h >= 900, h <= 930 { return true }
        return false
    }

    // MARK: Chrome reporting (item 12 contract)

    /// Tell AppRouter which form the custom chrome took and where the nav
    /// pill sits, so each tab's controller can stamp the matching
    /// kh-chrome-* class on its page. The router only notifies on change.
    private func publishChrome(sidebarForm: Bool, in geo: GeometryProxy) {
        let size = geo.size
        let frame: CGRect
        if sidebarForm {
            let center = sidebarClusterCenter(in: geo)
            frame = CGRect(
                x: center.x - NavPillMetrics.railWidth / 2,
                y: center.y + (clusterHeight / 2) - NavPillMetrics.railHeight,
                width: NavPillMetrics.railWidth,
                height: NavPillMetrics.railHeight
            )
        } else {
            let width = min(430, max(0, size.width - 28))
            let bottom = max(10, geo.safeAreaInsets.bottom - 6)
            frame = CGRect(
                x: (size.width - width) / 2,
                y: size.height - bottom - NavPillMetrics.barHeight,
                width: width,
                height: NavPillMetrics.barHeight
            )
        }
        router.updateChromeForm(sidebarForm ? .sidebar : .bottomBar, frame: frame)
    }

    /// Height of the sidebar cluster as currently composed (utility pills
    /// appear/disappear above the nav pill).
    private var clusterHeight: CGFloat {
        var height = NavPillMetrics.railHeight
        if router.activeCanGoBack { height += NavPillMetrics.utilitySize + NavPillMetrics.clusterSpacing }
        if router.activeScrolledDown { height += NavPillMetrics.utilitySize + NavPillMetrics.clusterSpacing }
        return height
    }

    // MARK: Sidebar cluster (trailing rail + separated utility pills)

    /// The rail cluster's center: on the trailing edge (inside the 84pt
    /// the site reserves), vertically centered slightly below center.
    private func sidebarClusterCenter(in geo: GeometryProxy) -> CGPoint {
        CGPoint(
            x: geo.size.width - geo.safeAreaInsets.trailing - 10 - NavPillMetrics.railWidth / 2,
            y: geo.size.height / 2 + 30
        )
    }

    private func sidebarCluster(in geo: GeometryProxy) -> some View {
        VStack(spacing: NavPillMetrics.clusterSpacing) {
            if router.activeScrolledDown {
                utilityPill(systemImage: "arrow.up", label: "Scroll to top") {
                    router.scrollToTopOnActiveTab()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            if router.activeCanGoBack {
                utilityPill(systemImage: "chevron.backward", label: "Back") {
                    router.goBackOnActiveTab()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
            NavPill(
                tabs: tabs,
                vertical: true,
                selectedTab: router.selectedTab,
                accent: accent,
                onSelect: selectTab
            )
        }
        .animation(.easeInOut(duration: 0.22), value: router.activeCanGoBack)
        .animation(.easeInOut(duration: 0.22), value: router.activeScrolledDown)
        .position(sidebarClusterCenter(in: geo))
    }

    // MARK: Bottom cluster (bar + separated utility pills above its trailing end)

    private func bottomCluster(in geo: GeometryProxy) -> some View {
        VStack(alignment: .trailing, spacing: 10) {
            if router.activeCanGoBack || router.activeScrolledDown {
                HStack(spacing: 10) {
                    if router.activeScrolledDown {
                        utilityPill(systemImage: "arrow.up", label: "Scroll to top") {
                            router.scrollToTopOnActiveTab()
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                    if router.activeCanGoBack {
                        utilityPill(systemImage: "chevron.backward", label: "Back") {
                            router.goBackOnActiveTab()
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
            }
            NavPill(
                tabs: tabs,
                vertical: false,
                selectedTab: router.selectedTab,
                accent: accent,
                onSelect: selectTab
            )
        }
        .animation(.easeInOut(duration: 0.22), value: router.activeCanGoBack)
        .animation(.easeInOut(duration: 0.22), value: router.activeScrolledDown)
        .frame(maxWidth: 430)
        .padding(.horizontal, 14)
        .padding(.bottom, max(10, geo.safeAreaInsets.bottom - 6))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    // MARK: Shared pieces

    /// A standalone utility control: its own small glass pill, matching the
    /// nav pill's material, never inside the pill with the four tabs.
    private func utilityPill(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .frame(width: NavPillMetrics.utilitySize, height: NavPillMetrics.utilitySize)
                .background { glassCircle }
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var glassCircle: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .overlay(Circle().fill(Color.black.opacity(0.45)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
    }

    /// One selection path for taps and for the slide gesture's release.
    /// Re-tapping the already-selected Search tab reopens its sheet
    /// (selection alone wouldn't change, so the tap would do nothing —
    /// item 11's backstop).
    private func selectTab(_ tab: AppTab) {
        if tab == router.selectedTab {
            if tab == .search { router.reopenSearchOnActiveTab() }
        } else {
            router.selectedTab = tab
        }
    }
}

// MARK: - Nav pill metrics

private enum NavPillMetrics {
    static let utilitySize: CGFloat = 44
    static let clusterSpacing: CGFloat = 12

    // Vertical (sidebar) pill: fixed size.
    static let railWidth: CGFloat = 64
    static let railItemWidth: CGFloat = 52
    static let railItemHeight: CGFloat = 46

    // Horizontal (bottom) pill: fixed height, width from the proposal.
    static let barHeight: CGFloat = 62
    static let barItemHeight: CGFloat = 50

    static let itemSpacing: CGFloat = 2
    static let pillPadding: CGFloat = 6

    static var railHeight: CGFloat {
        pillPadding * 2 + railItemHeight * 4 + itemSpacing * 3
    }
}

// MARK: - The nav pill with the native hover-slide gesture

/// The glass capsule holding the four tabs. Selection lives in an oval
/// highlight that springs between items; while a finger is down, the
/// highlight follows the finger instead, the item under it magnifies, and
/// a selection haptic ticks whenever the hovered item changes — the
/// press-hold-slide-release feel of the native bar Noah sent a video of.
/// A plain tap is just a press and release on one item, so taps and
/// slides share one path.
private struct NavPill: View {
    let tabs: [ComicsTabShell.TabItem]
    let vertical: Bool
    let selectedTab: AppTab
    let accent: Color
    let onSelect: (AppTab) -> Void

    @State private var hoverIndex: Int?
    @State private var dragging = false
    private let feedback = UISelectionFeedbackGenerator()

    private var selectedIndex: Int {
        tabs.firstIndex { $0.tab == selectedTab } ?? 0
    }

    /// The item the oval highlight belongs to right now: the finger's item
    /// while sliding, otherwise the selected tab.
    private var activeIndex: Int {
        hoverIndex ?? selectedIndex
    }

    var body: some View {
        if vertical {
            pill(size: CGSize(width: NavPillMetrics.railWidth, height: NavPillMetrics.railHeight))
                .frame(width: NavPillMetrics.railWidth, height: NavPillMetrics.railHeight)
        } else {
            GeometryReader { gp in
                pill(size: gp.size)
            }
            .frame(height: NavPillMetrics.barHeight)
        }
    }

    private func pill(size: CGSize) -> some View {
        let itemSize = itemSize(in: size)
        return ZStack(alignment: .topLeading) {
            // The oval highlight: accent-tinted under the selected tab,
            // plain glass-white while the finger is visiting another item.
            Capsule()
                .fill(activeIndex == selectedIndex ? accent.opacity(0.30) : Color.white.opacity(0.22))
                .frame(width: itemSize.width, height: itemSize.height)
                .offset(highlightOffset(in: size))
                .animation(.spring(response: 0.32, dampingFraction: 0.82), value: activeIndex)

            items(size: size, itemSize: itemSize)
        }
        .frame(width: size.width, height: size.height)
        .background { glassCapsule }
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
        .scaleEffect(dragging ? 1.03 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: dragging)
        .contentShape(Capsule())
        .gesture(dragGesture(size: size))
    }

    @ViewBuilder
    private func items(size: CGSize, itemSize: CGSize) -> some View {
        let layout = vertical
            ? AnyLayout(VStackLayout(spacing: NavPillMetrics.itemSpacing))
            : AnyLayout(HStackLayout(spacing: NavPillMetrics.itemSpacing))
        layout {
            ForEach(Array(tabs.enumerated()), id: \.offset) { index, item in
                itemView(index: index, item: item, itemSize: itemSize)
            }
        }
        .padding(NavPillMetrics.pillPadding)
    }

    private func itemView(index: Int, item: ComicsTabShell.TabItem, itemSize: CGSize) -> some View {
        let selected = index == selectedIndex
        let distance = hoverIndex.map { abs(index - $0) }
        let lift: CGFloat = distance == nil ? 1.0 : (distance == 0 ? 1.22 : (distance == 1 ? 1.07 : 1.0))
        return Group {
            if vertical {
                Image(systemName: selected ? item.selectedIcon : item.icon)
                    .font(.system(size: 21))
            } else {
                VStack(spacing: 2) {
                    Image(systemName: selected ? item.selectedIcon : item.icon)
                        .font(.system(size: 21))
                    Text(item.title)
                        .font(.system(size: 10, weight: .medium))
                }
            }
        }
        .foregroundStyle(selected ? accent : Color.white.opacity(0.78))
        .scaleEffect(lift)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hoverIndex)
        .frame(width: itemSize.width, height: itemSize.height)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onSelect(item.tab) }
    }

    private var glassCapsule: some View {
        Capsule()
            .fill(.ultraThinMaterial)
            .overlay(Capsule().fill(Color.black.opacity(0.45)))
    }

    // MARK: Gesture math

    private func itemSize(in size: CGSize) -> CGSize {
        if vertical {
            return CGSize(width: NavPillMetrics.railItemWidth, height: NavPillMetrics.railItemHeight)
        }
        let step = NavPillMetrics.itemSpacing
        let width = (size.width - NavPillMetrics.pillPadding * 2 - step * CGFloat(tabs.count - 1)) / CGFloat(tabs.count)
        return CGSize(width: width, height: NavPillMetrics.barItemHeight)
    }

    /// Offset of the highlight oval's top-left corner for the active item.
    private func highlightOffset(in size: CGSize) -> CGSize {
        let item = itemSize(in: size)
        let step = NavPillMetrics.itemSpacing
        if vertical {
            return CGSize(
                width: NavPillMetrics.pillPadding,
                height: NavPillMetrics.pillPadding + CGFloat(activeIndex) * (item.height + step)
            )
        }
        return CGSize(
            width: NavPillMetrics.pillPadding + CGFloat(activeIndex) * (item.width + step),
            height: NavPillMetrics.pillPadding
        )
    }

    /// Which item a point is over, or nil when the finger has slid past
    /// either end or wandered too far off the pill sideways — releasing
    /// out there changes nothing, like the native bar.
    private func index(at point: CGPoint, in size: CGSize) -> Int? {
        let step = NavPillMetrics.itemSpacing
        let item = itemSize(in: size)
        let along: CGFloat
        let across: CGFloat
        let itemExtent: CGFloat
        let pillExtent: CGFloat
        if vertical {
            along = point.y; across = point.x
            itemExtent = item.height; pillExtent = size.height
            guard across > -36, across < size.width + 36 else { return nil }
        } else {
            along = point.x; across = point.y
            itemExtent = item.width; pillExtent = size.width
            guard across > -36, across < size.height + 36 else { return nil }
        }
        guard along > -24, along < pillExtent + 24 else { return nil }
        let raw = (along - NavPillMetrics.pillPadding + step / 2) / (itemExtent + step)
        return min(max(Int(raw.rounded(.down)), 0), tabs.count - 1)
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if !dragging {
                    dragging = true
                    feedback.prepare()
                }
                let idx = index(at: value.location, in: size)
                if idx != hoverIndex {
                    hoverIndex = idx
                    if idx != nil {
                        feedback.selectionChanged()
                        feedback.prepare()
                    }
                }
            }
            .onEnded { value in
                dragging = false
                let idx = index(at: value.location, in: size)
                hoverIndex = nil
                if let idx {
                    onSelect(tabs[idx].tab)
                }
            }
    }
}
