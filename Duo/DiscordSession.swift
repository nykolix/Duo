import Combine
import Foundation
import UIKit
import UserNotifications

struct DiscordChannelEntry: Identifiable, Hashable {
    let conversation: DiscordConversation
    let type: Int

    var id: String {
        conversation.id
    }

    var isText: Bool {
        type == 0 || type == 5
    }

    var isVoice: Bool {
        type == 2 || type == 13
    }

    var isForum: Bool {
        type == 15 || type == 16
    }

    var iconName: String {
        if isVoice {
            return "speaker.wave.2.fill"
        }
        if isForum {
            return "list.bullet"
        }
        return "number"
    }
}

struct DiscordChannelSection: Identifiable {
    let id: String
    let title: String?
    let position: Int
    let channels: [DiscordChannelEntry]
}

/// Where the "New Messages" divider goes in a conversation that had unread
/// messages when it was opened.
struct DiscordNewMessagesMarker: Equatable {
    let firstUnreadMessageID: String
    let unreadCount: Int
}

/// A server search hit with the channel it belongs to.
struct DiscordGuildSearchResult: Identifiable, Equatable {
    let message: DiscordMessage
    let channelID: String
    let channelName: String

    var id: String {
        message.id
    }
}

/// A server channel that can be picked as a forward destination.
struct DiscordForwardChannel: Identifiable, Hashable {
    let conversation: DiscordConversation
    let guildName: String

    var id: String {
        conversation.id
    }
}

/// A message the chat screen should scroll to and briefly highlight once it
/// opens.
struct DiscordMessageJumpRequest: Equatable {
    let channelID: String
    let messageID: String
}

enum DiscordSessionError: LocalizedError {
    case notConnected
    case invalidInvite
    case emptyUsername
    case emptyServerName
    case emptyChannelName
    case emptyCategoryName
    case emptyGroupName
    case invalidConversation

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Connect to Discord first."
        case .invalidInvite:
            return "Paste a Discord invite link or code."
        case .emptyUsername:
            return "Enter a Discord username."
        case .emptyServerName:
            return "Enter a server name."
        case .emptyChannelName:
            return "Enter a channel name."
        case .emptyCategoryName:
            return "Enter a category name."
        case .emptyGroupName:
            return "Enter a group name."
        case .invalidConversation:
            return "Discord didn’t return a conversation."
        }
    }
}

@MainActor
final class DiscordSession: ObservableObject {
    static let shared = DiscordSession()

    @Published private(set) var user: DiscordUser?
    @Published private(set) var guilds: [DiscordGuild] = []
    @Published private(set) var dmConversations: [DiscordConversation] = []
    @Published private(set) var guildSections: [DiscordChannelSection] = []
    @Published private(set) var activeThreadsByParent: [String: [DiscordChannel]] = [:]
    @Published private(set) var selectedGuildID: String?
    @Published private(set) var messagesByChannel: [String: [DiscordMessage]] = [:]
    @Published private(set) var loadingMessageIDs: Set<String> = []
    @Published private(set) var loadingOlderMessageIDs: Set<String> = []
    @Published private(set) var messageErrors: [String: String] = [:]
    @Published private(set) var dmPreviews: [String: DiscordMessage] = [:]
    @Published private(set) var newMessagesMarkers: [String: DiscordNewMessagesMarker] = [:]
    @Published private(set) var unreadSnapshot = DiscordUnreadSnapshot(counts: [:], channelGuilds: [:])
    @Published private(set) var manuallyUnreadChannelIDs: Set<String> = Set(
        UserDefaults.standard.stringArray(
            forKey: "uno.manuallyUnreadConversations"
        ) ?? []
    )
    @Published private(set) var isLoadingChannels = false
    @Published private(set) var isRestoring = true
    @Published var errorMessage: String?
    @Published var channelError: String?
    @Published private(set) var readActionError: String?
    @Published private(set) var guildActionError: String?
    @Published private(set) var actionConfirmation: String?
    @Published private(set) var blockedUserIDs: Set<String> = []
    @Published private(set) var friendUserIDs: Set<String> = []
    @Published private(set) var outgoingFriendRequestIDs: Set<String> = []
    @Published private(set) var incomingFriendRequestIDs: Set<String> = []

    private var client: DiscordAPIClient?
    private var liveGateway: DiscordGatewayClient?
    private var activeChannelID: String?
    private var activeConversation: DiscordConversation?
    private var isApplicationActive = true
    private var graceTask: Task<Void, Never>?
    private var graceDeadline: Date?
    private var hasFinishedGraceForCurrentAway = false
    private var robloxWasActive = false
    private var robloxWatchTask: Task<Void, Never>?
    private var graceBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var robloxWakeBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var terminationObserver: NSObjectProtocol?
    private var resignActiveObserver: NSObjectProtocol?
    @Published private(set) var isInGracePeriod = false
    @Published private(set) var graceSecondsRemaining = 0
    private var hasRestored = false
    private var messagesLoadedAt: [String: Date] = [:]
    private var noMoreOlderMessages: Set<String> = []
    private var pendingUnreadCounts: [String: Int] = [:]
    private var pendingMessageJump: DiscordMessageJumpRequest?
    private var guildMembersCache: [String: [DiscordGuildMember]] = [:]
    private var guildMembersLoading: Set<String> = []
    private var channelGuildCache: [String: String] = [:]
    private var loadedGuildSectionsCache: [String: [DiscordChannelSection]] = [:]
    private var connectGeneration = 0
    @Published private(set) var presenceStatus: DiscordPresenceStatus = .online
    @Published private(set) var platformIndicator: DiscordPlatformIndicator = DiscordPlatformIndicator.current
    @Published private(set) var presenceActivity: DiscordPresenceActivity?
    @Published private(set) var presences: [String: DiscordUserPresence] = [:]
    @Published private(set) var customStatus: DiscordCustomStatus? = DiscordCustomStatusStore.load()
    @Published private(set) var gatewayReady = false
    @Published private(set) var gatewayStatus = "Not started"
    @Published private(set) var gatewayLastClose = ""
    @Published private(set) var typingByChannel: [String: [DiscordTypingUser]] = [:]
    @Published private(set) var voiceStates: [String: DiscordVoiceState] = [:]
    @Published private(set) var mutedChannelIDs: Set<String> = []
    @Published private(set) var mutedGuildIDs: Set<String> = []
    @Published private(set) var mentionChannelIDs: Set<String> = []
    @Published private(set) var pinnedRevision = 0
    @Published private(set) var gatewayFreezeMinutes: Int = {
        let stored = UserDefaults.standard.integer(
            forKey: "UnoGatewayFreezeMinutes"
        )
        return stored == 0 ? 5 : min(max(stored, 2), 360)
    }()
    private let gatewayFreezeMinutesKey = "UnoGatewayFreezeMinutes"
    private var typingExpiryTasks: [String: Task<Void, Never>] = [:]
    private var muteExpiryTask: Task<Void, Never>?
    private var scheduledMuteExpiry: Date?
    private var hasChosenStatus = false
    private var readActionErrorToken = UUID()
    private var guildActionErrorToken = UUID()
    private var actionConfirmationToken = UUID()
    private var leavingGuildIDs: Set<String> = []
    private var leavingGroupIDs: Set<String> = []

    var effectivePresenceStatus: DiscordPresenceStatus {
        presenceStatus
    }

    var guildConversations: [DiscordConversation] {
        guildSections.flatMap { section in
            section.channels.filter(\.isText).map(\.conversation)
        }
    }

    var visibleConversations: [DiscordConversation] {
        selectedGuildID == nil ? dmConversations : guildConversations
    }

    /// Text channels from a server whose channel list Uno has already loaded.
    func loadedTextChannels(guildID: String) -> [DiscordConversation] {
        let sections: [DiscordChannelSection]
        if selectedGuildID == guildID {
            sections = guildSections
        } else if let cached = loadedGuildSectionsCache[guildID] {
            sections = cached
        } else {
            return []
        }

        return sections.flatMap { section in
            section.channels.filter(\.isText).map(\.conversation)
        }
    }

    /// Text channels from every server whose channel list Uno has loaded, for
    /// forwarding destinations.
    func loadedForwardChannels() -> [DiscordForwardChannel] {
        var result: [DiscordForwardChannel] = []
        var seen = Set<String>()

        for guild in guilds {
            let sections: [DiscordChannelSection]
            if guild.id == selectedGuildID {
                sections = guildSections
            } else if let cached = loadedGuildSectionsCache[guild.id] {
                sections = cached
            } else {
                continue
            }

            for section in sections {
                for entry in section.channels where entry.isText {
                    let conversation = entry.conversation
                    guard seen.insert(conversation.id).inserted else { continue }
                    result.append(
                        DiscordForwardChannel(
                            conversation: conversation,
                            guildName: guild.name
                        )
                    )
                }
            }
        }

        return result
    }

    var selectedGuildName: String? {
        guard let selectedGuildID else { return nil }
        return guilds.first(where: { $0.id == selectedGuildID })?.name
    }

    var selectedGuild: DiscordGuild? {
        guard let selectedGuildID else { return nil }
        return guilds.first(where: { $0.id == selectedGuildID })
    }

    var dmUnread: Int {
        unreadSnapshot.dmUnread
    }

    func unreadCount(for channelID: String) -> Int {
        unreadSnapshot.counts[channelID] ?? 0
    }

    func isConversationMarkedUnread(_ channelID: String) -> Bool {
        manuallyUnreadChannelIDs.contains(channelID)
    }

    /// The unread count shown on a sidebar row, including a local Mark as
    /// Unread flag until the conversation is opened or marked as read.
    func effectiveUnreadCount(for channelID: String) -> Int {
        let count = unreadCount(for: channelID)
        if count > 0 { return count }
        return isConversationMarkedUnread(channelID) ? 1 : 0
    }

    func markConversationUnread(_ conversation: DiscordConversation) {
        guard !conversation.id.isEmpty else { return }
        guard manuallyUnreadChannelIDs.insert(conversation.id).inserted else {
            return
        }
        persistManualUnread()
    }

    func clearManualUnread(for channelID: String) {
        guard manuallyUnreadChannelIDs.remove(channelID) != nil else { return }
        persistManualUnread()
    }

    private func clearManualUnread(inGuildID guildID: String) {
        let sections = selectedGuildID == guildID
            ? guildSections
            : (loadedGuildSectionsCache[guildID] ?? [])
        var channelIDs = Set(
            sections.flatMap(\.channels).map(\.conversation.id)
        )
        for (channelID, channelGuildID) in channelGuildCache
        where channelGuildID == guildID {
            channelIDs.insert(channelID)
        }

        let updated = manuallyUnreadChannelIDs.subtracting(channelIDs)
        guard updated != manuallyUnreadChannelIDs else { return }
        manuallyUnreadChannelIDs = updated
        persistManualUnread()
    }

    private func persistManualUnread() {
        UserDefaults.standard.set(
            Array(manuallyUnreadChannelIDs).sorted(),
            forKey: "uno.manuallyUnreadConversations"
        )
    }

    func guildUnreadCount(_ guildID: String) -> Int {
        unreadSnapshot.guildUnread(guildID)
    }

    func preview(for conversation: DiscordConversation) -> DiscordMessage? {
        dmPreviews[conversation.id]
    }

    func refreshUnreadSnapshot() {
        unreadSnapshot = DiscordUnreadStore.shared.snapshot()
        mutedChannelIDs = DiscordUnreadStore.shared.mutedChannels()
        mutedGuildIDs = DiscordUnreadStore.shared.mutedGuilds()
        mentionChannelIDs = DiscordUnreadStore.shared.mentionChannels()
        scheduleMuteExpiryRefresh()
    }

    func hasUnreadMention(for channelID: String) -> Bool {
        mentionChannelIDs.contains(channelID)
    }

    /// Whether any channel in a server has an unread mention of you.
    func guildHasUnreadMention(_ guildID: String) -> Bool {
        guard !mentionChannelIDs.isEmpty else { return false }
        for channelID in mentionChannelIDs {
            if unreadSnapshot.channelGuilds[channelID] == guildID {
                return true
            }
            if channelGuildCache[channelID] == guildID {
                return true
            }
            if selectedGuildID == guildID,
               guildSections.contains(where: { section in
                   section.channels.contains(where: { $0.conversation.id == channelID })
               }) {
                return true
            }
            if let cached = loadedGuildSectionsCache[guildID],
               cached.contains(where: { section in
                   section.channels.contains(where: { $0.conversation.id == channelID })
               }) {
                return true
            }
        }
        return false
    }

    func isChannelMuted(_ channelID: String) -> Bool {
        mutedChannelIDs.contains(channelID)
    }

    func isGuildMuted(_ guildID: String) -> Bool {
        mutedGuildIDs.contains(guildID)
    }

    func setChannelMuted(_ muted: Bool, for channelID: String) {
        DiscordUnreadStore.shared.setChannelMuted(muted, for: channelID)
        mutedChannelIDs = DiscordUnreadStore.shared.mutedChannels()
        scheduleMuteExpiryRefresh()
    }

    func setGuildMuted(_ muted: Bool, for guildID: String) {
        DiscordUnreadStore.shared.setGuildMuted(muted, for: guildID)
        mutedGuildIDs = DiscordUnreadStore.shared.mutedGuilds()
        scheduleMuteExpiryRefresh()
    }

    /// Mutes a channel for a while; it unmutes itself when the time is up.
    func muteChannel(_ channelID: String, for duration: TimeInterval) {
        DiscordUnreadStore.shared.muteChannel(
            channelID,
            until: Date().addingTimeInterval(duration)
        )
        mutedChannelIDs = DiscordUnreadStore.shared.mutedChannels()
        scheduleMuteExpiryRefresh()
    }

    /// Mutes a server for a while; it unmutes itself when the time is up.
    func muteGuild(_ guildID: String, for duration: TimeInterval) {
        DiscordUnreadStore.shared.muteGuild(
            guildID,
            until: Date().addingTimeInterval(duration)
        )
        mutedGuildIDs = DiscordUnreadStore.shared.mutedGuilds()
        scheduleMuteExpiryRefresh()
    }

    /// Wakes up when the next timed mute ends so the rows and badge refresh.
    private func scheduleMuteExpiryRefresh() {
        guard let next = DiscordUnreadStore.shared.nextMuteExpiry() else {
            muteExpiryTask?.cancel()
            muteExpiryTask = nil
            scheduledMuteExpiry = nil
            return
        }

        if muteExpiryTask != nil,
           let scheduledMuteExpiry,
           abs(scheduledMuteExpiry.timeIntervalSince(next)) < 1 {
            return
        }

        muteExpiryTask?.cancel()
        scheduledMuteExpiry = next
        let delay = max(0.5, next.timeIntervalSinceNow + 0.35)

        muteExpiryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.scheduledMuteExpiry = nil
            self.muteExpiryTask = nil
            self.refreshUnreadSnapshot()
            DiscordUnreadStore.shared.updateBadge()
        }
    }

    func restoreIfNeeded() async {
        guard !hasRestored else { return }
        hasRestored = true

        defer { isRestoring = false }

        guard let token = ApiKeyManager.shared.get(key: DiscordConfig.userTokenKey), !token.isEmpty else {
            return
        }

        let connected = await connect(token: token, rememberAccount: false)
        if connected,
           let user = self.user,
           let activeToken = ApiKeyManager.shared.get(
               key: DiscordConfig.userTokenKey
           ),
           !DiscordSavedAccountsStore.shared.isSaved(user.id),
           !DiscordSavedAccountsStore.shared.wasRemoved(user.id) {
            DiscordSavedAccountsStore.shared.remember(
                user: user,
                token: activeToken,
                platformIndicator: platformIndicator,
                webLoginProperties: DiscordClientProperties.webLoginProperties
            )
        } else if !connected {
            // Let a later launch or background wake try restoring again.
            hasRestored = false
        }
    }

    func connect(
        token: String,
        rememberAccount: Bool = true
    ) async -> Bool {
        let trimmed = DiscordConfig.normalizedToken(token)
        guard !trimmed.isEmpty else {
            errorMessage = "Paste a Discord user token."
            return false
        }

        stopLiveGateway()
        liveGateway = nil
        cancelOfflineGracePeriod()

        var client = DiscordAPIClient(token: trimmed)
        var account: (
            user: DiscordUser,
            guilds: [DiscordGuild],
            dmChannels: [DiscordDMChannel]
        )

        do {
            account = try await loadAccount(with: client)
        } catch {
            if case DiscordAPIError.http(401, _) = error,
               let previous = previousUserToken(excluding: trimmed) {
                let fallbackClient = DiscordAPIClient(token: previous)
                if let recovered = try? await loadAccount(
                    with: fallbackClient
                ) {
                    client = fallbackClient
                    account = recovered
                    _ = ApiKeyManager.shared.set(
                        key: DiscordConfig.userTokenKey,
                        value: previous
                    )
                    ApiKeyManager.shared.remove(
                        key: DiscordConfig.previousUserTokenKey
                    )
                } else {
                    errorMessage = error.localizedDescription
                    return false
                }
            } else {
                errorMessage = error.localizedDescription
                return false
            }
        }

        let user = account.user
        let guilds = account.guilds
        let dmChannels = account.dmChannels

        // Persist the token that actually authenticated before the Gateway
        // starts, so a rotated token from READY can never be overwritten by the
        // originally pasted token.
        _ = ApiKeyManager.shared.set(
            key: DiscordConfig.userTokenKey,
            value: client.authToken
        )

        if rememberAccount {
            DiscordSavedAccountsStore.shared.remember(
                user: user,
                token: client.authToken,
                platformIndicator: platformIndicator,
                webLoginProperties: DiscordClientProperties.webLoginProperties
            )
        } else {
            DiscordSavedAccountsStore.shared.updateToken(
                for: user.id,
                token: client.authToken
            )
        }

        connectGeneration += 1
        self.client = client
        self.user = user
        self.guilds = guilds
        self.activeChannelID = nil
        self.activeConversation = nil
        self.dmConversations = dmChannels
            .compactMap { DiscordConversation(dm: $0) }
            .sorted { lhs, rhs in
                DiscordSnowflake.sortKey(lhs.lastMessageID ?? "0") >
                    DiscordSnowflake.sortKey(rhs.lastMessageID ?? "0")
            }
        self.selectedGuildID = nil
        self.guildSections = []
        self.activeThreadsByParent = [:]
        self.loadedGuildSectionsCache = [:]
        self.messagesByChannel = [:]
        self.loadingMessageIDs = []
        self.loadingOlderMessageIDs = []
        self.noMoreOlderMessages = []
        self.messageErrors = [:]
        self.messagesLoadedAt = [:]
        self.channelGuildCache = [:]
        self.dmPreviews = [:]
        self.newMessagesMarkers = [:]
        self.pendingUnreadCounts = [:]
        self.pendingMessageJump = nil
        self.guildMembersCache = [:]
        self.guildMembersLoading = []
        self.channelError = nil
        self.errorMessage = nil
        self.presenceStatus = .online
        self.hasChosenStatus = false
        self.gatewayReady = false
        self.presenceActivity = nil
        self.presences = [:]
        self.readActionError = nil
        self.guildActionError = nil
        self.actionConfirmation = nil
        self.blockedUserIDs = []
        self.friendUserIDs = []
        self.outgoingFriendRequestIDs = []
        self.incomingFriendRequestIDs = []
        self.clearAllTyping()
        self.voiceStates = [:]

        let unreadStore = DiscordUnreadStore.shared
        unreadStore.activate(
            userID: user.id,
            username: user.username,
            displayName: user.displayName
        )
        for dmChannel in dmChannels {
            guard let conversation = DiscordConversation(dm: dmChannel) else { continue }
            unreadStore.setGuildID(nil, for: conversation.id)
            if let lastMessageID = dmChannel.lastMessageId {
                unreadStore.seedBaselineIfMissing(lastMessageID, for: conversation.id)
            }
        }
        refreshUnreadSnapshot()
        loadDMPreviewsSoon()
        await refreshPresenceStatus()

        Task { @MainActor [weak self] in
            await Task.yield()
            self?.startLiveGatewayIfNeeded()
        }

        return true
    }

    /// Switches to another remembered account using the token saved in
    /// Keychain. The current account stays remembered.
    func switchAccount(to account: DiscordSavedAccount) async -> Bool {
        guard account.id != user?.id else { return true }
        guard let token = DiscordSavedAccountsStore.shared.token(for: account.id) else {
            errorMessage = "This account’s token isn’t saved on this device."
            return false
        }

        let previousWebLogin = DiscordClientProperties.webLoginProperties
        let previousIndicator = platformIndicator
        applyStoredConfiguration(for: account)

        let connected = await connect(token: token)
        guard connected else {
            DiscordClientProperties.webLoginProperties = previousWebLogin
            platformIndicator = previousIndicator
            DiscordPlatformIndicator.current = previousIndicator
            liveGateway?.initialPresenceStatus = presenceStatus.gatewayValue
            DiscordSpotifyPresence.shared.setPreferredStatus(
                presenceStatus.gatewayValue
            )
            startLiveGatewayIfNeeded()
            return false
        }

        return true
    }

    private func applyStoredConfiguration(for account: DiscordSavedAccount) {
        if let raw = account.platformIndicatorRaw,
           let indicator = DiscordPlatformIndicator(rawValue: raw) {
            platformIndicator = indicator
            DiscordPlatformIndicator.current = indicator
        }
        DiscordClientProperties.webLoginProperties =
            DiscordSavedAccountsStore.shared.webLoginProperties(for: account)
    }

    private func loadAccount(
        with client: DiscordAPIClient
    ) async throws -> (
        user: DiscordUser,
        guilds: [DiscordGuild],
        dmChannels: [DiscordDMChannel]
    ) {
        async let currentUserRequest = client.currentUser()
        async let guildsRequest = client.guilds()
        async let dmChannelsRequest = client.dmChannels()

        let (user, guilds, dmChannels) = try await (
            currentUserRequest,
            guildsRequest,
            dmChannelsRequest
        )
        return (user, guilds, dmChannels)
    }

    private func previousUserToken(excluding current: String) -> String? {
        guard let raw = ApiKeyManager.shared.get(
            key: DiscordConfig.previousUserTokenKey
        ) else {
            return nil
        }

        let normalized = DiscordConfig.normalizedToken(raw)
        guard !normalized.isEmpty, normalized != current else {
            return nil
        }
        return normalized
    }

    func logout() {
        stopLiveGateway()
        liveGateway = nil
        cancelOfflineGracePeriod()
        connectGeneration += 1
        muteExpiryTask?.cancel()
        muteExpiryTask = nil
        scheduledMuteExpiry = nil

        client = nil
        user = nil
        activeChannelID = nil
        activeConversation = nil
        guilds = []
        dmConversations = []
        guildSections = []
        activeThreadsByParent = [:]
        loadedGuildSectionsCache = [:]
        selectedGuildID = nil
        messagesByChannel = [:]
        loadingMessageIDs = []
        loadingOlderMessageIDs = []
        noMoreOlderMessages = []
        messageErrors = [:]
        messagesLoadedAt = [:]
        channelGuildCache = [:]
        dmPreviews = [:]
        newMessagesMarkers = [:]
        pendingUnreadCounts = [:]
        pendingMessageJump = nil
        guildMembersCache = [:]
        guildMembersLoading = []
        isLoadingChannels = false
        channelError = nil
        errorMessage = nil
        unreadSnapshot = DiscordUnreadSnapshot(counts: [:], channelGuilds: [:])
        mentionChannelIDs = []
        presenceStatus = .online
        hasChosenStatus = false
        gatewayReady = false
        presenceActivity = nil
        presences = [:]
        readActionError = nil
        guildActionError = nil
        actionConfirmation = nil
        blockedUserIDs = []
        friendUserIDs = []
        outgoingFriendRequestIDs = []
        incomingFriendRequestIDs = []
        leavingGuildIDs = []
        leavingGroupIDs = []
        clearAllTyping()
        voiceStates = [:]
        DiscordSpotifyPresence.shared.setPreferredStatus(DiscordPresenceStatus.online.gatewayValue)
        DiscordRobloxPresence.shared.stop()
        DiscordFallGuysPresence.shared.stop()

        ApiKeyManager.shared.remove(key: DiscordConfig.userTokenKey)
        ApiKeyManager.shared.remove(key: DiscordConfig.previousUserTokenKey)
        DiscordClientProperties.webLoginProperties = nil
        DiscordQoSToken.clear()
        DiscordSpotifyWeb.shared.reset()
        DiscordUnreadStore.shared.clearUnreadData()
    }

    private func loadDMPreviewsSoon() {
        let conversations = Array(dmConversations.prefix(20))
        guard !conversations.isEmpty else { return }

        let generation = connectGeneration
        Task { [weak self] in
            await self?.loadDMPreviews(for: conversations, generation: generation)
        }
    }

    private func loadDMPreviews(
        for conversations: [DiscordConversation],
        generation: Int
    ) async {
        guard let client else { return }

        for start in stride(from: 0, to: conversations.count, by: 4) {
            guard !Task.isCancelled else { return }

            let end = min(start + 4, conversations.count)
            let batch = Array(conversations[start..<end])

            let results: [(String, DiscordMessage?)] = await withTaskGroup(
                of: (String, DiscordMessage?).self
            ) { group in
                for conversation in batch {
                    group.addTask {
                        let message = try? await client.lastMessage(
                            channelID: conversation.id
                        )
                        return (conversation.id, message)
                    }
                }

                var collected: [(String, DiscordMessage?)] = []
                for await result in group {
                    collected.append(result)
                }
                return collected
            }

            guard generation == connectGeneration, self.client != nil else { return }

            for (channelID, message) in results {
                guard let message else { continue }

                if let existing = dmPreviews[channelID] {
                    if DiscordSnowflake.isNewer(message.id, than: existing.id) {
                        dmPreviews[channelID] = message
                    }
                } else {
                    dmPreviews[channelID] = message
                }
            }
        }
    }

    func selectGuild(_ id: String?) {
        guard id != selectedGuildID else { return }
        selectedGuildID = id
        guildSections = id.flatMap { loadedGuildSectionsCache[$0] } ?? []
        activeThreadsByParent = [:]
        channelError = nil
        isLoadingChannels = false
        messagesLoadedAt = [:]
    }

    func loadGuildChannels(id: String) async {
        guard let client, selectedGuildID == id else { return }

        let generation = connectGeneration
        isLoadingChannels = true
        channelError = nil
        defer {
            if selectedGuildID == id, generation == connectGeneration {
                isLoadingChannels = false
            }
        }

        do {
            async let channelsRequest = client.guildChannels(guildID: id)
            async let threadsRequest = client.activeGuildThreads(guildID: id)

            let channels = try await channelsRequest
            let threads = try? await threadsRequest
            guard selectedGuildID == id, generation == connectGeneration else {
                return
            }

            let unreadStore = DiscordUnreadStore.shared
            for channel in channels {
                channelGuildCache[channel.id] = id
            }
            for channel in channels where channel.isTextBased {
                unreadStore.setGuildID(id, for: channel.id)
                if let lastMessageID = channel.lastMessageId {
                    unreadStore.seedBaselineIfMissing(lastMessageID, for: channel.id)
                }
            }

            guildSections = Self.makeSections(from: channels)
            loadedGuildSectionsCache[id] = guildSections
            activeThreadsByParent = Self.threadsByParent(threads ?? [])
            refreshUnreadSnapshot()
        } catch is CancellationError {
            return
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            guard selectedGuildID == id, generation == connectGeneration else {
                return
            }
            channelError = error.localizedDescription
        }
    }

    private static func makeSections(from channels: [DiscordChannel]) -> [DiscordChannelSection] {
        let categories = channels
            .filter(\.isCategory)
            .sorted { ($0.position ?? 0) < ($1.position ?? 0) }

        let categoryIDs = Set(categories.map(\.id))
        let visible = channels.filter { channel in
            channel.type == 0 ||
            channel.type == 2 ||
            channel.type == 5 ||
            channel.type == 13 ||
            channel.type == 15 ||
            channel.type == 16
        }

        func entry(_ channel: DiscordChannel) -> DiscordChannelEntry {
            DiscordChannelEntry(
                conversation: DiscordConversation(channel: channel),
                type: channel.type
            )
        }

        var sections: [DiscordChannelSection] = []

        let uncategorized = visible
            .filter { channel in
                guard let parentID = channel.parentId else { return true }
                return !categoryIDs.contains(parentID)
            }
            .sorted { ($0.position ?? 0) < ($1.position ?? 0) }

        if !uncategorized.isEmpty {
            sections.append(
                DiscordChannelSection(
                    id: "uncategorized",
                    title: nil,
                    position: -1,
                    channels: uncategorized.map(entry)
                )
            )
        }

        for category in categories {
            let children = visible
                .filter { $0.parentId == category.id }
                .sorted { ($0.position ?? 0) < ($1.position ?? 0) }

            sections.append(
                DiscordChannelSection(
                    id: category.id,
                    title: category.name ?? "Category",
                    position: category.position ?? 0,
                    channels: children.map(entry)
                )
            )
        }

        return sections
    }

    func loadMessages(for conversation: DiscordConversation) async {
        guard let client else { return }

        let channelID = conversation.id
        captureUnreadCount(for: channelID)

        if let loadedAt = messagesLoadedAt[channelID],
           Date().timeIntervalSince(loadedAt) < 5,
           let cached = messagesByChannel[channelID] {
            recordNewMessagesMarker(for: channelID, messages: cached)
            if let latest = cached.last {
                if conversation.kind != .textChannel {
                    dmPreviews[channelID] = latest
                }
                DiscordUnreadStore.shared.markSeen(
                    channelID: channelID,
                    lastMessageID: latest.id
                )
                refreshUnreadSnapshot()
            }
            return
        }

        guard !loadingMessageIDs.contains(channelID) else { return }

        let generation = connectGeneration
        loadingMessageIDs.insert(channelID)
        messageErrors[channelID] = nil
        defer {
            if generation == connectGeneration {
                loadingMessageIDs.remove(channelID)
            }
        }

        do {
            let fetched = try await client.messages(channelID: channelID, limit: 50)
            guard self.client != nil, generation == connectGeneration else { return }

            if fetched.count < 50 {
                noMoreOlderMessages.insert(channelID)
            } else {
                noMoreOlderMessages.remove(channelID)
            }

            let chronological = Array(fetched.reversed())
            let existing = messagesByChannel[channelID] ?? []
            let merged = Self.mergeMessages(
                existing: existing,
                fetched: chronological
            )
            recordNewMessagesMarker(for: channelID, messages: merged)
            messagesByChannel[channelID] = merged
            messagesLoadedAt[channelID] = Date()

            if let latest = fetched.first ?? chronological.last {
                if conversation.kind != .textChannel {
                    dmPreviews[channelID] = latest
                }
                DiscordUnreadStore.shared.markSeen(
                    channelID: channelID,
                    lastMessageID: latest.id
                )
                refreshUnreadSnapshot()
            } else if let lastMessageID = conversation.lastMessageID {
                DiscordUnreadStore.shared.markSeen(
                    channelID: channelID,
                    lastMessageID: lastMessageID
                )
                refreshUnreadSnapshot()
            }
        } catch is CancellationError {
            return
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            guard generation == connectGeneration else { return }
            messageErrors[channelID] = error.localizedDescription
        }
    }

    /// Whether there may be older messages to load above the loaded history.
    func canLoadOlderMessages(for channelID: String) -> Bool {
        client != nil &&
            !noMoreOlderMessages.contains(channelID) &&
            !loadingOlderMessageIDs.contains(channelID) &&
            !loadingMessageIDs.contains(channelID) &&
            !(messagesByChannel[channelID]?.isEmpty ?? true)
    }

    func isLoadingOlderMessages(for channelID: String) -> Bool {
        loadingOlderMessageIDs.contains(channelID)
    }

    /// Loads the next older page of messages and prepends it to the loaded
    /// history. Returns false when there is nothing older to load.
    func loadOlderMessages(for conversation: DiscordConversation) async -> Bool {
        let channelID = conversation.id
        guard let client,
              let existing = messagesByChannel[channelID],
              let oldest = existing.first,
              !noMoreOlderMessages.contains(channelID),
              !loadingOlderMessageIDs.contains(channelID) else {
            return false
        }

        let generation = connectGeneration
        loadingOlderMessageIDs.insert(channelID)
        messageErrors[channelID] = nil
        defer {
            if generation == connectGeneration {
                loadingOlderMessageIDs.remove(channelID)
            }
        }

        do {
            let fetched = try await client.messages(
                channelID: channelID,
                limit: 50,
                before: oldest.id
            )
            guard self.client != nil, generation == connectGeneration else {
                return false
            }

            if fetched.count < 50 {
                noMoreOlderMessages.insert(channelID)
            }
            guard !fetched.isEmpty else { return false }

            let chronological = Array(fetched.reversed())
            let current = messagesByChannel[channelID] ?? existing
            messagesByChannel[channelID] = Self.mergeMessages(
                existing: current,
                fetched: chronological
            )
            messagesLoadedAt[channelID] = Date()
            return true
        } catch is CancellationError {
            return false
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return false
            }
            guard generation == connectGeneration else { return false }
            messageErrors[channelID] = error.localizedDescription
            return false
        }
    }

    /// The "New Messages" marker for a conversation that had unread messages
    /// when it was opened, until the chat screen clears it.
    func newMessagesMarker(for channelID: String) -> DiscordNewMessagesMarker? {
        newMessagesMarkers[channelID]
    }

    func clearNewMessagesMarker(for channelID: String) {
        pendingUnreadCounts[channelID] = nil
        guard newMessagesMarkers[channelID] != nil else { return }
        newMessagesMarkers[channelID] = nil
    }

    /// Remembers how many messages were unread when the chat was opened, in
    /// case a live Gateway message marks the channel read before its history
    /// has loaded and the divider position has been picked.
    private func captureUnreadCount(for channelID: String) {
        let count = DiscordUnreadStore.shared.unreadCount(for: channelID)
        guard count > 0 else { return }
        pendingUnreadCounts[channelID] = max(pendingUnreadCounts[channelID] ?? 0, count)
    }

    /// Picks where the "New Messages" divider belongs from the unread count
    /// saved before the chat is marked read: the first of the newest unread
    /// messages in the loaded history.
    private func recordNewMessagesMarker(
        for channelID: String,
        messages: [DiscordMessage]
    ) {
        let unreadCount = max(
            DiscordUnreadStore.shared.unreadCount(for: channelID),
            pendingUnreadCounts[channelID] ?? 0
        )
        guard unreadCount > 0, !messages.isEmpty else { return }

        let index = min(max(messages.count - unreadCount, 0), messages.count - 1)
        let marker = DiscordNewMessagesMarker(
            firstUnreadMessageID: messages[index].id,
            unreadCount: unreadCount
        )
        pendingUnreadCounts[channelID] = nil
        if newMessagesMarkers[channelID] != marker {
            newMessagesMarkers[channelID] = marker
        }
    }

    private static func mergeMessages(
        existing: [DiscordMessage],
        fetched: [DiscordMessage]
    ) -> [DiscordMessage] {
        var byID: [String: DiscordMessage] = [:]

        for message in fetched {
            byID[message.id] = message
        }

        for message in existing {
            if var current = byID[message.id] {
                if let reactions = message.reactions {
                    current.reactions = reactions
                }
                byID[message.id] = current
            } else {
                byID[message.id] = message
            }
        }

        return byID.values.sorted { lhs, rhs in
            let lhsKey = DiscordSnowflake.sortKey(lhs.id)
            let rhsKey = DiscordSnowflake.sortKey(rhs.id)
            if lhsKey != rhsKey {
                return lhsKey < rhsKey
            }
            return lhs.timestamp < rhs.timestamp
        }
    }

    func sendMessage(
        _ content: String,
        in conversation: DiscordConversation,
        replyingTo replyTarget: DiscordMessage? = nil,
        attachments: [DiscordPendingAttachment] = []
    ) async -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || !attachments.isEmpty), let client else {
            return false
        }

        let channelID = conversation.id

        do {
            let message = try await client.sendMessage(
                channelID: channelID,
                content: trimmed,
                replyToMessageID: replyTarget?.id,
                attachments: attachments
            )

            var current = messagesByChannel[channelID] ?? []
            if let index = current.firstIndex(where: { $0.id == message.id }) {
                current[index] = message
            } else {
                current.append(message)
            }
            messagesByChannel[channelID] = current
            messagesLoadedAt[channelID] = Date()
            messageErrors[channelID] = nil

            if conversation.kind != .textChannel {
                dmPreviews[channelID] = message
                moveDMToTop(channelID)
            }

            DiscordUnreadStore.shared.markSeen(
                channelID: channelID,
                lastMessageID: message.id
            )
            refreshUnreadSnapshot()
            return true
        } catch {
            messageErrors[channelID] = error.localizedDescription
            return false
        }
    }

    /// Sends a copy of a message, preserving its text, any embed link and its
    /// image attachments, to another conversation.
    func forwardMessage(
        _ message: DiscordMessage,
        to conversation: DiscordConversation
    ) async -> Bool {
        guard client != nil else { return false }

        var content = message.content
        for link in (message.embeds ?? []).compactMap({ $0.linkURL?.absoluteString }) {
            guard !content.contains(link) else { continue }
            if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                content = link
            } else {
                content += "\n\(link)"
            }
        }

        let imageAttachments = (message.attachments ?? [])
            .filter(\.isImage)
            .prefix(10)
        var pendingAttachments: [DiscordPendingAttachment] = []
        for attachment in imageAttachments {
            guard let url = attachment.imageURL else { continue }
            guard let downloaded = await downloadForwardAttachment(
                attachment,
                url: url
            ) else {
                return false
            }
            pendingAttachments.append(downloaded)
        }

        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !pendingAttachments.isEmpty else {
            return false
        }

        return await sendMessage(
            content,
            in: conversation,
            attachments: pendingAttachments
        )
    }

    private func downloadForwardAttachment(
        _ attachment: DiscordAttachment,
        url: URL
    ) async -> DiscordPendingAttachment? {
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                return nil
            }
            guard !data.isEmpty else { return nil }

            return DiscordPendingAttachment(
                data: data,
                filename: attachment.filename,
                mimeType: Self.forwardMimeType(for: attachment)
            )
        } catch {
            return nil
        }
    }

    private static func forwardMimeType(
        for attachment: DiscordAttachment
    ) -> String {
        if let contentType = attachment.contentType, !contentType.isEmpty {
            return contentType
        }

        let lower = attachment.filename.lowercased()
        if lower.hasSuffix(".png") {
            return "image/png"
        }
        if lower.hasSuffix(".gif") {
            return "image/gif"
        }
        if lower.hasSuffix(".webp") {
            return "image/webp"
        }
        return "image/jpeg"
    }

    func editMessage(
        _ message: DiscordMessage,
        content: String,
        in conversation: DiscordConversation
    ) async -> Bool {
        guard let client else { return false }

        let channelID = conversation.id
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var current = messagesByChannel[channelID],
              let index = current.firstIndex(where: { $0.id == message.id }) else {
            return false
        }

        let original = current[index]
        current[index].content = trimmed
        messagesByChannel[channelID] = current
        messageErrors[channelID] = nil

        do {
            let updated = try await client.editMessage(
                channelID: channelID,
                messageID: message.id,
                content: trimmed
            )

            var latest = messagesByChannel[channelID] ?? []
            if let updatedIndex = latest.firstIndex(where: { $0.id == updated.id }) {
                latest[updatedIndex] = updated
                messagesByChannel[channelID] = latest
            }
            if dmPreviews[channelID]?.id == updated.id {
                dmPreviews[channelID] = updated
            }
            messageErrors[channelID] = nil
            return true
        } catch {
            var reverted = messagesByChannel[channelID] ?? []
            if let revertedIndex = reverted.firstIndex(where: {
                $0.id == original.id
            }) {
                reverted[revertedIndex] = original
                messagesByChannel[channelID] = reverted
            }
            messageErrors[channelID] = error.localizedDescription
            return false
        }
    }

    func deleteMessage(
        _ message: DiscordMessage,
        in conversation: DiscordConversation
    ) async -> Bool {
        guard let client else { return false }

        let channelID = conversation.id
        guard var current = messagesByChannel[channelID],
              let index = current.firstIndex(where: { $0.id == message.id }) else {
            return false
        }

        let original = current[index]
        let previousPreview = dmPreviews[channelID]
        current.remove(at: index)
        messagesByChannel[channelID] = current
        if previousPreview?.id == message.id {
            dmPreviews[channelID] = current.last
        }
        messageErrors[channelID] = nil

        do {
            try await client.deleteMessage(
                channelID: channelID,
                messageID: message.id
            )
            return true
        } catch {
            var reverted = messagesByChannel[channelID] ?? []
            let insertIndex = min(index, reverted.count)
            reverted.insert(original, at: insertIndex)
            messagesByChannel[channelID] = reverted
            if previousPreview?.id == message.id {
                dmPreviews[channelID] = previousPreview
            }
            messageErrors[channelID] = error.localizedDescription
            return false
        }
    }

    /// Loads the members who reacted to a message with one emoji.
    func reactionUsers(
        channelID: String,
        messageID: String,
        emoji: String
    ) async throws -> [DiscordUser] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        return try await client.reactionUsers(
            channelID: channelID,
            messageID: messageID,
            emoji: trimmed
        )
    }

    func toggleReaction(
        _ emoji: String,
        on message: DiscordMessage,
        in conversation: DiscordConversation
    ) async -> Bool {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let client else { return false }

        let channelID = conversation.id
        guard var currentMessages = messagesByChannel[channelID],
              let index = currentMessages.firstIndex(where: { $0.id == message.id }) else {
            return false
        }

        let originalReactions = currentMessages[index].reactions
        let isRemoving = originalReactions?.first(where: {
            $0.emoji.apiValue == trimmed
        })?.me == true

        var updatedReactions = originalReactions ?? []

        if let reactionIndex = updatedReactions.firstIndex(where: {
            $0.emoji.apiValue == trimmed
        }) {
            if isRemoving {
                updatedReactions[reactionIndex].count -= 1
                updatedReactions[reactionIndex].me = false
                if updatedReactions[reactionIndex].count <= 0 {
                    updatedReactions.remove(at: reactionIndex)
                }
            } else {
                updatedReactions[reactionIndex].count += 1
                updatedReactions[reactionIndex].me = true
            }
        } else {
            updatedReactions.append(
                DiscordReaction(
                    count: 1,
                    me: true,
                    emoji: Self.parsedEmoji(trimmed)
                )
            )
        }

        currentMessages[index].reactions = updatedReactions.isEmpty
            ? nil
            : updatedReactions
        messagesByChannel[channelID] = currentMessages
        messageErrors[channelID] = nil

        do {
            if isRemoving {
                try await client.removeReaction(
                    channelID: channelID,
                    messageID: message.id,
                    emoji: trimmed
                )
            } else {
                try await client.addReaction(
                    channelID: channelID,
                    messageID: message.id,
                    emoji: trimmed
                )
            }
            return true
        } catch {
            var revertedMessages = messagesByChannel[channelID] ?? []
            if let revertedIndex = revertedMessages.firstIndex(where: {
                $0.id == message.id
            }) {
                revertedMessages[revertedIndex].reactions = originalReactions
                messagesByChannel[channelID] = revertedMessages
            }
            messageErrors[channelID] = error.localizedDescription
            return false
        }
    }

    private static func parsedEmoji(_ value: String) -> DiscordEmoji {
        let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2 {
            let name = String(parts[0])
            let id = String(parts[1])
            if !name.isEmpty, !id.isEmpty, UInt64(id) != nil {
                return DiscordEmoji(id: id, name: name)
            }
        }
        return DiscordEmoji(id: nil, name: value)
    }

    func openConversation(for route: DiscordNotificationRoute) async -> DiscordConversation? {
        guard let client else { return nil }

        var resolved: DiscordConversation?

        if let guildID = route.guildID, !guildID.isEmpty {
            if selectedGuildID != guildID {
                selectGuild(guildID)
            }

            resolved = guildConversations.first(where: { $0.id == route.channelID })

            if resolved == nil {
                await loadGuildChannels(id: guildID)
                resolved = guildConversations.first(where: { $0.id == route.channelID })
            }
        } else if let dm = dmConversations.first(where: { $0.id == route.channelID }) {
            resolved = dm
        } else {
            do {
                let dmChannels = try await client.dmChannels()
                dmConversations = dmChannels
                    .compactMap { DiscordConversation(dm: $0) }
                    .sorted { lhs, rhs in
                        DiscordSnowflake.sortKey(lhs.lastMessageID ?? "0") >
                            DiscordSnowflake.sortKey(rhs.lastMessageID ?? "0")
                    }
                for dmChannel in dmChannels {
                    guard let conversation = DiscordConversation(dm: dmChannel) else {
                        continue
                    }
                    DiscordUnreadStore.shared.setGuildID(nil, for: conversation.id)
                    if let lastMessageID = dmChannel.lastMessageId {
                        DiscordUnreadStore.shared.seedBaselineIfMissing(
                            lastMessageID,
                            for: conversation.id
                        )
                    }
                }
                refreshUnreadSnapshot()
                resolved = dmConversations.first(where: { $0.id == route.channelID })
            } catch {
                resolved = nil
            }
        }

        if resolved == nil {
            resolved = DiscordConversation(route: route)
        }

        guard let conversation = resolved else { return nil }

        startLiveGatewayIfNeeded()
        await loadMessages(for: conversation)
        return conversation
    }

    /// Leaves a server through Discord, removes it from the rail and selects
    /// another server, or Direct Messages, when it was the open one.
    func leaveGuild(_ guildID: String) {
        guard !guildID.isEmpty, leavingGuildIDs.insert(guildID).inserted else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let succeeded = await self.performLeaveGuild(guildID)
            self.leavingGuildIDs.remove(guildID)
            if !succeeded {
                self.flashGuildActionError("Couldn’t leave that server.")
            }
        }
    }

    private func performLeaveGuild(_ guildID: String) async -> Bool {
        guard let client else { return false }

        let generation = connectGeneration
        do {
            try await client.leaveGuild(guildID: guildID)
        } catch {
            return false
        }
        guard generation == connectGeneration, self.client != nil else {
            return false
        }

        removeGuildLocally(guildID)
        return true
    }

    private func removeGuildLocally(_ guildID: String) {
        let wasSelected = selectedGuildID == guildID

        let sections = wasSelected
            ? guildSections
            : (loadedGuildSectionsCache[guildID] ?? [])
        var channelIDs = Set(sections.flatMap(\.channels).map(\.conversation.id))
        for (channelID, channelGuildID) in channelGuildCache
        where channelGuildID == guildID {
            channelIDs.insert(channelID)
        }

        clearManualUnread(inGuildID: guildID)
        for channelID in channelIDs {
            DiscordUnreadStore.shared.markSeen(
                channelID: channelID,
                lastMessageID: nil
            )
        }

        guilds.removeAll { $0.id == guildID }
        loadedGuildSectionsCache[guildID] = nil
        guildMembersCache[guildID] = nil
        guildMembersLoading.remove(guildID)

        if wasSelected {
            if let next = guilds.first {
                selectGuild(next.id)
            } else {
                selectGuild(nil)
            }
        }

        refreshUnreadSnapshot()
    }

    /// Creates a text channel in a server, refreshes the sidebar and returns
    /// the new channel so it can be opened.
    func createTextChannel(
        named name: String,
        inGuildID guildID: String
    ) async throws -> DiscordConversation {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DiscordSessionError.emptyChannelName
        }
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let normalized = Self.normalizedChannelName(trimmed)
        let channel = try await client.createTextChannel(
            guildID: guildID,
            name: normalized
        )
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        if selectedGuildID == guildID {
            await loadGuildChannels(id: guildID)
            if let conversation = guildConversations
                .first(where: { $0.id == channel.id }) {
                return conversation
            }
        }

        return DiscordConversation(channel: channel)
    }

    private static func normalizedChannelName(_ name: String) -> String {
        let parts = name.lowercased().split(whereSeparator: { $0.isWhitespace })
        return parts.joined(separator: "-")
    }

    /// Creates a channel category in a server and refreshes the sidebar so it
    /// shows up ready to hold channels.
    @discardableResult
    func createCategory(
        named name: String,
        inGuildID guildID: String
    ) async throws -> DiscordChannel {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DiscordSessionError.emptyCategoryName
        }
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let category = try await client.createCategory(
            guildID: guildID,
            name: trimmed
        )
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        if selectedGuildID == guildID {
            await loadGuildChannels(id: guildID)
        }

        return category
    }

    /// Renames a group DM through Discord and updates the DM list right away.
    func renameGroupDM(
        _ conversation: DiscordConversation,
        to name: String
    ) async throws -> DiscordConversation {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DiscordSessionError.emptyGroupName
        }
        guard conversation.kind == .groupDM else {
            throw DiscordSessionError.invalidConversation
        }
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        try await client.renameGroupDM(channelID: conversation.id, name: trimmed)
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        let updated = conversation.renamingGroup(to: trimmed)
        if let index = dmConversations.firstIndex(where: { $0.id == conversation.id }) {
            dmConversations[index] = updated
        }
        if activeConversation?.id == conversation.id {
            activeConversation = updated
        }
        return updated
    }

    /// Loads a group DM's current recipients from Discord.
    func loadGroupDM(
        _ conversation: DiscordConversation
    ) async throws -> (
        conversation: DiscordConversation,
        recipientIDs: Set<String>
    ) {
        guard conversation.kind == .groupDM, !conversation.id.isEmpty else {
            throw DiscordSessionError.invalidConversation
        }
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let channel = try await client.groupDMChannel(channelID: conversation.id)
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }
        guard let refreshed = DiscordConversation(dm: channel) else {
            throw DiscordSessionError.invalidConversation
        }

        refreshDMConversation(refreshed)
        let recipientIDs = Set((channel.recipients ?? []).map(\.id))
        return (refreshed, recipientIDs)
    }

    /// Adds a friend to a group DM through Discord and updates it right away.
    func addFriend(
        _ friend: DiscordUser,
        toGroupDM conversation: DiscordConversation
    ) async throws -> DiscordConversation {
        guard conversation.kind == .groupDM, !conversation.id.isEmpty else {
            throw DiscordSessionError.invalidConversation
        }
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        try await client.addGroupDMRecipient(
            channelID: conversation.id,
            userID: friend.id
        )
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        if let channel = try? await client.groupDMChannel(channelID: conversation.id),
           let refreshed = DiscordConversation(dm: channel) {
            guard generation == connectGeneration, self.client != nil else {
                throw DiscordSessionError.notConnected
            }
            refreshDMConversation(refreshed)
            return refreshed
        }

        let updated = conversation.addingGroupRecipient(friend)
        refreshDMConversation(updated)
        return updated
    }

    private func refreshDMConversation(_ updated: DiscordConversation) {
        let previous = dmConversations.first(where: { $0.id == updated.id })
            ?? (activeConversation?.id == updated.id ? activeConversation : nil)
        let conversation = previous.map {
            updated.preservingLastMessageID(from: $0)
        } ?? updated

        if let index = dmConversations.firstIndex(where: { $0.id == conversation.id }) {
            dmConversations[index] = conversation
        } else {
            dmConversations.insert(conversation, at: 0)
        }
        if activeConversation?.id == conversation.id {
            activeConversation = conversation
        }
    }

    /// Leaves a group DM through Discord and removes it from the DM list.
    func leaveGroupDM(_ conversation: DiscordConversation) {
        guard conversation.kind == .groupDM,
              !conversation.id.isEmpty,
              leavingGroupIDs.insert(conversation.id).inserted else {
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let succeeded = await self.performLeaveGroupDM(conversation.id)
            self.leavingGroupIDs.remove(conversation.id)
            if !succeeded {
                self.flashGuildActionError("Couldn’t leave that group.")
            }
        }
    }

    private func performLeaveGroupDM(_ channelID: String) async -> Bool {
        guard let client else { return false }

        let generation = connectGeneration
        do {
            try await client.leaveGroupDM(channelID: channelID)
        } catch {
            return false
        }
        guard generation == connectGeneration, self.client != nil else {
            return false
        }

        removeGroupDMLocally(channelID)
        return true
    }

    private func removeGroupDMLocally(_ channelID: String) {
        dmConversations.removeAll { $0.id == channelID }
        dmPreviews[channelID] = nil
        messagesByChannel[channelID] = nil
        newMessagesMarkers[channelID] = nil
        pendingUnreadCounts[channelID] = nil
        clearManualUnread(for: channelID)
        DiscordUnreadStore.shared.markSeen(channelID: channelID, lastMessageID: nil)
        clearDeliveredNotifications(for: channelID)

        if activeChannelID == channelID {
            activeChannelID = nil
            activeConversation = nil
        }

        refreshUnreadSnapshot()
    }

    /// Creates a server through Discord, selects it and loads its channels.
    func createServer(named name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DiscordSessionError.emptyServerName
        }
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let created = try await client.createGuild(name: trimmed)
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        if !guilds.contains(where: { $0.id == created.id }) {
            guilds.append(created)
        }
        if selectedGuildID != created.id {
            selectGuild(created.id)
        }
        await loadGuildChannels(id: created.id)
    }

    func joinInvite(_ input: String) async throws -> String {
        let invite = try await joinInviteCode(input)
        return invite.guild?.name ?? "the server"
    }

    /// Joins the server behind an invite and returns its first text channel
    /// so the invite can open it.
    func joinInviteAndOpen(_ input: String) async throws -> DiscordConversation? {
        let invite = try await joinInviteCode(input)
        guard let guildID = invite.guild?.id else { return nil }
        return loadedTextChannels(guildID: guildID).first
    }

    /// Loads an invite's server preview without joining it.
    func resolveInvite(_ code: String) async throws -> DiscordInviteCode {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let invite = try await client.resolveInvite(code: code)
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }
        return invite
    }

    private func joinInviteCode(_ input: String) async throws -> DiscordInviteCode {
        guard let code = Self.inviteCode(from: input) else {
            throw DiscordSessionError.invalidInvite
        }
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let invite = try await client.joinInvite(code: code)
        guilds = try await client.guilds()

        if let guildID = invite.guild?.id {
            if selectedGuildID != guildID {
                selectGuild(guildID)
            }
            await loadGuildChannels(id: guildID)
        }

        return invite
    }

    private static func inviteCode(from input: String) -> String? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let prefixes = [
            "discord.gg/",
            "discord.com/invite/",
            "discordapp.com/invite/"
        ]

        for prefix in prefixes {
            if let range = value.range(of: prefix, options: .caseInsensitive) {
                value = String(value[range.upperBound...])
                break
            }
        }

        if let queryIndex = value.firstIndex(of: "?") {
            value = String(value[..<queryIndex])
        }
        if let hashIndex = value.firstIndex(of: "#") {
            value = String(value[..<hashIndex])
        }

        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return value.isEmpty ? nil : value
    }

    func loadFriends() async throws -> [DiscordUser] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let relationships = try await client.relationships()
        var seen = Set<String>()

        return relationships
            .filter(\.isFriend)
            .compactMap { relationship -> DiscordUser? in
                guard let user = relationship.user, seen.insert(user.id).inserted else {
                    return nil
                }
                return user
            }
            .sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
    }

    /// Loads everyone you have blocked from Discord.
    func loadBlockedUsers() async throws -> [DiscordUser] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let relationships = try await client.relationships()
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        let blocked = relationships.filter { $0.type == 2 }
        blockedUserIDs = Set(blocked.map(\.id))

        var seen = Set<String>()
        return blocked
            .compactMap { relationship -> DiscordUser? in
                guard let user = relationship.user,
                      !user.id.isEmpty,
                      seen.insert(user.id).inserted else {
                    return nil
                }
                return user
            }
            .sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                    == .orderedAscending
            }
    }

    func sendFriendRequest(_ username: String) async throws {
        let trimmed = username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))

        guard !trimmed.isEmpty else {
            throw DiscordSessionError.emptyUsername
        }
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        try await client.sendFriendRequest(username: trimmed)
    }

    /// Loads incoming and outgoing friend requests from Discord.
    func loadFriendRequests() async throws -> (
        incoming: [DiscordUser],
        outgoing: [DiscordUser]
    ) {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let relationships = try await client.relationships()
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        var incoming: [DiscordUser] = []
        var outgoing: [DiscordUser] = []
        var seenIncoming = Set<String>()
        var seenOutgoing = Set<String>()

        for relationship in relationships {
            guard let user = relationship.user, !user.id.isEmpty else { continue }
            switch relationship.type {
            case 3:
                if seenIncoming.insert(user.id).inserted {
                    incoming.append(user)
                }
            case 4:
                if seenOutgoing.insert(user.id).inserted {
                    outgoing.append(user)
                }
            default:
                break
            }
        }

        let byName: (DiscordUser, DiscordUser) -> Bool = { lhs, rhs in
            lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                == .orderedAscending
        }
        return (incoming.sorted(by: byName), outgoing.sorted(by: byName))
    }

    /// Sends a friend request to a user through Discord.
    func sendFriendRequest(to userID: String) async -> Bool {
        guard let client, !userID.isEmpty else { return false }

        let generation = connectGeneration
        do {
            try await client.addFriend(userID: userID)
        } catch {
            return false
        }
        guard generation == connectGeneration, self.client != nil else {
            return false
        }
        outgoingFriendRequestIDs.insert(userID)
        return true
    }

    func isUserFriendRequestPending(_ userID: String) -> Bool {
        outgoingFriendRequestIDs.contains(userID)
    }

    /// Accepts an incoming friend request through Discord.
    func acceptFriendRequest(from userID: String) async -> Bool {
        guard let client, !userID.isEmpty else { return false }

        let generation = connectGeneration
        do {
            try await client.acceptFriendRequest(userID: userID)
        } catch {
            return false
        }
        guard generation == connectGeneration, self.client != nil else {
            return false
        }
        friendUserIDs.insert(userID)
        incomingFriendRequestIDs.remove(userID)
        DiscordUnreadStore.shared.removeIncomingFriendRequest(userID)
        return true
    }

    /// Declines an incoming friend request or ignores an outgoing one.
    func removeFriendRequest(with userID: String) async -> Bool {
        guard let client, !userID.isEmpty else { return false }

        let generation = connectGeneration
        do {
            try await client.removeRelationship(userID: userID)
        } catch {
            return false
        }
        guard generation == connectGeneration, self.client != nil else {
            return false
        }
        incomingFriendRequestIDs.remove(userID)
        DiscordUnreadStore.shared.removeIncomingFriendRequest(userID)
        return true
    }

    /// Applies a friend request answer handled from a notification action.
    func handleFriendRequestAnswered(userID: String, accepted: Bool) {
        guard !userID.isEmpty else { return }
        incomingFriendRequestIDs.remove(userID)
        DiscordUnreadStore.shared.removeIncomingFriendRequest(userID)
        if accepted {
            friendUserIDs.insert(userID)
        } else {
            friendUserIDs.remove(userID)
        }
        if client != nil {
            Task { [weak self] in
                await self?.loadRelationships()
            }
        }
    }

    /// Loads your friends and which users you have blocked from Discord.
    func loadRelationships() async {
        guard let client else { return }

        let generation = connectGeneration
        guard let relationships = try? await client.relationships() else { return }
        guard generation == connectGeneration, self.client != nil else { return }

        blockedUserIDs = Set(
            relationships
                .filter { $0.type == 2 }
                .map(\.id)
        )
        friendUserIDs = Set(
            relationships
                .filter { $0.type == 1 }
                .map(\.id)
        )
        outgoingFriendRequestIDs = Set(
            relationships
                .filter { $0.type == 4 }
                .map(\.id)
        )
        incomingFriendRequestIDs = Set(
            relationships
                .filter { $0.type == 3 }
                .map(\.id)
        )
        DiscordUnreadStore.shared.setIncomingFriendRequestIDs(
            incomingFriendRequestIDs
        )
    }

    func isUserBlocked(_ userID: String) -> Bool {
        blockedUserIDs.contains(userID)
    }

    func isUserFriend(_ userID: String) -> Bool {
        friendUserIDs.contains(userID)
    }

    /// Blocks a user through Discord, updating the state right away and
    /// restoring it when Discord refuses the request.
    func blockUser(_ userID: String) async -> Bool {
        guard let client, !userID.isEmpty else { return false }

        let wasBlocked = blockedUserIDs.contains(userID)
        let wasFriend = friendUserIDs.contains(userID)
        let wasOutgoingRequest = outgoingFriendRequestIDs.contains(userID)
        blockedUserIDs.insert(userID)
        friendUserIDs.remove(userID)
        outgoingFriendRequestIDs.remove(userID)

        let generation = connectGeneration
        do {
            try await client.blockUser(userID: userID)
        } catch {
            guard generation == connectGeneration, self.client != nil else {
                return false
            }
            if wasBlocked {
                blockedUserIDs.insert(userID)
            } else {
                blockedUserIDs.remove(userID)
            }
            if wasFriend {
                friendUserIDs.insert(userID)
            }
            if wasOutgoingRequest {
                outgoingFriendRequestIDs.insert(userID)
            }
            return false
        }
        return true
    }

    /// Unblocks a user through Discord, updating the state right away and
    /// restoring it when Discord refuses the request.
    func unblockUser(_ userID: String) async -> Bool {
        guard let client, !userID.isEmpty else { return false }

        let wasBlocked = blockedUserIDs.contains(userID)
        blockedUserIDs.remove(userID)

        let generation = connectGeneration
        do {
            try await client.unblockUser(userID: userID)
        } catch {
            guard generation == connectGeneration, self.client != nil else {
                return false
            }
            if wasBlocked {
                blockedUserIDs.insert(userID)
            }
            return false
        }
        return true
    }

    /// Removes a friend through Discord, updating the state right away and
    /// restoring it when Discord refuses the request.
    func removeFriend(_ userID: String) async -> Bool {
        guard let client, !userID.isEmpty else { return false }

        let wasFriend = friendUserIDs.contains(userID)
        friendUserIDs.remove(userID)

        let generation = connectGeneration
        do {
            try await client.removeRelationship(userID: userID)
        } catch {
            guard generation == connectGeneration, self.client != nil else {
                return false
            }
            if wasFriend {
                friendUserIDs.insert(userID)
            }
            return false
        }
        return true
    }

    /// Loads your private Discord note for a user.
    func userNote(for userID: String) async -> String {
        guard let client, !userID.isEmpty else { return "" }

        let generation = connectGeneration
        do {
            let note = try await client.userNote(userID: userID)
            guard generation == connectGeneration, self.client != nil else {
                return ""
            }
            return note.note?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        } catch {
            return ""
        }
    }

    /// Saves your private Discord note for a user; an empty note clears it.
    func setUserNote(_ note: String, for userID: String) async -> Bool {
        guard let client, !userID.isEmpty else { return false }

        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let generation = connectGeneration
        do {
            try await client.setUserNote(trimmed, userID: userID)
        } catch {
            return false
        }
        guard generation == connectGeneration, self.client != nil else {
            return false
        }
        return true
    }

    func createInvite(channelID: String) async throws -> String {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let invite = try await client.createInvite(channelID: channelID)
        return invite.code
    }

    /// Creates an invite link for a server's first text channel for sharing.
    func createShareInviteURL(forGuildID guildID: String) async -> URL? {
        guard let client else { return nil }

        let channelID: String?
        if let loaded = loadedTextChannels(guildID: guildID).first {
            channelID = loaded.id
        } else if let channels = try? await client.guildChannels(guildID: guildID) {
            channelID = channels.first(where: { $0.type == 0 })?.id
        } else {
            channelID = nil
        }

        guard let channelID else {
            flashGuildActionError("Couldn’t create an invite link for that server.")
            return nil
        }

        do {
            let invite = try await client.createInvite(channelID: channelID)
            return URL(string: "https://discord.gg/\(invite.code)")
        } catch {
            flashGuildActionError("Couldn’t create an invite link for that server.")
            return nil
        }
    }

    /// Creates an invite for a channel, copies the link, and shows a short confirmation.
    func createAndCopyInviteLink(for conversation: DiscordConversation) {
        let channelID = conversation.id
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let code = try await self.createInvite(channelID: channelID)
                UIPasteboard.general.string = "https://discord.gg/\(code)"
                self.showConfirmation("Invite link copied")
            } catch {
                self.flashGuildActionError("Couldn’t create an invite link.")
            }
        }
    }

    func guildRoles(guildID: String) async throws -> [DiscordRole] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        return try await client.guildRoles(guildID: guildID)
    }

    /// Loads fresh details for a server, including description, counts and
    /// boosts.
    func serverDetails(guildID: String) async throws -> DiscordGuild {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        return try await client.guildDetails(guildID: guildID)
    }

    /// Loads the selected server's boost level and boost count.
    func guildBoostInfo(guildID: String) async throws -> DiscordGuildBoostInfo {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        return try await client.guildBoostInfo(guildID: guildID)
    }

    /// Loads a server's banner image URL, or nil when it has no banner.
    func guildBannerURL(guildID: String) async throws -> URL? {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let guild = try await client.guildDetails(guildID: guildID)
        return guild.bannerURL
    }

    func guildMembers(
        guildID: String,
        after: String? = nil
    ) async throws -> [DiscordGuildMember] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        return try await client.guildMembers(
            guildID: guildID,
            after: after
        )
    }

    /// Loads a server's members once for mention suggestions and keeps them in
    /// memory for the other channels of the same server.
    func loadMembersForMentions(guildID: String) async -> [DiscordGuildMember] {
        if let cached = guildMembersCache[guildID], !cached.isEmpty {
            return cached
        }

        guard !guildMembersLoading.contains(guildID), client != nil else {
            return guildMembersCache[guildID] ?? []
        }
        guildMembersLoading.insert(guildID)
        defer { guildMembersLoading.remove(guildID) }

        do {
            var loaded: [String: DiscordGuildMember] = [:]
            var page = try await guildMembers(guildID: guildID)
            for member in page {
                loaded[member.id] = member
            }

            var pages = 1
            while page.count >= 100, pages < 10, let lastID = page.last?.id {
                let nextPage = try await guildMembers(
                    guildID: guildID,
                    after: lastID
                )
                guard !nextPage.isEmpty else { break }

                for member in nextPage {
                    loaded[member.id] = member
                }
                page = nextPage
                pages += 1
            }

            let sorted = loaded.values.sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                    == .orderedAscending
            }
            guildMembersCache[guildID] = sorted
            return sorted
        } catch {
            return guildMembersCache[guildID] ?? []
        }
    }

    /// Loads the topic of a text channel, or nil when it has none.
    func channelTopic(channelID: String) async throws -> String? {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let channel = try await client.channel(channelID: channelID)
        let topic = channel.topic?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let topic, !topic.isEmpty else { return nil }
        return topic
    }

    /// Saves a text channel's topic through Discord and returns the saved
    /// topic, or nil when the topic was cleared.
    @discardableResult
    func updateChannelTopic(
        channelID: String,
        topic: String
    ) async throws -> String? {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let updated = try await client.updateChannelTopic(
            channelID: channelID,
            topic: trimmed.isEmpty ? nil : trimmed
        )
        let saved = updated.topic?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = (saved?.isEmpty == false) ? saved : nil

        NotificationCenter.default.post(
            name: .discordChannelTopicDidChange,
            object: nil,
            userInfo: [
                "channelID": channelID,
                "topic": normalized ?? ""
            ]
        )
        return normalized
    }

    /// Loads the channel's slow mode delay in seconds, or 0 when it is off.
    func channelSlowMode(channelID: String) async throws -> Int {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let channel = try await client.channel(channelID: channelID)
        return max(0, channel.rateLimitPerUser ?? 0)
    }

    /// Saves a text channel's slow mode delay in seconds through Discord and
    /// returns the saved delay.
    @discardableResult
    func updateChannelSlowMode(
        channelID: String,
        seconds: Int
    ) async throws -> Int {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let updated = try await client.updateChannelSlowMode(
            channelID: channelID,
            seconds: seconds
        )
        let saved = max(0, updated.rateLimitPerUser ?? seconds)

        NotificationCenter.default.post(
            name: .discordChannelSlowModeDidChange,
            object: nil,
            userInfo: [
                "channelID": channelID,
                "seconds": saved
            ]
        )
        return saved
    }

    /// Loads the active threads that belong to one channel, newest activity
    /// first.
    func activeThreads(
        guildID: String,
        parentChannelID: String
    ) async throws -> [DiscordChannel] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let threads = try await client.activeGuildThreads(guildID: guildID)
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        let grouped = Self.threadsByParent(threads)
        if selectedGuildID == guildID {
            activeThreadsByParent = grouped
        }
        return grouped[parentChannelID] ?? []
    }

    private static func threadsByParent(
        _ threads: [DiscordChannel]
    ) -> [String: [DiscordChannel]] {
        var grouped: [String: [DiscordChannel]] = [:]

        for thread in threads {
            guard let parentID = thread.parentId, !parentID.isEmpty else {
                continue
            }
            if thread.threadMetadata?.archived == true {
                continue
            }
            grouped[parentID, default: []].append(thread)
        }

        for parentID in Array(grouped.keys) {
            grouped[parentID] = grouped[parentID]?.sorted { lhs, rhs in
                DiscordSnowflake.sortKey(lhs.lastMessageId ?? lhs.id) >
                    DiscordSnowflake.sortKey(rhs.lastMessageId ?? rhs.id)
            }
        }

        return grouped
    }

    /// The presence last shared by the Gateway for a user, when known.
    func presence(for userID: String?) -> DiscordUserPresence? {
        guard let userID, !userID.isEmpty else { return nil }
        return presences[userID]
    }

    /// The presence of the other person in a direct message.
    func presence(for conversation: DiscordConversation) -> DiscordUserPresence? {
        guard conversation.kind == .directMessage,
              let recipientID = conversation.recipientID else {
            return nil
        }
        return presences[recipientID]
    }

    /// Asks the Gateway to send presence updates for members of a guild.
    func subscribeToPresence(guildID: String, userIDs: [String]) {
        liveGateway?.subscribeToPresence(guildID: guildID, userIDs: userIDs)
    }

    /// Loads the custom emojis available in a server, sorted by name.
    func guildEmojis(guildID: String) async throws -> [DiscordEmoji] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let emojis = try await client.guildEmojis(guildID: guildID)
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        return emojis
            .filter { emoji in
                guard let id = emoji.id, !id.isEmpty,
                      let name = emoji.name, !name.isEmpty else {
                    return false
                }
                return emoji.available != false
            }
            .sorted { lhs, rhs in
                (lhs.name ?? "").localizedCaseInsensitiveCompare(rhs.name ?? "")
                    == .orderedAscending
            }
    }

    /// Starts a thread on a message and returns the conversation for it.
    func createThread(
        from message: DiscordMessage,
        in conversation: DiscordConversation,
        name: String
    ) async throws -> DiscordConversation {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let channel = try await client.createThreadFromMessage(
            channelID: conversation.id,
            messageID: message.id,
            name: trimmed
        )
        let thread = DiscordConversation(
            thread: channel,
            fallbackGuildID: conversation.guildID
        )
        if let guildID = thread.guildID {
            DiscordUnreadStore.shared.setGuildID(guildID, for: thread.id)
        }
        return thread
    }

    func guildMember(
        guildID: String,
        userID: String
    ) async throws -> DiscordGuildMember {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        return try await client.guildMember(
            guildID: guildID,
            userID: userID
        )
    }

    /// Loads your nickname in a server, or nil when none is set.
    func ownNickname(inGuildID guildID: String) async throws -> String? {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        let member = try await client.currentGuildMember(guildID: guildID)
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }

        let nick = member.nick?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return nick.isEmpty ? nil : nick
    }

    /// Sets your nickname in a server through Discord; nil resets it.
    func setOwnNickname(_ nick: String?, guildID: String) async throws {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let generation = connectGeneration
        try await client.setOwnNickname(nick, guildID: guildID)
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }
    }

    /// Loads a user's Discord profile, with their bio and shared servers.
    func userProfile(userID: String) async throws -> DiscordUserProfile {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        return try await client.userProfile(userID: userID)
    }

    func loadScheduledEvents(guildID: String) async throws -> [DiscordScheduledEvent] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let events = try await client.scheduledEvents(guildID: guildID)
        return events.sorted { lhs, rhs in
            lhs.scheduledStartTime < rhs.scheduledStartTime
        }
    }

    func startDirectMessage(with friend: DiscordUser) async throws -> DiscordConversation {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let channel = try await client.createDM(recipientID: friend.id)

        let conversation: DiscordConversation
        if let existing = dmConversations.first(where: { $0.id == channel.id }) {
            conversation = existing
        } else if let resolved = DiscordConversation(dm: channel),
                  resolved.title != "Direct Message" {
            conversation = resolved
        } else {
            conversation = DiscordConversation(
                directMessageID: channel.id,
                recipient: friend
            )
        }

        if let index = dmConversations.firstIndex(where: { $0.id == conversation.id }) {
            dmConversations.remove(at: index)
        }
        dmConversations.insert(conversation, at: 0)
        DiscordUnreadStore.shared.setGuildID(nil, for: conversation.id)
        refreshUnreadSnapshot()

        return conversation
    }

    /// Creates a group DM through Discord and adds it to the top of the DM list.
    func startGroupDM(
        with friends: [DiscordUser]
    ) async throws -> DiscordConversation {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let ownID = user?.id
        var seen = Set<String>()
        let recipients = friends.filter { friend in
            guard !friend.id.isEmpty, friend.id != ownID else { return false }
            return seen.insert(friend.id).inserted
        }
        guard recipients.count >= 2 else {
            throw DiscordSessionError.invalidConversation
        }

        let channel = try await client.createGroupDM(
            recipientIDs: recipients.map(\.id)
        )
        guard let resolved = DiscordConversation(dm: channel) else {
            throw DiscordSessionError.invalidConversation
        }

        let conversation: DiscordConversation
        if let existing = dmConversations.first(where: { $0.id == resolved.id }) {
            conversation = existing
        } else {
            conversation = resolved
        }

        if let index = dmConversations.firstIndex(where: { $0.id == conversation.id }) {
            dmConversations.remove(at: index)
        }
        dmConversations.insert(conversation, at: 0)
        DiscordUnreadStore.shared.setGuildID(nil, for: conversation.id)
        refreshUnreadSnapshot()

        return conversation
    }

    func startLiveGatewayIfNeeded() {
        guard let client else { return }

        installTerminationObserverIfNeeded()
        DiscordRobloxPresence.shared.setPollingInterval(isApplicationActive ? 30 : 5)

        if let userID = user?.id {
            DiscordSpotifyPresence.shared.configure(userID: userID)
        }

        DiscordSpotifyPresence.shared.onActivityChange = { [weak self] activity in
            self?.presenceActivity = activity
        }

        if let liveGateway {
            liveGateway.initialPresenceStatus = presenceStatus.gatewayValue
            liveGateway.start()
            gatewayReady = liveGateway.isReady
            DiscordSpotifyPresence.shared.start(gateway: liveGateway)
            DiscordRobloxPresence.shared.start()
            DiscordRobloxPresence.shared.resendActivity()
            DiscordFallGuysPresence.shared.start()
            DiscordFallGuysPresence.shared.resendActivity()
            DiscordAppPresence.shared.reapplyActivityIfNeeded()
            return
        }

        let gateway = DiscordGatewayClient(token: client.authToken)
        gateway.onStatusChange = { [weak self] status in
            self?.gatewayStatus = status
        }
        gateway.onCloseDetail = { [weak self] detail in
            self?.gatewayLastClose = detail
        }
        gateway.onMessageCreate = { [weak self] message in
            self?.handleGatewayMessage(message)
        }
        gateway.onMessageUpdate = { [weak self] message in
            self?.handleGatewayMessageUpdate(message)
        }
        gateway.onMessageUpdatePartial = { [weak self] raw in
            self?.handleGatewayMessageUpdatePartial(raw)
        }
        gateway.onMessageDelete = { [weak self] channelID, messageID in
            self?.handleGatewayMessageDelete(
                channelID: channelID,
                messageID: messageID
            )
        }
        gateway.onTypingStart = { [weak self] event in
            self?.handleGatewayTyping(event)
        }
        gateway.onPresenceUpdate = { [weak self] presence in
            self?.handleGatewayPresence(presence)
        }
        gateway.onVoiceStateUpdate = { [weak self] state in
            self?.handleGatewayVoiceState(state)
        }
        gateway.onGuildCreate = { [weak self] guild in
            self?.seedVoiceStates(fromGuild: guild)
            self?.scanPresences(fromGuild: guild)
        }
        gateway.onReady = {
            DiscordSpotifyPresence.shared.gatewayDidBecomeReady()
        }
        gateway.onReadyData = { [weak self] ready in
            self?.handleGatewayReady(ready)
        }
        gateway.onReadySupplemental = { [weak self] supplemental in
            self?.scanPresences(in: supplemental)
        }
        gateway.onAuthToken = { [weak self] freshToken in
            self?.applyRotatedToken(freshToken)
        }
        gateway.onTokenRejected = { [weak self] in
            self?.handleTokenRejected()
        }
        gateway.onConnectionStateChange = { [weak self] ready in
            self?.gatewayReady = ready
            if !ready {
                self?.presenceActivity = nil
            }
        }
        liveGateway = gateway
        gatewayReady = false
        gateway.initialPresenceStatus = presenceStatus.gatewayValue
        DiscordSpotifyPresence.shared.setPreferredStatus(presenceStatus.gatewayValue)
        DiscordSpotifyPresence.shared.start(gateway: gateway)
        DiscordRobloxPresence.shared.start()
        DiscordRobloxPresence.shared.resendActivity()
        DiscordFallGuysPresence.shared.start()
        DiscordFallGuysPresence.shared.resendActivity()
        DiscordAppPresence.shared.reapplyActivityIfNeeded()
        gateway.start()
    }

    private func installTerminationObserverIfNeeded() {
        guard terminationObserver == nil else { return }

        terminationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handleWillTerminate()
                }
            } else {
                Task { @MainActor in
                    self?.handleWillTerminate()
                }
            }
        }

        if resignActiveObserver == nil {
            resignActiveObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        self?.prepareBackgroundAudio()
                        self?.beginOfflineGracePeriod()
                    }
                } else {
                    Task { @MainActor in
                        self?.prepareBackgroundAudio()
                        self?.beginOfflineGracePeriod()
                    }
                }
            }
        }
    }

    private func handleWillTerminate() {
        guard user != nil else { return }

        // Start a fresh freeze timer at the moment Uno terminates, so the
        // countdown still begins even when the app is closed from the switcher.
        let now = Date()
        let deadline = now.addingTimeInterval(
            TimeInterval(gatewayFreezeMinutes * 60)
        )
        graceTask?.cancel()
        graceTask = nil
        graceDeadline = deadline
        graceSecondsRemaining = gatewayFreezeMinutes * 60
        isInGracePeriod = true
        hasFinishedGraceForCurrentAway = false

        DiscordGatewayLiveActivity.shared.start(
            deadline: deadline,
            detail: presenceActivity?.details,
            startedAt: now
        )
        DiscordFreezeTimer.schedule(
            deadline: deadline,
            minutes: gatewayFreezeMinutes
        )
        dispatchGatewayRelay(deadline: deadline, waitForCompletion: true)

        DiscordSpotifyPresence.shared.freeze()
        liveGateway?.sendTerminationHeartbeat()
    }

    func stopLiveGateway() {
        DiscordSpotifyPresence.shared.stop()
        DiscordRobloxPresence.shared.stop()
        DiscordFallGuysPresence.shared.stop()
        liveGateway?.disconnect()
        gatewayReady = false
        gatewayStatus = "Stopped"
        presenceActivity = nil
        voiceStates = [:]
    }

    func setPresenceStatus(_ status: DiscordPresenceStatus) {
        hasChosenStatus = true
        presenceStatus = status
        syncOwnPresence(with: status)
        liveGateway?.initialPresenceStatus = status.gatewayValue
        DiscordSpotifyPresence.shared.setPreferredStatus(status.gatewayValue)

        if let client {
            let gatewayValue = status.gatewayValue
            Task {
                _ = try? await client.updateUserStatus(gatewayValue)
            }
        }
    }

    /// Saves a custom status on the device and sends it with the Gateway
    /// presence. Returns false when the presence update couldn't be sent.
    @discardableResult
    func setCustomStatus(_ status: DiscordCustomStatus?) -> Bool {
        let normalized = status?.normalized()
        customStatus = normalized
        DiscordCustomStatusStore.save(normalized)
        return DiscordSpotifyPresence.shared.setCustomStatus(
            normalized?.activityPayload
        )
    }

    /// Discord closed the Gateway with 4004 for a token that did not change:
    /// the token is dead (usually because it was used from another client than
    /// the one that created it). Drop it and return to the sign-in screen with
    /// a plain message instead of leaving a dead session on screen.
    private func handleTokenRejected() {
        guard user != nil else { return }
        logout()
        errorMessage = "Discord rejected that token. Pick the app you copied it from, then paste a new token."
    }

    /// READY can carry a rotated `auth_token`; Discord expects the client to
    /// persist and use it from then on. Keeping the old token makes the next
    /// IDENTIFY fail with close code 4004.
    private func applyRotatedToken(_ raw: String) {
        let normalized = DiscordConfig.normalizedToken(raw)
        guard !normalized.isEmpty else { return }

        if let current = ApiKeyManager.shared.get(key: DiscordConfig.userTokenKey) {
            let normalizedCurrent = DiscordConfig.normalizedToken(current)
            if !normalizedCurrent.isEmpty, normalizedCurrent != normalized {
                _ = ApiKeyManager.shared.set(
                    key: DiscordConfig.previousUserTokenKey,
                    value: normalizedCurrent
                )
            }
        }

        _ = ApiKeyManager.shared.set(
            key: DiscordConfig.userTokenKey,
            value: normalized
        )
        if let id = user?.id {
            DiscordSavedAccountsStore.shared.updateToken(
                for: id,
                token: normalized
            )
        }
        client?.updateToken(normalized)
        liveGateway?.updateToken(normalized)
    }

    private func handleGatewayReady(_ ready: [String: Any]) {
        applyRelationships(fromReady: ready)
        scanDiscordPresence(in: ready, ownUserID: user?.id)
        scanPresences(in: ready)
        seedVoiceStates(fromReady: ready)

        guard !hasChosenStatus else { return }

        if let currentSessionID = ready["session_id"] as? String,
           let sessions = ready["sessions"] as? [[String: Any]],
           let current = sessions.first(where: {
               ($0["session_id"] as? String) == currentSessionID
           }),
           let status = current["status"] as? String,
           status.lowercased() != "unknown" {
            applyPresenceStatus(DiscordPresenceStatus(settingsValue: status))
            return
        }

        if let settings = ready["user_settings"] as? [String: Any],
           let status = settings["status"] as? String,
           status.lowercased() != "unknown" {
            applyPresenceStatus(DiscordPresenceStatus(settingsValue: status))
        }
    }

    private func applyRelationships(fromReady ready: [String: Any]) {
        guard let entries = ready["relationships"] as? [[String: Any]] else {
            return
        }

        var blocked = Set<String>()
        var friends = Set<String>()
        var outgoing = Set<String>()
        var incoming = Set<String>()
        for entry in entries {
            guard let type = entry["type"] as? Int else { continue }
            guard type == 1 || type == 2 || type == 3 || type == 4 else { continue }

            let userID = (entry["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (entry["user_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            guard let userID else { continue }

            switch type {
            case 2:
                blocked.insert(userID)
            case 3:
                incoming.insert(userID)
            case 4:
                outgoing.insert(userID)
            default:
                friends.insert(userID)
            }
        }
        blockedUserIDs = blocked
        friendUserIDs = friends
        outgoingFriendRequestIDs = outgoing
        incomingFriendRequestIDs = incoming
        DiscordUnreadStore.shared.setIncomingFriendRequestIDs(incoming)
    }

    private func applyPresenceStatus(_ resolved: DiscordPresenceStatus) {
        guard resolved != presenceStatus else { return }
        presenceStatus = resolved
        syncOwnPresence(with: resolved)
        liveGateway?.initialPresenceStatus = resolved.gatewayValue
        DiscordSpotifyPresence.shared.setPreferredStatus(resolved.gatewayValue)
    }

    private func syncOwnPresence(with status: DiscordPresenceStatus) {
        guard let id = user?.id else { return }
        let existingText = presences[id]?.statusText
        let updated = DiscordUserPresence(
            status: status,
            statusText: status == .offline ? nil : existingText
        )
        if presences[id] != updated {
            presences[id] = updated
        }
    }

    private func handleGatewayPresence(_ presence: [String: Any]) {
        let userID = Self.presenceUserID(from: presence)
        if let userID {
            applyPresence(userID: userID, from: presence)
        }

        guard let ownUserID = user?.id, userID == ownUserID else { return }
        applySpotifyActivity(from: presence)
    }

    private static func presenceUserID(from presence: [String: Any]) -> String? {
        if let userObject = presence["user"] as? [String: Any],
           let id = userObject["id"] as? String,
           !id.isEmpty {
            return id
        }
        if let id = presence["user_id"] as? String, !id.isEmpty {
            return id
        }
        return nil
    }

    private func applyPresence(userID: String, from presence: [String: Any]) {
        guard presence["status"] != nil || presence["activities"] != nil else {
            return
        }

        let existing = presences[userID]
        let status: DiscordPresenceStatus
        if let rawStatus = (presence["status"] as? String)?.lowercased() {
            status = Self.presenceStatus(from: rawStatus) ?? existing?.status ?? .offline
        } else {
            status = existing?.status ?? .offline
        }

        let statusText = status == .offline
            ? nil
            : Self.presenceStatusText(from: presence)
        let updated = DiscordUserPresence(status: status, statusText: statusText)
        if presences[userID] != updated {
            presences[userID] = updated
        }
    }

    private static func presenceStatus(from value: String) -> DiscordPresenceStatus? {
        switch value {
        case "online":
            return .online
        case "idle":
            return .idle
        case "dnd":
            return .dnd
        case "offline", "invisible":
            return .offline
        default:
            return nil
        }
    }

    private static func presenceStatusText(from presence: [String: Any]) -> String? {
        guard let activities = presence["activities"] as? [[String: Any]] else {
            return nil
        }
        return presenceStatusText(in: activities)
    }

    private static func presenceStatusText(in activities: [[String: Any]]) -> String? {
        var customText: String?
        var activityText: String?

        for activity in activities {
            let name = (activity["name"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let type = (activity["type"] as? NSNumber)?.intValue
                ?? (activity["type"] as? Int)
                ?? -1

            if type == 4 || name.lowercased() == "custom status" {
                if customText == nil {
                    customText = customStatusText(from: activity)
                }
                continue
            }

            guard activityText == nil, !name.isEmpty else { continue }
            let details = (activity["details"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            activityText = formattedActivity(name: name, type: type, details: details)
        }

        if let customText, !customText.isEmpty { return customText }
        return activityText
    }

    private static func customStatusText(from activity: [String: Any]) -> String? {
        let state = (activity["state"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var emojiText: String?
        if let emoji = activity["emoji"] as? [String: Any],
           let name = emoji["name"] as? String,
           !name.isEmpty {
            let id = emoji["id"] as? String
            if id?.isEmpty ?? true {
                emojiText = name
            }
        }

        if let emojiText {
            return state.isEmpty ? emojiText : "\(emojiText) \(state)"
        }
        return state.isEmpty ? nil : state
    }

    private static func formattedActivity(
        name: String,
        type: Int,
        details: String?
    ) -> String {
        switch type {
        case 0:
            return "Playing \(name)"
        case 1:
            return "Streaming \(name)"
        case 2:
            if name.lowercased() == "spotify", let details, !details.isEmpty {
                return "Listening to \(details)"
            }
            return "Listening to \(name)"
        case 3:
            return "Watching \(name)"
        case 5:
            return "Competing in \(name)"
        default:
            return name
        }
    }

    private func scanPresences(fromGuild guild: [String: Any]) {
        if let presences = guild["presences"] as? [Any] {
            applyPresences(from: presences)
        }
    }

    private func scanPresences(in container: [String: Any]) {
        if let presences = container["presences"] as? [Any] {
            applyPresences(from: presences)
        }
        if let friends = container["friends"] as? [Any] {
            applyPresences(from: friends)
        }
        if let guilds = container["guilds"] as? [Any] {
            applyPresences(from: guilds)
            for case let guild as [String: Any] in guilds {
                scanPresences(in: guild)
            }
        } else if let guilds = container["guilds"] as? [String: Any] {
            applyPresences(from: Array(guilds.values))
            for value in guilds.values {
                if let guild = value as? [String: Any] {
                    scanPresences(in: guild)
                } else if let list = value as? [Any] {
                    applyPresences(from: list)
                }
            }
        }
        if let merged = container["merged_presences"] as? [String: Any] {
            scanPresences(in: merged)
        }
    }

    private func applyPresences(from entries: [Any]) {
        for case let entry as [String: Any] in entries {
            guard let userID = Self.presenceUserID(from: entry) else { continue }
            applyPresence(userID: userID, from: entry)
        }
    }

    private func scanDiscordPresence(
        in ready: [String: Any],
        ownUserID: String?
    ) {
        if let sessions = ready["sessions"] as? [[String: Any]] {
            for session in sessions {
                if let activities = session["activities"] as? [[String: Any]],
                   applySpotifyActivity(in: activities) {
                    return
                }
                if let hidden = session["hidden_activities"] as? [[String: Any]],
                   applySpotifyActivity(in: hidden) {
                    return
                }
            }
        }

        if let presences = ready["presences"] as? [[String: Any]] {
            for presence in presences {
                if let userID = (presence["user"] as? [String: Any])?["id"] as? String,
                   let ownUserID,
                   userID == ownUserID {
                    if applySpotifyActivity(from: presence) {
                        return
                    }
                }
            }
        }

        if let merged = ready["merged_presences"] as? [String: Any],
           let friends = merged["friends"] as? [[String: Any]] {
            for presence in friends {
                if let userID = (presence["user"] as? [String: Any])?["id"] as? String,
                   let ownUserID,
                   userID == ownUserID {
                    if applySpotifyActivity(from: presence) {
                        return
                    }
                }
            }
        }
    }

    @discardableResult
    private func applySpotifyActivity(from presence: [String: Any]) -> Bool {
        guard let activities = presence["activities"] as? [[String: Any]] else {
            return false
        }
        return applySpotifyActivity(in: activities)
    }

    @discardableResult
    private func applySpotifyActivity(
        in activities: [[String: Any]]
    ) -> Bool {
        guard let activity = activities.first(where: {
            ($0["name"] as? String)?.lowercased() == "spotify"
        }) else {
            return false
        }

        let details = activity["details"] as? String ?? ""
        let state = activity["state"] as? String ?? ""
        guard !details.isEmpty, !state.isEmpty else { return false }

        let assets = activity["assets"] as? [String: Any]
        let album = assets?["large_text"] as? String

        var startedAt: Date?
        var endsAt: Date?
        if let timestamps = activity["timestamps"] as? [String: Any] {
            if let start = Self.millisecondDate(timestamps["start"]) {
                startedAt = start
            }
            if let end = Self.millisecondDate(timestamps["end"]) {
                endsAt = end
            }
        }

        DiscordSpotifyPresence.shared.acceptDiscordActivity(
            details: details,
            state: state,
            album: album,
            startedAt: startedAt,
            endsAt: endsAt
        )
        return true
    }

    private static func millisecondDate(_ value: Any?) -> Date? {
        let milliseconds: Double?
        if let double = value as? Double {
            milliseconds = double
        } else if let number = value as? NSNumber {
            milliseconds = number.doubleValue
        } else if let string = value as? String {
            milliseconds = Double(string)
        } else {
            milliseconds = nil
        }

        guard let milliseconds, milliseconds > 0 else { return nil }
        return Date(timeIntervalSince1970: milliseconds / 1000)
    }

    func prepareBackgroundAudio() {
        guard user != nil else { return }
        installBackgroundHandlers()
        DiscordAppPresence.shared.startMonitoringIfNeeded()
        DiscordGraceAudio.shared.ensurePlaying()
    }

    /// Whether Uno keeps watching in the background for Roblox or for whatever
    /// app the user opens next.
    private var backgroundPresenceWatchEnabled: Bool {
        DiscordRobloxPresence.shared.isConfigured ||
            DiscordAppPresence.shared.isWatching ||
            DiscordFallGuysPresence.shared.isConfigured
    }

    func setGatewayFreezeMinutes(_ minutes: Int) {
        let clamped = min(max(minutes, 2), 360)
        gatewayFreezeMinutes = clamped
        UserDefaults.standard.set(clamped, forKey: gatewayFreezeMinutesKey)
    }

    private func dispatchGatewayRelay(deadline: Date, waitForCompletion: Bool = false) {
        guard let raw = ApiKeyManager.shared.get(key: DiscordConfig.userTokenKey) else {
            return
        }
        DiscordFreezeRelay.start(
            discordToken: raw,
            minutes: gatewayFreezeMinutes,
            deadline: deadline,
            waitForCompletion: waitForCompletion
        )
    }

    func setPlatformIndicator(_ indicator: DiscordPlatformIndicator) {
        guard platformIndicator != indicator else { return }

        platformIndicator = indicator
        DiscordPlatformIndicator.current = indicator
        if let id = user?.id {
            DiscordSavedAccountsStore.shared.updatePlatformIndicator(
                for: id,
                indicator: indicator
            )
        }
        liveGateway?.reconnectForPlatformChange()
    }

    /// Uploads a new avatar for your account and refreshes it across the app.
    func changeAvatar(with image: UIImage) async -> Bool {
        guard let client, let current = user else { return false }
        guard let dataURI = Self.avatarDataURI(from: image) else { return false }

        let generation = connectGeneration
        do {
            let updated = try await client.updateAvatar(imageDataURI: dataURI)
            guard generation == connectGeneration, self.client != nil else {
                return false
            }
            let merged = current.withAvatar(updated.avatar)
            user = merged
            DiscordSavedAccountsStore.shared.updateUser(merged)
            return true
        } catch {
            return false
        }
    }

    private static func avatarDataURI(from image: UIImage) -> String? {
        let side: CGFloat = 512
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: side, height: side)
        )
        let resized = renderer.image { _ in
            let size = image.size
            guard size.width > 0, size.height > 0 else { return }
            let scale = max(side / size.width, side / size.height)
            let drawSize = CGSize(
                width: size.width * scale,
                height: size.height * scale
            )
            let origin = CGPoint(
                x: (side - drawSize.width) / 2,
                y: (side - drawSize.height) / 2
            )
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
        guard let data = resized.jpegData(compressionQuality: 0.8) else {
            return nil
        }
        return "data:image/jpeg;base64,\(data.base64EncodedString())"
    }

    func beginOfflineGracePeriod() {
        guard user != nil else { return }
        if hasFinishedGraceForCurrentAway { return }

        installBackgroundHandlers()
        DiscordAppPresence.shared.startMonitoringIfNeeded()
        DiscordRobloxPresence.shared.setPollingInterval(5)

        if isInGracePeriod, graceTask != nil {
            DiscordGraceAudio.shared.start()
            let deadline = graceDeadline ?? Date()
            DiscordGatewayLiveActivity.shared.start(
                deadline: deadline,
                detail: presenceActivity?.details,
                startedAt: deadline.addingTimeInterval(
                    -TimeInterval(gatewayFreezeMinutes * 60)
                )
            )
            DiscordFreezeTimer.schedule(
                deadline: deadline,
                minutes: gatewayFreezeMinutes
            )
            if !isApplicationActive, backgroundPresenceWatchEnabled {
                beginRobloxWatch()
            }
            return
        }

        DiscordSpotifyPresence.shared.freeze()

        let now = Date()
        let duration = TimeInterval(gatewayFreezeMinutes * 60)
        graceDeadline = now.addingTimeInterval(duration)
        graceSecondsRemaining = gatewayFreezeMinutes * 60
        isInGracePeriod = true
        hasFinishedGraceForCurrentAway = false
        robloxWasActive = false

        graceTask?.cancel()
        DiscordGraceAudio.shared.start()
        DiscordGatewayLiveActivity.shared.start(
            deadline: graceDeadline ?? now,
            detail: presenceActivity?.details,
            startedAt: now
        )
        DiscordFreezeTimer.schedule(deadline: graceDeadline ?? now, minutes: gatewayFreezeMinutes)
        dispatchGatewayRelay(deadline: graceDeadline ?? now)

        if graceBackgroundTaskID == .invalid {
            graceBackgroundTaskID = UIApplication.shared.beginBackgroundTask { [weak self] in
                self?.endGraceBackgroundTask()
            }
        }

        graceTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }

                let remaining = self.graceDeadline?.timeIntervalSinceNow ?? 0
                if remaining <= 0 {
                    self.tickOfflineGrace()
                    if self.isInGracePeriod {
                        // Roblox kept the freeze alive and moved the deadline.
                        continue
                    }
                    return
                }

                // Wake at most once every 15 seconds instead of every second.
                let delay = min(15, max(1, remaining))
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))

                guard !Task.isCancelled else { return }
                self.tickOfflineGrace()
            }
        }

        if !isApplicationActive, backgroundPresenceWatchEnabled {
            beginRobloxWatch()
        }
    }

    private func tickOfflineGrace() {
        guard isInGracePeriod, graceDeadline != nil else { return }

        DiscordGraceAudio.shared.ensurePlaying()

        let presenceActive = DiscordRobloxPresence.shared.isActive ||
            DiscordAppPresence.shared.isActive ||
            DiscordFallGuysPresence.shared.isActive
        if presenceActive != robloxWasActive {
            robloxWasActive = presenceActive
            if !presenceActive {
                // The watched app closed: give the normal freeze time from here.
                extendGrace(
                    to: Date().addingTimeInterval(
                        TimeInterval(gatewayFreezeMinutes * 60)
                    )
                )
            }
        }

        let remaining = Int(ceil((graceDeadline ?? Date()).timeIntervalSinceNow))
        if remaining <= 0 {
            if DiscordRobloxPresence.shared.isActive ||
                DiscordAppPresence.shared.isActive ||
                DiscordFallGuysPresence.shared.isActive {
                // Keep the Gateway online while Roblox or a selected app is
                // open, rolling the countdown forward instead of ending the freeze.
                robloxWasActive = true
                extendGrace(to: Date().addingTimeInterval(60 * 60))
                return
            }
            graceSecondsRemaining = 0
            finishOfflineGrace()
            return
        }

        if graceSecondsRemaining != remaining {
            graceSecondsRemaining = remaining
        }
    }

    private func extendGrace(to deadline: Date) {
        let now = Date()
        let seconds = max(60, deadline.timeIntervalSince(now))
        graceDeadline = deadline
        graceSecondsRemaining = Int(ceil(seconds))

        DiscordGatewayLiveActivity.shared.start(
            deadline: deadline,
            detail: presenceActivity?.details,
            startedAt: now
        )
        DiscordFreezeTimer.schedule(
            deadline: deadline,
            minutes: Int(ceil(seconds / 60))
        )
        dispatchGatewayRelay(deadline: deadline)
    }

    func cancelOfflineGracePeriod() {
        graceTask?.cancel()
        graceTask = nil
        robloxWatchTask?.cancel()
        robloxWatchTask = nil
        graceDeadline = nil
        graceSecondsRemaining = 0
        hasFinishedGraceForCurrentAway = false
        robloxWasActive = false
        endRobloxWakeTask()
        DiscordRobloxPresence.shared.setPollingInterval(30)

        if isInGracePeriod {
            isInGracePeriod = false
            DiscordSpotifyPresence.shared.refresh()
        }

        DiscordGatewayLiveActivity.shared.end(status: "Gateway active")
        DiscordFreezeTimer.cancel()
        DiscordFreezeRelay.cancel()
        DiscordGraceAudio.shared.stop()
        endGraceBackgroundTask()
    }

    private func finishOfflineGrace() {
        graceTask = nil
        graceDeadline = nil
        graceSecondsRemaining = 0
        isInGracePeriod = false
        hasFinishedGraceForCurrentAway = true
        robloxWasActive = false

        DiscordSpotifyPresence.shared.stop()
        liveGateway?.disconnect()
        liveGateway = nil
        gatewayReady = false
        presenceActivity = nil
        gatewayStatus = "Offline (grace ended)"
        voiceStates = [:]

        DiscordGatewayLiveActivity.shared.end(status: "Gateway offline")
        DiscordFreezeTimer.expire()

        if !isApplicationActive,
           user != nil,
           backgroundPresenceWatchEnabled {
            // Keep watching in the background so opening a game or Roblox can
            // bring Discord back online.
            if DiscordRobloxPresence.shared.isConfigured {
                DiscordRobloxPresence.shared.start()
                DiscordRobloxPresence.shared.setPollingInterval(5)
                DiscordRobloxPresence.shared.refreshNow()
            } else {
                DiscordRobloxPresence.shared.stop()
            }
            if DiscordFallGuysPresence.shared.isConfigured {
                DiscordFallGuysPresence.shared.start()
                DiscordFallGuysPresence.shared.refreshNow()
            } else {
                DiscordFallGuysPresence.shared.stop()
            }
            DiscordAppPresence.shared.startMonitoringIfNeeded()
            DiscordGraceAudio.shared.ensurePlaying()
            beginRobloxWatch()
        } else {
            DiscordRobloxPresence.shared.stop()
            DiscordFallGuysPresence.shared.stop()
            DiscordGraceAudio.shared.stop()
        }
        endGraceBackgroundTask()
    }

    /// While Discord is offline, keeps Uno alive in the background and watches
    /// Roblox and the app on screen so opening one can start the Gateway again.
    private func beginRobloxWatch() {
        guard user != nil,
              !isApplicationActive,
              backgroundPresenceWatchEnabled,
              robloxWatchTask == nil else {
            return
        }

        installBackgroundHandlers()
        DiscordAppPresence.shared.startMonitoringIfNeeded()
        if DiscordRobloxPresence.shared.isConfigured {
            DiscordRobloxPresence.shared.start()
            DiscordRobloxPresence.shared.setPollingInterval(5)
        }
        if DiscordFallGuysPresence.shared.isConfigured {
            DiscordFallGuysPresence.shared.start()
        }

        robloxWatchTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                DiscordGraceAudio.shared.ensurePlaying()

                if self.liveGateway == nil,
                   DiscordRobloxPresence.shared.isActive ||
                    DiscordAppPresence.shared.isActive ||
                    DiscordFallGuysPresence.shared.isActive {
                    self.startGatewayForRoblox()
                    return
                }

                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func startGatewayForRoblox() {
        robloxWatchTask?.cancel()
        robloxWatchTask = nil
        guard user != nil,
              client != nil,
              !isApplicationActive,
              liveGateway == nil else {
            return
        }

        hasFinishedGraceForCurrentAway = false
        installBackgroundHandlers()
        DiscordRobloxPresence.shared.setPollingInterval(5)
        beginRobloxWakeTask()
        startLiveGatewayIfNeeded()
        DiscordSpotifyPresence.shared.freeze()
        beginOfflineGracePeriod()
    }

    private func installBackgroundHandlers() {
        DiscordRobloxPresence.shared.onActiveChange = { [weak self] active in
            guard active else { return }
            self?.handleRobloxActiveWhileAway()
        }
        DiscordAppPresence.shared.onActiveChange = { [weak self] active in
            guard active else { return }
            self?.handleAppPresenceActiveWhileAway()
        }
        DiscordFallGuysPresence.shared.onActiveChange = { [weak self] active in
            guard active else { return }
            self?.handleFallGuysActiveWhileAway()
        }
        DiscordGraceAudio.shared.onExternalAudioStarted = { [weak self] in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handleExternalAudioStart()
                }
            } else {
                Task { @MainActor in
                    self?.handleExternalAudioStart()
                }
            }
        }
    }

    /// Called when another app starts audio while Uno is in the background.
    /// Roblox takes audio focus on launch, so this is the earliest sign it was
    /// opened.
    private func handleExternalAudioStart() {
        guard !isApplicationActive, user != nil, client != nil else { return }
        beginRobloxWakeTask()
        DiscordAppPresence.shared.startMonitoringIfNeeded()
        guard DiscordRobloxPresence.shared.isConfigured else { return }
        DiscordRobloxPresence.shared.start()
        DiscordRobloxPresence.shared.setPollingInterval(5)
        DiscordRobloxPresence.shared.refreshNow()
    }

    private func handleRobloxActiveWhileAway() {
        guard !isApplicationActive,
              user != nil,
              client != nil,
              DiscordRobloxPresence.shared.isActive else {
            return
        }

        beginRobloxWakeTask()

        if liveGateway == nil {
            startGatewayForRoblox()
        } else {
            startLiveGatewayIfNeeded()
            DiscordRobloxPresence.shared.resendActivity()
            DiscordGraceAudio.shared.ensurePlaying()
        }
    }

    /// Called when opening a game or app set automatic presence while Uno is
    /// in the background, so the Gateway wakes up to show it on Discord.
    private func handleAppPresenceActiveWhileAway() {
        guard !isApplicationActive,
              user != nil,
              client != nil,
              DiscordAppPresence.shared.isActive else {
            return
        }

        beginRobloxWakeTask()

        if liveGateway == nil {
            startGatewayForRoblox()
        } else {
            startLiveGatewayIfNeeded()
            DiscordAppPresence.shared.reapplyActivityIfNeeded()
            DiscordGraceAudio.shared.ensurePlaying()
        }
    }

    private func handleFallGuysActiveWhileAway() {
        guard !isApplicationActive,
              user != nil,
              client != nil,
              DiscordFallGuysPresence.shared.isActive else {
            return
        }

        beginRobloxWakeTask()

        if liveGateway == nil {
            startGatewayForRoblox()
        } else {
            startLiveGatewayIfNeeded()
            DiscordFallGuysPresence.shared.resendActivity()
            DiscordGraceAudio.shared.ensurePlaying()
        }
    }

    private func beginRobloxWakeTask() {
        guard !isApplicationActive,
              robloxWakeBackgroundTaskID == .invalid else {
            return
        }

        robloxWakeBackgroundTaskID = UIApplication.shared.beginBackgroundTask(
            withName: "Roblox Watch"
        ) { [weak self] in
            guard let self else { return }
            self.endRobloxWakeTask()
            guard !self.isApplicationActive,
                  !DiscordGraceAudio.shared.isPlaying,
                  DiscordRobloxPresence.shared.isConfigured ||
                    DiscordAppPresence.shared.isWatching ||
                    DiscordFallGuysPresence.shared.isConfigured,
                  self.user != nil,
                  self.client != nil else {
                return
            }
            self.beginRobloxWakeTask()
        }
    }

    private func endRobloxWakeTask() {
        guard robloxWakeBackgroundTaskID != .invalid else { return }

        UIApplication.shared.endBackgroundTask(robloxWakeBackgroundTaskID)
        robloxWakeBackgroundTaskID = .invalid
    }

    /// Wakes the background watch and Discord connection when iOS runs a
    /// background refresh or a Shortcuts automation while Uno is in the
    /// background.
    func wakeForBackgroundRefresh() async {
        guard DiscordRobloxPresence.shared.isConfigured ||
            DiscordAppPresence.shared.isWatching ||
            DiscordFallGuysPresence.shared.isConfigured else {
            return
        }
        if UIApplication.shared.applicationState == .active { return }

        isApplicationActive = false

        if user == nil || client == nil, !hasRestored {
            await restoreIfNeeded()
        }
        guard user != nil, client != nil else { return }

        installBackgroundHandlers()
        DiscordGraceAudio.shared.ensurePlaying()
        DiscordAppPresence.shared.startMonitoringIfNeeded()
        DiscordRobloxPresence.shared.start()
        DiscordRobloxPresence.shared.setPollingInterval(5)
        DiscordRobloxPresence.shared.refreshNow()
        DiscordFallGuysPresence.shared.start()
        DiscordFallGuysPresence.shared.refreshNow()
        beginRobloxWakeTask()

        if hasFinishedGraceForCurrentAway {
            if DiscordAppPresence.shared.isActive ||
                DiscordRobloxPresence.shared.isActive ||
                DiscordFallGuysPresence.shared.isActive {
                startGatewayForRoblox()
            } else {
                beginRobloxWatch()
            }
        } else {
            startLiveGatewayIfNeeded()
            if isInGracePeriod {
                beginRobloxWatch()
            } else {
                beginOfflineGracePeriod()
            }
        }

        if DiscordRobloxPresence.shared.isActive {
            handleRobloxActiveWhileAway()
        }
        if DiscordFallGuysPresence.shared.isActive {
            handleFallGuysActiveWhileAway()
        }
    }

    private func endGraceBackgroundTask() {
        guard graceBackgroundTaskID != .invalid else { return }

        UIApplication.shared.endBackgroundTask(graceBackgroundTaskID)
        graceBackgroundTaskID = .invalid
    }

    func setApplicationActive(_ active: Bool) {
        guard isApplicationActive != active else { return }
        isApplicationActive = active

        guard active else { return }
        hasFinishedGraceForCurrentAway = false
        endRobloxWakeTask()
        DiscordAppPresence.shared.clearForForeground()
        DiscordAppPresence.shared.startMonitoringIfNeeded()
        DiscordRobloxPresence.shared.setPollingInterval(30)

        refreshUnreadSnapshot()
        DiscordSpotifyPresence.shared.refresh()
        Task { [weak self] in
            await self?.refreshPresenceStatus()
        }

        if let conversation = activeConversation {
            if let lastMessageID = messagesByChannel[conversation.id]?.last?.id {
                DiscordUnreadStore.shared.markSeen(
                    channelID: conversation.id,
                    lastMessageID: lastMessageID
                )
            }
            clearDeliveredNotifications(for: conversation.id)
            refreshUnreadSnapshot()

            Task { [weak self] in
                await self?.loadMessages(for: conversation)
            }
        }
    }

    private func refreshPresenceStatus() async {
        guard let client else { return }
        guard let settings = try? await client.userSettings() else { return }

        if !hasChosenStatus {
            presenceStatus = DiscordPresenceStatus(settingsValue: settings.status)
        }
        DiscordSpotifyPresence.shared.setPreferredStatus(presenceStatus.gatewayValue)
    }

    func setActiveChannel(_ conversation: DiscordConversation) {
        activeChannelID = conversation.id
        activeConversation = conversation
        clearManualUnread(for: conversation.id)
        captureUnreadCount(for: conversation.id)
        clearDeliveredNotifications(for: conversation.id)
    }

    private func clearDeliveredNotifications(for channelID: String) {
        let center = UNUserNotificationCenter.current()

        center.getDeliveredNotifications { notifications in
            let identifiers = notifications
                .filter { notification in
                    (notification.request.content.userInfo["channelID"] as? String) == channelID
                }
                .map(\.request.identifier)

            guard !identifiers.isEmpty else { return }
            center.removeDeliveredNotifications(withIdentifiers: identifiers)
        }
    }

    func clearActiveChannel(_ channelID: String) {
        pendingUnreadCounts[channelID] = nil
        if activeChannelID == channelID {
            activeChannelID = nil
            activeConversation = nil
        }
    }

    private func handleGatewayMessageUpdate(_ message: DiscordMessage) {
        let channelID = message.channelId

        if var current = messagesByChannel[channelID],
           let index = current.firstIndex(where: { $0.id == message.id }) {
            var updated = message
            if updated.reactions == nil {
                updated.reactions = current[index].reactions
            }
            if updated.pinned == nil {
                updated.pinned = current[index].pinned
            }
            if updated.embeds == nil {
                updated.embeds = current[index].embeds
            }

            current[index] = updated
            messagesByChannel[channelID] = current

            if dmPreviews[channelID]?.id == updated.id {
                dmPreviews[channelID] = updated
            }
            return
        }

        if let preview = dmPreviews[channelID], preview.id == message.id {
            var updated = message
            if updated.reactions == nil {
                updated.reactions = preview.reactions
            }
            if updated.pinned == nil {
                updated.pinned = preview.pinned
            }
            if updated.embeds == nil {
                updated.embeds = preview.embeds
            }
            dmPreviews[channelID] = updated
        }
    }

    private func handleGatewayMessageUpdatePartial(_ raw: [String: Any]) {
        guard let channelID = raw["channel_id"] as? String,
              let messageID = raw["id"] as? String,
              JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let patch = try? JSONDecoder().decode(DiscordMessagePatch.self, from: data),
              patch.id == messageID else {
            return
        }

        if var current = messagesByChannel[channelID],
           let index = current.firstIndex(where: { $0.id == messageID }) {
            let updated = current[index].applying(patch)
            current[index] = updated
            messagesByChannel[channelID] = current

            if dmPreviews[channelID]?.id == updated.id {
                dmPreviews[channelID] = updated
            }
            return
        }

        if let preview = dmPreviews[channelID], preview.id == messageID {
            dmPreviews[channelID] = preview.applying(patch)
        }
    }

    private func handleGatewayMessageDelete(
        channelID: String,
        messageID: String
    ) {
        if var current = messagesByChannel[channelID],
           let index = current.firstIndex(where: { $0.id == messageID }) {
            current.remove(at: index)
            messagesByChannel[channelID] = current

            if dmPreviews[channelID]?.id == messageID {
                dmPreviews[channelID] = current.last
            }
            return
        }

        if dmPreviews[channelID]?.id == messageID {
            dmPreviews[channelID] = nil
        }
    }

    private func handleGatewayMessage(_ message: DiscordMessage) {
        let channelID = message.channelId
        clearTyping(channelID: channelID, userID: message.author.id)
        let isViewingChannel = activeChannelID == channelID
        let isActivelyViewing = isViewingChannel && isApplicationActive
        let isOwnMessage = message.author.id == user?.id
        let isDirectMessage = dmConversations.contains(where: { $0.id == channelID })
        let guildID: String? = isDirectMessage ? nil : (
            guildConversations.first(where: { $0.id == channelID })?.guildID ??
            channelGuildCache[channelID] ??
            DiscordUnreadStore.shared.guildID(forChannel: channelID)
        )

        if var existing = messagesByChannel[channelID] {
            if let index = existing.firstIndex(where: { $0.id == message.id }) {
                existing[index] = message
            } else {
                existing.append(message)
            }
            messagesByChannel[channelID] = existing
        } else if isViewingChannel {
            messagesByChannel[channelID] = [message]
        }

        if isDirectMessage {
            if let existing = dmPreviews[channelID] {
                if DiscordSnowflake.isNewer(message.id, than: existing.id) {
                    dmPreviews[channelID] = message
                    moveDMToTop(channelID)
                }
            } else {
                dmPreviews[channelID] = message
                moveDMToTop(channelID)
            }
        }

        if isActivelyViewing {
            DiscordUnreadStore.shared.markSeen(
                channelID: channelID,
                lastMessageID: message.id
            )
        } else if isOwnMessage {
            DiscordUnreadStore.shared.setBaseline(message.id, for: channelID)
        } else {
            DiscordUnreadStore.shared.setGuildID(guildID ?? "unknown", for: channelID)
            DiscordUnreadStore.shared.setBaseline(message.id, for: channelID)
            DiscordUnreadStore.shared.addUnread(count: 1, channelID: channelID)
            let isMention = DiscordMentionDetector.mentions(
                message,
                identity: DiscordMentionIdentity(user: user)
            )
            if isMention {
                DiscordUnreadStore.shared.addUnreadMention(channelID: channelID)
            }
            DiscordUnreadStore.shared.updateBadge()

            if !isApplicationActive,
               !DiscordUnreadStore.shared.isMuted(channelID: channelID),
               let conversation = activeConversationForNotifications(channelID) {
                let guildName = conversation.guildID.flatMap { id in
                    guilds.first(where: { $0.id == id })?.name
                }
                Task {
                    await DiscordBackgroundNotifications.schedule(
                        messages: [message],
                        conversation: conversation,
                        guildName: guildName,
                        isMention: isMention
                    )
                }
            }
        }

        if isApplicationActive {
            refreshUnreadSnapshot()
        }
    }

    func typingUsers(for channelID: String) -> [DiscordTypingUser] {
        typingByChannel[channelID] ?? []
    }

    private func handleGatewayTyping(_ event: DiscordTypingEvent) {
        guard isApplicationActive else { return }
        guard event.userID != user?.id else { return }

        let name = event.displayName ?? knownTypingName(
            userID: event.userID,
            channelID: event.channelID
        )

        var users = typingByChannel[event.channelID] ?? []
        users.removeAll { $0.userID == event.userID }
        users.append(
            DiscordTypingUser(userID: event.userID, displayName: name)
        )
        typingByChannel[event.channelID] = users
        scheduleTypingExpiry(channelID: event.channelID, userID: event.userID)
    }

    private func knownTypingName(userID: String, channelID: String) -> String {
        if let author = messagesByChannel[channelID]?
            .last(where: { $0.author.id == userID })?.author {
            return author.displayName
        }

        if let dm = dmConversations.first(where: { $0.id == channelID }),
           dm.kind == .directMessage {
            return dm.title
        }

        return "Someone"
    }

    private func scheduleTypingExpiry(channelID: String, userID: String) {
        let key = "\(channelID):\(userID)"
        typingExpiryTasks[key]?.cancel()
        typingExpiryTasks[key] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10 * 1_000_000_000)

            guard !Task.isCancelled, let self else { return }
            self.clearTyping(channelID: channelID, userID: userID)
        }
    }

    private func clearTyping(channelID: String, userID: String) {
        let key = "\(channelID):\(userID)"
        typingExpiryTasks[key]?.cancel()
        typingExpiryTasks[key] = nil

        guard var users = typingByChannel[channelID] else { return }
        users.removeAll { $0.userID == userID }

        if users.isEmpty {
            typingByChannel[channelID] = nil
        } else {
            typingByChannel[channelID] = users
        }
    }

    private func clearAllTyping() {
        for task in typingExpiryTasks.values {
            task.cancel()
        }
        typingExpiryTasks = [:]

        if !typingByChannel.isEmpty {
            typingByChannel = [:]
        }
    }

    func voiceMembers(for channelID: String) -> [DiscordVoiceMember] {
        voiceStates.values
            .filter { $0.channelID == channelID }
            .map(\.member)
            .sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                    == .orderedAscending
            }
    }

    /// Keeps the list of who is connected to each voice channel up to date
    /// from the Gateway's voice state events.
    private func handleGatewayVoiceState(_ data: [String: Any]) {
        guard let guildID = data["guild_id"] as? String,
              let userID = data["user_id"] as? String,
              !guildID.isEmpty,
              !userID.isEmpty else {
            return
        }

        let key = "\(guildID):\(userID)"
        let existing = voiceStates[key]

        guard let channelID = data["channel_id"] as? String, !channelID.isEmpty else {
            if existing != nil {
                voiceStates.removeValue(forKey: key)
            }
            return
        }

        var name: String?
        var avatarURL: URL?
        if let member = data["member"] as? [String: Any] {
            if let userValue = member["user"],
               let memberUser = Self.decodeDiscordUser(userValue) {
                name = memberUser.displayName
                avatarURL = memberUser.avatarURL
            }
            if let nick = member["nick"] as? String, !nick.isEmpty {
                name = nick
            }
        }

        let fallback: DiscordVoiceMember? = {
            if let existing { return existing.member }
            if let user, user.id == userID {
                return DiscordVoiceMember(
                    userID: user.id,
                    displayName: user.displayName,
                    avatarURL: user.avatarURL
                )
            }
            return nil
        }()

        let state = DiscordVoiceState(
            guildID: guildID,
            channelID: channelID,
            member: DiscordVoiceMember(
                userID: userID,
                displayName: name ?? fallback?.displayName ?? "Someone",
                avatarURL: avatarURL ?? fallback?.avatarURL
            )
        )

        if existing != state {
            voiceStates[key] = state
        }
    }

    private func seedVoiceStates(fromReady ready: [String: Any]) {
        if let guilds = ready["guilds"] as? [[String: Any]] {
            for guild in guilds {
                seedVoiceStates(fromGuild: guild)
            }
        }
    }

    private func seedVoiceStates(fromGuild guild: [String: Any]) {
        guard let guildID = guild["id"] as? String,
              let states = guild["voice_states"] as? [[String: Any]] else {
            return
        }

        for raw in states {
            var data = raw
            if data["guild_id"] == nil {
                data["guild_id"] = guildID
            }
            handleGatewayVoiceState(data)
        }
    }

    private static func decodeDiscordUser(_ value: Any) -> DiscordUser? {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else {
            return nil
        }
        return try? JSONDecoder().decode(DiscordUser.self, from: data)
    }

    private func activeConversationForNotifications(
        _ channelID: String
    ) -> DiscordConversation? {
        if let active = activeConversation, active.id == channelID {
            return active
        }
        if let dm = dmConversations.first(where: { $0.id == channelID }) {
            return dm
        }
        return guildConversations.first(where: { $0.id == channelID })
    }

    private func moveDMToTop(_ channelID: String) {
        guard let index = dmConversations.firstIndex(where: { $0.id == channelID }),
              index != 0 else {
            return
        }

        let conversation = dmConversations.remove(at: index)
        dmConversations.insert(conversation, at: 0)
    }

    func messages(for channelID: String) -> [DiscordMessage] {
        messagesByChannel[channelID] ?? []
    }

    func pinnedMessages(for channelID: String) async throws -> [DiscordMessage] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        return try await client.pinnedMessages(channelID: channelID)
    }

    func pinMessage(
        _ message: DiscordMessage,
        in conversation: DiscordConversation
    ) async -> Bool {
        guard let client else { return false }

        let channelID = conversation.id

        do {
            try await client.pinMessage(
                channelID: channelID,
                messageID: message.id
            )
            setMessagePinned(true, messageID: message.id, channelID: channelID)
            pinnedRevision += 1
            messageErrors[channelID] = nil
            return true
        } catch {
            messageErrors[channelID] = error.localizedDescription
            return false
        }
    }

    func unpinMessage(
        _ message: DiscordMessage,
        in conversation: DiscordConversation
    ) async -> Bool {
        guard let client else { return false }

        let channelID = conversation.id

        do {
            try await client.unpinMessage(
                channelID: channelID,
                messageID: message.id
            )
            setMessagePinned(false, messageID: message.id, channelID: channelID)
            pinnedRevision += 1
            messageErrors[channelID] = nil
            return true
        } catch {
            messageErrors[channelID] = error.localizedDescription
            return false
        }
    }

    private func setMessagePinned(
        _ pinned: Bool,
        messageID: String,
        channelID: String
    ) {
        if var current = messagesByChannel[channelID],
           let index = current.firstIndex(where: { $0.id == messageID }) {
            current[index].pinned = pinned
            messagesByChannel[channelID] = current
        }

        if var preview = dmPreviews[channelID], preview.id == messageID {
            preview.pinned = pinned
            dmPreviews[channelID] = preview
        }
    }

    func showMessage(
        _ message: DiscordMessage,
        in conversation: DiscordConversation
    ) {
        let channelID = conversation.id
        var current = messagesByChannel[channelID] ?? []

        if let index = current.firstIndex(where: { $0.id == message.id }) {
            current[index] = message
        } else {
            current.append(message)
            current.sort { lhs, rhs in
                let lhsKey = DiscordSnowflake.sortKey(lhs.id)
                let rhsKey = DiscordSnowflake.sortKey(rhs.id)
                if lhsKey != rhsKey {
                    return lhsKey < rhsKey
                }
                return lhs.timestamp < rhs.timestamp
            }
        }

        messagesByChannel[channelID] = current
        messagesLoadedAt[channelID] = Date()
    }

    /// Searches the selected server's messages through Discord and resolves
    /// each hit's channel name for display. Optional channel and author
    /// filters narrow the search.
    func searchGuildMessages(
        guildID: String,
        query: String,
        channelID: String? = nil,
        authorID: String? = nil
    ) async throws -> [DiscordGuildSearchResult] {
        guard let client else {
            throw DiscordSessionError.notConnected
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedChannel = channelID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAuthor = authorID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasChannel = trimmedChannel?.isEmpty == false
        let hasAuthor = trimmedAuthor?.isEmpty == false
        guard !trimmed.isEmpty || hasChannel || hasAuthor else { return [] }

        let generation = connectGeneration
        let found = try await client.searchGuildMessages(
            guildID: guildID,
            content: trimmed,
            channelID: hasChannel ? trimmedChannel : nil,
            authorID: hasAuthor ? trimmedAuthor : nil
        )
        guard generation == connectGeneration, self.client != nil else {
            throw DiscordSessionError.notConnected
        }
        guard !found.isEmpty else { return [] }

        var channelNames: [String: String] = [:]
        if selectedGuildID == guildID {
            for section in guildSections {
                for entry in section.channels {
                    channelNames[entry.conversation.id] = entry.conversation.title
                }
            }
        }

        if found.contains(where: { channelNames[$0.channelId] == nil }),
           let channels = try? await client.guildChannels(guildID: guildID) {
            for channel in channels {
                if let name = channel.name, !name.isEmpty {
                    channelNames[channel.id] = name
                }
            }
        }

        return found.map { message in
            DiscordGuildSearchResult(
                message: message,
                channelID: message.channelId,
                channelName: channelNames[message.channelId] ?? "channel"
            )
        }
    }

    /// Resolves the channel a Discord message link points at so the chat can
    /// open it. Returns nil when Uno cannot open that server or channel.
    func conversationForDiscordLink(
        guildID: String,
        channelID: String
    ) async -> DiscordConversation? {
        if guildID == "@me" {
            return await resolveDMConversation(channelID: channelID)
        }

        guard let client,
              guilds.contains(where: { $0.id == guildID }) else {
            return nil
        }

        if let cached = loadedGuildSectionsCache[guildID],
           let entry = cached
               .flatMap(\.channels)
               .first(where: { $0.conversation.id == channelID }) {
            if selectedGuildID != guildID {
                selectGuild(guildID)
            }
            return entry.conversation
        }

        if selectedGuildID == guildID, guildSections.isEmpty {
            await loadGuildChannels(id: guildID)
            if let entry = guildSections
                .flatMap(\.channels)
                .first(where: { $0.conversation.id == channelID }) {
                return entry.conversation
            }
        }

        let generation = connectGeneration
        guard let channel = try? await client.channel(channelID: channelID) else {
            return nil
        }
        guard generation == connectGeneration, self.client != nil else {
            return nil
        }
        if let channelGuildID = channel.guildId, channelGuildID != guildID {
            return nil
        }
        guard channel.type != 4 else { return nil }

        let conversation: DiscordConversation
        if channel.type == 10 || channel.type == 11 || channel.type == 12 {
            conversation = DiscordConversation(
                thread: channel,
                fallbackGuildID: guildID
            )
        } else {
            conversation = DiscordConversation(channel: channel)
        }

        if selectedGuildID != guildID {
            selectGuild(guildID)
            await loadGuildChannels(id: guildID)
        }

        return conversation
    }

    private func resolveDMConversation(
        channelID: String
    ) async -> DiscordConversation? {
        if let existing = dmConversations.first(where: { $0.id == channelID }) {
            return existing
        }

        guard let client else { return nil }
        let generation = connectGeneration
        guard let channels = try? await client.dmChannels() else { return nil }
        guard generation == connectGeneration, self.client != nil else {
            return nil
        }
        guard let channel = channels.first(where: { $0.id == channelID }),
              let conversation = DiscordConversation(dm: channel) else {
            return nil
        }

        if !dmConversations.contains(where: { $0.id == conversation.id }) {
            dmConversations.insert(conversation, at: 0)
        }
        return conversation
    }

    /// Resolves the conversation for a server search result, loading the
    /// guild's channels when needed.
    func conversationForSearchResult(
        _ result: DiscordGuildSearchResult,
        guildID: String
    ) async -> DiscordConversation? {
        if selectedGuildID == guildID,
           let existing = guildConversations.first(where: { $0.id == result.channelID }) {
            return existing
        }

        if selectedGuildID != guildID {
            selectGuild(guildID)
        }
        await loadGuildChannels(id: guildID)
        if let existing = guildConversations.first(where: { $0.id == result.channelID }) {
            return existing
        }

        guard let client else { return nil }

        if let channels = try? await client.guildChannels(guildID: guildID),
           let channel = channels.first(where: { $0.id == result.channelID }) {
            return DiscordConversation(channel: channel)
        }

        return DiscordConversation(
            id: result.channelID,
            title: result.channelName,
            guildID: guildID
        )
    }

    /// Resolves the conversation a saved message belongs to so it can be
    /// opened again and jumped to.
    func conversationForSavedMessage(
        _ saved: DiscordSavedMessage
    ) async -> DiscordConversation {
        let kind = DiscordConversation.Kind(notificationValue: saved.kind)

        if kind == .textChannel {
            if let guildID = saved.guildID {
                if selectedGuildID == guildID,
                   let existing = guildConversations.first(where: {
                       $0.id == saved.channelID
                   }) {
                    return existing
                }

                if selectedGuildID != guildID {
                    selectGuild(guildID)
                }
                await loadGuildChannels(id: guildID)
                if let existing = guildConversations.first(where: {
                    $0.id == saved.channelID
                }) {
                    return existing
                }

                if let client,
                   let channels = try? await client.guildChannels(guildID: guildID),
                   let channel = channels.first(where: { $0.id == saved.channelID }) {
                    return DiscordConversation(channel: channel)
                }

                return DiscordConversation(
                    id: saved.channelID,
                    title: saved.channelName,
                    guildID: guildID
                )
            }

            return DiscordConversation(
                id: saved.channelID,
                title: saved.channelName,
                guildID: nil
            )
        }

        if let existing = dmConversations.first(where: { $0.id == saved.channelID }) {
            return existing
        }

        if let client,
           let channels = try? await client.dmChannels(),
           let channel = channels.first(where: { $0.id == saved.channelID }),
           let conversation = DiscordConversation(dm: channel) {
            return conversation
        }

        return DiscordConversation(
            id: saved.channelID,
            title: saved.channelName,
            kind: kind,
            guildID: saved.guildID
        )
    }

    /// Asks the chat screen to scroll to a message and briefly highlight it
    /// the next time that conversation opens.
    func requestMessageJump(channelID: String, messageID: String) {
        pendingMessageJump = DiscordMessageJumpRequest(
            channelID: channelID,
            messageID: messageID
        )
    }

    func takePendingMessageJump(for channelID: String) -> DiscordMessageJumpRequest? {
        guard let request = pendingMessageJump, request.channelID == channelID else {
            return nil
        }
        pendingMessageJump = nil
        return request
    }

    /// Fetches a single message by ID and adds it to the loaded history so the
    /// chat can scroll to it even when it is older than the loaded page.
    func loadMessage(
        id: String,
        in conversation: DiscordConversation
    ) async -> Bool {
        let channelID = conversation.id
        if messagesByChannel[channelID]?.contains(where: { $0.id == id }) == true {
            return true
        }

        guard let client else { return false }

        let generation = connectGeneration
        do {
            let message = try await client.message(channelID: channelID, messageID: id)
            guard self.client != nil, generation == connectGeneration else { return false }
            showMessage(message, in: conversation)
            return true
        } catch {
            return false
        }
    }

    /// Marks a chat as read: acknowledges its newest message with Discord and
    /// clears its unread badge, showing a short error when that fails.
    func markConversationAsRead(_ conversation: DiscordConversation) {
        clearManualUnread(for: conversation.id)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let succeeded = await self.acknowledgeChannelRead(
                channelID: conversation.id,
                knownMessageID: conversation.lastMessageID
            )
            if !succeeded {
                self.flashReadActionError("Couldn’t mark that chat as read.")
            }
        }
    }

    /// Marks a server as read: acknowledges the newest message of each unread
    /// channel with Discord and clears its unread badges.
    func markGuildAsRead(_ guildID: String) {
        clearManualUnread(inGuildID: guildID)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let succeeded = await self.acknowledgeGuildRead(guildID)
            if !succeeded {
                self.flashReadActionError("Couldn’t mark that server as read.")
            }
        }
    }

    private func acknowledgeChannelRead(
        channelID: String,
        knownMessageID: String?
    ) async -> Bool {
        guard let client else { return false }

        var messageID = newestKnownMessageID(for: channelID, fallback: knownMessageID)
        if messageID == nil {
            messageID = (try? await client.lastMessage(channelID: channelID))?.id
        }

        guard let messageID, !messageID.isEmpty else {
            DiscordUnreadStore.shared.markSeen(channelID: channelID, lastMessageID: nil)
            refreshUnreadSnapshot()
            return true
        }

        do {
            try await client.acknowledgeMessage(channelID: channelID, messageID: messageID)
        } catch {
            return false
        }

        DiscordUnreadStore.shared.markSeen(channelID: channelID, lastMessageID: messageID)
        refreshUnreadSnapshot()
        return true
    }

    private func acknowledgeGuildRead(_ guildID: String) async -> Bool {
        guard let client else { return false }

        var targets: [(channelID: String, lastMessageID: String?)] = []
        if selectedGuildID == guildID, !guildSections.isEmpty {
            for section in guildSections {
                for entry in section.channels where entry.isText {
                    targets.append((entry.conversation.id, entry.conversation.lastMessageID))
                }
            }
        } else {
            let channels = (try? await client.guildChannels(guildID: guildID)) ?? []
            for channel in channels where channel.isTextBased {
                targets.append((channel.id, channel.lastMessageId))
            }
        }

        guard !targets.isEmpty else { return true }

        let snapshot = unreadSnapshot
        var allSucceeded = true
        var changed = false

        for target in targets {
            let unread = snapshot.counts[target.channelID] ?? 0
            let baseline = DiscordUnreadStore.shared.baseline(for: target.channelID)
            let messageID = newestKnownMessageID(
                for: target.channelID,
                fallback: target.lastMessageID
            )

            let isAhead: Bool = {
                guard let messageID, let baseline else { return false }
                return DiscordSnowflake.isNewer(messageID, than: baseline)
            }()

            guard unread > 0
                || isAhead
                || DiscordUnreadStore.shared.hasUnreadMention(channelID: target.channelID) else {
                continue
            }

            guard let messageID else {
                DiscordUnreadStore.shared.markSeen(
                    channelID: target.channelID,
                    lastMessageID: nil
                )
                changed = true
                continue
            }

            do {
                try await client.acknowledgeMessage(
                    channelID: target.channelID,
                    messageID: messageID
                )
                DiscordUnreadStore.shared.markSeen(
                    channelID: target.channelID,
                    lastMessageID: messageID
                )
                changed = true
            } catch {
                allSucceeded = false
            }
        }

        if changed {
            refreshUnreadSnapshot()
        }

        return allSucceeded
    }

    private func newestKnownMessageID(for channelID: String, fallback: String?) -> String? {
        if let loaded = messagesByChannel[channelID]?.last?.id, !loaded.isEmpty {
            return loaded
        }
        if let baseline = DiscordUnreadStore.shared.baseline(for: channelID), !baseline.isEmpty {
            return baseline
        }
        if let fallback, !fallback.isEmpty {
            return fallback
        }
        return nil
    }

    private func flashReadActionError(_ text: String) {
        let token = UUID()
        readActionErrorToken = token
        readActionError = text

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, self.readActionErrorToken == token else { return }
            self.readActionError = nil
        }
    }

    private func flashGuildActionError(_ text: String) {
        let token = UUID()
        guildActionErrorToken = token
        guildActionError = text

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, self.guildActionErrorToken == token else { return }
            self.guildActionError = nil
        }
    }

    /// Shows a short confirmation banner in the home view.
    func showConfirmation(_ text: String) {
        let token = UUID()
        actionConfirmationToken = token
        actionConfirmation = text

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, self.actionConfirmationToken == token else { return }
            self.actionConfirmation = nil
        }
    }

    func isLoadingMessages(for channelID: String) -> Bool {
        loadingMessageIDs.contains(channelID)
    }

    func messageError(for channelID: String) -> String? {
        messageErrors[channelID]
    }
}

@MainActor
enum DiscordWakeBridge {
    static func wakeForBackgroundRefresh() async {
        await DiscordSession.shared.wakeForBackgroundRefresh()
    }

    static func wakeFromShortcut() async {
        await DiscordSession.shared.wakeForBackgroundRefresh()
        // Keep the process alive briefly so the Gateway can connect and send
        // the Roblox activity before the intent finishes.
        try? await Task.sleep(nanoseconds: 3_000_000_000)
    }
}
