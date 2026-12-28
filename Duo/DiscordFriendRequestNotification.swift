import Foundation
import UserNotifications

extension Notification.Name {
    static let discordFriendRequestAnswered = Notification.Name(
        "uno.discord.friendRequest.answered"
    )
}

/// Adds Accept and Decline actions to friend request notifications so a
/// request can be answered without opening the app.
enum DiscordFriendRequestNotification {
    static let categoryIdentifier = "uno.discord.friendRequest.actions"
    static let acceptActionIdentifier = "uno.discord.friendRequest.accept"
    static let declineActionIdentifier = "uno.discord.friendRequest.decline"

    static var areNotificationsEnabled: Bool {
        UserDefaults.standard.object(
            forKey: DiscordConfig.friendRequestNotificationsEnabledKey
        ) as? Bool ?? true
    }

    static var category: UNNotificationCategory {
        let accept = UNNotificationAction(
            identifier: acceptActionIdentifier,
            title: "Accept",
            options: []
        )
        let decline = UNNotificationAction(
            identifier: declineActionIdentifier,
            title: "Decline",
            options: [.destructive]
        )
        return UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [accept, decline],
            intentIdentifiers: [],
            options: []
        )
    }

    static func respond(
        actionIdentifier: String,
        userID: String
    ) async -> Bool {
        guard !userID.isEmpty else { return false }
        guard let rawToken = ApiKeyManager.shared.get(
            key: DiscordConfig.userTokenKey
        ) else {
            return false
        }
        let token = DiscordConfig.normalizedToken(rawToken)
        guard !token.isEmpty else { return false }

        let accepted: Bool
        if actionIdentifier == acceptActionIdentifier {
            accepted = true
        } else if actionIdentifier == declineActionIdentifier {
            accepted = false
        } else {
            return false
        }

        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25

        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let client = DiscordAPIClient(token: token, session: session)

        do {
            if accepted {
                try await client.acceptFriendRequest(userID: userID)
            } else {
                try await client.removeRelationship(userID: userID)
            }
        } catch {
            return false
        }

        await MainActor.run {
            DiscordSession.shared.handleFriendRequestAnswered(
                userID: userID,
                accepted: accepted
            )
            NotificationCenter.default.post(
                name: .discordFriendRequestAnswered,
                object: nil,
                userInfo: [
                    "userID": userID,
                    "accepted": accepted
                ]
            )
        }
        return true
    }
}
