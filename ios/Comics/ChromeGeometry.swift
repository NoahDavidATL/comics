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

/// The Library page's sub-views that have their own sidebar
/// destinations. The raw values are the site's own route fragments,
/// verified against the site's client code: its hash router
/// initialises the Library tab from #downloads / #following at boot,
/// and My List is its 'saved' tab.
enum LibrarySubTab: Equatable {
    case downloads
    case following
    case myList
}

/// Every destination the shell's tab bar can select: the four core
/// tabs plus the sidebar-only Library destinations. Mirrors AppTab
/// one-to-one (AppRouter converts); living here keeps the routing
/// decision fully testable.
enum TabDestination: Equatable {
    case home
    case search
    case explore
    case library
    case downloads
    case following
    case myList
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

    /// Which Library sub-view a URL fragment names, in the site's own
    /// route vocabulary ("saved" is its name for My List).
    static func librarySubTab(forFragment fragment: String?) -> LibrarySubTab? {
        switch fragment {
        case "downloads":
            return .downloads
        case "following":
            return .following
        case "saved":
            return .myList
        default:
            return nil
        }
    }

    /// The section a destination belongs to. The sidebar-only
    /// destinations are Library sub-views, so they share the Library
    /// family. Search returns nil: its web view is a result layer
    /// whose base page is the Home page by design, so it is exempt
    /// from rerouting — native Search owns that tab's selection.
    static func family(of destination: TabDestination) -> SiteSection? {
        switch destination {
        case .home:
            return .home
        case .explore:
            return .explore
        case .library, .downloads, .following, .myList:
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

    static func destination(for subTab: LibrarySubTab) -> TabDestination {
        switch subTab {
        case .downloads:
            return .downloads
        case .following:
            return .following
        case .myList:
            return .myList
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
    ///   always reroutes, to that section's core tab — or, for a
    ///   Library URL whose fragment names a sub-view, to that
    ///   sub-view's sidebar destination.
    /// - Inside the Library family, a fragment naming a different
    ///   sub-view reroutes to that sub-view's destination. A plain
    ///   Library URL never reroutes within the family: it is every
    ///   sub-view destination's own start page, so it cannot be told
    ///   apart from one — it is shared ground for the whole family,
    ///   and the core Library tab stays one tap away in the bar.
    /// - Anything else stays in place: in-page sub-tab switches via
    ///   the site's own tab bar (which never change the URL), hash
    ///   views inside the current section, and the reader.
    static func resolveTarget(path: String, fragment: String?, current: TabDestination) -> TabDestination? {
        guard let targetSection = section(forPath: path) else { return nil }
        guard let currentFamily = family(of: current) else { return nil }
        if targetSection != currentFamily {
            if targetSection == .library, let sub = librarySubTab(forFragment: fragment) {
                return destination(for: sub)
            }
            return coreDestination(for: targetSection)
        }
        if targetSection == .library {
            if let sub = librarySubTab(forFragment: fragment) {
                let dest = destination(for: sub)
                return dest == current ? nil : dest
            }
            return nil
        }
        return nil
    }
}

// MARK: - The system bar's rendered form

enum SystemBarGeometry {
    enum Form: Equatable {
        case sidebar
        case bottomBar
    }

    struct Reading: Equatable {
        var form: Form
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
            return Reading(form: .sidebar, occupiedStrip: strip, isCompactPill: pill)
        }
        return Reading(
            form: .bottomBar,
            occupiedStrip: windowSize.height - frame.minY,
            isCompactPill: false
        )
    }
}
