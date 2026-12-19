import Combine
import Foundation
import UIKit

@MainActor
final class DiscordSession: ObservableObject {
    @Published private(set) var user: DiscordUser?
    @Published private(set) var guilds: [DiscordGuild] = []
    @Published private(set) var dmConversations: [DiscordConversation] = []
    @Published private(set) var guildConversations: [DiscordConversation] = []
    @Published private(set) var selectedGuildID: String?
    @Published private(set) var messagesByChannel: [String: [DiscordMessage]] = [:]
    @Published private(set) var loadingMessageIDs: Set<String> = []
    @Published private(set) var messageErrors: [String: String] = [:]
    @Published private(set) var isLoadingChannels = false
    @Published private(set) var isRestoring = true
    @Published var errorMessage: String?
    @Published var channelError: String?

    private var client: DiscordAPIClient?
    private var liveGateway: DiscordGatewayClient?
    private var activeChannelID: String?
    private var graceTask: Task<Void, Never>?
    private var graceBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var hasRestored = false

    var visibleConversations: [DiscordConversation] {
        selectedGuildID == nil ? dmConversations : guildConversations
    }

    var selectedGuildName: String? {
        guard let selectedGuildID else { return nil }
        return guilds.first(where: { $0.id == selectedGuildID })?.name
    }

    func restoreIfNeeded() async {
        guard !hasRestored else { return }
        hasRestored = true

        defer { isRestoring = false }

        guard let token = ApiKeyManager.shared.get(key: DiscordConfig.userTokenKey), !token.isEmpty else {
            return
        }

        _ = await connect(token: token)
    }

    func connect(token: String) async -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Paste a Discord user token."
            return false
        }

        stopLiveGateway()
        liveGateway = nil
        cancelOfflineGracePeriod()

        let client = DiscordAPIClient(token: trimmed)

        do {
            let user = try await client.currentUser()
            let guilds = try await client.guilds()
            let dmChannels = try await client.dmChannels()

            self.client = client
            self.user = user
            self.guilds = guilds
            self.dmConversations = dmChannels.compactMap { DiscordConversation(dm: $0) }
            self.selectedGuildID = nil
            self.guildConversations = []
            self.messagesByChannel = [:]
            self.loadingMessageIDs = []
            self.messageErrors = [:]
            self.channelError = nil
            self.errorMessage = nil

            let unreadStore = DiscordUnreadStore.shared
            unreadStore.activate(userID: user.id)
            for dmChannel in dmChannels {
                guard let conversation = DiscordConversation(dm: dmChannel),
                      let lastMessageID = dmChannel.lastMessageId else {
                    continue
                }
                unreadStore.seedBaselineIfMissing(lastMessageID, for: conversation.id)
            }

            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func selectGuild(_ id: String?) {
        guard id != selectedGuildID else { return }
        selectedGuildID = id
        guildConversations = []
        channelError = nil
    }

    func loadGuildChannels(id: String) async {
        guard let client else { return }

        isLoadingChannels = true
        channelError = nil
        defer { isLoadingChannels = false }

        do {
            let channels = try await client.guildChannels(guildID: id)
            guard selectedGuildID == id else { return }

            let textChannels = channels
                .filter { $0.type == 0 }
                .sorted { ($0.position ?? 0) < ($1.position ?? 0) }

            let unreadStore = DiscordUnreadStore.shared
            for channel in textChannels {
                if let lastMessageID = channel.lastMessageId {
                    unreadStore.seedBaselineIfMissing(lastMessageID, for: channel.id)
                }
            }

            guildConversations = textChannels.map(DiscordConversation.init(channel:))
        } catch is CancellationError {
            return
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            guard selectedGuildID == id else { return }
            channelError = error.localizedDescription
        }
    }

    func loadMessages(for conversation: DiscordConversation) async {
        guard let client else { return }

        let channelID = conversation.id
        guard !loadingMessageIDs.contains(channelID) else { return }

        loadingMessageIDs = loadingMessageIDs.union([channelID])
        messageErrors[channelID] = nil
        defer { loadingMessageIDs = loadingMessageIDs.subtracting([channelID]) }

        do {
            let messages = try await client.messages(channelID: channelID, limit: 50)
            messagesByChannel[channelID] = Array(messages.reversed())

            if let latestMessageID = messages.first?.id ?? conversation.lastMessageID {
                DiscordUnreadStore.shared.markSeen(
                    channelID: channelID,
                    lastMessageID: latestMessageID
                )
            }
        } catch is CancellationError {
            return
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            messageErrors[channelID] = error.localizedDescription
        }
    }

    func sendMessage(
        _ content: String,
        in conversation: DiscordConversation,
        replyingTo replyTarget: DiscordMessage? = nil,
        attachment: DiscordPendingAttachment? = nil
    ) async -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || attachment != nil), let client else { return false }

        let channelID = conversation.id

        do {
            let message = try await client.sendMessage(
                channelID: channelID,
                content: trimmed,
                replyToMessageID: replyTarget?.id,
                attachment: attachment
            )
            var current = messagesByChannel[channelID] ?? []
            current.append(message)
            messagesByChannel[channelID] = current
            messageErrors[channelID] = nil
            DiscordUnreadStore.shared.markSeen(
                channelID: channelID,
                lastMessageID: message.id
            )
            return true
        } catch {
            messageErrors[channelID] = error.localizedDescription
            return false
        }
    }

    func toggleReaction(
        _ emoji: String,
        on message: DiscordMessage,
        in conversation: DiscordConversation
    ) async -> Bool {
        guard !emoji.isEmpty, let client else { return false }

        let channelID = conversation.id
        guard var currentMessages = messagesByChannel[channelID],
              let index = currentMessages.firstIndex(where: { $0.id == message.id }) else {
            return false
        }

        let originalReactions = currentMessages[index].reactions
        let isRemoving = originalReactions?.first(where: {
            $0.emoji.apiValue == emoji
        })?.me == true

        var updatedReactions = originalReactions ?? []

        if let reactionIndex = updatedReactions.firstIndex(where: {
            $0.emoji.apiValue == emoji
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
                    emoji: DiscordEmoji(id: nil, name: emoji)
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
                    emoji: emoji
                )
            } else {
                try await client.addReaction(
                    channelID: channelID,
                    messageID: message.id,
                    emoji: emoji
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
                dmConversations = dmChannels.compactMap { DiscordConversation(dm: $0) }
                for dmChannel in dmChannels {
                    guard let conversation = DiscordConversation(dm: dmChannel),
                          let lastMessageID = dmChannel.lastMessageId else {
                        continue
                    }
                    DiscordUnreadStore.shared.seedBaselineIfMissing(
                        lastMessageID,
                        for: conversation.id
                    )
                }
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

    func startLiveGatewayIfNeeded() {
        guard let client else { return }

        if let liveGateway {
            liveGateway.start()
            return
        }

        let gateway = DiscordGatewayClient(token: client.authToken)
        gateway.onMessageCreate = { [weak self] message in
            self?.handleGatewayMessage(message)
        }
        liveGateway = gateway
        gateway.start()
    }

    func stopLiveGateway() {
        liveGateway?.disconnect()
    }

    func beginOfflineGracePeriod() {
        guard user != nil, liveGateway != nil else { return }

        graceTask?.cancel()
        DiscordGraceAudio.shared.start()

        if graceBackgroundTaskID == .invalid {
            graceBackgroundTaskID = UIApplication.shared.beginBackgroundTask { [weak self] in
                self?.endGraceBackgroundTask()
            }
        }

        graceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5 * 60 * 1_000_000_000)

            guard !Task.isCancelled, let self else { return }
            self.finishOfflineGrace()
        }
    }

    func cancelOfflineGracePeriod() {
        graceTask?.cancel()
        graceTask = nil
        DiscordGraceAudio.shared.stop()
        endGraceBackgroundTask()
    }

    private func finishOfflineGrace() {
        graceTask = nil
        DiscordGraceAudio.shared.stop()
        endGraceBackgroundTask()

        liveGateway?.disconnect()
        liveGateway = nil
    }

    private func endGraceBackgroundTask() {
        guard graceBackgroundTaskID != .invalid else { return }

        UIApplication.shared.endBackgroundTask(graceBackgroundTaskID)
        graceBackgroundTaskID = .invalid
    }

    func setActiveChannel(_ channelID: String) {
        activeChannelID = channelID
    }

    func clearActiveChannel(_ channelID: String) {
        if activeChannelID == channelID {
            activeChannelID = nil
        }
    }

    private func handleGatewayMessage(_ message: DiscordMessage) {
        let channelID = message.channelId
        let isActiveChannel = activeChannelID == channelID
        let isOwnMessage = message.author.id == user?.id

        if var existing = messagesByChannel[channelID] {
            if !existing.contains(where: { $0.id == message.id }) {
                existing.append(message)
                messagesByChannel[channelID] = existing
            }
        } else if isActiveChannel {
            messagesByChannel[channelID] = [message]
        }

        if isActiveChannel {
            DiscordUnreadStore.shared.markSeen(
                channelID: channelID,
                lastMessageID: message.id
            )
        } else if isOwnMessage {
            DiscordUnreadStore.shared.setBaseline(message.id, for: channelID)
        } else {
            DiscordUnreadStore.shared.setBaseline(message.id, for: channelID)
            DiscordUnreadStore.shared.addUnread(count: 1, channelID: channelID)
            DiscordUnreadStore.shared.updateBadge()
        }
    }

    func messages(for channelID: String) -> [DiscordMessage] {
        messagesByChannel[channelID] ?? []
    }

    func isLoadingMessages(for channelID: String) -> Bool {
        loadingMessageIDs.contains(channelID)
    }

    func messageError(for channelID: String) -> String? {
        messageErrors[channelID]
    }
}
