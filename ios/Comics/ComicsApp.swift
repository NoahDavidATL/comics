import SwiftUI
import CoreSpotlight

@main
struct ComicsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ComicsTabShell()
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
