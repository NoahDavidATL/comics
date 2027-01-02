import SwiftUI
import UIKit

#if DEBUG && targetEnvironment(simulator)
private struct KHHeroPrimaryKey: EnvironmentKey {
    static let defaultValue = false
}
private extension EnvironmentValues {
    var khHeroProbeIsPrimary: Bool {
        get { self[KHHeroPrimaryKey.self] }
        set { self[KHHeroPrimaryKey.self] = newValue }
    }
}
private struct KHHeroProbeKey: PreferenceKey {
    static var defaultValue: [String: CGRect] { [:] }
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
private struct KHHeroProbeModifier: ViewModifier {
    let name: String
    let home: Bool
    @Environment(\.khHeroProbeIsPrimary) private var primary

    @ViewBuilder func body(content: Content) -> some View {
        if ProcessInfo.processInfo.arguments.contains("-ComicsLandscapeLayoutTest") && (primary || home) {
            content.background(
                GeometryReader { proxy in
                    Color.clear.preference(key: KHHeroProbeKey.self,
                        value: [name: proxy.frame(in: .named("khLandscapeLayoutTest"))])
                }
            )
        } else {
            content
        }
    }
}
extension View {
    func khHeroProbe(_ name: String) -> some View {
        modifier(KHHeroProbeModifier(name: name, home: false))
    }
    func khHomeProbe() -> some View {
        modifier(KHHeroProbeModifier(name: "home", home: true))
    }
    func khHeroProbePrimary() -> some View {
        environment(\.khHeroProbeIsPrimary, true)
    }
}

struct KHCoverViewerProbeKey: PreferenceKey {
    static var defaultValue: [String: CGRect] { [:] }
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func khCoverViewerProbe(_ name: String) -> some View {
        background {
            if ProcessInfo.processInfo.arguments.contains("-ComicsCoverViewerLayoutTest") {
                GeometryReader { proxy in
                    Color.clear.preference(key: KHCoverViewerProbeKey.self,
                        value: [name: proxy.frame(in: .named("khCoverViewerLayoutTest"))])
                }
            }
        }
    }
}

private struct KHCoverViewerTestViewport: View {
    private var args: [String] { ProcessInfo.processInfo.arguments }
    private func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    var body: some View {
        let parts = (value("-ComicsCoverViewerSize") ?? "1024,720").split(separator: ",").compactMap { Double($0) }
        let size = CGSize(width: parts[0], height: parts[1])
        let inset = (value("-ComicsCoverViewerInsets") ?? "24,0,20,88").split(separator: ",").compactMap { Double($0) }
        let insets = EdgeInsets(top: inset[0], leading: inset[1], bottom: inset[2], trailing: inset[3])
        GeometryReader { outer in
            let scale = min(outer.size.width / size.width, outer.size.height / size.height)
            ZStack(alignment: .topLeading) {
                KHIssueCoverViewer(
                    book: KHBookRow(
                        path: "/Documents/Fun & Games/Comics/Marvel/Marvel 1602 (2003)/Marvel 1602 (2003) #1.pdf",
                        t: value("-ComicsCoverViewerTitle") ?? "Marvel 1602 (2003) #1",
                        k: "25p1oqsr4ie", v: "mxx2en44"),
                    onClose: {},
                    layoutTestInsets: insets)
                Group {
                    VStack(spacing: 8) {
                        Text("10:55").font(.headline)
                        Text("91%").font(.caption)
                        Image(systemName: "wifi")
                    }
                    .foregroundStyle(.white)
                    .frame(width: max(0, insets.trailing - 16), height: 110)
                    .background(Color.white.opacity(0.1), in: Capsule())
                    .offset(x: size.width - insets.trailing + 8, y: 12)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "khCoverViewerLayoutTest")
            .onPreferenceChange(KHCoverViewerProbeKey.self) { frames in
                guard let path = value("-ComicsCoverViewerLayoutTest") else { return }
                var output: [String: [Double]] = [:]
                for (key, frame) in frames {
                    output[key] = [Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)]
                }
                if let data = try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys]) {
                    try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
                }
            }
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: outer.size.width, height: outer.size.height, alignment: .topLeading)
        }
        .background(Color.black)
        .ignoresSafeArea()
    }
}

struct KHLandscapeTestRoot<Content: View>: View {
    let content: Content
    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotEventLandscape") {
            ZStack {
                content
                    .hidden()
                    .accessibilityHidden(true)
                KHEventLandscapeScreenshotContainer()
            }
        } else if ProcessInfo.processInfo.arguments.contains("-ComicsCoverViewerLayoutTest") {
            KHCoverViewerTestViewport()
        } else if ProcessInfo.processInfo.arguments.contains("-ComicsLandscapeLayoutTest") {
            KHLandscapeTestViewport()
        } else {
            content
        }
    }
}

// The Duo simulator starts on its closed outer display. Lay out the real
// Home view at the open Duo size and record the frames SwiftUI actually gives it.
private struct KHLandscapeTestViewport: View {
    private var target: CGSize {
        ProcessInfo.processInfo.arguments.contains("-ComicsLayoutTestPortrait")
            ? CGSize(width: 720, height: 1024)
            : CGSize(width: 1024, height: 720)
    }

    var body: some View {
        GeometryReader { outer in
            let size = target
            let scale = min(outer.size.width / size.width, outer.size.height / size.height)
            HomeTabRootView()
                .frame(width: size.width, height: size.height)
                .coordinateSpace(name: "khLandscapeLayoutTest")
                .onPreferenceChange(KHHeroProbeKey.self) { value in
                    write(value)
                }
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: outer.size.width, height: outer.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
    }

    private func write(_ frames: [String: CGRect]) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-ComicsLandscapeLayoutTest"), i + 1 < args.count else { return }
        var output: [String: [Double]] = [:]
        for (key, frame) in frames {
            output[key] = [Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)]
        }
        if let data = try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: args[i + 1]), options: .atomic)
        }
    }
}
#else
extension View {
    func khHeroProbe(_ name: String) -> some View { self }
    func khHomeProbe() -> some View { self }
    func khHeroProbePrimary() -> some View { self }
    func khCoverViewerProbe(_ name: String) -> some View { self }
}
#endif

#if DEBUG && targetEnvironment(simulator)
final class KHEventLandscapeScreenshotRoot: UIViewController {
    private let eventHost: UIHostingController<AnyView> = UIHostingController(rootView: AnyView(
    private let eventHost: UIHostingController<AnyView> = UIHostingController(rootView: AnyView(
        NativeEventRootView(id: "queen-in-black", onClose: {})
        NativeEventRootView(id: "queen-in-black", onClose: {})
            .preferredColorScheme(.dark))
            .preferredColorScheme(.dark))


    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(eventHost)
        view.addSubview(eventHost.view)
        eventHost.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = CGSize(width: 1024, height: 720)
        let scale = min(view.bounds.width / size.width, view.bounds.height / size.height)
        eventHost.view.transform = .identity
        eventHost.view.bounds = CGRect(origin: .zero, size: size)
        eventHost.view.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        eventHost.view.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}

private struct KHEventLandscapeScreenshotView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> KHEventLandscapeScreenshotRoot {
        KHEventLandscapeScreenshotRoot()
    }
    func updateUIViewController(_ controller: KHEventLandscapeScreenshotRoot, context: Context) {}
}

struct KHEventLandscapeScreenshotContainer: View {
    var body: some View {
        KHEventLandscapeScreenshotView()
            .ignoresSafeArea()
    }
}
#endif
