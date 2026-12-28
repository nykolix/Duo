import Foundation

enum DiscordUnreadChecker {
    static func run() async -> Bool {
        guard let token = ApiKeyManager.shared.get(key: DiscordConfig.userTokenKey),
              !token.isEmpty else {
            return true
        }

        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25

        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let client = DiscordAPIClient(token: token, session: session)
        let store = DiscordUnreadStore.shared

        let identity: DiscordMentionIdentity
        if let storedUserID = store.currentUserID,
           !storedUserID.isEmpty,
           let username = store.currentUsername,
           let displayName = store.currentDisplayName {
            identity = DiscordMentionIdentity(
                userID: storedUserID,
                username: username,
                displayName: displayName
            )
        } else {
            do {
                let user = try await client.currentUser()
                store.activate(
                    userID: user.id,
                    username: user.username,
                    displayName: user.displayName
                )
                identity = DiscordMentionIdentity(
                    userID: user.id,
                    username: user.username,
                    displayName: user.displayName
                )
            } catch {
                return false
            }
        }

        var allChecksSucceeded = true

        do {
            try await checkFriendRequests(client: client)
        } catch {
            allChecksSucceeded = false
        }

        do {
            let dmChannels = try await client.dmChannels()
            await checkDirectMessages(
                dmChannels,
                client: client,
                identity: identity
            )
        } catch {
            allChecksSucceeded = false
        }

        do {
            let guilds = try await client.guilds()
            await checkGuilds(
                guilds,
                client: client,
                identity: identity
            )
        } catch {
            allChecksSucceeded = false
        }

        store.updateBadge()
        return allChecksSucceeded && !Task.isCancelled
    }

    private static func checkFriendRequests(client: DiscordAPIClient) async throws {
        let relationships = try await client.relationships()
        guard !Task.isCancelled else { return }

        var seen = Set<String>()
        let incoming = relationships
            .filter { $0.type == 3 }
            .compactMap(\.user)
            .filter { user in
                !user.id.isEmpty && seen.insert(user.id).inserted
            }

        let store = DiscordUnreadStore.shared
        let currentIDs = Set(incoming.map(\.id))
        let previousIDs = store.friendRequestNotificationBaseline()
        store.setFriendRequestNotificationBaseline(currentIDs)
        store.setIncomingFriendRequestIDs(currentIDs)

        // The first refresh records what is already pending without notifying.
        guard let previousIDs else { return }
        guard DiscordFriendRequestNotification.areNotificationsEnabled else { return }

        let newRequests = incoming.filter { !previousIDs.contains($0.id) }
        await DiscordBackgroundNotifications.scheduleFriendRequests(newRequests)
    }

    private static func checkDirectMessages(
        _ dmChannels: [DiscordDMChannel],
        client: DiscordAPIClient,
        identity: DiscordMentionIdentity
    ) async {
        for dm in dmChannels {
            guard !Task.isCancelled else { return }
            guard let conversation = DiscordConversation(dm: dm) else { continue }

            await checkChannel(
                channelID: dm.id,
                lastMessageID: dm.lastMessageId,
                conversation: conversation,
                guildID: nil,
                guildName: nil,
                client: client,
                identity: identity
            )
        }
    }

    private static func checkGuilds(
        _ guilds: [DiscordGuild],
        client: DiscordAPIClient,
        identity: DiscordMentionIdentity
    ) async {
        for start in stride(from: 0, to: guilds.count, by: 4) {
            guard !Task.isCancelled else { return }

            let end = min(start + 4, guilds.count)
            let batch = Array(guilds[start..<end])

            await withTaskGroup(of: Void.self) { group in
                for guild in batch {
                    group.addTask {
                        guard !Task.isCancelled else { return }

                        do {
                            let channels = try await client.guildChannels(guildID: guild.id)

                            for channel in channels where channel.type == 0 {
                                guard !Task.isCancelled else { return }

                                await checkChannel(
                                    channelID: channel.id,
                                    lastMessageID: channel.lastMessageId,
                                    conversation: DiscordConversation(channel: channel),
                                    guildID: guild.id,
                                    guildName: guild.name,
                                    client: client,
                                    identity: identity
                                )
                            }
                        } catch {
                            // Best-effort refresh: try the guild again on the next run.
                        }
                    }
                }

                await group.waitForAll()
            }
        }
    }

    private static func checkChannel(
        channelID: String,
        lastMessageID: String?,
        conversation: DiscordConversation,
        guildID: String?,
        guildName: String?,
        client: DiscordAPIClient,
        identity: DiscordMentionIdentity
    ) async {
        let store = DiscordUnreadStore.shared
        store.setGuildID(guildID, for: channelID)

        guard let lastMessageID, !lastMessageID.isEmpty else { return }

        guard let baseline = store.baseline(for: channelID) else {
            store.seedBaselineIfMissing(lastMessageID, for: channelID)
            return
        }

        guard DiscordSnowflake.isNewer(lastMessageID, than: baseline) else { return }
        guard !Task.isCancelled else { return }

        do {
            let messages = try await client.messages(channelID: channelID, limit: 50)
            guard !Task.isCancelled else { return }

            let newMessages = messages
                .reversed()
                .filter { message in
                    message.author.id != identity.userID &&
                    DiscordSnowflake.isNewer(message.id, than: baseline)
                }

            store.setBaseline(lastMessageID, for: channelID)

            guard !newMessages.isEmpty else { return }

            store.addUnread(count: newMessages.count, channelID: channelID)

            let isMention = newMessages.contains(where: {
                DiscordMentionDetector.mentions($0, identity: identity)
            })
            if isMention {
                store.addUnreadMention(channelID: channelID)
            }

            if !store.isMuted(channelID: channelID) {
                await DiscordBackgroundNotifications.schedule(
                    messages: newMessages,
                    conversation: conversation,
                    guildName: guildName,
                    isMention: isMention
                )
            }
        } catch {
            // Leave the baseline unchanged so the next refresh tries this channel again.
        }
    }
}
