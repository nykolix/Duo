import Combine
import Foundation

struct DiscordRobloxPresencePreview: Equatable {
    let title: String
    let state: String?
    let iconURL: URL?
    let avatarURL: URL?
    let primaryLinkURL: URL?
    let startedAt: Date?
    let isGame: Bool
    let serverDetails: String?
    let gameStats: String?
}

/// Polls Roblox's presence API for the cookie account (or the configured
/// username) and turns Roblox activity into Discord rich presence while Uno
/// is connected.
@MainActor
final class DiscordRobloxPresence: ObservableObject {
    static let shared = DiscordRobloxPresence()

    private static let robloxApplicationID = "363445589247131668"
    private static let usernameDefaultsKey = "UnoRobloxUsername"
    private static let cookieKey = "ROBLOX_SECURITY_COOKIE"
    private static let profileBaseURL = "https://www.roblox.com/users/"
    private static let gameBaseURL = "https://www.roblox.com/games/"
    private static let friendPresenceLimit = 50

    private struct RobloxPresence {
        let userID: Int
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
        let genre: String?
        let visits: Int?
        let favoritedCount: Int?
        let maxPlayers: Int?
        let ratingPercent: Int?
    }

    private struct ServerDetails {
        let playing: Int
        let maxPlayers: Int
        let fps: Double?
        let ping: Int?
    }

    private struct GameProfile {
        let displayName: String
        let tagline: String?
        let roundLength: String?
    }

    private struct PresenceContext {
        let gameName: String?
        let mapName: String?
        let creatorName: String?
        let genre: String?
        let visits: Int?
        let favoritedCount: Int?
        let ratingPercent: Int?
        let totalPlaying: Int?
        let server: ServerDetails?
        let rootPlaceID: Int?
        let friendsInServer: Int
        let friendsInGame: Int
    }

    private struct PresenceArtwork {
        let largeImage: String?
        let largeText: String?
        let largeURL: String?
        let smallImage: String?
        let smallText: String?
        let smallURL: String?

        static let none = PresenceArtwork(
            largeImage: nil,
            largeText: nil,
            largeURL: nil,
            smallImage: nil,
            smallText: nil,
            smallURL: nil
        )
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
    @Published private(set) var preview: DiscordRobloxPresencePreview?
    var onActiveChange: ((Bool) -> Void)?

    /// Whether a Roblox cookie is available to poll presence with.
    var isConfigured: Bool {
        !Self.cookieValue(
            from: ApiKeyManager.shared.get(key: Self.cookieKey) ?? ""
        ).isEmpty
    }

    private static let defaultPollInterval: TimeInterval = 30

    private var timer: Timer?
    private var pollInterval: TimeInterval = DiscordRobloxPresence.defaultPollInterval
    private var refreshTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var pollGeneration = 0
    private var isPolling = false
    private var pendingPoll = false
    private var robloxCookie = ""
    private var csrfToken: String?
    private var lookupKey: String?
    private var resolvedUserID: Int?
    private var resolvedUsername: String?
    private var currentActivityIdentity: String?
    private var currentActivitySignature: String?
    private var currentStartedAt: Date?
    private var gameCache: [Int: (details: GameDetails, fetchedAt: Date)] = [:]
    private var voteCache: [Int: (rating: Int?, fetchedAt: Date)] = [:]
    private var serverCache: (
        placeID: Int,
        servers: [String: ServerDetails],
        fetchedAt: Date
    )?
    private var placeNameCache: [Int: (name: String?, fetchedAt: Date)] = [:]
    private var friendCache: (accountID: Int, ids: [Int], fetchedAt: Date)?
    private var thumbnailCache: [String: (url: String?, fetchedAt: Date)] = [:]
    private var externalAssetCache: [String: (path: String?, fetchedAt: Date)] = [:]

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    private init() {}

    func start() {
        guard timer == nil else { return }
        startTimer()
        poll()
    }

    /// Speeds up polling while Uno is in the background so a Roblox launch is
    /// noticed within a few seconds.
    func setPollingInterval(_ interval: TimeInterval) {
        let clamped = min(max(interval, 3), Self.defaultPollInterval)
        guard pollInterval != clamped else { return }
        pollInterval = clamped
        guard timer != nil else { return }
        startTimer()
    }

    private func startTimer() {
        timer?.invalidate()

        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
        timer.tolerance = min(2, pollInterval * 0.2)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pollInterval = Self.defaultPollInterval
        refreshTask?.cancel()
        refreshTask = nil
        pollGeneration += 1
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
        pendingPoll = false
        clearActivity()
        setStatus("")
    }

    func refreshNow() {
        if isPolling {
            pendingPoll = true
        } else {
            poll()
        }
    }

    /// Re-sends the current activity after a Gateway restart cleared its
    /// cached Roblox presence.
    func resendActivity() {
        guard currentActivitySignature != nil || currentActivityIdentity != nil else {
            return
        }
        currentActivitySignature = nil
        if isPolling {
            pendingPoll = true
        } else {
            poll()
        }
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
        updateActiveState(false)
        clearDisplayedActivity()
    }

    private func updateActiveState(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        onActiveChange?(active)
    }

    private func clearDisplayedActivity() {
        preview = nil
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
            from: ApiKeyManager.shared.get(key: Self.cookieKey) ?? ""
        )
        robloxCookie = cookie
        guard !cookie.isEmpty else {
            lookupKey = nil
            resolvedUserID = nil
            resolvedUsername = nil
            pollGeneration += 1
            pollTask?.cancel()
            pollTask = nil
            isPolling = false
            pendingPoll = false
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
        pollGeneration += 1
        let generation = pollGeneration
        pollTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.pollGeneration == generation {
                    self.isPolling = false
                    self.pollTask = nil
                    if self.pendingPoll {
                        self.pendingPoll = false
                        self.poll()
                    }
                }
            }

            do {
                let account = try await self.resolveAccount(username: name, cookie: cookie)
                guard self.pollGeneration == generation else { return }
                let presences = try await self.fetchPresences(
                    userIDs: [account.id],
                    cookie: cookie
                )
                guard self.pollGeneration == generation else { return }
                let presence = presences.first(where: { $0.userID == account.id })
                    ?? RobloxPresence(
                        userID: account.id,
                        type: 0,
                        gameName: nil,
                        placeKey: nil,
                        placeID: nil,
                        rootPlaceID: nil,
                        universeID: nil,
                        serverID: nil
                    )
                self.updateActiveState(presence.active)
                let context = await self.enrich(
                    presence: presence,
                    accountID: account.id,
                    cookie: cookie
                )
                guard self.pollGeneration == generation else { return }
                let artwork = await self.resolveArtwork(
                    presence: presence,
                    context: context,
                    accountID: account.id,
                    accountName: account.name,
                    cookie: cookie
                )
                guard self.pollGeneration == generation else { return }
                self.apply(
                    presence,
                    context: context,
                    artwork: artwork,
                    accountID: account.id,
                    accountName: account.name
                )
            } catch let error as PresenceError {
                guard self.pollGeneration == generation else { return }
                if case .invalidCookie = error {
                    self.clearActivity()
                }
                self.setStatus(error.errorDescription ?? "Couldn't load Roblox presence.")
            } catch {
                // Keep the last presence through transient Roblox API errors.
                guard self.pollGeneration == generation else { return }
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

    private func fetchPresences(
        userIDs: [Int],
        cookie: String
    ) async throws -> [RobloxPresence] {
        guard !userIDs.isEmpty else { return [] }

        guard let url = URL(string: "https://presence.roblox.com/v1/presence/users") else {
            throw PresenceError.requestFailed
        }

        let json = try await requestJSON(
            url: url,
            method: "POST",
            body: ["userIds": userIDs],
            cookie: cookie
        )

        guard let presences = json["userPresences"] as? [[String: Any]] else {
            return []
        }

        return presences.compactMap { Self.presence(from: $0) }
    }

    private static func presence(from raw: [String: Any]) -> RobloxPresence? {
        guard let userID = raw["userId"] as? Int else { return nil }

        let type = (raw["userPresenceType"] as? Int) ?? 0
        let rawLocation = (raw["lastLocation"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let gameName: String? = {
            guard type == 2, let rawLocation, !rawLocation.isEmpty else {
                return nil
            }
            return rawLocation
        }()
        let placeID = raw["placeId"] as? Int
        let rootPlaceID = raw["rootPlaceId"] as? Int
        let universeID = raw["universeId"] as? Int
        let serverID = stringValue(raw["gameId"])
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
            userID: userID,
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
        accountID: Int,
        cookie: String
    ) async -> PresenceContext {
        guard presence.active, presence.type == 2 else {
            return PresenceContext(
                gameName: nil,
                mapName: nil,
                creatorName: nil,
                genre: nil,
                visits: nil,
                favoritedCount: nil,
                ratingPercent: nil,
                totalPlaying: nil,
                server: nil,
                rootPlaceID: presence.rootPlaceID,
                friendsInServer: 0,
                friendsInGame: 0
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

        let friends = await fetchFriendPresenceCounts(
            accountID: accountID,
            myPresence: presence,
            cookie: cookie
        )

        return PresenceContext(
            gameName: game?.name,
            mapName: mapName,
            creatorName: game?.creatorName,
            genre: game?.genre,
            visits: game?.visits,
            favoritedCount: game?.favoritedCount,
            ratingPercent: game?.ratingPercent,
            totalPlaying: game?.playing,
            server: server,
            rootPlaceID: rootPlaceID,
            friendsInServer: friends.inServer,
            friendsInGame: friends.inGame
        )
    }

    /// Counts friends who are in the same game (or the same server) as the
    /// signed-in Roblox account. Returns zeros when the list can't be loaded.
    private func fetchFriendPresenceCounts(
        accountID: Int,
        myPresence: RobloxPresence,
        cookie: String
    ) async -> (inServer: Int, inGame: Int) {
        let friendIDs = await fetchFriendIDs(accountID: accountID, cookie: cookie)
        let limited = Array(friendIDs.prefix(Self.friendPresenceLimit))
        guard !limited.isEmpty else { return (0, 0) }
        guard let presences = try? await fetchPresences(userIDs: limited, cookie: cookie) else {
            return (0, 0)
        }

        let myServer = myPresence.serverID?.lowercased()
        let myUniverse = myPresence.universeID
        let myRootPlace = myPresence.rootPlaceID
        var inServer = 0
        var inGame = 0

        for friend in presences where friend.type == 2 {
            let sameServer: Bool = {
                guard let myServer, let other = friend.serverID?.lowercased() else {
                    return false
                }
                return myServer == other
            }()
            let sameGame: Bool = {
                if let myUniverse, friend.universeID == myUniverse {
                    return true
                }
                if let myRootPlace, friend.rootPlaceID == myRootPlace {
                    return true
                }
                return false
            }()
            if sameServer { inServer += 1 }
            if sameServer || sameGame { inGame += 1 }
        }

        return (inServer, inGame)
    }

    private func fetchFriendIDs(
        accountID: Int,
        cookie: String
    ) async -> [Int] {
        let now = Date()
        if let cached = friendCache,
           cached.accountID == accountID,
           now.timeIntervalSince(cached.fetchedAt) < 300 {
            return cached.ids
        }

        guard let url = URL(
            string: "https://friends.roblox.com/v1/users/\(accountID)/friends?limit=200&sortOrder=Asc"
        ) else {
            return friendCache?.ids ?? []
        }

        do {
            let json = try await requestJSON(
                url: url,
                method: "GET",
                body: nil,
                cookie: cookie
            )
            guard let data = json["data"] as? [[String: Any]] else {
                return friendCache?.ids ?? []
            }
            let ids = data.compactMap { $0["id"] as? Int }
            friendCache = (accountID, ids, now)
            return ids
        } catch {
            return friendCache?.ids ?? []
        }
    }

    private func resolveArtwork(
        presence: RobloxPresence,
        context: PresenceContext,
        accountID: Int,
        accountName: String,
        cookie: String
    ) async -> PresenceArtwork {
        guard presence.active else { return .none }

        let profileURL = "\(Self.profileBaseURL)\(accountID)/profile"
        let avatar = await avatarAsset(userID: accountID, cookie: cookie)

        if presence.type == 2 {
            let rootPlaceID = context.rootPlaceID ?? presence.rootPlaceID
            let gameURL = rootPlaceID.map { "\(Self.gameBaseURL)\($0)" }
            let icon = await gameIconAsset(universeID: presence.universeID, cookie: cookie)
            let hasIcon = icon != nil
            let hasAvatar = hasIcon && avatar != nil
            return PresenceArtwork(
                largeImage: icon ?? avatar,
                largeText: context.gameName ?? presence.gameName,
                largeURL: gameURL,
                smallImage: hasIcon ? avatar : nil,
                smallText: hasAvatar ? accountName : nil,
                smallURL: hasAvatar ? profileURL : nil
            )
        }

        return PresenceArtwork(
            largeImage: avatar,
            largeText: accountName,
            largeURL: profileURL,
            smallImage: nil,
            smallText: nil,
            smallURL: nil
        )
    }

    private func avatarAsset(userID: Int, cookie: String) async -> String? {
        guard let url = URL(
            string: "https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds=\(userID)&size=150x150&format=Png&isCircular=true"
        ) else {
            return nil
        }
        guard let source = await thumbnailURL(
            cacheKey: "avatar:\(userID)",
            ttl: 3600,
            url: url,
            cookie: cookie
        ) else {
            return nil
        }
        return await externalAsset(for: source)
    }

    private func gameIconAsset(universeID: Int?, cookie: String) async -> String? {
        guard let universeID else { return nil }
        guard let url = URL(
            string: "https://thumbnails.roblox.com/v1/games/icons?universeIds=\(universeID)&returnPolicy=PlaceHolder&size=512x512&format=Png&isCircular=false"
        ) else {
            return nil
        }
        guard let source = await thumbnailURL(
            cacheKey: "game:\(universeID)",
            ttl: 21600,
            url: url,
            cookie: cookie
        ) else {
            return nil
        }
        return await externalAsset(for: source)
    }

    private func thumbnailURL(
        cacheKey: String,
        ttl: TimeInterval,
        url: URL,
        cookie: String
    ) async -> String? {
        let now = Date()
        if let cached = thumbnailCache[cacheKey],
           now.timeIntervalSince(cached.fetchedAt) < ttl {
            return cached.url
        }

        do {
            let json = try await requestJSON(
                url: url,
                method: "GET",
                body: nil,
                cookie: cookie
            )
            guard let data = json["data"] as? [[String: Any]],
                  let first = data.first,
                  (first["state"] as? String) == "Completed",
                  let image = first["imageUrl"] as? String,
                  !image.isEmpty else {
                return thumbnailCache[cacheKey]?.url
            }
            thumbnailCache[cacheKey] = (url: image, fetchedAt: now)
            return image
        } catch {
            return thumbnailCache[cacheKey]?.url
        }
    }

    /// Asks Discord to proxy an image URL so it can be shown on the activity
    /// card. Returns a `mp:external/...` asset path, or nil when the request
    /// fails (the activity is then sent without that image).
    private func externalAsset(for sourceURL: String) async -> String? {
        guard !sourceURL.isEmpty, sourceURL.count <= 256 else { return nil }

        let now = Date()
        if let cached = externalAssetCache[sourceURL] {
            let age = now.timeIntervalSince(cached.fetchedAt)
            if age < (cached.path == nil ? 120 : 86_400) {
                return cached.path
            }
        }

        guard let raw = ApiKeyManager.shared.get(key: DiscordConfig.userTokenKey) else {
            return nil
        }
        let token = DiscordConfig.normalizedToken(raw)
        guard !token.isEmpty else { return nil }

        guard let url = URL(
            string: "https://discord.com/api/v9/applications/\(Self.robloxApplicationID)/external-assets"
        ),
              let body = try? JSONSerialization.data(withJSONObject: ["urls": [sourceURL]])
        else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(token, forHTTPHeaderField: "Authorization")
        request.setValue(DiscordClientProperties.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(DiscordClientProperties.header, forHTTPHeaderField: "X-Super-Properties")
        request.setValue("en-US", forHTTPHeaderField: "X-Discord-Locale")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let array = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let path = array.first?["external_asset_path"] as? String,
                  !path.isEmpty else {
                externalAssetCache[sourceURL] = (path: nil, fetchedAt: now)
                return nil
            }
            let value = "mp:\(path)"
            externalAssetCache[sourceURL] = (path: value, fetchedAt: now)
            return value
        } catch {
            externalAssetCache[sourceURL] = (path: nil, fetchedAt: now)
            return nil
        }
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
            let rawGenre = (first["genre_l2"] as? String)
                ?? (first["genre_l1"] as? String)
                ?? (first["genre"] as? String)
            let genre = rawGenre?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rating = await fetchGameRating(
                universeID: universeID,
                cookie: cookie
            )
            let details = GameDetails(
                name: first["name"] as? String,
                creatorName: (first["creator"] as? [String: Any])?["name"] as? String,
                playing: first["playing"] as? Int,
                rootPlaceID: first["rootPlaceId"] as? Int,
                genre: (genre?.isEmpty == false && genre?.caseInsensitiveCompare("All") != .orderedSame)
                    ? genre
                    : nil,
                visits: first["visits"] as? Int,
                favoritedCount: first["favoritedCount"] as? Int,
                maxPlayers: first["maxPlayers"] as? Int,
                ratingPercent: rating
            )
            gameCache[universeID] = (details, Date())
            return details
        } catch {
            return gameCache[universeID]?.details
        }
    }

    /// Loads a game's like percentage from its Roblox votes.
    private func fetchGameRating(
        universeID: Int,
        cookie: String
    ) async -> Int? {
        let now = Date()
        if let cached = voteCache[universeID],
           now.timeIntervalSince(cached.fetchedAt) < 600 {
            return cached.rating
        }

        guard let url = URL(
            string: "https://games.roblox.com/v1/games/votes?universeIds=\(universeID)"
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
                  let first = data.first(where: {
                      ($0["id"] as? Int) == universeID
                  }) ?? data.first,
                  let up = first["upVotes"] as? Int,
                  let down = first["downVotes"] as? Int,
                  up + down > 0 else {
                voteCache[universeID] = (nil, now)
                return nil
            }
            let rating = Int(
                (Double(up) / Double(up + down) * 100).rounded()
            )
            voteCache[universeID] = (rating, now)
            return rating
        } catch {
            return voteCache[universeID]?.rating
        }
    }

    private static func gameProfile(
        universeID: Int?,
        rootPlaceID: Int?,
        name: String?
    ) -> GameProfile? {
        let compact = (name ?? "")
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()

        if universeID == 3647333358 ||
            rootPlaceID == 9872472334 ||
            compact.contains("evade") {
            return GameProfile(
                displayName: "Evade",
                tagline: "3-minute survival rounds",
                roundLength: "3:00"
            )
        }
        if universeID == 3717264063 ||
            rootPlaceID == 10118559731 ||
            compact.contains("nicosnextbots") {
            return GameProfile(
                displayName: "Nico's Nextbots",
                tagline: "Escaping the nextbots",
                roundLength: nil
            )
        }
        return nil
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
                        maxPlayers: maxPlayers,
                        fps: (server["fps"] as? NSNumber)?.doubleValue,
                        ping: (server["ping"] as? NSNumber)?.intValue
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
        artwork: PresenceArtwork,
        accountID: Int,
        accountName: String
    ) {
        updateActiveState(presence.active)

        guard presence.active else {
            clearDisplayedActivity()
            setStatus("\(accountName) is offline on Roblox")
            return
        }

        let profileURL = "\(Self.profileBaseURL)\(accountID)/profile"
        let details: String
        let state: String?
        let detailsURL: String?
        let stateURL: String?
        var buttonLabels: [String] = []
        var buttonURLs: [String] = []
        var statusDisplayType = 0

        switch presence.type {
        case 2:
            let rootPlaceID = context.rootPlaceID ?? presence.rootPlaceID
            let rawName = (presence.gameName ?? context.gameName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let profile = Self.gameProfile(
                universeID: presence.universeID,
                rootPlaceID: rootPlaceID,
                name: rawName.isEmpty ? context.gameName : rawName
            )
            details = Self.clamped(
                profile?.displayName ?? (rawName.isEmpty ? "A Roblox game" : rawName),
                128
            )

            var parts: [String] = []
            if let tagline = profile?.tagline {
                parts.append(tagline)
            }
            if let mapName = context.mapName?.trimmingCharacters(
                in: .whitespacesAndNewlines
            ),
               !mapName.isEmpty,
               mapName.caseInsensitiveCompare(details) != .orderedSame {
                parts.append("Map: \(Self.clamped(mapName, 42))")
            }
            if let server = context.server {
                parts.append("\(server.playing)/\(server.maxPlayers) in server")
                if let fps = server.fps, fps > 0 {
                    parts.append("\(Int(fps.rounded())) FPS")
                }
            } else if let playing = context.totalPlaying, playing > 0 {
                parts.append("\(Self.compactCount(playing)) playing")
            }
            if context.friendsInServer > 0 {
                parts.append(
                    context.friendsInServer == 1
                        ? "1 friend here"
                        : "\(context.friendsInServer) friends here"
                )
            } else if context.friendsInGame > 0 {
                parts.append(
                    context.friendsInGame == 1
                        ? "1 friend playing"
                        : "\(context.friendsInGame) friends playing"
                )
            }
            if let genre = context.genre?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !genre.isEmpty {
                parts.append(Self.clamped(genre, 24))
            }
            if let rating = context.ratingPercent, rating > 0 {
                parts.append("\(rating)% liked")
            }
            if let visits = context.visits, visits > 0 {
                parts.append("\(Self.compactCount(visits)) visits")
            }
            if let creator = context.creatorName?.trimmingCharacters(
                in: .whitespacesAndNewlines
            ),
               !creator.isEmpty {
                parts.append("by \(Self.clamped(creator, 40))")
            }
            state = Self.joined(parts, limit: 128)

            let gameURL = rootPlaceID.map { "\(Self.gameBaseURL)\($0)" }
            let joinURL: String? = {
                guard let rootPlaceID, rootPlaceID > 0,
                      let serverID = presence.serverID, !serverID.isEmpty else {
                    return nil
                }
                return "https://www.roblox.com/games/start?placeId=\(rootPlaceID)&gameInstanceId=\(serverID)"
            }()
            detailsURL = gameURL
            stateURL = joinURL ?? gameURL
            statusDisplayType = 2

            if let joinURL {
                buttonLabels.append("Join Server")
                buttonURLs.append(joinURL)
            } else if let gameURL {
                buttonLabels.append("View on Roblox")
                buttonURLs.append(gameURL)
            }
            buttonLabels.append("View Profile")
            buttonURLs.append(profileURL)
            setStatus("\(accountName) is playing \(Self.clamped(details, 48))")
        case 3:
            details = "Roblox Studio"
            state = "Building as \(accountName)"
            detailsURL = "https://create.roblox.com/"
            stateURL = profileURL
            statusDisplayType = 2
            buttonLabels = ["Open Creator Hub", "View Profile"]
            buttonURLs = ["https://create.roblox.com/", profileURL]
            setStatus("\(accountName) is in Roblox Studio")
        default:
            details = "Online on Roblox"
            state = accountName
            detailsURL = profileURL
            stateURL = profileURL
            buttonLabels = ["Open Roblox", "View Profile"]
            buttonURLs = ["https://www.roblox.com/", profileURL]
            setStatus("\(accountName) is online in Roblox")
        }

        let identity = "\(presence.type)|\(details)|\(presence.serverID ?? presence.placeKey ?? "")"
        if currentActivityIdentity != identity {
            currentActivityIdentity = identity
            currentStartedAt = Date()
        }
        let startedAt = currentStartedAt ?? Date()

        var activity: [String: Any] = [
            "name": "Roblox",
            "type": 0,
            "application_id": Self.robloxApplicationID,
            "platform": DiscordPlatformIndicator.current.activityPlatform,
            "details": details,
            "timestamps": [
                "start": Int(startedAt.timeIntervalSince1970 * 1000)
            ]
        ]
        if let state {
            activity["state"] = state
        }
        if presence.type == 2,
           let server = context.server,
           let serverID = presence.serverID,
           !serverID.isEmpty,
           server.maxPlayers > 0 {
            activity["party"] = [
                "id": "roblox:\(serverID)",
                "size": [server.playing, server.maxPlayers]
            ]
        }
        if let detailsURL {
            activity["details_url"] = detailsURL
        }
        if let stateURL {
            activity["state_url"] = stateURL
        }
        if statusDisplayType != 0 {
            activity["status_display_type"] = statusDisplayType
        }
        let assets = Self.assetsPayload(artwork)
        if !assets.isEmpty {
            activity["assets"] = assets
        }
        // Discord's own client sends button labels with their URLs in metadata.
        if !buttonLabels.isEmpty {
            activity["buttons"] = buttonLabels
            activity["metadata"] = ["button_urls": buttonURLs]
        }

        let signature: String = {
            if let data = try? JSONSerialization.data(
                withJSONObject: activity,
                options: [.sortedKeys]
            ),
               let text = String(data: data, encoding: .utf8) {
                return text
            }
            return "\(identity)|\(state ?? "")"
        }()
        if signature == currentActivitySignature {
            return
        }
        currentActivitySignature = signature

        let displayed = DiscordPresenceActivity(
            name: "Roblox",
            details: details,
            state: state,
            album: nil,
            startedAt: startedAt,
            endsAt: nil
        )
        let avatarPreviewURL = thumbnailCache["avatar:\(accountID)"]?.url
            .flatMap(URL.init(string:))
        let gameIconPreviewURL = presence.universeID
            .flatMap { thumbnailCache["game:\($0)"]?.url }
            .flatMap(URL.init(string:))
        let linkString: String? = presence.type == 2
            ? (stateURL ?? detailsURL)
            : (detailsURL ?? profileURL)
        let previewProfile: GameProfile? = presence.type == 2
            ? Self.gameProfile(
                universeID: presence.universeID,
                rootPlaceID: context.rootPlaceID ?? presence.rootPlaceID,
                name: context.gameName ?? presence.gameName
            )
            : nil
        let serverDetails: String? = {
            guard presence.type == 2, let server = context.server else {
                return nil
            }
            var parts = ["\(server.playing)/\(server.maxPlayers) in server"]
            if let fps = server.fps, fps > 0 {
                parts.append("\(Int(fps.rounded())) FPS")
            }
            if let ping = server.ping, ping > 0 {
                parts.append("\(ping) ms")
            }
            return parts.joined(separator: " · ")
        }()
        let gameStats: String? = {
            guard presence.type == 2 else { return nil }
            var parts: [String] = []
            if let round = previewProfile?.roundLength {
                parts.append("\(round) rounds")
            }
            if let genre = context.genre?.trimmingCharacters(
                in: .whitespacesAndNewlines
            ),
               !genre.isEmpty {
                parts.append(genre)
            }
            if let rating = context.ratingPercent, rating > 0 {
                parts.append("\(rating)% liked")
            }
            if let favorites = context.favoritedCount, favorites > 0 {
                parts.append("\(Self.compactCount(favorites)) favorites")
            }
            if let visits = context.visits, visits > 0 {
                parts.append("\(Self.compactCount(visits)) visits")
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }()
        let newPreview = DiscordRobloxPresencePreview(
            title: details,
            state: state,
            iconURL: presence.type == 2
                ? (gameIconPreviewURL ?? avatarPreviewURL)
                : avatarPreviewURL,
            avatarURL: avatarPreviewURL,
            primaryLinkURL: linkString.flatMap(URL.init(string:)),
            startedAt: startedAt,
            isGame: presence.type == 2,
            serverDetails: serverDetails,
            gameStats: gameStats
        )
        if preview != newPreview {
            preview = newPreview
        }
        DiscordSpotifyPresence.shared.setRobloxActivity(
            payload: activity,
            displayed: displayed
        )
    }

    private static func assetsPayload(_ artwork: PresenceArtwork) -> [String: String] {
        var assets: [String: String] = [:]
        if let image = artwork.largeImage {
            assets["large_image"] = image
            if let text = artwork.largeText, !text.isEmpty {
                assets["large_text"] = clamped(text, 128)
            }
            if let url = artwork.largeURL {
                assets["large_url"] = url
            }
        }
        if let image = artwork.smallImage {
            assets["small_image"] = image
            if let text = artwork.smallText, !text.isEmpty {
                assets["small_text"] = clamped(text, 128)
            }
            if let url = artwork.smallURL {
                assets["small_url"] = url
            }
        }
        return assets
    }

    private func setStatus(_ value: String) {
        guard status != value else { return }
        status = value
    }

    private static func joined(_ parts: [String], limit: Int) -> String? {
        var result = ""
        for part in parts {
            let candidate = result.isEmpty ? part : "\(result) · \(part)"
            if candidate.count <= limit {
                result = candidate
            } else if result.isEmpty {
                result = clamped(part, limit)
            }
        }
        return result.isEmpty ? nil : result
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

    private static func cookieValue(inSetCookieHeader header: String) -> String? {
        let marker = ".ROBLOSECURITY="
        guard let range = header.range(of: marker, options: .caseInsensitive) else {
            return nil
        }
        let remainder = header[range.upperBound...]
        let end = remainder.firstIndex(where: {
            $0 == ";" || $0 == "," || $0.isWhitespace || $0.isNewline
        }) ?? remainder.endIndex
        var value = String(remainder[..<end])
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
            value = String(value.dropFirst().dropLast())
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.lowercased() != "deleted" else { return nil }
        return value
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
        canRetry: Bool = true,
        authRetry: Bool = true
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
        let activeCookie = robloxCookie.isEmpty ? cookie : robloxCookie
        if !activeCookie.isEmpty {
            request.setValue(".ROBLOSECURITY=\(activeCookie)", forHTTPHeaderField: "Cookie")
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

        let cookieUpdated = acceptCookieUpdate(from: http)

        if http.statusCode == 401 {
            if authRetry, cookieUpdated {
                return try await requestJSONValue(
                    url: url,
                    method: method,
                    body: body,
                    cookie: robloxCookie,
                    canRetry: canRetry,
                    authRetry: false
                )
            }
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
                cookie: robloxCookie,
                canRetry: false,
                authRetry: authRetry
            )
        }

        guard (200..<300).contains(http.statusCode) else {
            throw PresenceError.requestFailed
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    /// Roblox rotates the `.ROBLOSECURITY` cookie through `Set-Cookie`
    /// response headers; saving the new value keeps presence working without
    /// asking for a fresh cookie.
    @discardableResult
    private func acceptCookieUpdate(from response: HTTPURLResponse) -> Bool {
        var headers: [String] = []
        for (key, value) in response.allHeaderFields {
            guard let key = key as? String,
                  key.caseInsensitiveCompare("Set-Cookie") == .orderedSame,
                  let text = value as? String else {
                continue
            }
            headers.append(text)
        }

        for header in headers {
            guard let updated = Self.cookieValue(inSetCookieHeader: header),
                  updated != robloxCookie else {
                continue
            }
            robloxCookie = updated
            _ = ApiKeyManager.shared.set(key: Self.cookieKey, value: updated)
            return true
        }
        return false
    }
}
