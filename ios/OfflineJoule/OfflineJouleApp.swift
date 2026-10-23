import SwiftUI
import JouleBluetooth

@main @MainActor struct OfflineJouleApp: App {
    @StateObject private var cooker = JouleController()
    @StateObject private var reminder = CookReminder()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            CookerView(cooker: cooker, reminder: reminder)
                .tint(Color(red: 0.04, green: 0.40, blue: 0.38))
                .onChange(of: cooker.clock) { now in
                    reminder.observe(celsius: cooker.telemetry?.bathCelsius,
                                     target: cooker.confirmedTarget,
                                     fresh: cooker.fresh && cooker.isAuthenticated && !cooker.controlUncertain,
                                     active: cooker.telemetry?.isActive == true && cooker.telemetry?.errorCode == 0,
                                     at: now)
                }
                .onChange(of: cooker.lastConfirmedStop) { _ in reminder.cancel() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active && cooker.connected && cooker.isAuthenticated && !cooker.isBusy {
                        cooker.refresh()
                    }
                }
        }
    }
}
