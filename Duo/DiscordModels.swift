import Foundation

enum DiscordConfig {
    static let userTokenKey = "DISCORD_USER_TOKEN"
}

struct DiscordUser: Codable, Identifiable, Hashable {
    let id: String
    let username: String
    let globalName: String?
    let avatar: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case username
        case globalName = "global_name"
        case avatar
    }

    var displayName: String {
        if let globalName, !globalName.isEmpty {
            return globalName
        }
        return username
    }

    var avatarURL: URL? {
        DiscordCDN.avatarURL(for: self)
    }
}

struct DiscordGuild: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let icon: String?

    var iconURL: URL? {
        DiscordCDN.guildIconURL(for: self)
    }
}

struct DiscordDMChannel: Codable, Identifiable, Hashable {
    let id: String
    let type: Int
    let recipients: [DiscordUser]?
    let name: String?
    let lastMessageId: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case recipients
        case name
        case lastMessageId = "last_message_id"
    }
}

struct DiscordChannel: Codable, Identifiable, Hashable {
    let id: String
    let type: Int
    let name: String?
    let guildId: String?
    let position: Int?
    let lastMessageId: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case name
        case guildId = "guild_id"
        case position
        case lastMessageId = "last_message_id"
    }
}

struct DiscordEmoji: Codable, Hashable {
    let id: String?
    let name: String?

    var display: String {
        name ?? "?"
    }

    var apiValue: String {
        if let id, !id.isEmpty, let name, !name.isEmpty {
            return "\(name):\(id)"
        }
        return name ?? ""
    }
}

struct DiscordReaction: Codable, Hashable, Identifiable {
    var count: Int
    var me: Bool
    let emoji: DiscordEmoji

    var id: String {
        emoji.apiValue
    }
}

struct DiscordAttachment: Codable, Hashable, Identifiable {
    let id: String
    let filename: String
    let contentType: String?
    let size: Int
    let url: String
    let proxyUrl: String?
    let height: Int?
    let width: Int?

    private enum CodingKeys: String, CodingKey {
        case id
        case filename
        case contentType = "content_type"
        case size
        case url
        case proxyUrl = "proxy_url"
        case height
        case width
    }

    var isImage: Bool {
        if let contentType {
            return contentType.hasPrefix("image/")
        }
        return width != nil && height != nil
    }

    var imageURL: URL? {
        guard isImage else { return nil }
        return URL(string: url)
    }
}

struct DiscordPendingAttachment {
    let data: Data
    let filename: String
    let mimeType: String
}

struct DiscordMessage: Codable, Identifiable, Hashable {
    let id: String
    let channelId: String
    let content: String
    let timestamp: String
    let author: DiscordUser
    var reactions: [DiscordReaction]?
    let attachments: [DiscordAttachment]?

    private enum CodingKeys: String, CodingKey {
        case id
        case channelId = "channel_id"
        case content
        case timestamp
        case author
        case reactions
        case attachments
    }
}

struct DiscordConversation: Identifiable, Hashable {
    enum Kind: Hashable {
        case directMessage
        case groupDM
        case textChannel
    }

    let id: String
    let title: String
    let detail: String
    let kind: Kind
    let avatarURL: URL?
    let symbol: String?
    let guildID: String?
    let lastMessageID: String?

    init?(dm: DiscordDMChannel) {
        guard dm.type == 1 || dm.type == 3 else { return nil }

        let recipients = dm.recipients ?? []
        self.id = dm.id
        self.guildID = nil
        self.lastMessageID = dm.lastMessageId

        if dm.type == 1 {
            let recipient = recipients.first
            self.title = recipient?.displayName ?? "Direct Message"
            self.detail = "Direct Message"
            self.kind = .directMessage
            self.avatarURL = recipient?.avatarURL
            self.symbol = nil
        } else {
            let groupName = dm.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.title = groupName.isEmpty ? "Group DM" : groupName
            let names = recipients.map(\.displayName).joined(separator: ", ")
            self.detail = names.isEmpty ? "Group DM" : names
            self.kind = .groupDM
            self.avatarURL = recipients.first?.avatarURL
            self.symbol = "person.2.fill"
        }
    }

    init(channel: DiscordChannel) {
        self.id = channel.id
        self.title = channel.name ?? "channel"
        self.detail = ""
        self.kind = .textChannel
        self.avatarURL = nil
        self.symbol = "number"
        self.guildID = channel.guildId
        self.lastMessageID = channel.lastMessageId
    }
}

enum DiscordCDN {
    static func avatarURL(for user: DiscordUser) -> URL? {
        if let avatar = user.avatar, !avatar.isEmpty {
            return URL(string: "https://cdn.discordapp.com/avatars/\(user.id)/\(avatar).png?size=128")
        }

        let index = ((UInt64(user.id) ?? 0) >> 22) % 6
        return URL(string: "https://cdn.discordapp.com/embed/avatars/\(index).png")
    }

    static func guildIconURL(for guild: DiscordGuild) -> URL? {
        guard let icon = guild.icon, !icon.isEmpty else { return nil }
        return URL(string: "https://cdn.discordapp.com/icons/\(guild.id)/\(icon).png?size=128")
    }
}

enum DiscordTimestamp {
    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plainFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    static func shortTime(_ timestamp: String) -> String {
        guard let date = fractionalFormatter.date(from: timestamp) ?? plainFormatter.date(from: timestamp) else {
            return ""
        }
        return timeFormatter.string(from: date)
    }
}

extension String {
    var discordInitials: String {
        let parts = split(whereSeparator: { $0.isWhitespace || $0 == "_" || $0 == "." }).prefix(2)
        let letters = parts.compactMap { $0.first }
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }
}
