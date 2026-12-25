import Foundation
import UIKit
import UserNotifications

/// Local notifications: a recording cut by iOS, a job finished out of sight, the signature about to
/// end. Nothing is sent anywhere, and everything works without the permission.
enum Notifier {
    /// Asks for the permission the first time; true when notifications can be shown.
    @discardableResult
    static func ask() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default: return false
        }
    }

    static func canAsk() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
    }

    /// Shows a notification after `delay` seconds, unless it is cancelled before.
    static func post(id: String, title: String, body: String, after delay: TimeInterval = 0) {
        let trigger = delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) : nil
        add(id: id, title: title, body: body, trigger: trigger)
    }

    /// Shows a notification at a date (nothing for a date already gone).
    static func post(id: String, title: String, body: String, at date: Date) {
        let delay = date.timeIntervalSinceNow
        guard delay > 1 else { return }
        post(id: id, title: title, body: body, after: delay)
    }

    static func cancel(_ ids: [String]) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// A job is done: said only when the app is not on screen.
    @MainActor
    static func tellIfAway(id: String, title: String, body: String) {
        guard UIApplication.shared.applicationState != .active else { return }
        post(id: id, title: title, body: body)
    }

    private static func add(id: String, title: String, body: String, trigger: UNNotificationTrigger?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
