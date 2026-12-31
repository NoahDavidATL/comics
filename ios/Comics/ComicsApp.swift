import SwiftUI
import CoreSpotlight

@main
struct ComicsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            KHProgressScreenshotRoot()
                .background(Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0))
                .preferredColorScheme(.dark)
                .task {
                    #if DEBUG
                    // Fallback for simulator screenshots: open Downloads
                    // through the same route as the Downloads Quick Action.
                    if ProcessInfo.processInfo.arguments.contains("-ComicsScreenshotDownloads") {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        AppRouter.shared.requestLibraryDownloads()
                    }
                    #endif
                }
                .onContinueUserActivity(CSSearchableItemActionType) { userActivity in
                    _ = AppNavigationRouter.shared.handleUserActivity(userActivity)
                }
        }
    }
}

private struct KHProgressScreenshotRoot: View {
    @State private var showProgress = false
    @State private var rx = ""

    var body: some View {
        ComicsTabShell()
        #if targetEnvironment(simulator) && DEBUG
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
