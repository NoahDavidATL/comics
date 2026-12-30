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
/// - The native press-and-hold-and-slide gesture (build 21: rebuilt as
///   the continuous Liquid Glass lens, matching the native bar 1:1 as
///   closely as SwiftUI allows): the finger presses, a glass lens forms
///   over the pressed item, follows the finger CONTINUOUSLY on a spring
///   with elastic stretch, magnifies the icon under it through the
///   glass, ticks a selection haptic as the nearest item changes, and
///   settles onto the item under the finger on release, committing that
///   tab. Plain taps select exactly as before. The lens math is pure
///   and unit-tested (ChromeGeometry.swift).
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
/// site reserves for it (20pt native edge margin + 56pt capsule = 76).
///
/// Build 21 placement fix: the rail anchors to the VISIBLE right edge
/// of the panel — the active tab's web view right edge, which spans
/// the full window — not to the safe-area edge. Build 20 subtracted
/// the Duo's large trailing inset (the hinge dead zone) from the
/// window width, parking the rail that far inside the panel, over the
/// page content, in both the plain and sheet-open states (the whole
/// cluster shares the one anchor). The capsule is 56pt wide, the
/// measured native sidebar metric — build 19/20's 64pt was the
/// horizontal bar's thickness carried over, and read too big.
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
            .onChange(of: router.activeVisibleRightEdge) { _, _ in publishChrome(sidebarForm: sidebarForm, in: geo) }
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
    ///
    /// The decision itself lives in ChromeGeometry.prefersRail so the
    /// test target can pin the device matrix.
    private static func prefersRail(size: CGSize, insets: EdgeInsets) -> Bool {
        ChromeGeometry.prefersRail(width: size.width, height: size.height, trailingInset: insets.trailing)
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
            frame = ChromeGeometry.railPillFrame(clusterCenter: center, clusterHeight: clusterHeight)
        } else {
            let width = min(430, max(0, size.width - 28))
            let bottom = max(10, geo.safeAreaInsets.bottom - 6)
            frame = CGRect(
                x: (size.width - width) / 2,
                y: size.height - bottom - ChromeMetrics.barHeight,
                width: width,
                height: ChromeMetrics.barHeight
            )
        }
        router.updateChromeForm(sidebarForm ? .sidebar : .bottomBar, frame: frame)
    }

    /// Height of the sidebar cluster as currently composed (utility pills
    /// appear/disappear above the nav pill).
    private var clusterHeight: CGFloat {
        var height = ChromeMetrics.railHeight
        if router.activeCanGoBack { height += ChromeMetrics.utilitySize + ChromeMetrics.clusterSpacing }
        if router.activeScrolledDown { height += ChromeMetrics.utilitySize + ChromeMetrics.clusterSpacing }
        return height
    }

    // MARK: Sidebar cluster (trailing rail + separated utility pills)

    /// The rail cluster's center: on the trailing edge, anchored to the
    /// VISIBLE right edge of the panel (the active tab's web view right
    /// edge, which spans the full window), inside the 84pt the site
    /// reserves; vertically centered slightly below center. Anchoring
    /// to the safe-area edge instead was the build-20 bug: on the
    /// closed Duo the trailing inset is the hinge dead zone, so the
    /// cluster — rail and utility pills alike, in every page state —
    /// sat that far inside the panel, over the content.
    private func sidebarClusterCenter(in geo: GeometryProxy) -> CGPoint {
        let visibleRight = ChromeGeometry.visibleRightEdge(
            webViewRightEdge: router.activeVisibleRightEdge,
            containerWidth: geo.size.width,
            trailingInset: geo.safeAreaInsets.trailing
        )
        return ChromeGeometry.railClusterCenter(containerSize: geo.size, visibleRight: visibleRight)
    }

    private func sidebarCluster(in geo: GeometryProxy) -> some View {
        VStack(spacing: ChromeMetrics.clusterSpacing) {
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
                .frame(width: ChromeMetrics.utilitySize, height: ChromeMetrics.utilitySize)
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

// MARK: - The nav pill with the native continuous-lens hover

/// The glass capsule holding the four tabs. At rest the selected item
/// sits in a filled oval highlight. While a finger is down, a glass
/// LENS forms over the pressed item and follows the finger
/// CONTINUOUSLY — a spring-integrated value stepped at 60 Hz (see
/// LensMath / SpringValue in ChromeGeometry.swift, where the math is
/// unit-tested) — stretching elastically with its lag behind the
/// finger, magnifying the icon under it through the glass, ticking a
/// selection haptic as the nearest item changes. On release the lens
/// settles onto the item under the finger and commits that tab;
/// releasing past the ends or too far sideways commits nothing, like
/// the native bar. A plain tap is a press and release on one item, so
/// taps and slides share one path.
private struct NavPill: View {
    let tabs: [ComicsTabShell.TabItem]
    let vertical: Bool
    let selectedTab: AppTab
    let accent: Color
    let onSelect: (AppTab) -> Void

    @State private var hoverIndex: Int?
    @State private var dragging = false
    /// The lens's along-axis centre, spring-integrated; nil at rest.
    @State private var lens: SpringValue?
    /// Lens formation, 0 = resting size, 1 = fully formed held lens.
    @State private var lensGrowth = SpringValue(0)
    @State private var fingerAlong: CGFloat = 0
    @State private var settleIndex: Int?
    private let feedback = UISelectionFeedbackGenerator()

    /// Shared 60 Hz clock for the lens springs; a tick is a no-op
    /// unless a lens is alive in this pill.
    private static let lensClock = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    private var selectedIndex: Int {
        tabs.firstIndex { $0.tab == selectedTab } ?? 0
    }

    /// Inset across the pill's axis (the native indicator's 4pt).
    private var crossPadding: CGFloat {
        vertical ? ChromeMetrics.railCrossPadding : ChromeMetrics.barCrossPadding
    }

    /// Inset at the pill's ends, along its axis.
    private var endPadding: CGFloat {
        vertical ? ChromeMetrics.railEndPadding : ChromeMetrics.barEndPadding
    }

    var body: some View {
        if vertical {
            pill(size: CGSize(width: ChromeMetrics.railWidth, height: ChromeMetrics.railHeight))
                .frame(width: ChromeMetrics.railWidth, height: ChromeMetrics.railHeight)
        } else {
            GeometryReader { gp in
                pill(size: gp.size)
            }
            .frame(height: ChromeMetrics.barHeight)
        }
    }

    private func pill(size: CGSize) -> some View {
        let item = itemSize(in: size)
        return ZStack(alignment: .topLeading) {
            if lens == nil {
                // Resting indicator: the selected item's filled oval.
                Capsule()
                    .fill(accent.opacity(0.30))
                    .frame(width: item.width, height: item.height)
                    .offset(highlightOffset(in: size))
                    .animation(.spring(response: 0.32, dampingFraction: 0.82), value: selectedIndex)
            } else {
                lensView(size: size, item: item)
            }

            items(size: size, itemSize: item)
        }
        .frame(width: size.width, height: size.height)
        .background { glassCapsule }
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
        .contentShape(Capsule())
        .gesture(dragGesture(size: size))
        .onReceive(Self.lensClock) { _ in advanceLens(size: size) }
    }

    /// The held lens: brighter glass than the pill, sized by the
    /// formation growth and the elastic stretch, centred on the
    /// spring-integrated lens position. At full growth it stands proud
    /// of the capsule across the axis, as the native lens does.
    private func lensView(size: CGSize, item: CGSize) -> some View {
        let itemExtent = vertical ? item.height : item.width
        let itemCross = vertical ? item.width : item.height
        let growth = min(max(lensGrowth.value, 0), 1.15)
        let center = lens?.value ?? 0
        let target = dragging
            ? lensTarget(size: size, itemExtent: itemExtent)
            : LensMath.itemCenter(index: settleIndex ?? selectedIndex, itemExtent: itemExtent,
                                  spacing: ChromeMetrics.itemSpacing, endPadding: endPadding)
        let stretch = LensMath.stretch(forLag: target - center)
        let alongSize = LensMath.lensAlongSize(itemExtent: itemExtent, growth: growth) * stretch
        let crossSize = LensMath.lensCrossSize(itemCross: itemCross, growth: growth) * (1 - (stretch - 1) * 0.3)
        let pillCross = vertical ? size.width : size.height
        let alongOrigin = center - alongSize / 2
        let crossOrigin = (pillCross - crossSize) / 2
        return Capsule()
            .fill(.ultraThinMaterial)
            .overlay(Capsule().fill(Color.white.opacity(0.26)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.30), lineWidth: 1))
            .frame(width: vertical ? crossSize : alongSize,
                   height: vertical ? alongSize : crossSize)
            .offset(x: vertical ? crossOrigin : alongOrigin,
                    y: vertical ? alongOrigin : crossOrigin)
    }

    @ViewBuilder
    private func items(size: CGSize, itemSize: CGSize) -> some View {
        let layout = vertical
            ? AnyLayout(VStackLayout(spacing: ChromeMetrics.itemSpacing))
            : AnyLayout(HStackLayout(spacing: ChromeMetrics.itemSpacing))
        layout {
            ForEach(Array(tabs.enumerated()), id: \.offset) { index, item in
                itemView(index: index, item: item, itemSize: itemSize)
            }
        }
        .padding(.horizontal, vertical ? crossPadding : endPadding)
        .padding(.vertical, vertical ? endPadding : crossPadding)
    }

    private func itemView(index: Int, item: ComicsTabShell.TabItem, itemSize: CGSize) -> some View {
        let selected = index == selectedIndex
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
        if let lens {
            let itemExtent = vertical ? itemSize.height : itemSize.width
            let center = LensMath.itemCenter(index: index, itemExtent: itemExtent,
                                             spacing: ChromeMetrics.itemSpacing, endPadding: endPadding)
            let mag = LensMath.magnification(distance: center - lens.value,
                                             pitch: itemExtent + ChromeMetrics.itemSpacing)
            if vertical {
                scaleX = mag.cross
                scaleY = mag.along
            } else {
                scaleX = mag.along
                scaleY = mag.cross
            }
        }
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
        .scaleEffect(x: scaleX, y: scaleY)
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

    // MARK: Lens spring driving

    /// One 60 Hz step of the lens springs. While dragging, the centre
    /// chases the finger's amplified target on the fast trail spring
    /// and the lens grows to its held size; after release it settles
    /// onto the committed (or previously selected) item on the slower
    /// settle spring and shrinks back to a resting oval, at which
    /// point the lens hands over to the resting indicator and dies.
    private func advanceLens(size: CGSize) {
        guard var current = lens else { return }
        let dt: CGFloat = 1.0 / 60.0
        let item = itemSize(in: size)
        let itemExtent = vertical ? item.height : item.width
        var growth = lensGrowth
        if dragging {
            current.step(target: lensTarget(size: size, itemExtent: itemExtent), dt: dt,
                         response: ChromeMetrics.lensTrailResponse,
                         dampingRatio: ChromeMetrics.lensTrailDamping)
            growth.step(target: 1, dt: dt,
                        response: ChromeMetrics.lensGrowResponse,
                        dampingRatio: ChromeMetrics.lensGrowDamping)
            lens = current
            lensGrowth = growth
        } else {
            let target = LensMath.itemCenter(index: settleIndex ?? selectedIndex, itemExtent: itemExtent,
                                             spacing: ChromeMetrics.itemSpacing, endPadding: endPadding)
            current.step(target: target, dt: dt,
                         response: ChromeMetrics.lensSettleResponse,
                         dampingRatio: ChromeMetrics.lensSettleDamping)
            growth.step(target: 0, dt: dt,
                        response: ChromeMetrics.lensSettleResponse,
                        dampingRatio: ChromeMetrics.lensSettleDamping)
            if current.isSettled(target: target), growth.value < 0.02 {
                lens = nil
                lensGrowth = SpringValue(0)
                settleIndex = nil
            } else {
                lens = current
                lensGrowth = growth
            }
        }
    }

    private func lensTarget(size: CGSize, itemExtent: CGFloat) -> CGFloat {
        let pillAlong = vertical ? size.height : size.width
        return LensMath.lensTarget(
            fingerAlong: fingerAlong,
            pillCenter: pillAlong / 2,
            firstCenter: LensMath.itemCenter(index: 0, itemExtent: itemExtent,
                                             spacing: ChromeMetrics.itemSpacing, endPadding: endPadding),
            lastCenter: LensMath.itemCenter(index: tabs.count - 1, itemExtent: itemExtent,
                                            spacing: ChromeMetrics.itemSpacing, endPadding: endPadding)
        )
    }

    // MARK: Gesture math

    private func itemSize(in size: CGSize) -> CGSize {
        if vertical {
            return CGSize(width: ChromeMetrics.railItemWidth, height: ChromeMetrics.railItemHeight)
        }
        let step = ChromeMetrics.itemSpacing
        let width = (size.width - endPadding * 2 - step * CGFloat(tabs.count - 1)) / CGFloat(tabs.count)
        return CGSize(width: width, height: ChromeMetrics.barItemHeight)
    }

    /// Offset of the resting oval's top-left corner for the selected item.
    private func highlightOffset(in size: CGSize) -> CGSize {
        let item = itemSize(in: size)
        let step = ChromeMetrics.itemSpacing
        if vertical {
            return CGSize(
                width: crossPadding,
                height: endPadding + CGFloat(selectedIndex) * (item.height + step)
            )
        }
        return CGSize(
            width: endPadding + CGFloat(selectedIndex) * (item.width + step),
            height: crossPadding
        )
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let item = itemSize(in: size)
                let itemExtent = vertical ? item.height : item.width
                fingerAlong = vertical ? value.location.y : value.location.x
                if !dragging {
                    dragging = true
                    feedback.prepare()
                    let startIndex = LensMath.nearestIndex(along: fingerAlong, itemExtent: itemExtent,
                                                           spacing: ChromeMetrics.itemSpacing,
                                                           endPadding: endPadding, count: tabs.count)
                    lens = SpringValue(LensMath.itemCenter(index: startIndex, itemExtent: itemExtent,
                                                           spacing: ChromeMetrics.itemSpacing,
                                                           endPadding: endPadding))
                    lensGrowth = SpringValue(0)
                    settleIndex = nil
                    hoverIndex = startIndex
                }
                let nearest = LensMath.nearestIndex(along: fingerAlong, itemExtent: itemExtent,
                                                    spacing: ChromeMetrics.itemSpacing,
                                                    endPadding: endPadding, count: tabs.count)
                if nearest != hoverIndex {
                    hoverIndex = nearest
                    feedback.selectionChanged()
                    feedback.prepare()
                }
            }
            .onEnded { value in
                dragging = false
                let item = itemSize(in: size)
                let itemExtent = vertical ? item.height : item.width
                let along = vertical ? value.location.y : value.location.x
                let across = vertical ? value.location.x : value.location.y
                let idx = LensMath.index(atAlong: along, across: across,
                                         pillAlong: vertical ? size.height : size.width,
                                         pillAcross: vertical ? size.width : size.height,
                                         itemExtent: itemExtent, spacing: ChromeMetrics.itemSpacing,
                                         endPadding: endPadding, count: tabs.count)
                hoverIndex = nil
                if let idx {
                    settleIndex = idx
                    onSelect(tabs[idx].tab)
                } else {
                    settleIndex = selectedIndex
                }
            }
    }
}
