import XCTest
import UIKit

/// Measurement harness (build 22): instantiates the GENUINE system
/// tab bar component — a stock UITabBarController, no app code — on
/// the simulator, in both of its modes, and prints the geometry the
/// system actually renders (bar frame in a known window, item count,
/// hidden state) to the test log with the SYSTEMBAR_MEASURE prefix.
///
/// The point is verification, not assertion: the numbers in the log
/// are the deliverable (the custom rail's "native metrics" in builds
/// 19–21 came from third-party write-ups; Noah's instruction was to
/// follow the iOS standard and not guess). This test therefore makes
/// no form assertions that could fail a build over a simulator's
/// idiom — a phone simulator may render the tabSidebar mode as a
/// bottom bar; whatever it renders is what gets printed.
final class SystemBarHarnessTests: XCTestCase {

    @MainActor
    func testMeasureSystemTabBar() {
        let windowSize = CGSize(width: 834, height: 1112)
        for mode in [UITabBarController.Mode.tabBar, .tabSidebar] {
            let controller = UITabBarController()
            controller.viewControllers = (0..<4).map { _ in UIViewController() }
            let window = UIWindow(frame: CGRect(origin: .zero, size: windowSize))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.mode = mode
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
            let bar = controller.tabBar
            let frame = bar.convert(bar.bounds, to: window)
            let modeName = mode == .tabSidebar ? "tabSidebar" : "tabBar"
            NSLog("SYSTEMBAR_MEASURE mode=%@ window=%.0fx%.0f tabBarFrame=%.0f,%.0f %.0fx%.0f hidden=%@ items=%d horizontalSizeClass=%ld",
                  modeName,
                  windowSize.width, windowSize.height,
                  frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
                  bar.isHidden ? "true" : "false",
                  bar.items?.count ?? -1,
                  controller.traitCollection.horizontalSizeClass.rawValue)
            window.isHidden = true
        }
    }
}
