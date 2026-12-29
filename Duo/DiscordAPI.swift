import Foundation

enum DiscordAPIError: LocalizedError {
    case invalidURL
    case invalidResponse
    case http(Int, String?)
    case network(Error)
    case decoding(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Couldn’t build a Discord request."
        case .invalidResponse:
            return "Discord sent an unexpected response."
        case .http(let status, let message):
            switch status {
            case 401:
                return "Discord rejected that token. Make sure it’s a user token, not a bot token."
            case 403:
                return message ?? "Discord denied access to that content."
            case 404:
                return message ?? "That Discord item doesn’t exist anymore."
            case 429:
                return "Discord is rate limiting requests. Try again in a moment."
            default:
                return message ?? "Discord returned an error (\(status))."
            }
        case .network(let error):
            if let urlError = error as? URLError {
                switch urlError.code {
                case .notConnectedToInternet:
                    return "You’re offline. Check your connection and try again."
                case .timedOut:
                    return "Discord took too long to respond."
                case .cannotFindHost, .cannotConnectToHost:
                    return "Couldn’t reach Discord."
                default:
                    break
                }
            }
            return "Couldn’t reach Discord. \(error.localizedDescription)"
        case .decoding:
            return "Discord returned data Uno couldn’t read."
        }
    }
}

private struct DiscordErrorPayload: Decodable {
    let message: String
    let retryAfter: Double?

    private enum CodingKeys: String, CodingKey {
        case message
        case retryAfter = "retry_after"
    }
}

final class DiscordAPIClient: @unchecked Sendable {
    private var token: String
    private let tokenLock = NSLock()
    private let session: URLSession

    var authToken: String {
        tokenLock.lock()
        defer { tokenLock.unlock() }
        return token
    }

    func updateToken(_ newToken: String) {
        tokenLock.lock()
        token = newToken
        tokenLock.unlock()
    }

    init(token: String, session: URLSession = .shared) {
        self.token = token
        self.session = session
    }

    func currentUser() async throws -> DiscordUser {
        try await request("users/@me")
    }

    func updateAvatar(imageDataURI: String) async throws -> DiscordUser {
        try await request(
            "users/@me",
            method: "PATCH",
            body: ["avatar": imageDataURI]
        )
    }

    /// Loads a user's profile, including their bio and the servers you share.
    func userProfile(userID: String) async throws -> DiscordUserProfile {
        let escaped = try encodePathComponent(userID)
        let data = try await perform(
            "users/\(escaped)/profile",
            query: [
                URLQueryItem(name: "with_mutual_guilds", value: "true"),
                URLQueryItem(name: "with_mutual_friends", value: "true")
            ]
        )

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DiscordAPIError.invalidResponse
        }

        let trimmedBio = (root["bio"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawGuilds = root["mutual_guilds"] as? [Any] ?? []
        let guilds = rawGuilds.compactMap { entry -> DiscordMutualGuild? in
            if let id = entry as? String, !id.isEmpty {
                return DiscordMutualGuild(id: id, nick: nil)
            }
            guard let raw = entry as? [String: Any],
                  let id = raw["id"] as? String,
                  !id.isEmpty else {
                return nil
            }
            let nick = raw["nick"] as? String
            return DiscordMutualGuild(
                id: id,
                nick: (nick?.isEmpty == false) ? nick : nil
            )
        }

        let userObject = root["user"] as? [String: Any]
        let rawBanner = (root["banner"] as? String) ?? (userObject?["banner"] as? String)
        let banner = (rawBanner?.isEmpty == false) ? rawBanner : nil
        let rawAccent = (root["accent_color"] as? NSNumber)
            ?? (userObject?["accent_color"] as? NSNumber)
        let accent = rawAccent?.intValue

        let mutualFriends: [DiscordUser]?
        if let rawFriends = root["mutual_friends"] as? [Any] {
            let decoder = JSONDecoder()
            mutualFriends = rawFriends.compactMap { entry -> DiscordUser? in
                guard JSONSerialization.isValidJSONObject(entry),
                      let friendData = try? JSONSerialization.data(withJSONObject: entry) else {
                    return nil
                }
                return try? decoder.decode(DiscordUser.self, from: friendData)
            }
        } else {
            mutualFriends = nil
        }

        return DiscordUserProfile(
            bio: (trimmedBio?.isEmpty == false) ? trimmedBio : nil,
            mutualGuilds: guilds,
            mutualFriends: mutualFriends,
            banner: banner,
            accentColor: (accent ?? 0) > 0 ? accent : nil
        )
    }

    func userSettings() async throws -> DiscordUserSettings {
        try await request("users/@me/settings")
    }

    func updateUserStatus(_ status: String) async throws -> DiscordUserSettings {
        try await request(
            "users/@me/settings",
            method: "PATCH",
            body: ["status": status]
        )
    }

    func guilds() async throws -> [DiscordGuild] {
        try await request(
            "users/@me/guilds",
            query: [URLQueryItem(name: "with_counts", value: "true")]
        )
    }

    func leaveGuild(guildID: String) async throws {
        try await requestEmpty(
            "users/@me/guilds/\(guildID)",
            method: "DELETE"
        )
    }

    func createGuild(name: String) async throws -> DiscordGuild {
        try await request(
            "guilds",
            method: "POST",
            body: ["name": name]
        )
    }

    func createTextChannel(
        guildID: String,
        name: String
    ) async throws -> DiscordChannel {
        try await request(
            "guilds/\(guildID)/channels",
            method: "POST",
            body: [
                "name": name,
                "type": 0
            ]
        )
    }

    func createCategory(
        guildID: String,
        name: String
    ) async throws -> DiscordChannel {
        try await request(
            "guilds/\(guildID)/channels",
            method: "POST",
            body: [
                "name": name,
                "type": 4
            ]
        )
    }

    func dmChannels() async throws -> [DiscordDMChannel] {
        try await request("users/@me/channels")
    }

    func guildChannels(guildID: String) async throws -> [DiscordChannel] {
        try await request("guilds/\(guildID)/channels")
    }

    func channel(channelID: String) async throws -> DiscordChannel {
        try await request("channels/\(channelID)")
    }

    func updateChannelTopic(
        channelID: String,
        topic: String?
    ) async throws -> DiscordChannel {
        var body: [String: Any] = [:]
        if let topic {
            body["topic"] = topic
        } else {
            body["topic"] = NSNull()
        }
        return try await request(
            "channels/\(channelID)",
            method: "PATCH",
            body: body
        )
    }

    func updateChannelSlowMode(
        channelID: String,
        seconds: Int
    ) async throws -> DiscordChannel {
        try await request(
            "channels/\(channelID)",
            method: "PATCH",
            body: ["rate_limit_per_user": max(0, seconds)]
        )
    }

    /// Loads a server's active threads. Discord returns them keyed by id, but
    /// a plain list is accepted too so both response shapes decode.
    func activeGuildThreads(guildID: String) async throws -> [DiscordChannel] {
        let escaped = try encodePathComponent(guildID)
        let data = try await perform("guilds/\(escaped)/threads/active")

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DiscordAPIError.invalidResponse
        }

        let rawEntries: [Any]
        if let map = root["threads"] as? [String: Any] {
            rawEntries = Array(map.values)
        } else if let list = root["threads"] as? [Any] {
            rawEntries = list
        } else {
            rawEntries = []
        }

        let decoder = JSONDecoder()
        return rawEntries.compactMap { entry -> DiscordChannel? in
            guard JSONSerialization.isValidJSONObject(entry),
                  let entryData = try? JSONSerialization.data(withJSONObject: entry) else {
                return nil
            }
            return try? decoder.decode(DiscordChannel.self, from: entryData)
        }
    }

    /// Loads a server's details, including its banner, description and counts.
    func guildDetails(guildID: String) async throws -> DiscordGuild {
        let escaped = try encodePathComponent(guildID)
        return try await request(
            "guilds/\(escaped)",
            query: [URLQueryItem(name: "with_counts", value: "true")]
        )
    }

    /// Loads a server's boost tier and boost count.
    func guildBoostInfo(guildID: String) async throws -> DiscordGuildBoostInfo {
        let escaped = try encodePathComponent(guildID)
        let data = try await perform("guilds/\(escaped)")

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DiscordAPIError.invalidResponse
        }

        let tier = (root["premium_tier"] as? NSNumber)?.intValue ?? 0
        let count = (root["premium_subscription_count"] as? NSNumber)?.intValue ?? 0
        return DiscordGuildBoostInfo(tier: tier, count: count)
    }

    func guildRoles(guildID: String) async throws -> [DiscordRole] {
        try await request("guilds/\(guildID)/roles")
    }

    /// Loads the custom emojis available in a server.
    func guildEmojis(guildID: String) async throws -> [DiscordEmoji] {
        let escaped = try encodePathComponent(guildID)
        return try await request("guilds/\(escaped)/emojis")
    }

    func guildMembers(
        guildID: String,
        after: String? = nil,
        limit: Int = 100
    ) async throws -> [DiscordGuildMember] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let after, !after.isEmpty {
            query.append(URLQueryItem(name: "after", value: after))
        }
        return try await request(
            "guilds/\(guildID)/members",
            query: query
        )
    }

    func guildMember(
        guildID: String,
        userID: String
    ) async throws -> DiscordGuildMember {
        try await request("guilds/\(guildID)/members/\(userID)")
    }

    func currentGuildMember(guildID: String) async throws -> DiscordGuildMember {
        try await request("users/@me/guilds/\(guildID)/member")
    }

    func setOwnNickname(_ nick: String?, guildID: String) async throws {
        var payload: [String: Any] = [:]
        if let nick {
            payload["nick"] = nick
        } else {
            payload["nick"] = NSNull()
        }

        try await requestEmpty(
            "guilds/\(guildID)/members/@me",
            method: "PATCH",
            body: payload
        )
    }

    func messages(
        channelID: String,
        limit: Int = 50,
        before: String? = nil
    ) async throws -> [DiscordMessage] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let before, !before.isEmpty {
            query.append(URLQueryItem(name: "before", value: before))
        }
        return try await request(
            "channels/\(channelID)/messages",
            query: query
        )
    }

    func pinnedMessages(channelID: String) async throws -> [DiscordMessage] {
        try await request("channels/\(channelID)/pins")
    }

    /// Searches a server's messages through Discord. Discord groups results in
    /// nested arrays for context, so each group's lead message is unwrapped.
    func searchGuildMessages(
        guildID: String,
        content: String,
        channelID: String? = nil,
        authorID: String? = nil,
        limit: Int = 25
    ) async throws -> [DiscordMessage] {
        var query = [URLQueryItem]()
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContent.isEmpty {
            query.append(URLQueryItem(name: "content", value: trimmedContent))
        }
        if let channelID, !channelID.isEmpty {
            query.append(URLQueryItem(name: "channel_id", value: channelID))
        }
        if let authorID, !authorID.isEmpty {
            query.append(URLQueryItem(name: "author_id", value: authorID))
        }
        query.append(URLQueryItem(name: "limit", value: String(min(max(limit, 1), 25))))

        let data = try await perform(
            "guilds/\(guildID)/messages/search",
            query: query
        )

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DiscordAPIError.invalidResponse
        }

        let entries = root["messages"] as? [Any] ?? []
        let decoder = JSONDecoder()
        var seen = Set<String>()
        var messages: [DiscordMessage] = []

        for entry in entries {
            let candidate: Any
            if let group = entry as? [Any] {
                guard let first = group.first else { continue }
                candidate = first
            } else {
                candidate = entry
            }

            guard JSONSerialization.isValidJSONObject(candidate),
                  let messageData = try? JSONSerialization.data(withJSONObject: candidate),
                  let message = try? decoder.decode(DiscordMessage.self, from: messageData),
                  seen.insert(message.id).inserted else {
                continue
            }
            messages.append(message)
        }

        return messages
    }

    func message(channelID: String, messageID: String) async throws -> DiscordMessage {
        try await request("channels/\(channelID)/messages/\(messageID)")
    }

    /// Starts a public thread on a message in a server channel.
    func createThreadFromMessage(
        channelID: String,
        messageID: String,
        name: String
    ) async throws -> DiscordChannel {
        try await request(
            "channels/\(channelID)/messages/\(messageID)/threads",
            method: "POST",
            body: ["name": name]
        )
    }

    func acknowledgeMessage(channelID: String, messageID: String) async throws {
        try await requestEmpty(
            "channels/\(channelID)/messages/\(messageID)/ack",
            method: "POST",
            body: ["token": NSNull()]
        )
    }

    func pinMessage(channelID: String, messageID: String) async throws {
        try await requestEmpty(
            "channels/\(channelID)/pins/\(messageID)",
            method: "PUT"
        )
    }

    func unpinMessage(channelID: String, messageID: String) async throws {
        try await requestEmpty(
            "channels/\(channelID)/pins/\(messageID)",
            method: "DELETE"
        )
    }

    func lastMessage(channelID: String) async throws -> DiscordMessage? {
        let messages: [DiscordMessage] = try await request(
            "channels/\(channelID)/messages",
            query: [URLQueryItem(name: "limit", value: "1")]
        )
        return messages.first
    }

    func sendMessage(
        channelID: String,
        content: String,
        replyToMessageID: String? = nil,
        attachments: [DiscordPendingAttachment] = []
    ) async throws -> DiscordMessage {
        var payload: [String: Any] = [:]

        if !content.isEmpty {
            payload["content"] = content
        }

        if let replyToMessageID, !replyToMessageID.isEmpty {
            payload["message_reference"] = [
                "type": 0,
                "message_id": replyToMessageID,
                "channel_id": channelID,
                "fail_if_not_exists": false
            ]
        }

        if !attachments.isEmpty {
            payload["attachments"] = attachments.enumerated().map {
                index,
                attachment -> [String: Any] in
                [
                    "id": index,
                    "filename": attachment.filename
                ]
            }

            let boundary = "UnoBoundary-\(UUID().uuidString)"
            let body = try multipartBody(
                payload: payload,
                attachments: attachments,
                boundary: boundary
            )

            return try await request(
                "channels/\(channelID)/messages",
                method: "POST",
                rawBody: body,
                contentType: "multipart/form-data; boundary=\(boundary)"
            )
        }

        return try await request(
            "channels/\(channelID)/messages",
            method: "POST",
            body: payload
        )
    }

    private func multipartBody(
        payload: [String: Any],
        attachments: [DiscordPendingAttachment],
        boundary: String
    ) throws -> Data {
        let payloadData: Data

        do {
            payloadData = try JSONSerialization.data(withJSONObject: payload)
        } catch {
            throw DiscordAPIError.network(error)
        }

        var body = Data()

        func append(_ string: String) {
            body.append(Data(string.utf8))
        }

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"payload_json\"\r\n")
        append("Content-Type: application/json\r\n\r\n")
        body.append(payloadData)
        append("\r\n")

        for (index, attachment) in attachments.enumerated() {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"files[\(index)]\"; filename=\"\(attachment.filename)\"\r\n")
            append("Content-Type: \(attachment.mimeType)\r\n\r\n")
            body.append(attachment.data)
            append("\r\n")
        }

        append("--\(boundary)--\r\n")

        return body
    }

    func editMessage(
        channelID: String,
        messageID: String,
        content: String
    ) async throws -> DiscordMessage {
        try await request(
            "channels/\(channelID)/messages/\(messageID)",
            method: "PATCH",
            body: ["content": content]
        )
    }

    func deleteMessage(
        channelID: String,
        messageID: String
    ) async throws {
        try await requestEmpty(
            "channels/\(channelID)/messages/\(messageID)",
            method: "DELETE"
        )
    }

    func addReaction(
        channelID: String,
        messageID: String,
        emoji: String
    ) async throws {
        let encodedEmoji = try encodeEmoji(emoji)
        try await requestEmpty(
            "channels/\(channelID)/messages/\(messageID)/reactions/\(encodedEmoji)/@me",
            method: "PUT"
        )
    }

    func removeReaction(
        channelID: String,
        messageID: String,
        emoji: String
    ) async throws {
        let encodedEmoji = try encodeEmoji(emoji)
        try await requestEmpty(
            "channels/\(channelID)/messages/\(messageID)/reactions/\(encodedEmoji)/@me",
            method: "DELETE"
        )
    }

    func reactionUsers(
        channelID: String,
        messageID: String,
        emoji: String,
        limit: Int = 100
    ) async throws -> [DiscordUser] {
        let encodedEmoji = try encodeEmoji(emoji)
        return try await request(
            "channels/\(channelID)/messages/\(messageID)/reactions/\(encodedEmoji)",
            query: [URLQueryItem(name: "limit", value: String(min(max(limit, 1), 100)))]
        )
    }

    func joinInvite(code: String) async throws -> DiscordInviteCode {
        try await request(
            "invites/\(code)",
            method: "POST",
            body: [:]
        )
    }

    func resolveInvite(code: String) async throws -> DiscordInviteCode {
        try await request(
            "invites/\(code)",
            query: [
                URLQueryItem(name: "with_counts", value: "true"),
                URLQueryItem(name: "with_expiration", value: "true")
            ]
        )
    }

    func createInvite(channelID: String) async throws -> DiscordInviteCode {
        try await request(
            "channels/\(channelID)/invites",
            method: "POST",
            body: [
                "max_age": 86400,
                "max_uses": 0,
                "temporary": false,
                "unique": false
            ]
        )
    }

    func relationships() async throws -> [DiscordRelationship] {
        try await request("users/@me/relationships")
    }

    func sendFriendRequest(username: String) async throws {
        var payload: [String: Any] = [:]

        if let hashIndex = username.lastIndex(of: "#") {
            let name = String(username[..<hashIndex])
            let discriminator = String(username[username.index(after: hashIndex)...])
            payload["username"] = name
            payload["discriminator"] = discriminator.isEmpty ? "0" : discriminator
        } else {
            payload["username"] = username
            payload["discriminator"] = "0"
        }

        try await requestEmpty(
            "users/@me/relationships",
            method: "POST",
            body: payload
        )
    }

    func blockUser(userID: String) async throws {
        try await requestEmpty(
            "users/@me/relationships/\(userID)",
            method: "PUT",
            body: ["type": 2]
        )
    }

    func unblockUser(userID: String) async throws {
        try await requestEmpty(
            "users/@me/relationships/\(userID)",
            method: "DELETE"
        )
    }

    func acceptFriendRequest(userID: String) async throws {
        try await requestEmpty(
            "users/@me/relationships/\(userID)",
            method: "PUT",
            body: [:]
        )
    }

    func addFriend(userID: String) async throws {
        try await requestEmpty(
            "users/@me/relationships/\(userID)",
            method: "PUT",
            body: [:]
        )
    }

    func removeRelationship(userID: String) async throws {
        try await requestEmpty(
            "users/@me/relationships/\(userID)",
            method: "DELETE"
        )
    }

    func leaveGroupDM(channelID: String) async throws {
        try await requestEmpty(
            "channels/\(channelID)",
            method: "DELETE"
        )
    }

    func renameGroupDM(channelID: String, name: String) async throws {
        try await requestEmpty(
            "channels/\(channelID)",
            method: "PATCH",
            body: ["name": name]
        )
    }

    func groupDMChannel(channelID: String) async throws -> DiscordDMChannel {
        try await request("channels/\(channelID)")
    }

    func addGroupDMRecipient(channelID: String, userID: String) async throws {
        try await requestEmpty(
            "channels/\(channelID)/recipients/\(userID)",
            method: "PUT"
        )
    }

    func userNote(userID: String) async throws -> DiscordUserNote {
        try await request("users/@me/notes/\(userID)")
    }

    func setUserNote(_ note: String, userID: String) async throws {
        try await requestEmpty(
            "users/@me/notes/\(userID)",
            method: "PUT",
            body: ["note": note]
        )
    }

    func createDM(recipientID: String) async throws -> DiscordDMChannel {
        try await request(
            "users/@me/channels",
            method: "POST",
            body: ["recipient_id": recipientID]
        )
    }

    func createGroupDM(recipientIDs: [String]) async throws -> DiscordDMChannel {
        try await request(
            "users/@me/channels",
            method: "POST",
            body: ["recipients": recipientIDs]
        )
    }

    func scheduledEvents(guildID: String) async throws -> [DiscordScheduledEvent] {
        try await request(
            "guilds/\(guildID)/scheduled-events",
            query: [URLQueryItem(name: "with_user_count", value: "true")]
        )
    }

    func connections() async throws -> [DiscordConnection] {
        try await request("users/@me/connections")
    }

    func spotifyAccessToken(accountID: String) async throws -> String {
        let escaped = try encodePathComponent(accountID)
        let response: DiscordSpotifyAccessToken = try await request(
            "users/@me/connections/spotify/\(escaped)/access-token"
        )
        return response.accessToken
    }

    private func encodePathComponent(_ value: String) throws -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/:")

        guard let encoded = value.addingPercentEncoding(
            withAllowedCharacters: allowed
        ) else {
            throw DiscordAPIError.invalidURL
        }
        return encoded
    }

    private func encodeEmoji(_ emoji: String) throws -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/:")

        guard let encoded = emoji.addingPercentEncoding(withAllowedCharacters: allowed) else {
            throw DiscordAPIError.invalidURL
        }
        return encoded
    }

    private func request<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        body: [String: Any]? = nil,
        rawBody: Data? = nil,
        contentType: String = "application/json"
    ) async throws -> T {
        let data = try await perform(
            path,
            query: query,
            method: method,
            body: body,
            rawBody: rawBody,
            contentType: contentType
        )

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw DiscordAPIError.decoding(error)
        }
    }

    private func requestEmpty(
        _ path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        body: [String: Any]? = nil
    ) async throws {
        _ = try await perform(
            path,
            query: query,
            method: method,
            body: body
        )
    }

    private func perform(
        _ path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        body: [String: Any]? = nil,
        rawBody: Data? = nil,
        contentType: String = "application/json"
    ) async throws -> Data {
        var components = URLComponents(string: "https://discord.com/api/v9/\(path)")
        if !query.isEmpty {
            components?.queryItems = query
        }

        guard let url = components?.url else {
            throw DiscordAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        var sentToken = authToken
        request.setValue(sentToken, forHTTPHeaderField: "Authorization")
        request.setValue(DiscordClientProperties.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(DiscordClientProperties.header, forHTTPHeaderField: "X-Super-Properties")
        request.setValue("en-US", forHTTPHeaderField: "X-Discord-Locale")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        if let rawBody {
            request.httpBody = rawBody
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        } else if let body {
            do {
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
            } catch {
                throw DiscordAPIError.network(error)
            }
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }

        var attempt = 0
        var authRetried = false
        while true {
            let data: Data
            let response: URLResponse

            do {
                (data, response) = try await session.data(for: request)
            } catch {
                throw DiscordAPIError.network(error)
            }

            guard let http = response as? HTTPURLResponse else {
                throw DiscordAPIError.invalidResponse
            }

            if http.statusCode == 429, attempt < 3 {
                let payload = try? JSONDecoder().decode(DiscordErrorPayload.self, from: data)
                let delay = min(max(payload?.retryAfter ?? 1, 0), 10)

                attempt += 1
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                continue
            }

            if http.statusCode == 401, !authRetried {
                authRetried = true

                // If the token changed while this request was in flight,
                // retry once with the newer token from the keychain.
                try? await Task.sleep(nanoseconds: 250_000_000)
                if let rawToken = ApiKeyManager.shared.get(
                    key: DiscordConfig.userTokenKey
                ) {
                    let latestToken = DiscordConfig.normalizedToken(rawToken)
                    if !latestToken.isEmpty, latestToken != sentToken {
                        updateToken(latestToken)
                        sentToken = latestToken
                        request.setValue(
                            latestToken,
                            forHTTPHeaderField: "Authorization"
                        )
                        continue
                    }
                }
            }

            guard (200..<300).contains(http.statusCode) else {
                let message = (try? JSONDecoder().decode(DiscordErrorPayload.self, from: data))?.message
                throw DiscordAPIError.http(http.statusCode, message)
            }

            return data
        }
    }
}
