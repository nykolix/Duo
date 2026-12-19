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
            return "Discord returned data Duo couldn’t read."
        }
    }
}

private struct DiscordErrorPayload: Decodable {
    let message: String
}

final class DiscordAPIClient {
    private let token: String
    private let session: URLSession
    private let decoder = JSONDecoder()

    var authToken: String {
        token
    }

    init(token: String, session: URLSession = .shared) {
        self.token = token
        self.session = session
    }

    func currentUser() async throws -> DiscordUser {
        try await request("users/@me")
    }

    func guilds() async throws -> [DiscordGuild] {
        try await request("users/@me/guilds")
    }

    func dmChannels() async throws -> [DiscordDMChannel] {
        try await request("users/@me/channels")
    }

    func guildChannels(guildID: String) async throws -> [DiscordChannel] {
        try await request("guilds/\(guildID)/channels")
    }

    func messages(channelID: String, limit: Int = 50) async throws -> [DiscordMessage] {
        try await request(
            "channels/\(channelID)/messages",
            query: [URLQueryItem(name: "limit", value: String(limit))]
        )
    }

    func sendMessage(
        channelID: String,
        content: String,
        replyToMessageID: String? = nil,
        attachment: DiscordPendingAttachment? = nil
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

        if let attachment {
            payload["attachments"] = [
                [
                    "id": 0,
                    "filename": attachment.filename
                ]
            ]

            let boundary = "DuoBoundary-\(UUID().uuidString)"
            let body = try multipartBody(
                payload: payload,
                attachment: attachment,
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
        attachment: DiscordPendingAttachment,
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
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"files[0]\"; filename=\"\(attachment.filename)\"\r\n")
        append("Content-Type: \(attachment.mimeType)\r\n\r\n")
        body.append(attachment.data)
        append("\r\n--\(boundary)--\r\n")

        return body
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
            return try decoder.decode(T.self, from: data)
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
        request.setValue(token, forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("Duo/1.0 (iOS)", forHTTPHeaderField: "User-Agent")

        if let rawBody {
            request.httpBody = rawBody
        } else if let body {
            do {
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
            } catch {
                throw DiscordAPIError.network(error)
            }
        }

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

        guard (200..<300).contains(http.statusCode) else {
            let message = (try? decoder.decode(DiscordErrorPayload.self, from: data))?.message
            throw DiscordAPIError.http(http.statusCode, message)
        }

        return data
    }
}
