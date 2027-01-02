import SwiftUI
import UIKit

// MARK: - CB-194: series list issue-row actions (Noah, Jan 1 2027)
//
// Every issue row in a series' list view carries three circled
// buttons on the right, in the order + (My List), download, info.
// The info button expands the row inline with the issue's cover,
// credits, release date, description, Read Issue and Mark as Read.
// Tapping the larger cover opens a full-screen high-resolution
// cover viewer with Save Image. Tapping the row itself opens the
// reader (the separate issue page is no longer pushed from rows).
// CB-203: tapping any issue list row, its cover, or its info button expands
// the same inline panel. Reading starts from that panel's Read button.

/// Download state of one issue, polled from the download manager.
struct KHRowDownloadState: Equatable {
    enum Kind { case idle, downloading, waiting, downloaded, failed }
    var kind: Kind = .idle
    var pct: Int = 0

    static func current(_ path: String) -> KHRowDownloadState {
        if OfflineComicStore.shared.has(path) { return KHRowDownloadState(kind: .downloaded, pct: 100) }
        if let live = BackgroundDownloadManager.shared.liveStates()[path] {
            switch live.state {
            case "downloading": return KHRowDownloadState(kind: .downloading, pct: live.pct)
            case "failed": return KHRowDownloadState(kind: .failed, pct: 0)
            default: return KHRowDownloadState(kind: .waiting, pct: 0)
            }
        }
        return KHRowDownloadState(kind: .idle, pct: 0)
    }
}

private let khRowGreen = Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255)
private let khRowGold = Color(red: 201 / 255, green: 162 / 255, blue: 39 / 255)

/// One circled row button, matching the series page's circled + / download.
private struct KHRowRing<Content: View>: View {
    var done = false
    var active = false
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .foregroundStyle(done ? khRowGreen : .white)
            .frame(width: 36, height: 36)
            .background(done ? khRowGreen.opacity(0.1) : (active ? Color.white.opacity(0.16) : Color.black.opacity(0.18)), in: Circle())
            .overlay { Circle().strokeBorder(done ? khRowGreen : Color.white.opacity(0.72), lineWidth: 1.5) }
            .contentShape(Circle())
    }
}

/// The row plus its inline info panel.
struct KHIssueRowBlock: View {
    let book: KHBookRow
    let dir: String
    let seriesName: String
    @Binding var expandedPath: String?
    let onOpen: (String) -> Void
    let onCover: (KHBookRow) -> Void
    var subtitle: String? = nil
    var siblingPaths: [String] = []
    var compact: Bool = false

    @ObservedObject private var store = NativeSearchStore.shared
    @State private var dl = KHRowDownloadState()
    @State private var showDoneMenu = false
    @State private var confirmDelete = false

    private var onList: Bool { store.savedList.contains("bk:" + book.path) }
    private var state: KHReadState? { store.readsBooks[book.path] }
    private var expanded: Bool { expandedPath == book.path }
    private var meta: KHIssueMeta? { store.issMeta(forPath: book.path) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { toggleInfo() } label: { rowBody }
                    .buttonStyle(.plain)
                    .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                    .accessibilityHint(expanded ? "Hides issue details" : "Shows issue details")
                actions
            }
            .padding(.leading, compact ? 0 : 16)
            .padding(.trailing, compact ? 0 : 12)
            .padding(.vertical, 10)
            if expanded {
                KHIssueInlineInfo(book: book, dir: dir, seriesName: seriesName,
                                  siblings: siblingPaths, onOpen: onOpen, onCover: onCover)
                    .transition(.opacity)
            }
            Divider().background(Color.white.opacity(0.12))
                .padding(.leading, 76)
        }
        .contextMenu {
            KHIssueMenuItems(book: book, dir: dir, seriesName: seriesName)
        }
        .onAppear { dl = KHRowDownloadState.current(book.path) }
        .onReceive(Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()) { _ in
            let next = KHRowDownloadState.current(book.path)
            if next != dl { dl = next }
        }
        .confirmationDialog(book.t, isPresented: $showDoneMenu, titleVisibility: .visible) {
            Button { onOpen(book.path) } label: { KHMenuLabel("Read", .read) }
            Button(role: .destructive) { confirmDelete = true } label: { KHMenuLabel("Delete Download", .remove) }
            Button(role: .cancel) {} label: { KHMenuLabel("Cancel", .cancel) }
        }
        .alert("Delete \(book.t) from this device?", isPresented: $confirmDelete) {
            Button("Delete Download", role: .destructive) {
                BackgroundDownloadManager.shared.delete(path: book.path)
                dl = KHRowDownloadState.current(book.path)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func toggleInfo() {
        withAnimation(.easeInOut(duration: 0.2)) {
            expandedPath = expanded ? nil : book.path
        }
    }

    private var rowBody: some View {
        let lgy = khLgyTag(book.path)
        let label = khBookLabel(book.path, siblings: siblingPaths, iss: store.iss ?? [:])
        return HStack(spacing: 12) {
            KHRemoteImage(urlString: store.cardCoverURL(k: book.k, v: book.v) ?? store.coverCardURL(path: book.path))
                .frame(width: 48, height: 72)
                .overlay(alignment: .bottom) { KHReadBar(path: book.path, height: 4) }
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(book.t)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if !lgy.isEmpty {
                        Text(lgy)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    if khIssueIsNew(path: book.path, date: meta?.date, state: state) {
                        Text("NEW")
                            .font(.caption2.weight(.bold))
                            .kerning(0.6)
                            .foregroundStyle(Color(red: 0xB3 / 255, green: 0x26 / 255, blue: 0x1E / 255))
                    }
                }
                if !label.isEmpty {
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    if subtitle == nil, let d = meta?.date, !d.isEmpty {
                        Text(String(d.prefix(10)))
                    }
                    if dl.kind == .downloading {
                        Text((subtitle == nil && meta?.date?.isEmpty == false ? "· " : "") + "Downloading \(dl.pct)%").foregroundStyle(khRowGreen)
                    }
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button {
                store.toggleSavedBook(path: book.path)
            } label: {
                KHRowRing {
                    KHFAIcon(def: onList ? KHActionIcon.saved.glyph : KHActionIcon.add.glyph, height: 13)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(onList ? "Remove from My List: \(book.t)" : "Add to My List: \(book.t)")

            Button {
                switch dl.kind {
                case .downloaded:
                    showDoneMenu = true
                case .downloading, .waiting:
                    BackgroundDownloadManager.shared.cancel(path: book.path)
                case .idle, .failed:
                    BackgroundDownloadManager.shared.start(
                        BackgroundDownloadManager.Request(
                            path: book.path, title: book.t, series: seriesName,
                            seriesDir: dir, issueNum: khIssLabel(book.path),
                            coverUrl: store.cardCoverURL(k: book.k, v: book.v) ?? "",
                            smart: false, pages: meta?.pg))
                }
                dl = KHRowDownloadState.current(book.path)
            } label: {
                KHRowRing(done: dl.kind == .downloaded) {
                    switch dl.kind {
                    case .downloaded:
                        KHFAIcon(def: KHActionIcon.downloaded.glyph, height: 14)
                    case .downloading, .waiting:
                        ZStack {
                            Circle().stroke(Color.white.opacity(0.18), lineWidth: 2.5)
                            Circle().trim(from: 0, to: max(0.03, CGFloat(dl.pct) / 100))
                                .stroke(khRowGreen, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            RoundedRectangle(cornerRadius: 1.5).fill(Color.white).frame(width: 8, height: 8)
                        }
                        .padding(3)
                    case .idle, .failed:
                        KHFAIcon(def: KHActionIcon.download.glyph, height: 14)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dl.kind == .downloaded ? "Downloaded: \(book.t)" : "Download \(book.t)")

            Button { toggleInfo() } label: {
                KHRowRing(active: expanded) {
                    KHFAIcon(def: KHActionIcon.details.glyph, height: 14)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Info for \(book.t)")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        }
    }
}


/// Shared expansion state for issue lists outside the series page.
/// Each mounted row has its own identity, so duplicate occurrences of the
/// same issue still expand independently.
final class KHIssueListExpansion: ObservableObject {
    static let shared = KHIssueListExpansion()
    @Published var active: UUID? = nil
}

/// Adapter that gives lists the standard issue row, including its
/// full-screen high-resolution cover viewer.
struct KHIssueListRow: View {
    let path: String
    var title: String? = nil
    var subtitle: String? = nil
    var compact: Bool = false
    var readOrderName: String? = nil
    var readOrderPaths: [String] = []
    var onRead: ((String) -> Void)? = nil

    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var expansion = KHIssueListExpansion.shared
    @State private var identity = UUID()
    @State private var coverBook: KHBookRow? = nil

    private var full: String { khFullPath(path) }

    var body: some View {
        let p = full
        let k = khShortHash(p)
        let dir = khDirOf(p)
        let book = KHBookRow(path: p, t: title ?? khBookName(p), k: k, v: store.covers[k])
        let relDir = dir.hasPrefix(khComicsRoot) ? String(dir.dropFirst(khComicsRoot.count)) : dir
        let series = store.byDir[dir]
        let siblings: [String] = khIsBookFile(p)
            ? (store.issuePathsByDir[relDir] ?? store.issuePathsByDir[dir] ?? [])
            : []
        KHIssueRowBlock(
            book: book, dir: dir,
            seriesName: series?.n ?? String(relDir.split(separator: "/").last ?? ""),
            expandedPath: Binding(
                get: { expansion.active == identity ? p : nil },
                set: { value in expansion.active = value == nil ? nil : identity }),
            onOpen: { opened in
                if let onRead {
                    onRead(opened)
                } else if let readOrderName, !readOrderPaths.isEmpty {
                    khOpenIssueFromOrder(opened, groupName: readOrderName,
                                         paths: readOrderPaths, router: AppRouter.shared)
                } else {
                    khOpenIssue(opened, router: AppRouter.shared) {}
                }
            },
            onCover: { b in coverBook = b },
            subtitle: subtitle, siblingPaths: siblings, compact: compact)
            .fullScreenCover(isPresented: Binding(
                get: { coverBook != nil },
                set: { if !$0 { coverBook = nil } })) {
                if let b = coverBook {
                    KHIssueCoverViewer(book: b) { coverBook = nil }
                }
            }
    }
}

/// A single comic listed among series is an issue row. Multi-issue series
/// and magazines keep their normal navigation.
func khSingleIssuePath(count: Int, first: String?, magazine: Bool) -> String? {
    guard count == 1, !magazine, let first, !first.isEmpty else { return nil }
    return khFullPath(first)
}

struct KHSingleSeriesListItem<Content: View>: View {
    let count: Int
    let first: String?
    let magazine: Bool
    var subtitle: String? = nil
    var compact: Bool = true
    @ViewBuilder var content: () -> Content

    var body: some View {
        if let path = khSingleIssuePath(count: count, first: first, magazine: magazine) {
            KHIssueListRow(path: path, subtitle: subtitle, compact: compact)
        } else {
            content()
        }
    }
}

/// v5: reading status shows only as a bar along the bottom edge of the cover.
/// Full-width green when read, gold filled to the fraction read when partly
/// read (faint dark track behind), nothing when unread.
struct KHReadBar: View {
    let path: String
    var height: CGFloat = 4
    @ObservedObject private var store = NativeSearchStore.shared

    var body: some View {
        let st = store.readsBooks[path]
        if let st, st.done {
            Rectangle().fill(Color(red: 0x34 / 255, green: 0xC7 / 255, blue: 0x59 / 255))
                .frame(height: height)
        } else if let st, st.page > 1 {
            let frac: CGFloat = st.pages > 0 ? max(0.03, min(1, CGFloat(st.page) / CGFloat(st.pages))) : 0.05
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.black.opacity(0.45))
                    Rectangle().fill(Color(red: 0xC9 / 255, green: 0xA2 / 255, blue: 0x27 / 255))
                        .frame(width: geo.size.width * frac)
                }
            }
            .frame(height: height)
        }
    }
}

/// NEW: released within the past 30 days (by calendar day) and not started or read.
func khIssueIsNew(path: String, date: String?, state: KHReadState?) -> Bool {
    if let state, state.done || state.page > 1 { return false }
    guard let date, date.count >= 7 else { return false }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM-dd"
    let ds = date.count == 7 ? String(date.prefix(7)) + "-01" : String(date.prefix(10))
    guard let d = f.date(from: ds) else { return false }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 999
    return days >= -2 && days <= 30
}

/// Inline issue info under the row.
struct KHIssueInlineInfo: View {
    let book: KHBookRow
    let dir: String
    let seriesName: String
    let siblings: [String]
    let onOpen: (String) -> Void
    let onCover: (KHBookRow) -> Void
    @ObservedObject private var store = NativeSearchStore.shared

    private var meta: KHIssueMeta? { store.issMeta(forPath: book.path) }
    private var state: KHReadState? { store.readsBooks[book.path] }

    private var creatorNames: [String] {
        var names = Set(store.kdCreators.map { $0.name })
        for n in store.variantArtists.keys { names.insert(n) }
        return Array(names)
    }

    private var kicker: String {
        let pub = store.byDir[dir]?.p ?? ""
        let no = khIssLabel(book.path)
        let issue = no.hasPrefix("#") ? "Issue " + no : no
        return [pub, issue].filter { !$0.isEmpty }.joined(separator: " · ").uppercased()
    }

    private var title: String {
        var t = book.t
        if let r = t.range(of: #"\s*#.*$"#, options: .regularExpression) { t.removeSubrange(r) }
        return khPlain(t)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                Button { onCover(book) } label: {
                    KHRemoteImage(urlString: store.coverCardURL(path: book.path)
                        ?? store.cardCoverURL(k: book.k, v: book.v))
                        .frame(width: 128, height: 194)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View the full-size cover of \(book.t)")
                VStack(alignment: .leading, spacing: 6) {
                    if !kicker.isEmpty {
                        Text(kicker)
                            .font(.caption.weight(.semibold))
                            .kerning(1.2)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Text(title)
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .padding(.bottom, 6)
                    if let w = meta?.w, !w.isEmpty { line("Written by", w, link: true) }
                    if let a = meta?.a, !a.isEmpty { line("Art by", a, link: true) }
                    if let c = meta?.cover, !c.isEmpty { line("Cover by", c, link: true) }
                    if let d = meta?.date, !d.isEmpty { line("Released", khFullDate(d), link: false) }
                }
                Spacer(minLength: 0)
            }
            if let b = meta?.blurb, !b.isEmpty {
                Text(b)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.86))
            }
            HStack(spacing: 10) {
                Button { onOpen(book.path) } label: {
                    Text(state?.done == true ? "Read Again" : (state?.page ?? 0) > 1 ? "Continue Reading" : "Read Issue")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 46)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    Task { await store.setReads(paths: [book.path], read: state?.done != true) }
                } label: {
                    KHActionLabel(state?.done == true ? "Mark as Unread" : "Mark as Read", KHActionIcon.mark(state?.done == true))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 46)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 16)
        .background(Color.white.opacity(0.035))
    }

    private func line(_ label: String, _ value: String, link: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 84, alignment: .leading)
            if link {
                KHCredText(text: value, names: creatorNames, role: khCreatorRoleLabel(label), subtleUnderline: true)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
            } else {
                Text(value)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
            }
        }
    }
}

func khFullDate(_ iso: String) -> String {
    let inFmt = DateFormatter()
    inFmt.locale = Locale(identifier: "en_US_POSIX")
    inFmt.timeZone = TimeZone(secondsFromGMT: 0)
    inFmt.dateFormat = iso.count == 7 ? "yyyy-MM" : "yyyy-MM-dd"
    guard let d = inFmt.date(from: String(iso.prefix(iso.count == 7 ? 7 : 10))) else { return iso }
    let out = DateFormatter()
    out.locale = Locale(identifier: "en_US")
    out.timeZone = TimeZone(secondsFromGMT: 0)
    out.dateFormat = iso.count == 7 ? "MMMM yyyy" : "MMMM d, yyyy"
    return out.string(from: d)
}

/// Full-screen high-resolution cover viewer with Save Image.
struct KHIssueCoverViewer: View {
    let book: KHBookRow
    let onClose: () -> Void
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var full: UIImage? = nil
    @State private var loading = true
    @State private var saving = false
    @State private var saveError = false
    @State private var shareItems: [Any]? = nil
    var layoutTestInsets: EdgeInsets? = nil

    private func viewerInsets(_ proxy: GeometryProxy) -> UIEdgeInsets {
        if let t = layoutTestInsets {
            return UIEdgeInsets(top: t.top, left: t.leading, bottom: t.bottom, right: t.trailing)
        }
        // Add only the overlap between this view and the unsafe regions.
        // If SwiftUI already placed the view inside the safe area, nothing
        // more is added.
        var insets = UIEdgeInsets.zero
        if let window = KHSearchNavigation.currentWindow() {
            // Compare the viewer's actual position with the window's safe
            // rectangle, including presentations that extend under the status bar.
            let frame = proxy.frame(in: .global)
            let safe = window.bounds.inset(by: window.safeAreaInsets)
            insets.top = max(insets.top, safe.minY - frame.minY)
            insets.left = max(insets.left, safe.minX - frame.minX)
            insets.bottom = max(insets.bottom, frame.maxY - safe.maxY)
            insets.right = max(insets.right, frame.maxX - safe.maxX)
            if let reading = router.systemBarReading, reading.form == .sidebar {
                if reading.side == .trailing {
                    insets.right = max(insets.right, frame.maxX - (window.bounds.maxX - reading.occupiedStrip))
                } else if reading.side == .leading {
                    insets.left = max(insets.left, window.bounds.minX + reading.occupiedStrip - frame.minX)
                }
            }
        }
        return insets
    }

    private var coverCredit: String? {
        if let c = store.issMeta(forPath: book.path)?.cover, !c.isEmpty { return c }
        #if DEBUG && targetEnvironment(simulator)
        if layoutTestInsets != nil { return "Scott McKowen" }
        #endif
        return nil
    }

    private func fittedSize(_ image: CGSize, in available: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0,
              available.width > 0, available.height > 0 else { return .zero }
        let scale = min(available.width / image.width, available.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    var body: some View {
        GeometryReader { outer in
            let insets = viewerInsets(outer)
            let compact = outer.size.height < 500
            let gap: CGFloat = compact ? 10 : 16
            ZStack {
                Color(red: 5 / 255, green: 5 / 255, blue: 7 / 255)
                VStack(spacing: gap) {
                    HStack(spacing: 8) {
                        Button(action: onClose) {
                            KHFAIcon(def: KHActionIcon.cancel.glyph, height: 17)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .overlay { Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5) }
                        }
                        .accessibilityLabel("Close")
                        .khCoverViewerProbe("close")
                        VStack(spacing: 2) {
                            Text(book.t)
                                .font(.headline)
                                .foregroundStyle(.white)
                                .lineLimit(compact ? 1 : 2)
                                .minimumScaleFactor(0.65)
                            if let c = coverCredit {
                                Text("Cover by \(c)")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .khCoverViewerProbe("title")
                        Color.clear.frame(width: 44, height: 44)
                    }
                    .padding(.horizontal, 14)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(2)

                    GeometryReader { stage in
                        let available = CGSize(width: max(0, stage.size.width - 32),
                                               height: max(0, stage.size.height))
                        let fitted = fittedSize(full?.size ?? CGSize(width: 2, height: 3), in: available)
                        ZStack {
                            if let full {
                                Image(uiImage: full)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: fitted.width, height: fitted.height)
                                    .clipped()
                                    .khCoverViewerProbe("cover")
                            } else {
                                KHRemoteImage(urlString: store.coverCardURL(path: book.path)
                                    ?? store.cardCoverURL(k: book.k, v: book.v),
                                    contentMode: .fit)
                                    .frame(width: fitted.width, height: fitted.height)
                                    .clipped()
                                    .khCoverViewerProbe("cover")
                            }
                            if loading { ProgressView().tint(.white) }
                        }
                        .frame(width: stage.size.width, height: stage.size.height)
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .clipped()
                    .layoutPriority(0)

                    Button { save() } label: {
                        HStack(spacing: 8) {
                            if saving {
                                ProgressView().tint(.black)
                            } else {
                                KHFAIcon(def: KHActionIcon.saveImage.glyph, height: 17)
                            }
                            Text("Save Image").lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 28)
                        .frame(minHeight: 46)
                        .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    .accessibilityLabel(saving ? "Saving full-resolution image" : "Save Image")
                    .khCoverViewerProbe("save")
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(2)
                }
                .padding(.top, max(0, insets.top) + (compact ? 6 : 10))
                .padding(.bottom, max(0, insets.bottom) + (compact ? 8 : 12))
                .padding(.leading, max(0, insets.left))
                .padding(.trailing, max(0, insets.right))
                .frame(width: outer.size.width, height: outer.size.height)
            }
            .frame(width: outer.size.width, height: outer.size.height)
        }
        .ignoresSafeArea(layoutTestInsets == nil ? .container : [], edges: .all)
        .task {
            #if DEBUG && targetEnvironment(simulator)
            if layoutTestInsets != nil {
                let args = ProcessInfo.processInfo.arguments
                if let i = args.firstIndex(of: "-ComicsCoverViewerImage"), i + 1 < args.count,
                   let image = UIImage(contentsOfFile: args[i + 1]) {
                    full = image
                } else {
                    full = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 612)).image { ctx in
                        UIColor(red: 0.35, green: 0.08, blue: 0.08, alpha: 1).setFill()
                        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 612))
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: UIFont.boldSystemFont(ofSize: 34),
                            .foregroundColor: UIColor.white
                        ]
                        ("Marvel 1602\n#1" as NSString).draw(
                            in: CGRect(x: 30, y: 40, width: 340, height: 120), withAttributes: attrs)
                    }
                }
                loading = false
                return
            }
            #endif
            if let u = khGalleryHiresURL(path: book.path, size: "full"),
               let req = store.imageRequest(u),
               let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let img = UIImage(data: data) {
                full = img
            }
            loading = false
        }
        .sheet(isPresented: Binding(get: { shareItems != nil }, set: { if !$0 { shareItems = nil } })) {
            if let shareItems { KHShareSheet(items: shareItems) }
        }
        .alert("Couldn't Save the Full-Resolution Cover", isPresented: $saveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The full-resolution image could not be downloaded. Try Save Image again.")
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            let file = await KHGallerySave.fullResFile(path: book.path, variantURL: "", name: book.t)
            await MainActor.run {
                saving = false
                if let file { shareItems = [file] } else { saveError = true }
            }
        }
    }
}
