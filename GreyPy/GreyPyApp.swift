import SwiftUI
import UIKit

@MainActor
final class GreyPyAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        BackgroundExecutionManager.shared.registerAtLaunch()
        return true
    }
}

@main
struct GreyPyApp: App {
    @UIApplicationDelegateAdaptor(GreyPyAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}
