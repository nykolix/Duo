import Combine
import Foundation

struct DiscordNotificationRoute: Equatable {
    let id = UUID()
    let channelID: String
    let messageID: String?
    let guildID: String?
    let channelTitle: String?
    let guildName: String?
    let kind: DiscordConversation.Kind?

    static func == (lhs: DiscordNotificationRoute, rhs: DiscordNotificationRoute) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
final class DiscordNotificationRouter: ObservableObject {
    static let shared = DiscordNotificationRouter()

    @Published private(set) var pendingRoute: DiscordNotificationRoute?
    @Published private(set) var pendingOpenAddFriend = false

    private init() {}

    func open(_ route: DiscordNotificationRoute) {
        pendingRoute = route
    }

    func takePendingRoute() -> DiscordNotificationRoute? {
        let route = pendingRoute
        pendingRoute = nil
        return route
    }

    func openAddFriend() {
        pendingOpenAddFriend = true
    }

    func takePendingOpenAddFriend() -> Bool {
        let value = pendingOpenAddFriend
        pendingOpenAddFriend = false
        return value
    }
}

extension DiscordConversation.Kind {
    init(notificationValue: String?) {
        switch notificationValue {
        case "text":
            self = .textChannel
        case "group":
            self = .groupDM
        default:
            self = .directMessage
        }
    }

    var notificationValue: String {
        switch self {
        case .directMessage:
            return "dm"
        case .groupDM:
            return "group"
        case .textChannel:
            return "text"
        }
    }
}

extension DiscordConversation {
    init?(route: DiscordNotificationRoute) {
        guard let title = route.channelTitle, !title.isEmpty else { return nil }

        let resolvedKind = route.kind ??
            (route.guildID == nil ? .directMessage : .textChannel)

        self.id = route.channelID
        self.title = title
        self.detail = resolvedKind == .textChannel
            ? ""
            : (resolvedKind == .groupDM ? "Group DM" : "Direct Message")
        self.kind = resolvedKind
        self.avatarURL = nil
        self.symbol = resolvedKind == .textChannel
            ? "number"
            : (resolvedKind == .groupDM ? "person.2.fill" : nil)
        self.guildID = route.guildID
        self.lastMessageID = route.messageID
        self.primaryTag = nil
        self.recipientID = nil
    }
}
