import Foundation

/// A conversation opened recently on the device, saved so the quick switcher
/// can list it again across launches.
struct DiscordRecentConversation: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case directMessage
        case groupDM
        case textChannel
    }

    let id: String
    let title: String
    let guildID: String?
    let kind: Kind
    let symbol: String?
    let avatarURL: String?

    init(conversation: DiscordConversation) {
        self.id = conversation.id
        self.title = conversation.title
        self.guildID = conversation.guildID
        switch conversation.kind {
        case .directMessage:
            self.kind = .directMessage
        case .groupDM:
            self.kind = .groupDM
        case .textChannel:
            self.kind = .textChannel
        }
        self.symbol = conversation.symbol
        self.avatarURL = conversation.avatarURL?.absoluteString
    }

    var conversationKind: DiscordConversation.Kind {
        switch kind {
        case .directMessage:
            return .directMessage
        case .groupDM:
            return .groupDM
        case .textChannel:
            return .textChannel
        }
    }

    var avatar: URL? {
        guard let avatarURL, !avatarURL.isEmpty else { return nil }
        return URL(string: avatarURL)
    }

    /// A conversation from the saved details for when Discord has no live
    /// copy to hand back.
    func fallbackConversation() -> DiscordConversation {
        DiscordConversation(
            id: id,
            title: title,
            kind: conversationKind,
            guildID: guildID,
            avatarURL: avatar,
            symbol: symbol
        )
    }
}

/// Recent conversations opened on the device, newest first.
enum DiscordRecentConversationStore {
    private static let defaultsKey = "uno.recentConversations"
    private static let maxCount = 6

    static func load() -> [DiscordRecentConversation] {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let stored = try? JSONDecoder().decode(
                [DiscordRecentConversation].self,
                from: data
              ) else {
            return []
        }

        var seen = Set<String>()
        var result: [DiscordRecentConversation] = []

        for item in stored {
            guard !item.id.isEmpty, seen.insert(item.id).inserted else { continue }
            result.append(item)
            if result.count == maxCount { break }
        }

        return result
    }

    static func save(_ conversations: [DiscordRecentConversation]) {
        guard let data = try? JSONEncoder().encode(conversations) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    static func recording(
        _ conversation: DiscordConversation,
        in existing: [DiscordRecentConversation]
    ) -> [DiscordRecentConversation] {
        guard !conversation.id.isEmpty else { return existing }

        let entry = DiscordRecentConversation(conversation: conversation)
        var updated = existing.filter { $0.id != entry.id }
        updated.insert(entry, at: 0)
        return Array(updated.prefix(maxCount))
    }
}
