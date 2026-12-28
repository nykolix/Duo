import Foundation

/// Tracks a temporary pause for new notifications, saved across launches.
enum DiscordNotificationPause {
    static func activeUntil(now: Date = Date()) -> Date? {
        let stored = UserDefaults.standard.double(
            forKey: DiscordConfig.notificationsPausedUntilKey
        )
        guard stored > 0 else { return nil }
        let date = Date(timeIntervalSince1970: stored)
        return date > now ? date : nil
    }

    static var isPaused: Bool {
        activeUntil() != nil
    }

    static func pause(for interval: TimeInterval) {
        UserDefaults.standard.set(
            Date().addingTimeInterval(interval).timeIntervalSince1970,
            forKey: DiscordConfig.notificationsPausedUntilKey
        )
    }

    static func resume() {
        UserDefaults.standard.removeObject(
            forKey: DiscordConfig.notificationsPausedUntilKey
        )
    }
}
