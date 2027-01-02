import SwiftUI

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

struct KHLandscapeTestRoot<Content: View>: View {
    let content: Content
    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("-ComicsLandscapeLayoutTest") {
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
}
#endif
