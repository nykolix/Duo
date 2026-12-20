import Foundation
import UserNotifications

/// Keeps the Gateway freeze countdown alive outside Uno: the deadline is saved
/// and a local notification is scheduled for when the freeze ends, so it still
/// fires after Uno is backgrounded or terminated without needing a Live Activity.
enum DiscordFreezeTimer {
    private static let endNotificationID = "uno.gateway.freeze.end"
    private static let deadlineKey = "UnoGatewayFreezeDeadline"
    private static let minutesKey = "UnoGatewayFreezeMinutesActive"

    private static var center: UNUserNotificationCenter {
        UNUserNotificationCenter.current()
    }

    static var deadline: Date? {
        let stored = UserDefaults.standard.double(forKey: deadlineKey)
        guard stored > 0 else { return nil }
        return Date(timeIntervalSince1970: stored)
    }

    static func schedule(deadline: Date, minutes: Int) {
        UserDefaults.standard.set(deadline.timeIntervalSince1970, forKey: deadlineKey)
        UserDefaults.standard.set(minutes, forKey: minutesKey)

        let content = UNMutableNotificationContent()
        content.title = "Gateway freeze ended"
        content.body = "Uno's \(minutes)-minute freeze is over. Discord now shows you offline."
        content.sound = .default
        content.threadIdentifier = "uno.gateway"

        let interval = max(1, deadline.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: interval,
            repeats: false
        )
        let request = UNNotificationRequest(
            identifier: endNotificationID,
            content: content,
            trigger: trigger
        )

        center.removePendingNotificationRequests(withIdentifiers: [endNotificationID])
        center.add(request)
    }

    /// Called when Uno comes back to the foreground: the freeze is over early.
    static func cancel() {
        UserDefaults.standard.removeObject(forKey: deadlineKey)
        UserDefaults.standard.removeObject(forKey: minutesKey)
        center.removePendingNotificationRequests(withIdentifiers: [endNotificationID])
        center.removeDeliveredNotifications(withIdentifiers: [endNotificationID])
    }

    /// Called when the freeze finishes while Uno is still alive. The pending
    /// notification is left alone so it can still fire at the deadline.
    static func expire() {
        UserDefaults.standard.removeObject(forKey: deadlineKey)
        UserDefaults.standard.removeObject(forKey: minutesKey)
    }
}
