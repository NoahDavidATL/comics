import SwiftUI
import Network
import CoreSpotlight

#if DEBUG
/// Simulator screenshots only: seed a few downloaded comics (and
/// mark some issues read) so Downloads and Search can be captured
/// with content. Never runs without the launch argument.
enum KHScreenshotSeed {
    static let root = khComicsRoot
    static func applyIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-ComicsSeedDownloads") else { return }
        let store = OfflineComicStore.shared
        store.deleteAll()
        // Keep Smart Downloads from adding issues during the capture.
        UserDefaults.standard.set(false, forKey: "kh.smartEnabled")
        let books: [(String, String, String, String, Int64)] = [
            ("Marvel/Amazing Spider-Man (2022)/Amazing Spider-Man (2022) #3.pdf", "Amazing Spider-Man (2022) #3", "Amazing Spider-Man (2022)", "3", 48_300_000),
            ("Marvel/Amazing Spider-Man (2022)/Amazing Spider-Man (2022) #1.pdf", "Amazing Spider-Man (2022) #1", "Amazing Spider-Man (2022)", "1", 52_100_000),
            ("Marvel/Amazing Spider-Man (2022)/Amazing Spider-Man (2022) #2.pdf", "Amazing Spider-Man (2022) #2", "Amazing Spider-Man (2022)", "2", 45_700_000),
            ("Marvel/Uncanny X-Men (2024)/Uncanny X-Men (2024) #2.pdf", "Uncanny X-Men (2024) #2", "Uncanny X-Men (2024)", "2", 38_200_000),
            ("Marvel/Uncanny X-Men (2024)/Uncanny X-Men (2024) #1.pdf", "Uncanny X-Men (2024) #1", "Uncanny X-Men (2024)", "1", 41_900_000),
        ]
        var t = Date().timeIntervalSince1970 * 1000
        for (rel, title, series, num, size) in books {
            let path = root + rel
            let dir = (path as NSString).deletingLastPathComponent
            FileManager.default.createFile(atPath: store.fileURL(path).path, contents: Data([0x25, 0x50, 0x44, 0x46]))
            store.save(OfflineComicStore.Entry(
                path: path, title: title, size: size, savedAt: t, contentType: "application/pdf",
                rev: "", id: "", series: series, seriesDir: dir, issueNum: num, coverUrl: "", smart: false, pages: 24))
            t -= 1000
        }
    }
}
#endif

@main
struct ComicsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        #if DEBUG
        KHScreenshotSeed.applyIfRequested()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-ComicsDropCloseScreenshot") {
                    KHDropCloseScreenshotRoot()
                } else {
                    KHComicsRootSwitch()
                }
                #else
                KHComicsRootSwitch()
                #endif
            }
                .background(Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0))
                .preferredColorScheme(.dark)
                .task {
                    await KHOfflineLaunch.run()
                }
                .onAppear { KHAdminFooterOverlay.install(); KHBackToTop.shared.start() }
                .task {
                    #if DEBUG
                    // Fallback for simulator screenshots: open Downloads
                    // through the same route as the Downloads Quick Action.
                    if ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotDownloads") {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        AppRouter.shared.requestLibraryDownloads()
                    }
                    // Long-press screenshots: open Library or Search directly.
                    let shotArgs = ProcessInfo.processInfo.arguments
                    if shotArgs.contains("-ComicsScreenshotLibrary") {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        AppRouter.shared.selectTab(.library)
                    }
                    if shotArgs.contains("-ComicsScreenshotSearch") {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        AppRouter.shared.presentSearch()
                    }
                    #endif
                }
                .onContinueUserActivity(CSSearchableItemActionType) { userActivity in
                    _ = AppNavigationRouter.shared.handleUserActivity(userActivity)
                }
        }
    }
}

private func khScreenshotCuratedOrderName() -> String {
    let args = ProcessInfo.processInfo.arguments
    if let i = args.firstIndex(of: "-ComicsScreenshotCuratedOrder"), i + 1 < args.count {
        return args[i + 1]
    }
    return "Spider-Man"
}

private struct KHProgressScreenshotRoot: View {
    @State private var showProgress = false
    @State private var showCuratedOrder = false
    @State private var curatedOrderName = khScreenshotCuratedOrderName()
    @State private var rx = ""
    @State private var showCreator = false

    var body: some View {
        ComicsTabShell()
        #if DEBUG
            .fullScreenCover(isPresented: $showCreator) {
                NavigationStack {
                    NativeCreatorView(name: "Todd Nauck")
                }
            }
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotCreator") else { return }
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                showCreator = true
            }
        #endif
        #if targetEnvironment(simulator) && DEBUG
            .fullScreenCover(isPresented: $showCuratedOrder) {
                NavigationStack {
                    // Opens the reading-order GROUP page, the same
                    // destination Explore → Reading Orders uses.
                    // Read launch arguments directly because the cover can
                    // retain state from before the launch task updated it.
                    let requested = khScreenshotCuratedOrderName()
                    if let g = NativeSearchStore.shared.orders.first(where: { $0.n == requested }) {
                        NativeOrderView(group: g)
                    } else {
                        NativeCuratedOrderView(hero: requested)
                    }
                }
            }
            .task {
                let args = ProcessInfo.processInfo.arguments
                guard let i = args.firstIndex(of: "-ComicsScreenshotCuratedOrder"), i + 1 < args.count else { return }
                curatedOrderName = args[i + 1]
                for _ in 0..<90 {
                    let store = NativeSearchStore.shared
                    if store.secondaryLoaded && !store.orders.isEmpty {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        showCuratedOrder = true
                        return
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                showCuratedOrder = true
            }
            .fullScreenCover(isPresented: $showProgress) {
                NavigationStack {
                    NativeCharView(name: "X-Men", rx: rx)
                }
            }
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotProgress") else { return }
                for _ in 0..<90 {
                    if let ch = NativeSearchStore.shared.kdChars.first(where: { $0.name == "X-Men" }) {
                        rx = ch.rx
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        showProgress = true
                        return
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        #endif
    }
}

/// Launch connectivity check for the offline-launch route: the
/// network path first, then (like the web's ndProbeLaunch) a probe
/// of the site, since a satisfied path can still have no internet.
enum KHOfflineLaunch {
    @MainActor
    static func run() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ComicsForceOfflineLaunch") {
            AppRouter.shared.routeOfflineLaunchIfNeeded(offline: true)
            return
        }
        #endif
        let pathOffline = await pathIsOffline()
        if pathOffline {
            AppRouter.shared.routeOfflineLaunchIfNeeded(offline: true)
            return
        }
        let reachable = await probe()
        AppRouter.shared.routeOfflineLaunchIfNeeded(offline: !reachable)
    }

    static func pathIsOffline() async -> Bool {
        await withCheckedContinuation { cont in
            let monitor = NWPathMonitor()
            let done = LockedFlag()
            monitor.pathUpdateHandler = { path in
                if done.set() {
                    monitor.cancel()
                    cont.resume(returning: path.status != .satisfied)
                }
            }
            monitor.start(queue: DispatchQueue(label: "kh.launchpath"))
        }
    }

    static func probe() async -> Bool {
        let t = Int(Date().timeIntervalSince1970 * 1000)
        guard let url = URL(string: khSiteOrigin + "/api/connection?t=\(t)") else { return true }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        req.httpMethod = "GET"
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            // Any HTTP response means the device is online; transient 5xx
            // server errors must not bounce an online launch to Downloads.
            return resp is HTTPURLResponse
        } catch {
            return false
        }
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    /// True only the first time.
    func set() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if value { return false }
        value = true
        return true
    }
}

private struct KHComicsRootSwitch: View {
    var body: some View {
        #if DEBUG && targetEnvironment(simulator)
        KHLandscapeTestRoot(content: KHProgressScreenshotRoot())
            .onAppear { KHReaderToolbarTestWindow.installIfRequested() }
        #else
        KHProgressScreenshotRoot()
        #endif
    }
}
