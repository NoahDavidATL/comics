import SwiftUI
import UIKit

// MARK: - Native Cover Flow (Dec 30 2026)
//
// The web's Cover Flow (openGallery / cfMount), natively:
// full-screen large covers, swipeable in order, with the
// current cover's title and position, tapping the cover
// through to its issue (or event). One reusable surface for
// every web entry point: series pages (all issue covers),
// the issue page's cover, event pages (owned parts), creator
// pages (variant covers + connecting-variant sets), Home's
// cover-artist rows and Explore's Years event flow.

struct KHCoverFlowItem: Identifiable, Equatable {
    var id: String { (eventId ?? "") + "|" + path }
    /// The library issue path ("" when the item is not an
    /// issue — e.g. an event in the Years flow).
    var path: String
    var title: String
    /// Direct art URL when the cover is not a library cover
    /// (variant images); otherwise the path's cover is used.
    var imageURL: String? = nil
    /// Event items open the event page on selection.
    var eventId: String? = nil
    /// Reading-order child-group items open that group's page.
    var orderGroupIndex: Int? = nil
    /// Topic items open the topic page with this pattern.
    var topicRx: String? = nil
    /// Chapter items carry their curated chapter id (the
    /// character page scrolls to the chapter on selection).
    var chapterId: String? = nil
}

struct KHCoverFlowView: View {
    let items: [KHCoverFlowItem]
    let onSelect: (KHCoverFlowItem) -> Void
    @State private var index: Int
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = NativeSearchStore.shared
    @ObservedObject private var router = AppRouter.shared
    @State private var shareItems: [Any]? = nil

    init(items: [KHCoverFlowItem], startIndex: Int = 0,
         onSelect: @escaping (KHCoverFlowItem) -> Void) {
        self.items = items
        self.onSelect = onSelect
        _index = State(initialValue: min(max(0, startIndex), max(0, items.count - 1)))
    }

    private var current: KHCoverFlowItem? {
        items.indices.contains(index) ? items[index] : nil
    }

    /// Issue items (a real library path, not an event / order /
    /// chapter jump) carry the same action row the creator
    /// Cover Flow has (item 2): View Series, + My List,
    /// Save Image.
    private var currentIsIssue: Bool {
        guard let c = current else { return false }
        return !c.path.isEmpty && c.eventId == nil
            && c.orderGroupIndex == nil && c.chapterId == nil
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if items.isEmpty {
                Text("No covers to show")
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                TabView(selection: $index) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                        KHRemoteImage(urlString: item.imageURL
                            ?? (item.path.isEmpty ? nil
                                : store.coverCardURL(path: item.path) ?? store.coverURL(path: item.path)))
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.horizontal, 20)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if i == index { onSelect(item) }
                            }
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            VStack {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(current?.title ?? "")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if !items.isEmpty {
                            Text("\(index + 1) of \(items.count)")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        KHFAIcon(def: KHFA.xmark, height: 18)
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Close Cover Flow")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                Spacer()
                // Item 2: the action row for issue covers —
                // the same three actions as the creator-page
                // gallery (View Series / My List / Save Image).
                if currentIsIssue, let item = current {
                    HStack(spacing: 12) {
                        Button {
                            let dir = (item.path as NSString).deletingLastPathComponent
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
                            store.toggleSavedBook(path: item.path)
                        } label: {
                            HStack(spacing: 6) {
                                KHFAIcon(def: khIsOnList(store.savedList, path: item.path)
                                         ? KHFA.check : KHFA.plus, height: 13)
                                Text(khIsOnList(store.savedList, path: item.path) ? "On My List" : "My List")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)

                        Button {
                            saveImage(item)
                        } label: {
                            Text("Save Image")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                    .padding(.bottom, 14)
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

    private func saveImage(_ item: KHCoverFlowItem) {
        let urlString = item.imageURL
            ?? (item.path.isEmpty ? nil
                : store.coverCardURL(path: item.path) ?? store.coverURL(path: item.path))
        guard let urlString, let req = store.imageRequest(urlString) else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let img = UIImage(data: data) else { return }
            await MainActor.run { shareItems = [img] }
        }
    }
}
