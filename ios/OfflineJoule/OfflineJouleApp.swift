import SwiftUI
import JouleBluetooth
import UIKit

@MainActor final class JouleAppDelegate: NSObject, UIApplicationDelegate {
    // Instantiate the manager even when iOS relaunches us solely for Bluetooth restoration.
    static let cooker = JouleController()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = Self.cooker
        return true
    }
}

@main @MainActor struct OfflineJouleApp: App {
    @UIApplicationDelegateAdaptor(JouleAppDelegate.self) private var appDelegate
    @StateObject private var cooker = JouleAppDelegate.cooker
    @StateObject private var reminder = CookReminder()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            CookerView(cooker: cooker, reminder: reminder)
                .tint(Color(red: 0.04, green: 0.40, blue: 0.38))
                .onChange(of: cooker.lastConfirmedStop) { _ in reminder.cancel() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active { cooker.resume() }
                }
        }
    }
}
