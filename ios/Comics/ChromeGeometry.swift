import Foundation
import CoreGraphics

/// Pure routing and bar-geometry derivations for the native shell
/// (build 22). Everything in this file is free of SwiftUI/UIKit view
/// types so the ComicsTests target can pin it.
///
/// Build 22 retired the custom rail (builds 19–21): the chrome is the
/// REAL system tab bar / sidebar now, the system decides its
/// placement per pose (Apple's iPhone Duo guidance: standard
/// components receive the side layout automatically; don't override
/// the default bar placement), and this file no longer carries any
/// capsule metrics or lens math. What remains is the part that is
/// still the shell's own responsibility:
///
/// - SECTION ROUTING. Each tab's web view hosts one section of a
///   single site, and the site's pages link between sections. When a
///   link inside one tab's web view opens another section, the open
///   must route through the tab switch — the system bar's selection
///   has to match the content on screen. (Build 21 bug, Noah's
///   screenshot: the Library page open inside the Home tab's web
///   view, Home still highlighted.) SectionRouting is the pure
///   decision core of that rerouting; ComicsWebViewController and
///   AppRouter apply it.
///
/// - BAR FORM DERIVATION. The web layer still needs to know which
///   form the chrome took (kh-chrome-sidebar / kh-chrome-bottom on
///   <html>, which its sheet insets key on). The shell no longer
///   DECIDES the form — it READS it from the real tab bar's rendered
///   frame, reported per tab by ComicsWebViewController.
///   SystemBarGeometry turns a frame + window size into the form and
///   the strip the bar occupies, so what the pages are told always
///   describes the bar that is actually on screen, in either pose,
///   in Home and sheet-open states alike.

// MARK: - Site sections and tab destinations

/// A section of the site, as identified by the page URL's path.
/// The reader (/read?…) belongs to no section: it overlays whichever
/// section launched it, so it maps to nil and never moves selection.
enum SiteSection: Equatable {
    case home
    case explore
    case library
}

/// Every destination the shell can select or present: the three
/// tab-bar tabs plus Search. Search is NOT a tab (build 27, Noah:
/// "The toolbar will have Back and Search. The Tab Bar will have
/// Home. Explore. Library.") — it is a toolbar item that presents
/// the native search scene, and its web view is a result layer, not
/// a tab's content. The Library page's sub-views (Downloads,
/// Following, My List) are not destinations either: they are the
/// Library page's own sub-tabs, reached inside the Library tab.
/// Mirrors AppTab one-to-one (AppRouter converts); living here
/// keeps the routing decision fully testable.
enum TabDestination: Equatable {
    case home
    case search
    case explore
    case library
}

enum SectionRouting {
    /// Which section a URL path belongs to, or nil when the page is
    /// section-neutral (the reader, auth pages, anything unknown) and
    /// must never move the tab selection.
    static func section(forPath path: String) -> SiteSection? {
        var p = path
        if p.count > 1, p.hasSuffix("/") { p = String(p.dropLast()) }
        switch p {
        case "", "/", "/home":
            return .home
        case "/explore":
            return .explore
        case "/library":
            return .library
        default:
            return nil
        }
    }

    /// The section a destination belongs to. Search returns nil:
    /// its web view is a result layer whose base page is the Home
    /// page by design, so it is exempt from rerouting — the native
    /// search scene owns that layer.
    static func family(of destination: TabDestination) -> SiteSection? {
        switch destination {
        case .home:
            return .home
        case .explore:
            return .explore
        case .library:
            return .library
        case .search:
            return nil
        }
    }

    static func coreDestination(for section: SiteSection) -> TabDestination {
        switch section {
        case .home:
            return .home
        case .explore:
            return .explore
        case .library:
            return .library
        }
    }

    /// The rerouting decision: a navigation to (path, fragment) is
    /// requested inside the web view of `current`. Returns the
    /// destination the open should be routed to instead, or nil when
    /// the navigation belongs in place — same section, the current
    /// destination itself, a section-neutral page, or the exempt
    /// Search layer.
    ///
    /// Rules:
    /// - A different section than the current destination's family
    ///   always reroutes, to that section's tab. A Library URL whose
    ///   fragment names a sub-view (#downloads / #following /
    ///   #saved) still lands on the one Library tab — the fragment
    ///   rides along in the delivered route, and the Library page
    ///   itself shows the named sub-view (its hash router honours
    ///   the first two at boot; the shell taps the page's own saved
    ///   tab for the third).
    /// - Inside the current section, nothing reroutes: in-page
    ///   sub-tab switches, hash views inside the section, and the
    ///   reader all stay in place.
    /// - The result is therefore never `current` itself: a reroute
    ///   always changes the tab, and ordinary returns to a tab never
    ///   pass through here at all. (Build 27's no-reload invariant:
    ///   tab switches and re-taps load nothing — see TabLayout.)
    static func resolveTarget(path: String, fragment: String?, current: TabDestination) -> TabDestination? {
        // Item 39: the Classic Library lives at the root path
        // with the #classic fragment (the web Library page's
        // "Go to Classic Library" link is base + '/#classic').
        // By path alone it reads as Home, which rerouted it to
        // the Home tab and stranded it there; the classic
        // library is a Library surface.
        if fragment == "classic" {
            return current == .library ? nil : .library
        }
        guard let targetSection = section(forPath: path) else { return nil }
        guard let currentFamily = family(of: current) else { return nil }
        if targetSection != currentFamily {
            return coreDestination(for: targetSection)
        }
        return nil
    }
}

// MARK: - The shell's structure (build 27)

/// The tab bar's contents, pinned by tests because Noah's spec is
/// exact: the tab bar holds THREE tabs — Home, Explore, Library.
/// Search is not a tab and not a sidebar-only extra; it is a
/// toolbar item (with Back) that presents the native search scene.
/// There are no sidebar-only destinations anywhere in the shell.
enum TabLayout {
    /// The tab bar's tabs, in order.
    static let navigationTabs: [TabDestination] = [.home, .explore, .library]
    /// Bottom tab bar on the open Duo and wide screens (Jan 1 2027).
    static let bottomNavigationTabs: [TabDestination] = [.home, .search, .explore, .library]
    /// The side rail's separate search destination.

    static let searchDestination: TabDestination = .search
    /// Every selectable/presentable destination, tab order first.
    static let allDestinations: [TabDestination] = [.home, .search, .explore, .library]
}

// MARK: - Native search filter selection (build 27)

/// The native search scene's filter state, as edited in the filter
/// sheet and applied to a search run. Pure value type so the tests
/// can pin Noah's rules: the search form itself carries NO filters,
/// a search runs across everything by default, and filtering is
/// exclusively post-search — a draft edited in the sheet changes
/// nothing until Apply commits it (the view keeps the draft and the
/// applied value as separate copies of this struct).
struct SearchFilterSelection: Equatable {
    enum Format: Equatable {
        case all
        case comics
        case magazines
    }

    var format: Format = .all
    /// "" means every publisher — the default. A search always
    /// covers all publishers until the user narrows it in the sheet.
    var publisher: String = ""
    var hasFirstIssue: Bool = false
    var notStarted: Bool = false

    /// True when nothing narrows the search: the unfiltered state
    /// every search starts in.
    var isDefault: Bool {
        format == .all && publisher.isEmpty && !hasFirstIssue && !notStarted
    }

    /// How many facets currently narrow the search — the Filter
    /// button's badge count.
    var activeCount: Int {
        (format == .all ? 0 : 1)
            + (publisher.isEmpty ? 0 : 1)
            + (hasFirstIssue ? 1 : 0)
            + (notStarted ? 1 : 0)
    }
}

// MARK: - Shell chrome visibility (build 27)

enum ShellChrome {
    /// Whether a page path is the site's comic reader. The reader
    /// route is /read (the reader page itself, /read?path=…).
    static func isReaderPath(_ path: String) -> Bool {
        path == "/read" || path.hasPrefix("/read/")
    }

    /// All shell navigation — tab bar, sidebar, and the toolbar's
    /// Back/Search — hides ONLY while the active page is the
    /// reader (Noah, Dec 30 2026: "No navigation shown when the
    /// reader is open please"). The reader gets the full screen;
    /// its own in-page header and controls (its Library exit,
    /// thumbnails, page controls) are the page's UI, not shell
    /// navigation, and stay.
    ///
    /// Build 101 (Noah, Dec 30 2026, 17:16: "Navigation popped
    /// in late"): the chrome is in the FIRST frame, always —
    /// it is never gated on the launch overlay, a data load, or
    /// any store state. Builds 19/27 hid both bars while the
    /// launch tab's web-view overlay was up, and that overlay
    /// only clears on the page's ready signal, so on a cold
    /// launch the tab bar and toolbar appeared seconds late,
    /// once the first load landed. That gating superseded —
    /// the overlay still fades inside its own web view, but
    /// the shell's chrome no longer waits for it. Route state
    /// (the reader) is the only thing that hides chrome.
    static func chromeHidden(onReader: Bool) -> Bool {
        onReader
    }
}

// MARK: - The system bar's rendered form

/// Which vertical edge a sidebar-form bar hugs (nil when the
/// bar is a bottom bar). Content that must clear the bar —
/// the hero text column — needs the side, not just the strip.
enum KHBarSide: Equatable {
    case leading
    case trailing
}

enum SystemBarGeometry {
    enum Form: Equatable {
        case sidebar
        case bottomBar
    }

    struct Reading: Equatable {
        var form: Form
        /// The vertical edge a sidebar-form bar hugs; nil for
        /// the bottom form.
        var side: KHBarSide? = nil
        /// How much of the window's edge the bar occupies on its own
        /// side: for a sidebar, the distance from the nearer vertical
        /// edge to the bar's far edge; for a bottom bar, from the
        /// bottom edge to the bar's top. This is the strip content
        /// must clear — what the web layer's reserve describes.
        var occupiedStrip: CGFloat
        /// A sidebar that floats as a compact pill (the Duo's
        /// vertical presentation) rather than a full-height strip
        /// (the iPad sidebar). The shell's Back pill clusters
        /// directly above a compact pill; above a full-height strip
        /// it takes the top of the axis instead.
        var isCompactPill: Bool
    }

    /// Derive the form from the REAL tab bar's frame in window
    /// coordinates. A side presentation is a bar much taller than it
    /// is wide, hugging one vertical edge; anything else (the
    /// standard horizontal bar, floating or full-width) is the
    /// bottom form. An empty frame (bar not laid out yet) reads as
    /// the bottom form with no strip — the conservative default the
    /// pages start from.
    static func reading(tabBarFrame frame: CGRect, windowSize: CGSize) -> Reading {
        guard frame.width > 0, frame.height > 0,
              windowSize.width > 0, windowSize.height > 0 else {
            return Reading(form: .bottomBar, occupiedStrip: 0, isCompactPill: false)
        }
        // A side presentation is portrait-shaped — taller than it
        // is wide — and narrow relative to the window. (Build 22's
        // first CI test run caught an earlier height-vs-window
        // threshold: the Duo's compact pill is only ~261pt tall in
        // a 915pt window, so a "≥55% of window height" test misread
        // it as a bottom bar. Aspect + relative width is the
        // discriminating shape: every bottom bar, floating or
        // full-width, is wider than it is tall.)
        let isSide = frame.width <= windowSize.width * 0.5
            && frame.height > frame.width
        if isSide {
            let leading = frame.minX < windowSize.width / 2
            let strip = leading ? frame.maxX : windowSize.width - frame.minX
            let pill = frame.minY > 8 && frame.maxY < windowSize.height - 8
            return Reading(form: .sidebar, side: leading ? .leading : .trailing,
                           occupiedStrip: strip, isCompactPill: pill)
        }
        return Reading(
            form: .bottomBar,
            occupiedStrip: windowSize.height - frame.minY,
            isCompactPill: false
        )
    }
}

// MARK: - Home Screen Quick Actions (UIApplicationShortcutItems)
//
// The app icon's long-press menu has shipped the same three
// items since the Grok-era builds (Info.plist +
// project.yml): Continue Reading, Downloads, Search. The pure
// type -> action mapping lives here so the test bundle can pin
// it; AppRouter turns the actions into native destinations
// (the routes used to be delivered to the tabs' web views,
// which sit UNDER the native roots — Search survived because
// dispatch already intercepted it, but Continue Reading and
// Downloads navigated invisibly in the covered web view).

enum KHShortcutAction: Equatable {
    case continueReading
    case downloads
    case search
}

/// The action for a UIApplicationShortcutItem type string;
/// nil for anything the app does not declare.
func khShortcutAction(forType type: String) -> KHShortcutAction? {
    switch type {
    case "com.kody.comics.continue": return .continueReading
    case "com.kody.comics.downloads": return .downloads
    case "com.kody.comics.search": return .search
    default: return nil
    }
}
