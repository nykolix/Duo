import Foundation

enum DiscordConfig {
    static let userTokenKey = "DISCORD_USER_TOKEN"
    static let previousUserTokenKey = "DISCORD_USER_TOKEN_PREVIOUS"
    static let appLockEnabledKey = "UnoFaceIDLockEnabled"
    static let appAutoLockMinutesKey = "UnoFaceIDAutoLockMinutes"
    static let friendRequestNotificationsEnabledKey = "UnoFriendRequestNotificationsEnabled"
    static let notificationsPausedUntilKey = "UnoNotificationsPausedUntil"

    static func normalizedToken(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if value.lowercased().hasPrefix("authorization:") {
            value = String(value.dropFirst("authorization:".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if value.count >= 2,
           (value.hasPrefix("\"") && value.hasSuffix("\"")) ||
           (value.hasPrefix("'") && value.hasSuffix("'")) {
            value = String(value.dropFirst().dropLast())
        }

        if value.lowercased().hasPrefix("bearer ") {
            value = String(value.dropFirst("bearer ".count))
        }

        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var buildLabel: String {
        if let commit = Bundle.main.object(forInfoDictionaryKey: "UnoBuildCommit") as? String,
           !commit.isEmpty {
            return commit
        }
        let version = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "1.0"
        let build = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion"
        ) as? String ?? "1"
        return "\(version) (\(build))"
    }
}

struct DiscordUserSettings: Codable {
    let status: String?
}

enum DiscordPresenceStatus: String, CaseIterable, Identifiable {
    case online
    case idle
    case dnd
    case offline

    var id: String { rawValue }

    var label: String {
        switch self {
        case .online:
            return "Online"
        case .idle:
            return "Idle"
        case .dnd:
            return "Do Not Disturb"
        case .offline:
            return "Offline"
        }
    }

    var gatewayValue: String {
        self == .offline ? "invisible" : rawValue
    }

    init(settingsValue: String?) {
        switch settingsValue?.lowercased() {
        case "idle":
            self = .idle
        case "dnd":
            self = .dnd
        case "invisible", "offline":
            self = .offline
        default:
            self = .online
        }
    }
}

struct DiscordUserPresence: Equatable {
    let status: DiscordPresenceStatus
    let statusText: String?
}

struct DiscordPresenceActivity: Equatable {
    let name: String
    let details: String?
    let state: String?
    let album: String?
    let startedAt: Date?
    let endsAt: Date?
}

struct DiscordTypingEvent: Equatable {
    let channelID: String
    let userID: String
    let displayName: String?
}

struct DiscordTypingUser: Identifiable, Equatable {
    let userID: String
    let displayName: String

    var id: String {
        userID
    }
}

struct DiscordVoiceMember: Identifiable, Equatable {
    let userID: String
    let displayName: String
    let avatarURL: URL?

    var id: String {
        userID
    }
}

struct DiscordVoiceState: Equatable {
    let guildID: String
    let channelID: String
    let member: DiscordVoiceMember
}

struct DiscordRole: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let color: Int?
    let position: Int?
    let managed: Bool?
}

struct DiscordGuildMember: Codable, Identifiable, Hashable {
    let user: DiscordUser
    let nick: String?
    let roles: [String]?
    let joinedAt: String?

    var id: String {
        user.id
    }

    var displayName: String {
        if let nick, !nick.isEmpty {
            return nick
        }
        return user.displayName
    }

    var joinedDate: Date? {
        guard let joinedAt else { return nil }
        return DiscordTimestamp.date(from: joinedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case user
        case nick
        case roles
        case joinedAt = "joined_at"
    }
}

struct DiscordConnection: Codable, Identifiable {
    let id: String
    let type: String
    let name: String?
    let verified: Bool?
    let revoked: Bool?
}

struct DiscordSpotifyAccessToken: Codable {
    let accessToken: String

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
    }
}

struct DiscordPrimaryGuild: Codable, Hashable {
    let identityGuildID: String?
    let identityEnabled: Bool?
    let tag: String?
    let badge: String?

    private enum CodingKeys: String, CodingKey {
        case identityGuildID = "identity_guild_id"
        case identityEnabled = "identity_enabled"
        case tag
        case badge
    }

    var displayTag: String? {
        guard let tag, !tag.isEmpty else { return nil }
        return tag
    }
}

struct DiscordUser: Codable, Identifiable, Hashable {
    let id: String
    let username: String
    let globalName: String?
    let avatar: String?
    let bot: Bool?
    let primaryGuild: DiscordPrimaryGuild?
    let publicFlags: Int?
    let premiumType: Int?

    private enum CodingKeys: String, CodingKey {
        case id
        case username
        case globalName = "global_name"
        case avatar
        case bot
        case primaryGuild = "primary_guild"
        case publicFlags = "public_flags"
        case premiumType = "premium_type"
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

    func withAvatar(_ avatar: String?) -> DiscordUser {
        DiscordUser(
            id: id,
            username: username,
            globalName: globalName,
            avatar: avatar,
            bot: bot,
            primaryGuild: primaryGuild,
            publicFlags: publicFlags,
            premiumType: premiumType
        )
    }
}

struct DiscordMutualGuild: Codable, Identifiable, Hashable {
    let id: String
    let nick: String?
}

struct DiscordUserProfile: Codable {
    let bio: String?
    let mutualGuilds: [DiscordMutualGuild]?
    let mutualFriends: [DiscordUser]?
    let banner: String?
    let accentColor: Int?
}

struct DiscordGuildBoostInfo: Codable, Equatable {
    let tier: Int
    let count: Int
}

struct DiscordGuild: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let icon: String?
    let banner: String?
    let description: String?
    let features: [String]?
    let approximateMemberCount: Int?
    let approximatePresenceCount: Int?
    let premiumTier: Int?
    let premiumSubscriptionCount: Int?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case icon
        case banner
        case description
        case features
        case approximateMemberCount = "approximate_member_count"
        case approximatePresenceCount = "approximate_presence_count"
        case premiumTier = "premium_tier"
        case premiumSubscriptionCount = "premium_subscription_count"
    }

    var iconURL: URL? {
        DiscordCDN.guildIconURL(for: self)
    }

    var bannerURL: URL? {
        DiscordCDN.guildBannerURL(for: self)
    }

    var creationDate: Date? {
        guard let value = UInt64(id), value > 0 else { return nil }
        let milliseconds = (value >> 22) + 1_420_070_400_000
        return Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    var isVerified: Bool {
        features?.contains("VERIFIED") == true
    }

    var isCommunity: Bool {
        features?.contains("COMMUNITY") == true
    }
}

struct DiscordDMChannel: Codable, Identifiable, Hashable {
    let id: String
    let type: Int
    let recipients: [DiscordUser]?
    let name: String?
    let icon: String?
    let lastMessageId: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case recipients
        case name
        case icon
        case lastMessageId = "last_message_id"
    }
}

struct DiscordThreadMetadata: Codable, Hashable {
    let archived: Bool?
    let locked: Bool?
    let archiveTimestamp: String?
    let autoArchiveDuration: Int?
    let createTimestamp: String?

    private enum CodingKeys: String, CodingKey {
        case archived
        case locked
        case archiveTimestamp = "archive_timestamp"
        case autoArchiveDuration = "auto_archive_duration"
        case createTimestamp = "create_timestamp"
    }
}

struct DiscordChannel: Codable, Identifiable, Hashable {
    let id: String
    let type: Int
    let name: String?
    let topic: String?
    let guildId: String?
    let parentId: String?
    let position: Int?
    let lastMessageId: String?
    let messageCount: Int?
    let memberCount: Int?
    let rateLimitPerUser: Int?
    let threadMetadata: DiscordThreadMetadata?

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case name
        case topic
        case guildId = "guild_id"
        case parentId = "parent_id"
        case position
        case lastMessageId = "last_message_id"
        case messageCount = "message_count"
        case memberCount = "member_count"
        case rateLimitPerUser = "rate_limit_per_user"
        case threadMetadata = "thread_metadata"
    }

    var isTextBased: Bool {
        type == 0 || type == 5
    }

    var isVoice: Bool {
        type == 2 || type == 13
    }

    var isCategory: Bool {
        type == 4
    }

    var isForum: Bool {
        type == 15 || type == 16
    }
}

struct DiscordEmoji: Codable, Hashable {
    let id: String?
    let name: String?
    let animated: Bool?
    let available: Bool?

    init(
        id: String?,
        name: String?,
        animated: Bool? = nil,
        available: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.animated = animated
        self.available = available
    }

    var display: String {
        name ?? "?"
    }

    var apiValue: String {
        if let id, !id.isEmpty, let name, !name.isEmpty {
            return "\(name):\(id)"
        }
        return name ?? ""
    }

    var imageURL: URL? {
        guard let id, !id.isEmpty else { return nil }
        let ext = animated == true ? "gif" : "png"
        return URL(string: "https://cdn.discordapp.com/emojis/\(id).\(ext)?size=48")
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
    let spoiler: Bool?

    private enum CodingKeys: String, CodingKey {
        case id
        case filename
        case contentType = "content_type"
        case size
        case url
        case proxyUrl = "proxy_url"
        case height
        case width
        case spoiler
    }

    var isSpoiler: Bool {
        spoiler == true || filename.uppercased().hasPrefix("SPOILER_")
    }

    var isImage: Bool {
        if let contentType {
            return contentType.hasPrefix("image/")
        }
        return width != nil && height != nil
    }

    var isAudio: Bool {
        if let contentType {
            return contentType.lowercased().hasPrefix("audio/")
        }

        let lower = filename.lowercased()
        return [".mp3", ".m4a", ".wav", ".ogg", ".aac", ".flac", ".opus"]
            .contains { lower.hasSuffix($0) }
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

struct DiscordMessageReference: Codable, Hashable {
    let type: Int?
    let messageID: String?
    let channelID: String?
    let guildID: String?

    private enum CodingKeys: String, CodingKey {
        case type
        case messageID = "message_id"
        case channelID = "channel_id"
        case guildID = "guild_id"
    }
}

struct DiscordMessagePreview: Codable, Hashable {
    let id: String
    let content: String
    let author: DiscordUser
    let attachments: [DiscordAttachment]?

    var previewText: String {
        let trimmed = content
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if let attachments, !attachments.isEmpty {
            return attachments.contains(where: { $0.isImage }) ? "Photo" : "Attachment"
        }
        return ""
    }
}

struct DiscordEmbedMedia: Codable, Hashable {
    let url: String?
    let proxyUrl: String?
    let width: Int?
    let height: Int?

    private enum CodingKeys: String, CodingKey {
        case url
        case proxyUrl = "proxy_url"
        case width
        case height
    }

    var imageURL: URL? {
        guard let url, let parsed = URL(string: url) else { return nil }
        let scheme = parsed.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else { return nil }
        return parsed
    }
}

struct DiscordEmbedProvider: Codable, Hashable {
    let name: String?
    let url: String?
}

struct DiscordEmbed: Codable, Hashable {
    let title: String?
    let type: String?
    let description: String?
    let url: String?
    let color: Int?
    let provider: DiscordEmbedProvider?
    let thumbnail: DiscordEmbedMedia?
    let image: DiscordEmbedMedia?

    var linkURL: URL? {
        guard let url, let parsed = URL(string: url) else { return nil }
        let scheme = parsed.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" else { return nil }
        return parsed
    }

    var siteName: String? {
        if let name = provider?.name?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            return name
        }
        guard let host = linkURL?.host, !host.isEmpty else { return nil }
        if host.lowercased().hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }

    var accentColor: UInt32? {
        guard let color, color > 0, color <= 0xFFFFFF else { return nil }
        return UInt32(color)
    }

    var hasContent: Bool {
        let trimmedTitle = title?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedDescription = description?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedTitle.isEmpty || !trimmedDescription.isEmpty {
            return true
        }
        if siteName != nil || linkURL != nil {
            return true
        }
        return image?.imageURL != nil || thumbnail?.imageURL != nil
    }
}

struct DiscordMessage: Codable, Identifiable, Hashable {
    let id: String
    let channelId: String
    var content: String
    let timestamp: String
    let author: DiscordUser
    var reactions: [DiscordReaction]?
    let attachments: [DiscordAttachment]?
    var embeds: [DiscordEmbed]?
    let messageReference: DiscordMessageReference?
    let referencedMessage: DiscordMessagePreview?
    var pinned: Bool?

    private enum CodingKeys: String, CodingKey {
        case id
        case channelId = "channel_id"
        case content
        case timestamp
        case author
        case reactions
        case attachments
        case embeds
        case messageReference = "message_reference"
        case referencedMessage = "referenced_message"
        case pinned
    }

    var date: Date? {
        DiscordTimestamp.date(from: timestamp)
    }

    var previewText: String {
        let trimmed = content.discordSanitizedText
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmed.isEmpty {
            return trimmed
        }

        if let attachments, !attachments.isEmpty {
            if attachments.contains(where: { $0.isImage }) {
                return "Photo"
            }
            return attachments.first?.filename ?? "Attachment"
        }

        return ""
    }

    func listPreview(currentUserID: String?, conversation: DiscordConversation) -> String {
        let text = previewText
        guard !text.isEmpty else { return "" }

        if let currentUserID, author.id == currentUserID {
            return "You: \(text)"
        }

        if conversation.kind == .groupDM {
            return "\(author.displayName): \(text)"
        }

        return text
    }
}

struct DiscordMessagePatch: Codable {
    let id: String
    let channelId: String?
    let content: String?
    let timestamp: String?
    let author: DiscordUser?
    let reactions: [DiscordReaction]?
    let attachments: [DiscordAttachment]?
    let embeds: [DiscordEmbed]?
    let messageReference: DiscordMessageReference?
    let referencedMessage: DiscordMessagePreview?
    let pinned: Bool?

    private enum CodingKeys: String, CodingKey {
        case id
        case channelId = "channel_id"
        case content
        case timestamp
        case author
        case reactions
        case attachments
        case embeds
        case messageReference = "message_reference"
        case referencedMessage = "referenced_message"
        case pinned
    }
}

extension DiscordMessage {
    func applying(_ patch: DiscordMessagePatch) -> DiscordMessage {
        DiscordMessage(
            id: id,
            channelId: patch.channelId ?? channelId,
            content: patch.content ?? content,
            timestamp: patch.timestamp ?? timestamp,
            author: patch.author ?? author,
            reactions: patch.reactions ?? reactions,
            attachments: patch.attachments ?? attachments,
            embeds: patch.embeds ?? embeds,
            messageReference: patch.messageReference ?? messageReference,
            referencedMessage: patch.referencedMessage ?? referencedMessage,
            pinned: patch.pinned ?? pinned
        )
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
    let primaryTag: String?
    let recipientID: String?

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
            self.primaryTag = recipient?.primaryGuild?.displayTag
            self.recipientID = recipient?.id
        } else {
            let groupName = dm.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let names = recipients.map(\.displayName).joined(separator: ", ")
            let fallbackTitle = names.isEmpty ? "Group DM" : names

            self.title = groupName.isEmpty ? fallbackTitle : groupName
            self.detail = groupName.isEmpty ? "Group DM" : names
            self.kind = .groupDM
            if let icon = dm.icon, !icon.isEmpty {
                self.avatarURL = DiscordCDN.dmIconURL(channelID: dm.id, icon: icon)
            } else {
                self.avatarURL = recipients.first?.avatarURL
            }
            self.symbol = "person.2.fill"
            self.primaryTag = nil
            self.recipientID = nil
        }
    }

    init(channel: DiscordChannel) {
        self.id = channel.id
        self.title = channel.name ?? "channel"
        self.detail = ""
        self.kind = .textChannel
        self.avatarURL = nil
        self.symbol = channel.isTextBased ? "number" : "speaker.wave.2.fill"
        self.guildID = channel.guildId
        self.lastMessageID = channel.lastMessageId
        self.primaryTag = nil
        self.recipientID = nil
    }

    static let threadSymbol = "arrow.triangle.branch"

    init(thread: DiscordChannel, fallbackGuildID: String? = nil) {
        let trimmed = thread.name?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.id = thread.id
        self.title = trimmed.isEmpty ? "Thread" : trimmed
        self.detail = ""
        self.kind = .textChannel
        self.avatarURL = nil
        self.symbol = Self.threadSymbol
        self.guildID = thread.guildId ?? fallbackGuildID
        self.lastMessageID = thread.lastMessageId
        self.primaryTag = nil
        self.recipientID = nil
    }

    var isThread: Bool {
        kind == .textChannel && symbol == Self.threadSymbol
    }

    var channelLink: String {
        "https://discord.com/channels/\(guildID ?? "@me")/\(id)"
    }

    init(id: String, title: String, guildID: String?) {
        self.id = id
        self.title = title
        self.detail = ""
        self.kind = .textChannel
        self.avatarURL = nil
        self.symbol = "number"
        self.guildID = guildID
        self.lastMessageID = nil
        self.primaryTag = nil
        self.recipientID = nil
    }

    private init(
        copying conversation: DiscordConversation,
        title: String,
        detail: String? = nil,
        lastMessageID: String? = nil
    ) {
        self.id = conversation.id
        self.title = title
        self.detail = detail ?? conversation.detail
        self.kind = conversation.kind
        self.avatarURL = conversation.avatarURL
        self.symbol = conversation.symbol
        self.guildID = conversation.guildID
        self.lastMessageID = lastMessageID ?? conversation.lastMessageID
        self.primaryTag = conversation.primaryTag
        self.recipientID = conversation.recipientID
    }

    func renamingGroup(to name: String) -> DiscordConversation {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard kind == .groupDM, !trimmed.isEmpty else { return self }
        return DiscordConversation(copying: self, title: trimmed)
    }

    func preservingLastMessageID(from previous: DiscordConversation) -> DiscordConversation {
        guard lastMessageID == nil, let previousID = previous.lastMessageID else {
            return self
        }
        return DiscordConversation(
            copying: self,
            title: title,
            detail: detail,
            lastMessageID: previousID
        )
    }

    func addingGroupRecipient(_ recipient: DiscordUser) -> DiscordConversation {
        guard kind == .groupDM, !recipient.id.isEmpty else { return self }
        let name = recipient.displayName
        let separator = ", "

        if detail == "Group DM" {
            let newTitle = title.isEmpty || title == "Group DM"
                ? name
                : "\(title)\(separator)\(name)"
            return DiscordConversation(copying: self, title: newTitle)
        }

        let names = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let newDetail = names.isEmpty ? name : "\(names)\(separator)\(name)"
        return DiscordConversation(copying: self, title: title, detail: newDetail)
    }

    init(id: String, title: String, kind: Kind, guildID: String?) {
        self.id = id
        self.title = title
        self.detail = kind == .textChannel
            ? ""
            : (kind == .groupDM ? "Group DM" : "Direct Message")
        self.kind = kind
        self.avatarURL = nil
        self.symbol = kind == .textChannel
            ? "number"
            : (kind == .groupDM ? "person.2.fill" : nil)
        self.guildID = guildID
        self.lastMessageID = nil
        self.primaryTag = nil
        self.recipientID = nil
    }

    init(
        id: String,
        title: String,
        kind: Kind,
        guildID: String?,
        avatarURL: URL?,
        symbol: String?
    ) {
        self.id = id
        self.title = title
        self.detail = kind == .textChannel
            ? ""
            : (kind == .groupDM ? "Group DM" : "Direct Message")
        self.kind = kind
        self.avatarURL = avatarURL
        self.symbol = symbol ?? (kind == .textChannel
            ? "number"
            : (kind == .groupDM ? "person.2.fill" : nil))
        self.guildID = guildID
        self.lastMessageID = nil
        self.primaryTag = nil
        self.recipientID = nil
    }

    init(directMessageID: String, recipient: DiscordUser) {
        self.id = directMessageID
        self.title = recipient.displayName
        self.detail = "Direct Message"
        self.kind = .directMessage
        self.avatarURL = recipient.avatarURL
        self.symbol = nil
        self.guildID = nil
        self.lastMessageID = nil
        self.primaryTag = recipient.primaryGuild?.displayTag
        self.recipientID = recipient.id
    }
}

enum DiscordCDN {
    static func avatarURL(for user: DiscordUser, size: Int = 256) -> URL? {
        if let avatar = user.avatar, !avatar.isEmpty {
            let ext = avatar.hasPrefix("a_") ? "gif" : "png"
            return URL(string: "https://cdn.discordapp.com/avatars/\(user.id)/\(avatar).\(ext)?size=\(size)")
        }

        let index = ((UInt64(user.id) ?? 0) >> 22) % 6
        return URL(string: "https://cdn.discordapp.com/embed/avatars/\(index).png")
    }

    static func userBannerURL(userID: String, banner: String) -> URL? {
        guard !banner.isEmpty else { return nil }
        let ext = banner.hasPrefix("a_") ? "gif" : "png"
        return URL(string: "https://cdn.discordapp.com/banners/\(userID)/\(banner).\(ext)?size=600")
    }

    static func guildIconURL(for guild: DiscordGuild) -> URL? {
        guard let icon = guild.icon, !icon.isEmpty else { return nil }
        let ext = icon.hasPrefix("a_") ? "gif" : "png"
        return URL(string: "https://cdn.discordapp.com/icons/\(guild.id)/\(icon).\(ext)?size=256")
    }

    static func guildBannerURL(for guild: DiscordGuild) -> URL? {
        guard let banner = guild.banner, !banner.isEmpty else { return nil }
        let ext = banner.hasPrefix("a_") ? "gif" : "png"
        return URL(string: "https://cdn.discordapp.com/banners/\(guild.id)/\(banner).\(ext)?size=1024")
    }

    static func dmIconURL(channelID: String, icon: String) -> URL? {
        let ext = icon.hasPrefix("a_") ? "gif" : "png"
        return URL(string: "https://cdn.discordapp.com/channel-icons/\(channelID)/\(icon).\(ext)?size=256")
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

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMMd yyyy")
        return formatter
    }()

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd yyyy")
        return formatter
    }()

    private static let eventFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static func date(from timestamp: String) -> Date? {
        fractionalFormatter.date(from: timestamp) ?? plainFormatter.date(from: timestamp)
    }

    static func shortTime(_ timestamp: String) -> String {
        guard let date = date(from: timestamp) else { return "" }
        return timeFormatter.string(from: date)
    }

    static func timestampLabel(_ timestamp: String) -> String {
        guard let date = date(from: timestamp) else { return "" }
        let time = timeFormatter.string(from: date)

        if Calendar.current.isDateInToday(date) {
            return "Today at \(time)"
        }
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday at \(time)"
        }

        let day = shortDateFormatter.string(from: date)
        return "\(day) \(time)"
    }

    static func dayLabel(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return "Today"
        }
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday"
        }
        return dayFormatter.string(from: date)
    }

    static func relativeShort(_ timestamp: String) -> String {
        guard let date = date(from: timestamp) else { return "" }
        return relativeShort(date)
    }

    static func eventLabel(_ timestamp: String) -> String {
        guard let date = date(from: timestamp) else { return "" }
        return eventFormatter.string(from: date)
    }

    static func relativeShort(_ date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))

        if seconds < 60 {
            return "now"
        }

        let minutes = Int(seconds / 60)
        if minutes < 60 {
            return "\(minutes)m"
        }

        let hours = minutes / 60
        if hours < 24 {
            return "\(hours)h"
        }

        let days = hours / 24
        if days < 7 {
            return "\(days)d"
        }
        if days < 30 {
            return "\(days / 7)w"
        }
        if days < 365 {
            return "\(days / 30)mo"
        }
        return "\(days / 365)y"
    }
}

struct DiscordRelationship: Codable, Identifiable, Hashable {
    let id: String
    let type: Int
    let user: DiscordUser?

    var isFriend: Bool {
        type == 1
    }

    var displayUser: DiscordUser? {
        if let user {
            return user
        }
        return nil
    }
}

struct DiscordUserNote: Codable {
    let note: String?
}

struct DiscordInviteCode: Codable {
    let code: String
    let guild: DiscordInviteGuild?
    let approximateMemberCount: Int?

    private enum CodingKeys: String, CodingKey {
        case code
        case guild
        case approximateMemberCount = "approximate_member_count"
    }
}

struct DiscordInviteGuild: Codable, Hashable {
    let id: String
    let name: String?
    let icon: String?
}

struct DiscordScheduledEvent: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let description: String?
    let scheduledStartTime: String
    let scheduledEndTime: String?
    let status: Int?
    let entityType: Int?
    let location: String?
    let channelId: String?
    let entityMetadata: DiscordEventMetadata?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case scheduledStartTime = "scheduled_start_time"
        case scheduledEndTime = "scheduled_end_time"
        case status
        case entityType = "entity_type"
        case location
        case channelId = "channel_id"
        case entityMetadata = "entity_metadata"
    }

    var locationText: String? {
        if let location, !location.isEmpty {
            return location
        }
        if let metadataLocation = entityMetadata?.location, !metadataLocation.isEmpty {
            return metadataLocation
        }
        return nil
    }
}

struct DiscordEventMetadata: Codable, Hashable {
    let location: String?
}

extension String {
    var discordSanitizedText: String {
        discordSanitizedText(preservingChannelMentions: false)
    }

    func discordSanitizedText(preservingChannelMentions: Bool) -> String {
        var text = self
        text = text.replacingOccurrences(
            of: "<a?:([A-Za-z0-9_]+):\\d+>",
            with: ":$1:",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: "<@!?\\d+>",
            with: "@user",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: "<@&\\d+>",
            with: "@role",
            options: .regularExpression
        )
        if !preservingChannelMentions {
            text = text.replacingOccurrences(
                of: "<#\\d+>",
                with: "#channel",
                options: .regularExpression
            )
        }
        return text
    }

    var discordInitials: String {
        let parts = split(whereSeparator: { $0.isWhitespace || $0 == "_" || $0 == "." }).prefix(2)
        let letters = parts.compactMap { $0.first }
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }
}
