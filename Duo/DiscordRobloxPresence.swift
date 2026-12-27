import Combine
import Foundation

/// Polls Roblox's presence API for the cookie account (or the configured
/// username) and turns Roblox activity into Discord rich presence while Uno
/// is connected.
@MainActor
final class DiscordRobloxPresence: ObservableObject {
    static let shared = DiscordRobloxPresence()

    private static let robloxApplicationID = "363445589247131668"
    private static let usernameDefaultsKey = "UnoRobloxUsername"

    private struct RobloxPresence {
        let type: Int
        let gameName: String?
        let placeKey: String?
        let placeID: Int?
        let rootPlaceID: Int?
        let universeID: Int?
        let serverID: String?

        var active: Bool {
            type == 1 || type == 2 || type == 3
        }
    }

    private struct GameDetails {
        let name: String?
        let creatorName: String?
        let playing: Int?
        let rootPlaceID: Int?
    }

    private struct ServerDetails {
        let playing: Int
        let maxPlayers: Int
    }

    private struct PresenceContext {
        let gameName: String?
        let mapName: String?
        let creatorName: String?
        let totalPlaying: Int?
        let server: ServerDetails?
        let rootPlaceID: Int?
    }

    private enum PresenceError: LocalizedError {
        case invalidCookie
        case accountNotFound
        case requestFailed

        var errorDescription: String? {
            switch self {
            case .invalidCookie:
                return "Roblox cookie is invalid or expired."
            case .accountNotFound:
                return "Couldn't find that Roblox account."
            case .requestFailed:
                return "Couldn't load Roblox presence."
            }
        }
    }

    private(set) var isActive = false
    @Published private(set) var status = ""

    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var isPolling = false
    private var csrfToken: String?
    private var lookupKey: String?
    private var resolvedUserID: Int?
    private var resolvedUsername: String?
    private var currentActivityIdentity: String?
    private var currentActivitySignature: String?
    private var currentStartedAt: Date?
    private var gameCache: [Int: (details: GameDetails, fetchedAt: Date)] = [:]
    private var serverCache: (
        placeID: Int,
        servers: [String: ServerDetails],
        fetchedAt: Date
    )?
    private var placeNameCache: [Int: (name: String?, fetchedAt: Date)] = [:]

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    private init() {}

    func start() {
        guard timer == nil else { return }

        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
        timer.tolerance = 8
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        poll()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        refreshTask?.cancel()
        refreshTask = nil
        isPolling = false
        clearActivity()
        setStatus("")
    }

    func refreshNow() {
        poll()
    }

    func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            self?.poll()
        }
    }

    private func clearActivity() {
        isActive = false
        clearDisplayedActivity()
    }

    private func clearDisplayedActivity() {
        guard currentActivityIdentity != nil || currentActivitySignature != nil else {
            return
        }
        currentActivityIdentity = nil
        currentActivitySignature = nil
        currentStartedAt = nil
        DiscordSpotifyPresence.shared.setRobloxActivity(
            payload: nil,
            displayed: nil
        )
    }

    private func poll() {
        guard !isPolling else { return }

        let cookie = Self.cookieValue(
            from: ApiKeyManager.shared.get(key: "ROBLOX_SECURITY_COOKIE") ?? ""
        )
        guard !cookie.isEmpty else {
            lookupKey = nil
            resolvedUserID = nil
            resolvedUsername = nil
            clearActivity()
            setStatus("Add your Roblox cookie in API keys.")
            return
        }

        let raw = (UserDefaults.standard.string(forKey: Self.usernameDefaultsKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = raw.hasPrefix("@") ? String(raw.dropFirst()) : raw
        let key = name.isEmpty ? "__cookie__" : "name:\(name.lowercased())"
        if lookupKey != key {
            lookupKey = key
            resolvedUserID = nil
            resolvedUsername = nil
        }

        isPolling = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isPolling = false }

            do {
                let account = try await self.resolveAccount(username: name, cookie: cookie)
                let presence = try await self.fetchPresence(
                    userID: account.id,
                    cookie: cookie
                )
                let context = await self.enrich(presence: presence, cookie: cookie)
                self.apply(
                    presence,
                    context: context,
                    accountID: account.id,
                    accountName: account.name
                )
            } catch let error as PresenceError {
                if case .invalidCookie = error {
                    self.clearActivity()
                }
                self.setStatus(error.errorDescription ?? "Couldn't load Roblox presence.")
            } catch {
                // Keep the last presence through transient Roblox API errors.
                self.setStatus("Couldn't load Roblox presence.")
            }
        }
    }

    private func resolveAccount(
        username: String,
        cookie: String
    ) async throws -> (id: Int, name: String) {
        if let resolvedUserID {
            return (resolvedUserID, resolvedUsername ?? (username.isEmpty ? "Roblox" : username))
        }

        if !username.isEmpty,
           let account = try? await resolveUsername(username, cookie: cookie) {
            resolvedUserID = account.id
            resolvedUsername = account.name
            return account
        }

        let account = try await resolveAuthenticatedAccount(cookie: cookie)
        resolvedUserID = account.id
        resolvedUsername = account.name
        return account
    }

    private func resolveUsername(
        _ name: String,
        cookie: String
    ) async throws -> (id: Int, name: String)? {
        guard let url = URL(string: "https://users.roblox.com/v1/usernames/users") else {
            throw PresenceError.requestFailed
        }

        let json = try await requestJSON(
            url: url,
            method: "POST",
            body: [
                "usernames": [name],
                "excludeBannedUsers": false
            ],
            cookie: cookie
        )

        guard let data = json["data"] as? [[String: Any]],
              let first = data.first,
              let id = first["id"] as? Int else {
            return nil
        }

        return (id, (first["name"] as? String) ?? name)
    }

    private func resolveAuthenticatedAccount(
        cookie: String
    ) async throws -> (id: Int, name: String) {
        guard let url = URL(string: "https://users.roblox.com/v1/users/authenticated") else {
            throw PresenceError.requestFailed
        }

        let json = try await requestJSON(
            url: url,
            method: "GET",
            body: nil,
            cookie: cookie
        )

        guard let id = json["id"] as? Int,
              let name = json["name"] as? String,
              !name.isEmpty else {
            throw PresenceError.accountNotFound
        }

        return (id, name)
    }

    private func fetchPresence(
        userID: Int,
        cookie: String
    ) async throws -> RobloxPresence {
        guard let url = URL(string: "https://presence.roblox.com/v1/presence/users") else {
            throw PresenceError.requestFailed
        }

        let json = try await requestJSON(
            url: url,
            method: "POST",
            body: ["userIds": [userID]],
            cookie: cookie
        )

        guard let presences = json["userPresences"] as? [[String: Any]],
              let first = presences.first else {
            return RobloxPresence(
                type: 0,
                gameName: nil,
                placeKey: nil,
                placeID: nil,
                rootPlaceID: nil,
                universeID: nil,
                serverID: nil
            )
        }

        let type = (first["userPresenceType"] as? Int) ?? 0
        let rawLocation = (first["lastLocation"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let gameName: String? = {
            guard type == 2, let rawLocation, !rawLocation.isEmpty else {
                return nil
            }
            return rawLocation
        }()
        let placeID = first["placeId"] as? Int
        let rootPlaceID = first["rootPlaceId"] as? Int
        let universeID = first["universeId"] as? Int
        let serverID = Self.stringValue(first["gameId"])
        let placeKey: String? = {
            if let place = rootPlaceID {
                return String(place)
            }
            if let place = placeID {
                return String(place)
            }
            if let universe = universeID {
                return "u\(universe)"
            }
            return nil
        }()

        return RobloxPresence(
            type: type,
            gameName: gameName,
            placeKey: placeKey,
            placeID: placeID,
            rootPlaceID: rootPlaceID,
            universeID: universeID,
            serverID: serverID
        )
    }

    private func enrich(
        presence: RobloxPresence,
        cookie: String
    ) async -> PresenceContext {
        guard presence.active, presence.type == 2 else {
            return PresenceContext(
                gameName: nil,
                mapName: nil,
                creatorName: nil,
                totalPlaying: nil,
                server: nil,
                rootPlaceID: presence.rootPlaceID
            )
        }

        var game: GameDetails?
        var rootPlaceID = presence.rootPlaceID
        if let universeID = presence.universeID {
            game = await fetchGameDetails(universeID: universeID, cookie: cookie)
            if rootPlaceID == nil, let gameRoot = game?.rootPlaceID {
                rootPlaceID = gameRoot
            }
        }

        var mapName: String?
        if let placeID = presence.placeID,
           let rootPlaceID,
           placeID != rootPlaceID {
            mapName = await fetchPlaceName(placeID: placeID, cookie: cookie)
        }

        var server: ServerDetails?
        if let rootPlaceID,
           let serverID = presence.serverID {
            server = await fetchServerDetails(
                rootPlaceID: rootPlaceID,
                serverID: serverID,
                cookie: cookie
            )
        }

        return PresenceContext(
            gameName: game?.name,
            mapName: mapName,
            creatorName: game?.creatorName,
            totalPlaying: game?.playing,
            server: server,
            rootPlaceID: rootPlaceID
        )
    }

    private func fetchGameDetails(
        universeID: Int,
        cookie: String
    ) async -> GameDetails? {
        let now = Date()
        if let cached = gameCache[universeID],
           now.timeIntervalSince(cached.fetchedAt) < 120 {
            return cached.details
        }

        guard let url = URL(
            string: "https://games.roblox.com/v1/games?universeIds=\(universeID)"
        ) else {
            return nil
        }

        do {
            let json = try await requestJSON(
                url: url,
                method: "GET",
                body: nil,
                cookie: cookie
            )
            guard let data = json["data"] as? [[String: Any]],
                  let first = data.first else {
                return nil
            }
            let details = GameDetails(
                name: first["name"] as? String,
                creatorName: (first["creator"] as? [String: Any])?["name"] as? String,
                playing: first["playing"] as? Int,
                rootPlaceID: first["rootPlaceId"] as? Int
            )
            gameCache[universeID] = (details, Date())
            return details
        } catch {
            return gameCache[universeID]?.details
        }
    }

    private func fetchServerDetails(
        rootPlaceID: Int,
        serverID: String,
        cookie: String
    ) async -> ServerDetails? {
        let now = Date()
        let key = serverID.lowercased()
        if let cached = serverCache,
           cached.placeID == rootPlaceID,
           now.timeIntervalSince(cached.fetchedAt) < 60 {
            return cached.servers[key]
        }

        guard let url = URL(
            string: "https://games.roblox.com/v1/games/\(rootPlaceID)/servers/Public?limit=100"
        ) else {
            return nil
        }

        do {
            let json = try await requestJSON(
                url: url,
                method: "GET",
                body: nil,
                cookie: cookie
            )
            var servers: [String: ServerDetails] = [:]
            if let data = json["data"] as? [[String: Any]] {
                for server in data {
                    guard let id = server["id"] as? String,
                          let playing = server["playing"] as? Int,
                          let maxPlayers = server["maxPlayers"] as? Int else {
                        continue
                    }
                    servers[id.lowercased()] = ServerDetails(
                        playing: playing,
                        maxPlayers: maxPlayers
                    )
                }
            }
            serverCache = (rootPlaceID, servers, now)
            return servers[key]
        } catch {
            if let cached = serverCache, cached.placeID == rootPlaceID {
                return cached.servers[key]
            }
            return nil
        }
    }

    private func fetchPlaceName(
        placeID: Int,
        cookie: String
    ) async -> String? {
        let now = Date()
        if let cached = placeNameCache[placeID],
           now.timeIntervalSince(cached.fetchedAt) < 600 {
            return cached.name
        }

        guard let url = URL(
            string: "https://games.roblox.com/v1/games/multiget-place-details?placeIds=\(placeID)"
        ) else {
            return nil
        }

        do {
            let value = try await requestJSONValue(
                url: url,
                method: "GET",
                body: nil,
                cookie: cookie
            )
            guard let array = value as? [[String: Any]],
                  let first = array.first else {
                return nil
            }
            let name = first["name"] as? String
            placeNameCache[placeID] = (name, Date())
            return name
        } catch {
            return placeNameCache[placeID]?.name
        }
    }

    private func apply(
        _ presence: RobloxPresence,
        context: PresenceContext,
        accountID: Int,
        accountName: String
    ) {
        isActive = presence.active

        guard presence.active else {
            clearDisplayedActivity()
            setStatus("\(accountName) is offline on Roblox")
            return
        }

        let details: String
        let state: String?
        let button: [String: String]?

        switch presence.type {
        case 2:
            let rawName = (presence.gameName ?? context.gameName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            details = Self.clamped(rawName.isEmpty ? "A Roblox game" : rawName, 128)

            var parts: [String] = []
            if let mapName = context.mapName?.trimmingCharacters(
                in: .whitespacesAndNewlines
            ),
               !mapName.isEmpty,
               mapName.caseInsensitiveCompare(details) != .orderedSame {
                parts.append("Map: \(Self.clamped(mapName, 60))")
            }
            if let server = context.server {
                parts.append("\(server.playing)/\(server.maxPlayers) in server")
            } else if let playing = context.totalPlaying, playing > 0 {
                parts.append("\(Self.compactCount(playing)) playing")
            }
            if let creator = context.creatorName?.trimmingCharacters(
                in: .whitespacesAndNewlines
            ),
               !creator.isEmpty {
                parts.append("by \(Self.clamped(creator, 40))")
            }
            state = parts.isEmpty
                ? nil
                : Self.clamped(parts.joined(separator: " · "), 128)

            if let rootPlaceID = context.rootPlaceID ?? presence.rootPlaceID,
               rootPlaceID > 0 {
                button = [
                    "label": "View on Roblox",
                    "url": "https://www.roblox.com/games/\(rootPlaceID)"
                ]
            } else {
                button = nil
            }
            setStatus("\(accountName) is playing \(Self.clamped(details, 48))")
        case 3:
            details = "Roblox Studio"
            state = "Creating on Roblox"
            button = [
                "label": "View Roblox Profile",
                "url": "https://www.roblox.com/users/\(accountID)/profile"
            ]
            setStatus("\(accountName) is in Roblox Studio")
        default:
            details = "Online on Roblox"
            state = nil
            button = [
                "label": "View Roblox Profile",
                "url": "https://www.roblox.com/users/\(accountID)/profile"
            ]
            setStatus("\(accountName) is online in Roblox")
        }

        let identity = "\(presence.type)|\(details)|\(presence.serverID ?? presence.placeKey ?? "")"
        if currentActivityIdentity != identity {
            currentActivityIdentity = identity
            currentStartedAt = Date()
        }
        let startedAt = currentStartedAt ?? Date()
        let signature = "\(identity)|\(state ?? "")|\(button?["url"] ?? "")"
        if signature == currentActivitySignature {
            return
        }
        currentActivitySignature = signature

        var activity: [String: Any] = [
            "name": "Roblox",
            "type": 0,
            "application_id": Self.robloxApplicationID,
            "details": details,
            "timestamps": [
                "start": Int(startedAt.timeIntervalSince1970 * 1000)
            ]
        ]
        if let state {
            activity["state"] = state
        }
        if let button {
            activity["buttons"] = [button]
        }

        let displayed = DiscordPresenceActivity(
            name: "Roblox",
            details: details,
            state: state,
            album: nil,
            startedAt: startedAt,
            endsAt: nil
        )
        DiscordSpotifyPresence.shared.setRobloxActivity(
            payload: activity,
            displayed: displayed
        )
    }

    private func setStatus(_ value: String) {
        guard status != value else { return }
        status = value
    }

    private static func cookieValue(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = trimmed.range(of: ".ROBLOSECURITY=") else {
            return trimmed
        }
        let remainder = trimmed[range.upperBound...]
        return remainder
            .split(separator: ";", maxSplits: 1)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func stringValue(_ raw: Any?) -> String? {
        if let string = raw as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = raw as? Int {
            return String(number)
        }
        return nil
    }

    private static func clamped(_ value: String, _ limit: Int) -> String {
        guard value.count > limit else { return value }
        return String(value.prefix(max(0, limit - 3))) + "..."
    }

    private static func compactCount(_ value: Int) -> String {
        if value >= 1_000_000 {
            let millions = Double(value) / 1_000_000
            return millions >= 10
                ? String(format: "%.0fM", millions)
                : String(format: "%.1fM", millions)
        }
        if value >= 1_000 {
            let thousands = Double(value) / 1_000
            return thousands >= 10
                ? String(format: "%.0fK", thousands)
                : String(format: "%.1fK", thousands)
        }
        return String(value)
    }

    private func requestJSON(
        url: URL,
        method: String,
        body: [String: Any]?,
        cookie: String
    ) async throws -> [String: Any] {
        let value = try await requestJSONValue(
            url: url,
            method: method,
            body: body,
            cookie: cookie
        )
        guard let json = value as? [String: Any] else {
            throw PresenceError.requestFailed
        }
        return json
    }

    private func requestJSONValue(
        url: URL,
        method: String,
        body: [String: Any]?,
        cookie: String,
        canRetry: Bool = true
    ) async throws -> Any {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://www.roblox.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.roblox.com/", forHTTPHeaderField: "Referer")
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        if !cookie.isEmpty {
            request.setValue(".ROBLOSECURITY=\(cookie)", forHTTPHeaderField: "Cookie")
        }
        if let csrfToken, !csrfToken.isEmpty {
            request.setValue(csrfToken, forHTTPHeaderField: "X-CSRF-TOKEN")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PresenceError.requestFailed
        }

        if http.statusCode == 401 {
            throw PresenceError.invalidCookie
        }

        if http.statusCode == 403,
           canRetry,
           let fresh = http.value(forHTTPHeaderField: "x-csrf-token") ??
               http.value(forHTTPHeaderField: "X-CSRF-TOKEN"),
           !fresh.isEmpty {
            csrfToken = fresh
            return try await requestJSONValue(
                url: url,
                method: method,
                body: body,
                cookie: cookie,
                canRetry: false
            )
        }

        guard (200..<300).contains(http.statusCode) else {
            throw PresenceError.requestFailed
        }
        return try JSONSerialization.jsonObject(with: data)
    }
}
