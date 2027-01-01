import PDFKit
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
                                    card(item, artist: artist, natural: set.cols == 0)
                                }
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 8) {
                                    ForEach(Array(set.items.enumerated()), id: \.offset) { _, item in
                                        card(item, artist: artist, natural: set.cols == 0)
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

    private func card(_ item: KHCXItem, artist: String, natural: Bool = true) -> some View {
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
            Group {
                if natural {
                    KHNaturalStripImage(urlString: img.isEmpty ? nil : img, height: 186)
                } else {
                    KHRemoteImage(urlString: img.isEmpty ? nil : img, contentMode: .fit)
                        .aspectRatio(2 / 3, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                }
            }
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


// MARK: - High-resolution gallery covers (CB-170)
//
// The gallery shows the small card cover instantly, then swaps in the
// server's display version (~1600 px tall, /api/cover?s=hi). Save Image
// always fetches the full-resolution cover (/api/cover?s=full, page 1 at
// 300 dpi). Both are rendered once per file revision on the server and
// cached, so repeats cost no Dropbox fetch. Connecting-variant entries
// use the variant image's full-size source (wikia "original").

func khGalleryHiresURL(path: String, size: String) -> String? {
    guard !path.isEmpty else { return nil }
    let k = khShortHash(path)
    var u = khSiteOrigin + "/api/cover?k=" + k + "&s=" + size
    // .urlQueryAllowed leaves "&" raw, and every library path contains "Fun & Games".
    var comps = URLComponents()
    comps.queryItems = [URLQueryItem(name: "path", value: path)]
    if let enc = comps.percentEncodedQuery?.dropFirst(5) {
        u += "&path=" + enc
    }
    return u
}

func khVariantOriginalURL(_ u: String) -> String {
    guard let r = u.range(of: "/revision/latest") else { return u }
    return String(u[..<r.lowerBound]) + "/revision/latest?format=original"
}

func khIsVariantImage(_ u: String) -> Bool {
    !u.isEmpty && !u.contains("/api/cover") && (u.hasPrefix("http://") || u.hasPrefix("https://"))
}


enum KHGalleryPageRender {
    static func jpeg(path: String, full: Bool) async -> Data? {
        guard let url = khGalleryHiresURL(path: path, size: "page") else { return nil }
        guard let req = NativeSearchStore.shared.imageRequest(url) else { return nil }
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return nil }
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 { return nil }
        guard let doc = PDFDocument(data: data), let page = doc.page(at: 0) else { return nil }
        let box = page.bounds(for: .mediaBox)
        guard box.height > 1, box.width > 1 else { return nil }
        var scale = full ? (300.0 / 72.0) : (1600.0 / box.height)
        if full {
            let longest = max(box.width, box.height) * scale
            if longest > 4200 { scale *= 4200 / longest }
        }
        let size = CGSize(width: box.width * scale, height: box.height * scale)
        let image = page.thumbnail(of: size, for: .mediaBox)
        guard let jpeg = image.jpegData(compressionQuality: 0.9) else { return nil }
        let rev = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "x-cover-rev") ?? ""
        Task { await upload(path: path, size: full ? "full" : "hi", rev: rev, jpeg: jpeg) }
        return jpeg
    }

    static func upload(path: String, size: String, rev: String, jpeg: Data) async {
        guard var url = khGalleryHiresURL(path: path, size: size) else { return }
        if !rev.isEmpty { url += "&rev=" + rev }
        guard var req = NativeSearchStore.shared.imageRequest(url) else { return }
        req.httpMethod = "POST"
        req.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        req.httpBody = jpeg
        _ = try? await URLSession.shared.data(for: req)
    }
}

/// Small cover first, large display version swapped in when it arrives.
struct KHGalleryCoverImage: View {
    let small: String?
    let large: String?
    /// Book path, used to render the cached one-page PDF when the large JPEG is unavailable.
    var path: String = ""
    /// Only the current cover and its neighbours load the large version.
    var loadLarge: Bool = true
    @State private var smallImage: UIImage? = nil
    @State private var largeImage: UIImage? = nil

    var body: some View {
        ZStack {
            if let img = largeImage ?? smallImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(Color.secondary.opacity(0.15))
                    .aspectRatio(2 / 3, contentMode: .fit)
            }
        }
        .task(id: (small ?? "") + "|" + (large ?? "") + (loadLarge ? "|1" : "|0")) {
            smallImage = nil
            largeImage = nil
            if let small {
                smallImage = await withCheckedContinuation { cont in
                    KHImageLoader.shared.load(small, maxPixelSize: 700) { cont.resume(returning: $0) }
                }
            }
            guard loadLarge, let large, large != small else { return }
            let hi: UIImage? = await withCheckedContinuation { cont in
                KHImageLoader.shared.load(large, maxPixelSize: 1800) { cont.resume(returning: $0) }
            }
            if let hi, !Task.isCancelled { largeImage = hi; return }
            guard !path.isEmpty, !khIsVariantImage(large) else { return }
            if let data = await KHGalleryPageRender.jpeg(path: path, full: false), let rendered = UIImage(data: data), !Task.isCancelled {
                largeImage = rendered
            }
        }
    }
}

/// Downloads the full-resolution bytes and writes them to a temp file so
/// the share sheet saves the original JPEG, not a re-encoded copy.
enum KHGallerySave {
    /// Full-resolution bytes only. A variant uses that variant's
    /// original image, never the displayed copy. An ordinary cover
    /// uses /api/cover?s=full, then a 300 dpi render of s=page.
    /// The whole attempt is retried once. Nothing smaller is returned.
    static func fullResFile(path: String, variantURL: String, name: String) async -> URL? {
        if let file = await fullResOnce(path: path, variantURL: variantURL, name: name) { return file }
        return await fullResOnce(path: path, variantURL: variantURL, name: name)
    }

    private static func fullResOnce(path: String, variantURL: String, name: String) async -> URL? {
        let store = NativeSearchStore.shared
        var rendered: Data? = nil
        if khIsVariantImage(variantURL) {
            let original = khVariantOriginalURL(variantURL)
            if let req = store.imageRequest(original),
               let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               UIImage(data: data) != nil {
                rendered = data
            }
        } else {
            if let full = khGalleryHiresURL(path: path, size: "full"),
               let req = store.imageRequest(full),
               let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               UIImage(data: data) != nil {
                rendered = data
            }
            if rendered == nil, !path.isEmpty {
                rendered = await KHGalleryPageRender.jpeg(path: path, full: true)
            }
        }
        if let data = rendered {
            let safe = name.replacingOccurrences(of: "/", with: " ")
            let dir = FileManager.default.temporaryDirectory
            let file = dir.appendingPathComponent(safe + " cover.jpg")
            do {
                try data.write(to: file, options: .atomic)
                return file
            } catch { return nil }
        }
        return nil
    }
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
        if khIsVariantImage(e.img) { return e.img }
        return store.coverCardURL(path: e.path) ?? store.coverURL(path: e.path)
    }
    private func largeURL(_ e: KHCXGalleryEntry) -> String? {
        if khIsVariantImage(e.img) { return khVariantOriginalURL(e.img) }
        return khGalleryHiresURL(path: e.path, size: "hi")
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
                        KHGalleryCoverImage(small: imageURL(e), large: largeURL(e), path: e.path, loadLarge: abs(i - index) <= 1)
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
                            if savingImage {
                                ProgressView()
                                    .tint(.white)
                                    .frame(minWidth: 72, minHeight: 18)
                            } else {
                                Text("Save Image")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                        .disabled(savingImage)
                        .accessibilityLabel(savingImage ? "Saving full-resolution image" : "Save Image")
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
        .alert("Couldn’t Save the Full-Resolution Cover", isPresented: $saveImageError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The full-resolution image could not be downloaded. Try Save Image again.")
        }
    }

    @State private var savingImage = false
    @State private var saveImageError = false

    private func saveImage(_ e: KHCXGalleryEntry) {
        guard !savingImage else { return }
        savingImage = true
        saveImageError = false
        let name = bookName(e.path)
        Task {
            let file = await KHGallerySave.fullResFile(path: e.path, variantURL: e.img, name: name)
            await MainActor.run {
                savingImage = false
                if let file {
                    shareItems = [file]
                } else {
                    saveImageError = true
                }
            }
        }
    }
}


/// A horizontal strip cover: fixed height, width from the image's
/// own aspect ratio, fully visible, so the next cover starts after
/// this one with the row gap instead of overlapping it.
struct KHNaturalStripImage: View {
    let urlString: String?
    var height: CGFloat = 138
    @State private var image: UIImage? = nil

    private var ratio: CGFloat {
        guard let image, image.size.height > 1, image.size.width > 1 else { return 2.0 / 3.0 }
        return image.size.width / image.size.height
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Rectangle().fill(Color.secondary.opacity(0.15))
            }
        }
        .frame(width: max(1, height * ratio), height: height)
        .clipped()
        .task(id: urlString) {
            image = nil
            guard let urlString else { return }
            image = await withCheckedContinuation { cont in
                KHImageLoader.shared.load(urlString, maxPixelSize: 700) { cont.resume(returning: $0) }
            }
        }
    }
}
