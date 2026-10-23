import Foundation
import Combine
import UserNotifications
import JouleCore

@MainActor final class CookReminder: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var timer: CookTimer?
    @Published var message: String?
    private let identifier = "OfflineJoule.cookReminder"
    private let defaults: UserDefaults
    private var revision = UUID()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        UNUserNotificationCenter.current().delegate = self
        if let data = defaults.data(forKey: "cookTimer") {
            timer = try? JSONDecoder().decode(CookTimer.self, from: data)
        } else if let old = defaults.object(forKey: "reminderDeadline") as? Date, old > Date() {
            // Preserve a reminder created by the first build, without changing its deadline.
            timer = try? CookTimer(targetCelsius: 20, minutes: 1, start: .immediately, now: old.addingTimeInterval(-60))
        }
        defaults.removeObject(forKey: "reminderDeadline")
        persist()
    }

    func start(celsius: Float, minutes: Double, when: CookTimer.Start) {
        do {
            let next = try CookTimer(targetCelsius: celsius, minutes: minutes, start: when)
            cancel()
            timer = next; persist()
            // Request permission while the app is foregrounded, even during preheat.
            let token = revision
            Task {
                do {
                    let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                    guard token == revision else { return }
                    if !allowed { message = "Enable notifications for a timer alert while the app is closed." }
                    scheduleNotification()
                } catch { if token == revision { message = "The timer is saved, but notification permission could not be requested." } }
            }
        } catch { message = error.localizedDescription }
    }

    func observe(celsius: Float?, target: Float?, fresh: Bool, active: Bool, at now: Date) {
        guard var next = timer,
              next.observe(bathCelsius: celsius, confirmedTarget: target, fresh: fresh, active: active, now: now) else { return }
        timer = next; persist(); scheduleNotification()
    }

    func foodAdded() {
        guard var next = timer, next.foodWasAdded(now: Date()) else { return }
        timer = next; persist(); scheduleNotification()
    }

    func cancel() {
        revision = UUID(); timer = nil; message = nil
        defaults.removeObject(forKey: "cookTimer")
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    func remaining(at now: Date) -> String? { timer?.remaining(at: now) }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           willPresent notification: UNNotification,
                                           withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    private func persist() {
        if let timer, let data = try? JSONEncoder().encode(timer) { defaults.set(data, forKey: "cookTimer") }
    }

    private func scheduleNotification() {
        guard let deadline = timer?.deadline else { return }
        let token = revision
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard deadline > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = "Joule cooking timer finished"
        content.body = "Your cooking time is complete. Joule keeps holding temperature until you stop it."
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false))
        Task {
            do {
                let settings = await center.notificationSettings()
                guard token == revision else { return }
                guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else {
                    message = "Enable notifications for a timer alert while the app is closed."
                    return
                }
                try await center.add(request)
                // A cancelled timer must not leave an alert behind after the async add.
                if token != revision {
                    center.removePendingNotificationRequests(withIdentifiers: [identifier])
                    scheduleNotification()
                } else { message = nil }
            } catch { if token == revision { message = "Timer saved, but its notification could not be scheduled." } }
        }
    }
}
