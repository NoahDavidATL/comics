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


// MARK: - Character page Cover Flow (web cfMount, compact)
//
// The web character page puts a compact Cover Flow between the
// First Appearance and Latest Appearance tiles: one flat cover
// in the center, the neighbors turned away in perspective with
// a short reflection underneath, then ‹ dots › and a readout of
// the centered event (title, years · issue count). Sizing
// follows the web's compact measure(): on a phone the center
// cover and both side tiles share one cover width.

struct KHCompactCoverFlowGeom: Equatable {
    var cw: CGFloat
    var ch: CGFloat
    var pc: CGFloat
    var x1: CGFloat
    var x2: CGFloat
    var x3: CGFloat
    var reflH: CGFloat
    var stageH: CGFloat
    var pxPerCover: CGFloat
    var fadeStart: CGFloat
    var fadeEnd: CGFloat
    var three: Bool
}

func khCompactCoverFlowGeom(rowW: CGFloat, hasLeft: Bool, hasRight: Bool) -> KHCompactCoverFlowGeom {
    let three = rowW < 500
    let gap: CGFloat = three ? 10 : 7
    let edge: CGFloat = 2
    let a1 = 50.0, a2 = 56.0
    let s1 = 0.87, s2 = 0.8
    let pcf = 2.6
    let stageGuess = rowW
    let cw0 = max(36, min(three ? 150 : 92, floor((stageGuess - 2 * edge - (three ? 2 : 4) * gap) / (three ? 1.75 : 2.3))))
    let pc = (cw0 * 1.5 * pcf).rounded()
    func foot(_ w: Double, _ a: Double) -> Double {
        let t = a * .pi / 180
        let hw = w / 2
        let l = (hw * cos(t)) / (1 + (hw * sin(t)) / pc)
        let rr = (hw * cos(t)) / (1 - (hw * sin(t)) / pc)
        return (l + rr) * (three ? 1.27 : 1.12)
    }
    let unit = three ? foot(1, a1) * s1 : foot(1, a1) * s1 + foot(1, a2) * s2
    let outerExtra: Double = three ? 0 : 14
    let sideCount = (hasLeft ? 1 : 0) + (hasRight ? 1 : 0)
    let rowGap = 6.0
    var cw = 36.0
    var w = 36.0
    while w <= 124 {
        let stw = Double(rowW) - Double(sideCount) * w - Double(sideCount) * rowGap
        let need = w * (1 + 2 * unit) + 2 * Double(edge) + (three ? 2 : 4) * Double(gap) + (three ? 0 : 2 * outerExtra)
        if stw >= need { cw = w } else { break }
        w += 1
    }
    let ch = (cw * 1.5).rounded()
    let w1 = foot(cw * s1, a1)
    let w2 = foot(cw * s2, a2)
    let x1 = cw / 2 + Double(gap) + w1 / 2
    let x2 = x1 + w1 / 2 + Double(gap) + outerExtra + w2 / 2
    let x3 = x2 + w2 / 2 + Double(gap) + w2 / 2
    let reflH = (ch * 0.2).rounded()
    let stageH = 6 + ch + 2 + reflH + 8
    return KHCompactCoverFlowGeom(
        cw: CGFloat(cw), ch: CGFloat(ch), pc: CGFloat(pc),
        x1: CGFloat(x1), x2: CGFloat(x2), x3: CGFloat(x3),
        reflH: CGFloat(reflH), stageH: CGFloat(stageH),
        pxPerCover: CGFloat(max(30, x1)),
        fadeStart: three ? 1.35 : 2.35,
        fadeEnd: three ? 1.9 : 2.75,
        three: three)
}

struct KHCharCoverFlowItem: Identifiable, Equatable {
    let id: String
    let title: String
    let years: String
    let total: Int
    let coverURL: String?
}

struct KHCharCompactCoverFlow: View {
    let items: [KHCharCoverFlowItem]
    let geom: KHCompactCoverFlowGeom
    let onSelect: (KHCharCoverFlowItem) -> Void

    @State private var pos: Double
    @State private var dragStart: Double? = nil

    init(items: [KHCharCoverFlowItem], geom: KHCompactCoverFlowGeom,
         startIndex: Int? = nil,
         onSelect: @escaping (KHCharCoverFlowItem) -> Void) {
        self.items = items
        self.geom = geom
        self.onSelect = onSelect
        let n = items.count
        if let startIndex {
            // Runs carousel (curated reading orders): the web's
            // cfOldestUnfinishedIndex start.
            _pos = State(initialValue: Double(min(max(0, startIndex), max(0, n - 1))))
            return
        }
        // The web starts the character Cover Flow on a random
        // event. Screenshot runs pin the start to the first
        // event so the end-to-end captures are repeatable.
        let pinned = ProcessInfo.processInfo.arguments.contains("-ComicsCoverFlowStartFirst")
        let start = pinned ? 0 : (n > 1 ? Int.random(in: 0..<n) : 0)
        _pos = State(initialValue: Double(start))
    }

    private var last: Int { max(0, items.count - 1) }
    private var active: Int {
        min(max(0, Int(pos.rounded())), last)
    }

    var body: some View {
        VStack(spacing: 0) {
            stage
            nav
                .padding(.top, 4)
            readout
                .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Events Cover Flow")
    }

    private var stage: some View {
        ZStack {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                cover(item, index: i)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: geom.stageH)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in
                    if dragStart == nil { dragStart = pos }
                    guard abs(v.translation.width) > abs(v.translation.height) * 0.8 else { return }
                    let start = dragStart ?? pos
                    pos = rubber(start - Double(v.translation.width) / Double(geom.pxPerCover))
                }
                .onEnded { v in
                    dragStart = nil
                    let flicked = v.predictedEndTranslation.width - v.translation.width
                    var target = pos.rounded()
                    if flicked < -40 { target = floor(pos) + 1 }
                    if flicked > 40 { target = ceil(pos) - 1 }
                    spring(to: target)
                }
        )
    }

    private func rubber(_ x: Double) -> Double {
        let end = Double(last)
        if x < 0 { return -0.55 * sqrt(-x) * 1.4 }
        if x > end { return end + 0.55 * sqrt(x - end) * 1.4 }
        return x
    }

    private func spring(to target: Double) {
        let t = min(max(0, target.rounded()), Double(last))
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            pos = t
        }
    }

    private func kf(_ ad: Double, _ v0: Double, _ v1: Double, _ v2: Double, _ v3: Double) -> Double {
        if ad <= 1 {
            let t = ad * ad * (3 - 2 * ad)
            return v0 + (v1 - v0) * t
        }
        if ad <= 2 { return v1 + (v2 - v1) * (ad - 1) }
        return v2 + (v3 - v2) * min(1, ad - 2)
    }

    @ViewBuilder
    private func cover(_ item: KHCharCoverFlowItem, index i: Int) -> some View {
        let d = Double(i) - pos
        let ad = abs(d)
        if ad <= Double(geom.fadeEnd) + 0.3 {
            let sign = d < 0 ? -1.0 : 1.0
            let x = sign * kf(ad, 0, Double(geom.x1), Double(geom.x2), Double(geom.x3))
            let angle = -sign * kf(ad, 0, 50, 56, 58)
            let scale = kf(ad, 1, 0.87, 0.8, 0.76)
            let dim = min(0.5, ad <= 1 ? ad * 0.3 : 0.3 + (ad - 1) * 0.2)
            let op = ad <= Double(geom.fadeStart) ? 1 : max(0, 1 - (ad - Double(geom.fadeStart)) / Double(geom.fadeEnd - geom.fadeStart))
            let isCenter = ad < 0.5
            VStack(spacing: 2) {
                ZStack {
                    coverImage(item)
                    Color.black.opacity(dim)
                    LinearGradient(
                        colors: [Color.white.opacity(0.18), Color.white.opacity(0)],
                        startPoint: .topLeading, endPoint: .center)
                }
                .frame(width: geom.cw, height: geom.ch)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(Color.white.opacity(isCenter ? 0.16 : 0.08), lineWidth: 1)
                )
                .shadow(color: .black.opacity(isCenter ? 0.75 : 0.6), radius: isCenter ? 10 : 6, y: 4)

                coverImage(item)
                    .frame(width: geom.cw, height: geom.ch)
                    .clipped()
                    .scaleEffect(x: 1, y: -1)
                    .frame(width: geom.cw, height: geom.reflH, alignment: .top)
                    .clipped()
                    .mask(
                        LinearGradient(colors: [Color.black.opacity(0.55), Color.black.opacity(0)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .opacity(0.32)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .scaleEffect(scale)
            .rotation3DEffect(
                .degrees(angle),
                axis: (x: 0, y: 1, z: 0),
                anchor: .center,
                perspective: perspectiveAmount
            )
            .offset(x: CGFloat(x), y: 6 - (geom.stageH - geom.ch - geom.reflH - 2) / 2)
            .opacity(op)
            .zIndex(Double(100 - Int((ad * 10).rounded())))
            .onTapGesture {
                let wasCenter = i == Int(pos.rounded()) && abs(pos - pos.rounded()) <= 0.01
                if !wasCenter { spring(to: Double(i)) }
                onSelect(item)
            }
            .accessibilityLabel(item.title)
            .accessibilityIdentifier(isCenter ? "cf-center" : "cf-side-\(i)")
            .accessibilityAddTraits(.isButton)
        }
    }

    /// SwiftUI's perspective is relative (0 = none, 1 = default).
    /// The web uses a pixel perspective of about 2.6× the cover
    /// height, which is a mild foreshortening; 0.45 lands close.
    private var perspectiveAmount: CGFloat { 0.45 }

    private func coverImage(_ item: KHCharCoverFlowItem) -> some View {
        Group {
            if let url = item.coverURL {
                KHRemoteImage(urlString: url)
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.17), Color(white: 0.11)],
                                   startPoint: .top, endPoint: .bottom)
                    Text(item.title)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(white: 0.82))
                        .multilineTextAlignment(.center)
                        .padding(6)
                }
            }
        }
        .frame(width: geom.cw, height: geom.ch)
        .clipped()
    }

    private var nav: some View {
        HStack(spacing: 6) {
            Button {
                spring(to: Double(active - 1))
            } label: {
                Text("\u{2039}")
                    .font(.system(size: 20))
                    .foregroundStyle(active <= 0 ? Color(white: 0.28) : Color(red: 161/255, green: 161/255, blue: 166/255))
                    .frame(minWidth: 28, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(active <= 0)
            .accessibilityLabel("Previous Event")
            .accessibilityIdentifier("cf-prev")

            HStack(spacing: 7) {
                ForEach(dotIndices, id: \.self) { idx in
                    let on = idx == active
                    let edge = isDotEdge(idx)
                    let sz: CGFloat = on ? 7 : edge ? 4 : 5.5
                    Button {
                        spring(to: Double(idx))
                    } label: {
                        Circle()
                            .fill(on ? Color.white : Color.white.opacity(0.28))
                            .frame(width: sz, height: sz)
                            .frame(width: 12, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Event \(idx + 1)")
                }
            }

            Button {
                spring(to: Double(active + 1))
            } label: {
                Text("\u{203A}")
                    .font(.system(size: 20))
                    .foregroundStyle(active >= last ? Color(white: 0.28) : Color(red: 161/255, green: 161/255, blue: 166/255))
                    .frame(minWidth: 28, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(active >= last)
            .accessibilityLabel("Next Event")
            .accessibilityIdentifier("cf-next")
        }
    }

    private var dotIndices: [Int] {
        let n = items.count
        let count = min(5, n)
        let start = min(max(0, active - count / 2), max(0, n - count))
        return Array(start..<(start + count))
    }

    private func isDotEdge(_ idx: Int) -> Bool {
        let dots = dotIndices
        guard let first = dots.first, let lastDot = dots.last else { return false }
        return (idx == first && first > 0) || (idx == lastDot && lastDot < items.count - 1)
    }

    private var readout: some View {
        let cur = items.indices.contains(active) ? items[active] : nil
        let meta: String = {
            guard let cur else { return "" }
            let count = "\(cur.total) \(cur.total == 1 ? "Issue" : "Issues")"
            return cur.years.isEmpty ? count : "\(cur.years) \u{00b7} \(count)"
        }()
        return VStack(spacing: 2) {
            Text(cur?.title ?? "")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(red: 245/255, green: 245/255, blue: 247/255))
                .lineLimit(1)
            Text(meta)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(red: 161/255, green: 161/255, blue: 166/255))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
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
                        KHGalleryCoverImage(
                            small: item.imageURL
                                ?? (item.path.isEmpty ? nil
                                    : store.coverCardURL(path: item.path) ?? store.coverURL(path: item.path)),
                            large: khIsVariantImage(item.imageURL ?? "")
                                ? khVariantOriginalURL(item.imageURL ?? "")
                                : (item.path.isEmpty ? nil : khGalleryHiresURL(path: item.path, size: "hi")),
                            path: item.path,
                            loadLarge: abs(i - index) <= 1)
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
        .alert("Couldn’t Save the Full-Resolution Cover", isPresented: $saveImageError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The full-resolution image could not be downloaded. Try Save Image again.")
        }
    }

    @State private var savingImage = false
    @State private var saveImageError = false

    private func saveImage(_ item: KHCoverFlowItem) {
        guard !savingImage else { return }
        savingImage = true
        saveImageError = false
        let name = item.title.isEmpty ? "Cover" : item.title
        Task {
            let file = await KHGallerySave.fullResFile(path: item.path, variantURL: item.imageURL ?? "", name: name)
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


/// Full-width runs Cover Flow geometry — the web's cfMount with
/// compact: false (curated reading-order runs carousel).
func khRunsCoverFlowGeom(stageW: CGFloat) -> KHCompactCoverFlowGeom {
    let rowW = stageW > 0 ? stageW : 360
    let three = rowW < 500
    let gap: CGFloat = 14
    let edge: CGFloat = 10
    let a1 = 50.0, a2 = 56.0
    let s1 = 0.87, s2 = 0.8
    let pcf = 2.8
    let cw0 = max(36, min(three ? 150 : 140, floor((Double(rowW) - 2 * Double(edge) - (three ? 2 : 4) * Double(gap)) / (three ? 1.75 : 2.3))))
    let pc = (cw0 * 1.5 * pcf).rounded()
    func foot(_ w: Double, _ a: Double) -> Double {
        let t = a * .pi / 180
        let hw = w / 2
        let l = (hw * cos(t)) / (1 + (hw * sin(t)) / pc)
        let rr = (hw * cos(t)) / (1 - (hw * sin(t)) / pc)
        return (l + rr) * (three ? 1.27 : 1.12)
    }
    let unit = three ? foot(1, a1) * s1 : foot(1, a1) * s1 + foot(1, a2) * s2
    let outerExtra: Double = three ? 0 : 14
    let cwMax: Double = three ? 118 : 114
    let cw = max(48, min(cwMax, floor((Double(rowW) - 2 * Double(edge) - (three ? 2 : 4) * Double(gap) - (three ? 0 : 2 * outerExtra)) / (1 + 2 * unit))))
    let ch = (cw * 1.5).rounded()
    let w1 = foot(cw * s1, a1)
    let w2 = foot(cw * s2, a2)
    let x1 = cw / 2 + Double(gap) + w1 / 2
    let x2 = x1 + w1 / 2 + Double(gap) + outerExtra + w2 / 2
    let x3 = x2 + w2 / 2 + Double(gap) + w2 / 2
    let reflH = (ch * 0.2).rounded()
    let stageH = 6 + ch + 2 + reflH + 8
    return KHCompactCoverFlowGeom(
        cw: CGFloat(cw), ch: CGFloat(ch), pc: CGFloat(pc),
        x1: CGFloat(x1), x2: CGFloat(x2), x3: CGFloat(x3),
        reflH: CGFloat(reflH), stageH: CGFloat(stageH),
        pxPerCover: CGFloat(max(30, x1)),
        fadeStart: three ? 1.35 : 2.35,
        fadeEnd: three ? 1.9 : 3.0,
        three: three)
}

/// Measures its width and draws the full-width runs Cover Flow.
struct KHRunsCoverFlow: View {
    let items: [KHCharCoverFlowItem]
    let startIndex: Int
    let onSelect: (KHCharCoverFlowItem) -> Void
    @State private var width: CGFloat = 360

    var body: some View {
        KHCharCompactCoverFlow(items: items, geom: khRunsCoverFlowGeom(stageW: width),
                               startIndex: startIndex, onSelect: onSelect)
            .id(items.map(\.id).joined(separator: "|"))
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { width = geo.size.width }
                        .onChange(of: geo.size.width) { _, w in width = w }
                }
            )
    }
}

/// Measures the appearances row and lays out the web's
/// First Appearance / Cover Flow / Latest Appearance columns.
struct KHCharAppearancesRow<FA: View, Latest: View, Flow: View>: View {
    let hasLeft: Bool
    let hasRight: Bool
    @ViewBuilder var fa: (CGFloat) -> FA
    @ViewBuilder var latest: (CGFloat) -> Latest
    @ViewBuilder var flow: (KHCompactCoverFlowGeom) -> Flow
    @State private var rowW: CGFloat = 340

    var body: some View {
        let geom = khCompactCoverFlowGeom(rowW: rowW, hasLeft: hasLeft, hasRight: hasRight)
        HStack(alignment: .top, spacing: 6) {
            if hasLeft { fa(geom.cw) }
            flow(geom)
                .frame(maxWidth: .infinity)
            if hasRight { latest(geom.cw) }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { rowW = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in rowW = w }
            }
        )
    }
}


// MARK: - Direct scrolling to a character event
//
// Each event section carries an invisible probe. Scrolling the
// enclosing UIScrollView uses the probe's actual position, so a
// nested event section lands at the top even when SwiftUI's
// ScrollViewReader does not resolve its identifier.
final class KHCharScrollRegistry {
    final class WeakView {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }
    var views: [String: WeakView] = [:]

    @discardableResult
    func scroll(to id: String) -> Bool {
        guard let view = views[id]?.view, view.window != nil else { return false }
        var parent = view.superview
        while let current = parent {
            if let scroll = current as? UIScrollView {
                scroll.layoutIfNeeded()
                let point = view.convert(CGPoint.zero, to: scroll)
                let minY = -scroll.adjustedContentInset.top
                let maxY = max(minY, scroll.contentSize.height - scroll.bounds.height
                               + scroll.adjustedContentInset.bottom)
                let y = min(max(point.y - scroll.adjustedContentInset.top - 8, minY), maxY)
                UIView.animate(withDuration: 0.55, delay: 0,
                               options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]) {
                    scroll.contentOffset = CGPoint(x: scroll.contentOffset.x, y: y)
                } completion: { _ in
                    scroll.setNeedsLayout()
                    scroll.layoutIfNeeded()
                }
                return true
            }
            parent = current.superview
        }
        return false
    }
}

struct KHCharScrollProbe: UIViewRepresentable {
    let id: String
    let registry: KHCharScrollRegistry

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        registry.views[id] = .init(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        registry.views[id] = .init(uiView)
    }
}
