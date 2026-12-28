import Foundation
import UserNotifications

enum DiscordBackgroundNotifications {
    static func schedule(
        messages: [DiscordMessage],
        conversation: DiscordConversation,
        guildName: String?,
        isMention: Bool = false
    ) async {
        guard !DiscordNotificationPause.isPaused else { return }
        guard let latest = messages.last else { return }

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        guard settings.authorizationStatus == .authorized ||
              settings.authorizationStatus == .provisional ||
              settings.authorizationStatus == .ephemeral else {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = latest.author.displayName
        content.subtitle = subtitle(for: conversation, guildName: guildName)
        content.body = body(messages: messages, latest: latest)
        content.sound = .default

        let isDirectMessage = conversation.kind == .directMessage ||
            conversation.kind == .groupDM
        if isDirectMessage || isMention {
            content.categoryIdentifier = DiscordNotificationReply.categoryIdentifier
        }

        var userInfo: [String: Any] = [
            "channelID": conversation.id,
            "messageID": latest.id,
            "channelTitle": conversation.title,
            "kind": conversation.kind.notificationValue
        ]
        if let guildID = conversation.guildID, !guildID.isEmpty {
            userInfo["guildID"] = guildID
        }
        if let guildName, !guildName.isEmpty {
            userInfo["guildName"] = guildName
        }
        content.userInfo = userInfo

        let identifier = "discord-\(conversation.id)-\(latest.id)"
        let request = UNNotificationRequest(
            identifier: identifier,
            content: content,
            trigger: nil
        )

        try? await center.add(request)
    }

    static func scheduleFriendRequests(_ requests: [DiscordUser]) async {
        guard !DiscordNotificationPause.isPaused else { return }
        guard !requests.isEmpty else { return }

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        guard settings.authorizationStatus == .authorized ||
              settings.authorizationStatus == .provisional ||
              settings.authorizationStatus == .ephemeral else {
            return
        }

        for user in requests {
            let content = UNMutableNotificationContent()
            content.title = "Friend Request"
            content.subtitle = user.displayName
            content.body = "@\(user.username) sent you a friend request."
            content.sound = .default
            content.categoryIdentifier = DiscordFriendRequestNotification.categoryIdentifier
            content.userInfo = [
                "kind": "friendRequest",
                "userID": user.id
            ]

            let identifier = "friend-request-\(user.id)"
            let request = UNNotificationRequest(
                identifier: identifier,
                content: content,
                trigger: nil
            )

            try? await center.add(request)
        }
    }

    static func scheduleFriendRequestError(accepted: Bool) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        guard settings.authorizationStatus == .authorized ||
              settings.authorizationStatus == .provisional ||
              settings.authorizationStatus == .ephemeral else {
            return
        }

        let content = UNMutableNotificationContent()
        content.title = accepted
            ? "Couldn’t accept friend request"
            : "Couldn’t decline friend request"
        content.body = "Open Uno to try again."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "friend-request-error-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )

        try? await center.add(request)
    }

    private static func subtitle(
        for conversation: DiscordConversation,
        guildName: String?
    ) -> String {
        switch conversation.kind {
        case .directMessage:
            return "Direct Message"
        case .groupDM:
            return conversation.title == "Group DM"
                ? "Group DM"
                : "Group DM • \(conversation.title)"
        case .textChannel:
            if let guildName, !guildName.isEmpty {
                return "#\(conversation.title) • \(guildName)"
            }
            return "#\(conversation.title)"
        }
    }

    private static func body(
        messages: [DiscordMessage],
        latest: DiscordMessage
    ) -> String {
        let content = latest.previewText

        if messages.count > 1 {
            if content.isEmpty {
                return "\(messages.count) new messages"
            }
            return "\(messages.count) new messages • \(content)"
        }

        return content.isEmpty ? "New message" : content
    }
}
