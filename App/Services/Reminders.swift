import Foundation
import UserNotifications

/// Local notifications for check-ins. They're scheduled on the phone; nothing goes through a server.
/// Each one has three buttons, so people can answer from the lock screen.
enum Reminders {
    static let category = "CHECKIN"
    static let worse = "CHECKIN_WORSE"
    static let same = "CHECKIN_SAME"
    static let better = "CHECKIN_BETTER"

    static func registerCategories() {
        let actions = [
            UNNotificationAction(identifier: worse, title: "More breakouts", options: []),
            UNNotificationAction(identifier: same, title: "About the same", options: []),
            UNNotificationAction(identifier: better, title: "Clearer", options: []),
        ]
        let cat = UNNotificationCategory(identifier: category, actions: actions, intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([cat])
    }

    /// UI tests can't tap the system's permission alert, so they launch with -uiTest to skip it.
    static var promptsAllowed: Bool {
        #if DEBUG
        return !ProcessInfo.processInfo.arguments.contains("-uiTest")
        #else
        return true
        #endif
    }

    static func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    @discardableResult
    static func request() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func id(_ checkIn: UUID) -> String { "checkin-\(checkIn.uuidString)" }

    static func content(for c: CheckIn) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        let days = max(1, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: c.created), to: Calendar.current.startOfDay(for: c.due)).day ?? 3)
        if c.kind == .long {
            content.title = "Two-week skin check"
            content.body = "Two weeks ago you had \(c.foodsText). How's your skin looking now?"
        } else {
            content.title = "Quick skin check-in"
            content.body = "\(days) day\(days == 1 ? "" : "s") ago you had \(c.foodsText). Any new breakouts since?"
        }
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = ["checkIn": c.id.uuidString]
        return content
    }

    static func schedule(_ c: CheckIn) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id(c.id)])
        guard c.outcome == nil, c.due > Date() else { return }
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: c.due)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        center.add(UNNotificationRequest(identifier: id(c.id), content: content(for: c), trigger: trigger))
    }

    /// For trying it out: the same notification, a few seconds from now.
    static func preview(_ c: CheckIn, in seconds: TimeInterval = 5) {
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "preview-\(UUID().uuidString)", content: content(for: c), trigger: trigger))
    }

    static func cancel(_ checkIn: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id(checkIn)])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id(checkIn)])
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
