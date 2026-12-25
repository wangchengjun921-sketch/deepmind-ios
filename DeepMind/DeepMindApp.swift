import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions:
            [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationManager.shared.setup()
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        NotificationManager.shared.stopForegroundPolling()
        NotificationManager.shared.beginBackgroundPolling()
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        NotificationManager.shared.endBackgroundPolling()
        NotificationManager.shared.startForegroundPolling()
    }
}

@main
struct DeepMindApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
