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

/// The compact INLINE Cover Flow — the web's cf-mid in the
/// character page's appearances row (Item F, Dec 30): the
/// current event's cover flat in the center, the previous
/// and next events' covers angled at the sides. Swiping
/// moves between events; tapping the center cover selects
/// it (the caller switches to Events mode and scrolls to
/// that event, as the web's onSelect does); tapping a side
/// cover moves it to the center.
struct KHInlineCoverFan: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        let coverURL: String?
    }
    let items: [Item]
    let onSelect: (Item) -> Void
    @State private var index: Int

    init(items: [Item], startIndex: Int, onSelect: @escaping (Item) -> Void) {
        self.items = items
        self.onSelect = onSelect
        _index = State(initialValue: min(max(0, startIndex), max(0, items.count - 1)))
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if index + 1 < items.count {
                    cover(items[index + 1], angle: 14, xOff: 30, z: 1)
                }
                if index - 1 >= 0 {
                    cover(items[index - 1], angle: -14, xOff: -30, z: 1)
                }
                if items.indices.contains(index) {
                    cover(items[index], angle: 0, xOff: 0, z: 2)
                }
            }
            .frame(height: 96)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onEnded { v in
                        withAnimation(.easeOut(duration: 0.18)) {
                            if v.translation.width < -30, index + 1 < items.count {
                                index += 1
                            } else if v.translation.width > 30, index > 0 {
                                index -= 1
                            }
                        }
                    })
            Text("Events").font(.caption.bold())
                .foregroundStyle(.white.opacity(0.7))
        }
        .accessibilityLabel("Events Cover Flow")
    }

    private func cover(_ item: Item, angle: Double, xOff: CGFloat, z: Double) -> some View {
        KHRemoteImage(urlString: item.coverURL)
            .frame(width: 54, height: 81)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .rotationEffect(.degrees(angle))
            .offset(x: xOff)
            .zIndex(z)
            .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 2)
            .onTapGesture {
                if angle == 0 {
                    onSelect(item)
                } else if let i = items.firstIndex(where: { $0.id == item.id }) {
                    withAnimation(.easeOut(duration: 0.18)) { index = i }
                }
            }
    }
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
