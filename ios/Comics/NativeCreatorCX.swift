import SwiftUI
import UIKit

// MARK: - Connecting-cover sets on creator pages
//
// The web's CX artist pages (home.js renderConnecting / cxSetHtml)
// in native form: for the 11 CX_SETS artists, their curated
// connecting-cover sets sit on the creator page in Todd Nauck's
// format — no "Connecting Covers" header; each set is its title
// ("<Name> Connecting Variants" unless the set carries its own)
// plus the issue count, a "Download Connected Image" button when
// the set has a panorama (all but the nodl sets), and the actual
// covers in a strip (124pt cards, 2px apart; a set with cols > 0
// lays out as a grid with that many columns instead). A card shows
// the variant cover image, falling back to the book's own cover;
// books not in the library are dimmed and inert, as on the web.
// Tapping an owned card opens the Cover Flow at that cover when
// the book is in the artist's gallery list, else opens the book —
// the web's two card kinds.

struct KHCXSetsSection: View {
    let name: String
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var flow: KHCXGalleryRequest? = nil
    @State private var shareItems: [Any]? = nil

    private var artist: String? {
        khCXArtist(forName: name, alias: store.cxAlias)
    }
    private var sets: [KHCXSet] {
        guard let artist else { return [] }
        return store.cxArtists[artist] ?? []
    }
    private var gallery: [KHCXGalleryEntry] {
        guard let artist else { return [] }
        // galList(name) = creatorIndex covers: the books whose
        // COVER credit names the artist, full paths, natural sort.
        let credited: [String] = {
            guard let iss = store.iss else { return [] }
            return iss.filter { _, meta in
                khCreditMatch(meta.cover, name: artist)
            }.map { khFullPath($0.key) }
            .sorted(by: khNatLess)
        }()
        return khCXGalleryList(sets: sets, creditedPaths: credited) { path in
            // iss is keyed by library-relative path; gallery paths
            // are full.
            store.iss?[String(path.dropFirst(khComicsRoot.count))] != nil
        }
    }

    var body: some View {
        if let artist, !sets.isEmpty {
            ForEach(sets, id: \.id) { set in
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(khCXDisplayTitle(set))
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text(khCXIssuesWord(set.items.count))
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.6))
                            Spacer()
                        }
                        if let note = set.note, !note.isEmpty {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        if !set.nodl {
                            Button {
                                downloadPanorama(set)
                            } label: {
                                Text("Download Connected Image")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(.white)
                        }
                        if set.cols > 0 {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2),
                                                     count: set.cols),
                                      spacing: 2) {
                                ForEach(Array(set.items.enumerated()), id: \.offset) { _, item in
                                    card(item, artist: artist)
                                }
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 2) {
                                    ForEach(Array(set.items.enumerated()), id: \.offset) { _, item in
                                        card(item, artist: artist)
                                            .frame(width: 124)
                                    }
                                }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 16))
                }
            }
            .fullScreenCover(item: $flow) { req in
                KHCXGalleryView(artist: artist, entries: req.entries, start: req.index)
            }
            .sheet(isPresented: Binding(get: { shareItems != nil },
                                         set: { if !$0 { shareItems = nil } })) {
                if let shareItems {
                    KHShareSheet(items: shareItems)
                }
            }
        }
    }

    private func card(_ item: KHCXItem, artist: String) -> some View {
        let full = khLibraryPath(forVariantRel: item.relPath)
        // iss is keyed by the library-relative path.
        let owned = store.iss?[item.relPath] != nil
        let img = item.imageURL.flatMap { $0.isEmpty ? nil : $0 }
            ?? store.coverCardURL(path: full) ?? store.coverURL(path: full) ?? ""
        return Button {
            let gi = khCXGalleryIndex(gallery, path: full, img: (item.imageURL ?? ""))
            if gi >= 0 {
                flow = KHCXGalleryRequest(entries: gallery, index: gi)
            } else {
                _ = router.presentNativeIssue(full)
            }
        } label: {
            KHRemoteImage(urlString: img.isEmpty ? nil : img)
                .aspectRatio(2 / 3, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .clipped()
                .accessibilityLabel(item.label + " Variant Cover")
        }
        .buttonStyle(.plain)
        .disabled(!owned)
        .opacity(owned ? 1 : 0.45)
    }

    /// The web's Download Connected Image: GET
    /// /api/connecting-panorama?id=<set>&download=1. Native saves
    /// through the standard share sheet (Save Image / Save to
    /// Files), the iOS equivalent of the web download.
    private func downloadPanorama(_ set: KHCXSet) {
        let urlString = khSiteOrigin + "/api/connecting-panorama?id="
            + (set.id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? set.id)
            + "&download=1"
        Task {
            guard let req = store.imageRequest(urlString),
                  let (data, _) = try? await URLSession.shared.data(for: req),
                  let img = UIImage(data: data) else { return }
            await MainActor.run { shareItems = [img] }
        }
    }
}

struct KHCXGalleryRequest: Identifiable {
    let id = UUID()
    var entries: [KHCXGalleryEntry]
    var index: Int
}

struct KHShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - Cover Flow
//
// The web's cover gallery (openGallery) in native form: a
// full-screen pager over the artist's covers — connecting
// variants first — with the artist's name and "i / N" at the top,
// the book's name under the cover, and the web's three actions:
// View Series, My List (the book entry), Save Image. Covers use
// the variant image when the entry carries one, else the book's
// own cover (the web's heroArt fallback).

struct KHCXGalleryView: View {
    let artist: String
    let entries: [KHCXGalleryEntry]
    @State private var index: Int
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.dismiss) private var dismiss
    @State private var shareItems: [Any]? = nil

    init(artist: String, entries: [KHCXGalleryEntry], start: Int) {
        self.artist = artist
        self.entries = entries
        _index = State(initialValue: min(max(0, start), max(0, entries.count - 1)))
    }

    private var entry: KHCXGalleryEntry? {
        entries.indices.contains(index) ? entries[index] : nil
    }
    private func imageURL(_ e: KHCXGalleryEntry) -> String? {
        if !e.img.isEmpty { return e.img }
        return store.coverCardURL(path: e.path) ?? store.coverURL(path: e.path)
    }
    private func bookName(_ path: String) -> String {
        (path as NSString).lastPathComponent
            .replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive])
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 12) {
                HStack {
                    Button { dismiss() } label: {
                        KHFAIcon(def: KHFA.xmark, height: 16)
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Close")
                    Spacer()
                    Text(artist)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Text(entries.isEmpty ? "" : "\(index + 1) / \(entries.count)")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                        // Item 1: the counter never wraps —
                        // one line, sized to its content.
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 72, alignment: .trailing)
                }
                .padding(.horizontal, 12)

                TabView(selection: $index) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { i, e in
                        KHRemoteImage(urlString: imageURL(e))
                            .aspectRatio(2 / 3, contentMode: .fit)
                            .padding(.horizontal, 28)
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                if let entry {
                    Text(bookName(entry.path))
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    HStack(spacing: 12) {
                        Button {
                            let dir = (entry.path as NSString).deletingLastPathComponent
                            dismiss()
                            if !router.presentNativeSeries(dir) {
                                router.openFromNativeExplore(["kind": "series", "dir": dir]) { _ in }
                            }
                        } label: {
                            Text("View Series")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white)
                        .foregroundStyle(.black)

                        Button {
                            store.toggleSavedBook(path: entry.path)
                        } label: {
                            HStack(spacing: 6) {
                                KHFAIcon(def: khIsOnList(store.savedList, path: entry.path)
                                         ? KHFA.check : KHFA.plus, height: 13)
                                Text(khIsOnList(store.savedList, path: entry.path) ? "On My List" : "My List")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)

                        Button {
                            saveImage(entry)
                        } label: {
                            Text("Save Image")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                    .padding(.bottom, 10)
                }
            }
        }
        .sheet(isPresented: Binding(get: { shareItems != nil },
                                     set: { if !$0 { shareItems = nil } })) {
            if let shareItems {
                KHShareSheet(items: shareItems)
            }
        }
    }

    private func saveImage(_ e: KHCXGalleryEntry) {
        guard let urlString = imageURL(e),
              let req = store.imageRequest(urlString) else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let img = UIImage(data: data) else { return }
            await MainActor.run { shareItems = [img] }
        }
    }
}
