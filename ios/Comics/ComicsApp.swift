import SwiftUI
import CoreSpotlight

@main
struct ComicsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ComicsWebView()
                .ignoresSafeArea()
                .background(Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0))
                .preferredColorScheme(.dark)
                .onContinueUserActivity(CSSearchableItemActionType) { userActivity in
                    _ = AppNavigationRouter.shared.handleUserActivity(userActivity)
                }
        }
    }
}
