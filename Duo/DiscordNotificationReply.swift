import Foundation
import UserNotifications

/// Adds a Reply action to DM and mention notifications so a quick reply can be
/// sent through Discord without opening the app.
enum DiscordNotificationReply {
    static let categoryIdentifier = "uno.discord.message.reply"
    static let actionIdentifier = "uno.discord.message.reply.action"

    static func registerCategories() {
        let reply = UNTextInputNotificationAction(
            identifier: actionIdentifier,
            title: "Reply",
            options: [],
            textInputButtonTitle: "Send",
            textInputPlaceholder: "Message"
        )
        let category = UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [reply],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([
            category,
            DiscordFriendRequestNotification.category
        ])
    }

    static func sendReply(
        _ text: String,
        channelID: String
    ) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !channelID.isEmpty else { return false }
        guard let rawToken = ApiKeyManager.shared.get(
            key: DiscordConfig.userTokenKey
        ) else {
            return false
        }
        let token = DiscordConfig.normalizedToken(rawToken)
        guard !token.isEmpty else { return false }

        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25

        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let client = DiscordAPIClient(token: token, session: session)

        do {
            let message = try await client.sendMessage(
                channelID: channelID,
                content: trimmed
            )
            DiscordUnreadStore.shared.markSeen(
                channelID: channelID,
                lastMessageID: message.id
            )
            await MainActor.run {
                DiscordSession.shared.refreshUnreadSnapshot()
            }
            return true
        } catch {
            return false
        }
    }
}
