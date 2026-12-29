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
    private static let pcCodeDefaultsKey = "UnoPCBridgeCode"
    private static let apiBaseURL = "https://uno-api-yymr.freemilk.app"
    private static let evadeUniverseID = 3647333358
    private static let evadeRootPlaceID = 9872472334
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
        let profile: GameProfile?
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
        let profile: GameProfile?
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

    private struct PCBridgeState: Equatable {
        let phase: String?
        let map: String?
        let mapOptions: [String]
        let timeLeft: Int?
        let result: String?
        let round: Int?
        let placeID: String?
        let serverID: String?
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

    private static var pcCode: String {
        (UserDefaults.standard.string(forKey: pcCodeDefaultsKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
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
    private var friendCache: (accountID: Int, ids: [Int], fetchedAt: Date)?
    private var friendPresenceCache: (
        accountID: Int,
        key: String,
        inServer: Int,
        inGame: Int,
        fetchedAt: Date
    )?
    private var thumbnailCache: [String: (url: String?, fetchedAt: Date)] = [:]
    private var externalAssetCache: [String: (path: String?, fetchedAt: Date)] = [:]
    private var pcBridgeState: PCBridgeState?
    private var pcBridgeWatching = false
    private var pcBridgeWatchGeneration = 0
    private var pcBridgeTimer: Timer?
    private var pcBridgeRefreshInFlight = false
    private var pcBridgeFailureCount = 0
    private var pcBridgeRoundEndsAt: Date?
    private var pcBridgePriorityKey: String?
    private var pcBridgeNextFetchAt = Date.distantPast
    private var lastSnapshot: (
        presence: RobloxPresence,
        context: PresenceContext,
        artwork: PresenceArtwork,
        accountID: Int,
        accountName: String
    )?

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 180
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
        lastSnapshot = nil
        stopPCBridgeWatch(clearState: true)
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
        let json = try await requestJSON(
            path: "v1/roblox/usernames",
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
        let json = try await requestJSON(
            path: "v1/roblox/users/authenticated",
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

        let json = try await requestJSON(
            path: "v1/roblox/presence/users",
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
                friendsInGame: 0,
                profile: nil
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
            friendsInGame: friends.inGame,
            profile: game?.profile
        )
    }

    /// Counts friends who are in the same game (or the same server) as the
    /// signed-in Roblox account. Returns zeros when the list can't be loaded.
    private func fetchFriendPresenceCounts(
        accountID: Int,
        myPresence: RobloxPresence,
        cookie: String
    ) async -> (inServer: Int, inGame: Int) {
        let now = Date()
        let key = [
            myPresence.serverID?.lowercased() ?? "",
            String(myPresence.universeID ?? 0),
            String(myPresence.rootPlaceID ?? 0)
        ].joined(separator: "|")
        if let cached = friendPresenceCache,
           cached.accountID == accountID,
           cached.key == key,
           now.timeIntervalSince(cached.fetchedAt) < 15 {
            return (cached.inServer, cached.inGame)
        }

        let friendIDs = await fetchFriendIDs(accountID: accountID, cookie: cookie)
        let limited = Array(friendIDs.prefix(Self.friendPresenceLimit))
        guard !limited.isEmpty else {
            friendPresenceCache = (accountID, key, 0, 0, now)
            return (0, 0)
        }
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

        friendPresenceCache = (accountID, key, inServer, inGame, now)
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

        do {
            let json = try await requestJSON(
                path: "v1/roblox/friends/\(accountID)?limit=200&sortOrder=Asc",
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
        guard let source = await thumbnailURL(
            cacheKey: "avatar:\(userID)",
            ttl: 3600,
            path: "v1/roblox/thumbnails/avatar?userId=\(userID)&size=150x150&format=Png&isCircular=true",
            cookie: cookie
        ) else {
            return nil
        }
        return await externalAsset(for: source)
    }

    private func gameIconAsset(universeID: Int?, cookie: String) async -> String? {
        guard let universeID else { return nil }
        guard let source = await thumbnailURL(
            cacheKey: "game:\(universeID)",
            ttl: 21600,
            path: "v1/roblox/thumbnails/game?universeId=\(universeID)&returnPolicy=PlaceHolder&size=512x512&format=Png&isCircular=false",
            cookie: cookie
        ) else {
            return nil
        }
        return await externalAsset(for: source)
    }

    private func thumbnailURL(
        cacheKey: String,
        ttl: TimeInterval,
        path: String,
        cookie: String
    ) async -> String? {
        let now = Date()
        if let cached = thumbnailCache[cacheKey],
           now.timeIntervalSince(cached.fetchedAt) < ttl {
            return cached.url
        }

        do {
            let json = try await requestJSON(
                path: path,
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
           now.timeIntervalSince(cached.fetchedAt) < 60 {
            return cached.details
        }

        do {
            let json = try await requestJSON(
                path: "v1/games/\(universeID)",
                method: "GET",
                body: nil,
                cookie: cookie
            )
            let live = json["live"] as? [String: Any] ?? [:]
            let game = json["game"] as? [String: Any] ?? [:]
            let profile = Self.parseProfile(
                game: game,
                liveName: live["name"] as? String
            )
            let rawGenre = live["genre"] as? String
            let genre = rawGenre?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rootPlaceID = (live["rootPlaceId"] as? Int)
                ?? (game["rootPlaceId"] as? Int)
            let details = GameDetails(
                name: live["name"] as? String,
                creatorName: live["creatorName"] as? String,
                playing: live["playing"] as? Int,
                rootPlaceID: rootPlaceID,
                genre: (genre?.isEmpty == false && genre?.caseInsensitiveCompare("All") != .orderedSame)
                    ? genre
                    : nil,
                visits: live["visits"] as? Int,
                favoritedCount: live["favoritedCount"] as? Int,
                maxPlayers: live["maxPlayers"] as? Int,
                ratingPercent: live["ratingPercent"] as? Int,
                profile: profile
            )
            gameCache[universeID] = (details, Date())
            return details
        } catch {
            return gameCache[universeID]?.details
        }
    }

    private static func parseProfile(
        game: [String: Any],
        liveName: String?
    ) -> GameProfile? {
        guard let rawSlug = game["slug"] as? String else { return nil }
        let slug = rawSlug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !slug.isEmpty else { return nil }

        let display = (game["displayName"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let tagline = (game["tagline"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var name = (display?.isEmpty == false) ? display! : (liveName ?? slug)
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = slug }
        return GameProfile(
            displayName: name,
            tagline: (tagline?.isEmpty == false) ? tagline : nil
        )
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
           now.timeIntervalSince(cached.fetchedAt) < 20 {
            return cached.servers[key]
        }

        do {
            let json = try await requestJSON(
                path: "v1/roblox/games/\(rootPlaceID)/servers?limit=100",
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

        do {
            let value = try await requestJSONValue(
                path: "v1/roblox/places/\(placeID)",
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

    private func startPCBridgeWatchIfNeeded() {
        guard !pcBridgeWatching else { return }
        pcBridgeWatching = true
        pcBridgeWatchGeneration += 1
        pcBridgeFailureCount = 0
        pcBridgeNextFetchAt = Date.distantPast
        let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPCBridgeIfNeeded()
            }
        }
        timer.tolerance = 0.15
        RunLoop.main.add(timer, forMode: .common)
        pcBridgeTimer = timer
        refreshPCBridgeIfNeeded()
    }

    private func stopPCBridgeWatch(clearState: Bool) {
        pcBridgeWatching = false
        pcBridgeWatchGeneration += 1
        pcBridgeTimer?.invalidate()
        pcBridgeTimer = nil
        pcBridgeFailureCount = 0
        pcBridgeNextFetchAt = Date.distantPast
        guard clearState else { return }
        pcBridgeState = nil
        pcBridgeRoundEndsAt = nil
        pcBridgePriorityKey = nil
    }

    private func refreshPCBridgeIfNeeded() {
        guard pcBridgeWatching, !pcBridgeRefreshInFlight else { return }
        guard Date() >= pcBridgeNextFetchAt else { return }
        let code = Self.pcCode
        guard !code.isEmpty else { return }
        let pollGen = pollGeneration
        let watchGen = pcBridgeWatchGeneration
        pcBridgeRefreshInFlight = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.pcBridgeRefreshInFlight = false }
            do {
                let state = try await self.fetchPCBridgeState(code: code)
                guard self.pollGeneration == pollGen,
                      self.pcBridgeWatchGeneration == watchGen,
                      self.pcBridgeWatching else {
                    return
                }
                self.pcBridgeFailureCount = 0
                let now = Date()
                let changed: Bool
                if let state {
                    changed = self.pcBridgeState != state
                    self.pcBridgeState = state
                    self.pcBridgeNextFetchAt = now
                    if let snapshot = self.lastSnapshot,
                       let bridgeServer = state.serverID, !bridgeServer.isEmpty,
                       let presenceServer = snapshot.presence.serverID,
                       !presenceServer.isEmpty,
                       bridgeServer.caseInsensitiveCompare(presenceServer) != .orderedSame {
                        self.refreshNow()
                    }
                } else {
                    changed = self.pcBridgeState != nil
                    self.pcBridgeState = nil
                    self.pcBridgeRoundEndsAt = nil
                    self.pcBridgePriorityKey = nil
                    self.pcBridgeNextFetchAt = now.addingTimeInterval(3)
                }
                if changed, let snapshot = self.lastSnapshot {
                    self.apply(
                        snapshot.presence,
                        context: snapshot.context,
                        artwork: snapshot.artwork,
                        accountID: snapshot.accountID,
                        accountName: snapshot.accountName
                    )
                }
            } catch {
                guard self.pollGeneration == pollGen,
                      self.pcBridgeWatchGeneration == watchGen,
                      self.pcBridgeWatching else {
                    return
                }
                self.pcBridgeFailureCount += 1
                self.pcBridgeNextFetchAt = Date().addingTimeInterval(2)
                guard self.pcBridgeFailureCount >= 4, self.pcBridgeState != nil else {
                    return
                }
                self.pcBridgeState = nil
                self.pcBridgeRoundEndsAt = nil
                self.pcBridgePriorityKey = nil
                if let snapshot = self.lastSnapshot {
                    self.apply(
                        snapshot.presence,
                        context: snapshot.context,
                        artwork: snapshot.artwork,
                        accountID: snapshot.accountID,
                        accountName: snapshot.accountName
                    )
                }
            }
        }
    }

    private func fetchPCBridgeState(code: String) async throws -> PCBridgeState? {
        guard var components = URLComponents(string: "\(Self.apiBaseURL)/v1/pc/roblox") else {
            throw PresenceError.requestFailed
        }
        components.queryItems = [URLQueryItem(name: "code", value: code)]
        guard let url = components.url else { throw PresenceError.requestFailed }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 3
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PresenceError.requestFailed
        }
        let online = (json["online"] as? NSNumber)?.boolValue ?? false
        let playing = (json["playing"] as? NSNumber)?.boolValue ?? false
        guard online, playing else { return nil }
        let app = (json["app"] as? String)?.lowercased()
        guard app == nil || app == "evade" else { return nil }
        let phase = (json["phase"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let map = (json["map"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawOptions = json["mapOptions"] as? [String] ?? []
        let options = rawOptions
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let result = (json["result"] as? String)?.lowercased()
        return PCBridgeState(
            phase: (phase?.isEmpty == false) ? phase : nil,
            map: (map?.isEmpty == false) ? map : nil,
            mapOptions: Array(options.prefix(6)),
            timeLeft: Self.intValue(json["timeLeft"]),
            result: (result == "survived" || result == "downed") ? result : nil,
            round: Self.intValue(json["round"]),
            placeID: Self.stringValue(json["placeId"]),
            serverID: Self.stringValue(json["serverId"])
        )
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

        lastSnapshot = (presence, context, artwork, accountID, accountName)

        let profileURL = "\(Self.profileBaseURL)\(accountID)/profile"
        let details: String
        let state: String?
        let detailsURL: String?
        let stateURL: String?
        var buttonLabels: [String] = []
        var buttonURLs: [String] = []
        var statusDisplayType = 0

        let rootPlaceID = context.rootPlaceID ?? presence.rootPlaceID
        let knownGame = RobloxKnownGames.game(universeID: presence.universeID)
            ?? RobloxKnownGames.game(rootPlaceID: rootPlaceID)
        let isEvade = presence.type == 2 && (
            presence.universeID == Self.evadeUniverseID
                || rootPlaceID == Self.evadeRootPlaceID
                || presence.placeID == Self.evadeRootPlaceID
                || knownGame?.slug == "evade"
        )
        if isEvade, !Self.pcCode.isEmpty {
            startPCBridgeWatchIfNeeded()
        } else {
            stopPCBridgeWatch(clearState: true)
        }
        var activeBridge: PCBridgeState?
        if isEvade, let bridge = pcBridgeState {
            if let bridgeServer = bridge.serverID, !bridgeServer.isEmpty,
               let presenceServer = presence.serverID, !presenceServer.isEmpty,
               bridgeServer.caseInsensitiveCompare(presenceServer) != .orderedSame {
                activeBridge = nil
            } else {
                activeBridge = bridge
            }
        }
        let bridgeKey: String? = activeBridge.map { bridge in
            [
                bridge.phase ?? "",
                bridge.map ?? "",
                bridge.result ?? "",
                bridge.mapOptions.joined(separator: ","),
                bridge.round.map { String($0) } ?? ""
            ].joined(separator: "|")
        }
        let bridgeChanged = bridgeKey != pcBridgePriorityKey
        pcBridgePriorityKey = bridgeKey
        var bridgeCountdownEnd: Date?
        if let activeBridge,
           (activeBridge.phase == nil || activeBridge.phase == "voting" || activeBridge.phase == "playing") {
            if let timeLeft = activeBridge.timeLeft, timeLeft > 0 {
                let candidate = Date().addingTimeInterval(TimeInterval(timeLeft))
                if let existing = pcBridgeRoundEndsAt,
                   abs(existing.timeIntervalSince(candidate)) <= 12 {
                    bridgeCountdownEnd = existing
                } else {
                    pcBridgeRoundEndsAt = candidate
                    bridgeCountdownEnd = candidate
                }
            } else if activeBridge.phase == "playing" || activeBridge.phase == nil,
                      let existing = pcBridgeRoundEndsAt,
                      existing > Date() {
                bridgeCountdownEnd = existing
            } else {
                pcBridgeRoundEndsAt = nil
            }
        } else {
            pcBridgeRoundEndsAt = nil
        }

        switch presence.type {
        case 2:
            let rawName = (presence.gameName ?? context.gameName ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let profile = context.profile
            let gameTitle = knownGame?.displayName
                ?? profile?.displayName
                ?? (rawName.isEmpty ? "A Roblox game" : rawName)
            let mapName = RobloxKnownGames.modeLabel(
                placeName: context.mapName,
                gameTitle: gameTitle,
                knownGame: knownGame
            )
            if let activeBridge {
                let scene = Self.bridgeText(activeBridge)
                details = Self.clamped(scene.details, 128)
                state = Self.clamped(scene.state, 128)
            } else {
                if let mapName, !mapName.isEmpty {
                    details = Self.clamped("\(gameTitle) · \(mapName)", 128)
                } else {
                    details = Self.clamped(gameTitle, 128)
                }

                var parts: [String] = []
                if let server = context.server {
                    parts.append("\(server.playing)/\(server.maxPlayers) in server")
                    if let fps = server.fps, fps > 0 {
                        parts.append("\(Int(fps.rounded())) FPS")
                    }
                }
                if let playing = context.totalPlaying, playing > 0 {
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
                state = Self.joined(parts, limit: 128)
            }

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
        let identityChanged = currentActivityIdentity != identity
        if identityChanged {
            currentActivityIdentity = identity
            currentStartedAt = Date()
        }
        let startedAt = currentStartedAt ?? Date()

        var activity: [String: Any] = [
            "name": "Roblox",
            "type": 0,
            "application_id": Self.robloxApplicationID,
            "platform": DiscordPlatformIndicator.current.activityPlatform,
            "details": details
        ]
        var timestamps: [String: Int] = [:]
        if activeBridge != nil, let end = bridgeCountdownEnd {
            timestamps["end"] = Int(end.timeIntervalSince1970 * 1000)
        } else {
            timestamps["start"] = Int(startedAt.timeIntervalSince1970 * 1000)
        }
        activity["timestamps"] = timestamps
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
            displayed: displayed,
            priority: (identityChanged || bridgeChanged) ? .high : .low
        )
    }

    private static func bridgeText(_ bridge: PCBridgeState) -> (details: String, state: String) {
        let phase = (bridge.phase ?? "playing").lowercased()
        let map = bridge.map?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMap = (map?.isEmpty == false) ? map : nil
        switch phase {
        case "voting":
            let options = bridge.mapOptions.filter { !$0.isEmpty }
            let text = options.isEmpty
                ? "Voting for the next map"
                : "Voting: " + options.joined(separator: " · ")
            return ("Evade · Map Vote", text)
        case "results":
            let details = cleanMap.map { "Evade · \($0)" } ?? "Evade · Round Results"
            let state: String
            if bridge.result == "survived" {
                state = "Survived the round"
            } else if bridge.result == "downed" {
                state = "Downed"
            } else {
                state = "Round complete"
            }
            return (details, state)
        case "menu":
            return ("Evade", "In the main menu")
        default:
            let details = cleanMap.map { "Evade · \($0)" } ?? "Evade"
            let state: String
            if let round = bridge.round, round > 0 {
                state = "Round \(round) in progress"
            } else {
                state = "Round in progress"
            }
            return (details, state)
        }
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let number = raw as? NSNumber { return number.intValue }
        if let value = raw as? Int { return value }
        return nil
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
        path: String,
        method: String,
        body: [String: Any]?,
        cookie: String
    ) async throws -> [String: Any] {
        let value = try await requestJSONValue(
            path: path,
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
        path: String,
        method: String,
        body: [String: Any]?,
        cookie: String
    ) async throws -> Any {
        let normalized = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard let result = try await directFallback(
            path: normalized,
            method: method,
            body: body,
            cookie: cookie
        ) else {
            throw PresenceError.requestFailed
        }
        return result
    }

    private func directFallback(
        path: String,
        method: String,
        body: [String: Any]?,
        cookie: String
    ) async throws -> Any? {
        if path.hasPrefix("v1/games/") {
            let rest = String(path.dropFirst("v1/games/".count))
            let segments = rest.split(separator: "/").map(String.init)
            guard segments.count == 1, let universeID = Int(segments[0]) else {
                return nil
            }
            return try await directGameFallback(universeID: universeID, cookie: cookie)
        }
        guard path.hasPrefix("v1/roblox/") else { return nil }
        let rest = String(path.dropFirst("v1/roblox/".count))
        let queryIndex = rest.firstIndex(of: "?")
        let route = queryIndex.map { String(rest[..<$0]) } ?? rest
        let query = queryIndex.map { String(rest[rest.index(after: $0)...]) } ?? ""
        let segments = route.split(separator: "/").map(String.init)
        var urlString: String?
        if route == "usernames" {
            urlString = "https://users.roblox.com/v1/usernames/users"
        } else if route == "users/authenticated" {
            urlString = "https://users.roblox.com/v1/users/authenticated"
        } else if route == "presence/users" {
            urlString = "https://presence.roblox.com/v1/presence/users"
        } else if segments.count == 2, segments[0] == "friends" {
            urlString = "https://friends.roblox.com/v1/users/\(segments[1])/friends"
                + (query.isEmpty ? "" : "?\(query)")
        } else if route == "thumbnails/avatar" {
            urlString = "https://thumbnails.roblox.com/v1/users/avatar-headshot?"
                + query.replacingOccurrences(of: "userId=", with: "userIds=")
        } else if route == "thumbnails/game" {
            urlString = "https://thumbnails.roblox.com/v1/games/icons?"
                + query.replacingOccurrences(of: "universeId=", with: "universeIds=")
        } else if segments.count == 3, segments[0] == "games", segments[2] == "servers" {
            let limitQuery = query.contains("limit=") ? query : "limit=100"
            urlString = "https://games.roblox.com/v1/games/\(segments[1])/servers/Public?\(limitQuery)"
        } else if segments.count == 2, segments[0] == "places" {
            urlString = "https://games.roblox.com/v1/games/multiget-place-details?placeIds=\(segments[1])"
        } else if segments.count == 2, segments[0] == "games", let universeID = Int(segments[1]) {
            return try await directGameFallback(universeID: universeID, cookie: cookie)
        }
        guard let urlString else { return nil }
        return try await directRobloxRequest(
            urlString: urlString,
            method: method,
            body: body,
            cookie: cookie
        )
    }

    private func directGameFallback(
        universeID: Int,
        cookie: String
    ) async throws -> Any {
        let raw = try await directRobloxRequest(
            urlString: "https://games.roblox.com/v1/games?universeIds=\(universeID)",
            method: "GET",
            body: nil,
            cookie: cookie
        ) as? [String: Any] ?? [:]
        let rows = raw["data"] as? [[String: Any]] ?? []
        guard let first = rows.first else {
            throw PresenceError.requestFailed
        }

        var rating: Int?
        if let votes = try? await directRobloxRequest(
            urlString: "https://games.roblox.com/v1/games/votes?universeIds=\(universeID)",
            method: "GET",
            body: nil,
            cookie: cookie
        ) as? [String: Any],
           let voteRows = votes["data"] as? [[String: Any]] {
            let row = voteRows.first(where: { ($0["id"] as? Int) == universeID }) ?? voteRows.first
            if let up = row?["upVotes"] as? Int,
               let down = row?["downVotes"] as? Int,
               up + down > 0 {
                rating = Int((Double(up) / Double(up + down) * 100).rounded())
            }
        }

        let rawGenre = (first["genre_l2"] as? String)
            ?? (first["genre_l1"] as? String)
            ?? (first["genre"] as? String)
        let genre = rawGenre?.trimmingCharacters(in: .whitespacesAndNewlines)

        var live: [String: Any] = [
            "universeId": first["id"] as? Int ?? universeID,
            "name": first["name"] as? String ?? "",
            "creatorName": (first["creator"] as? [String: Any])?["name"] as? String ?? "",
            "playing": first["playing"] as? Int ?? 0,
            "visits": first["visits"] as? Int ?? 0,
            "favoritedCount": first["favoritedCount"] as? Int ?? 0,
            "maxPlayers": first["maxPlayers"] as? Int ?? 0
        ]
        if let rootPlaceID = first["rootPlaceId"] as? Int {
            live["rootPlaceId"] = rootPlaceID
        }
        if let genre, !genre.isEmpty, genre.caseInsensitiveCompare("All") != .orderedSame {
            live["genre"] = genre
        }
        if let rating {
            live["ratingPercent"] = rating
        }

        var game: [String: Any] = ["universeId": universeID]
        if let rootPlaceID = first["rootPlaceId"] as? Int {
            game["rootPlaceId"] = rootPlaceID
        }
        if let profile = Self.fallbackGameProfile(universeID: universeID) {
            for (key, value) in profile {
                game[key] = value
            }
        } else {
            game["displayName"] = first["name"] as? String ?? ""
        }
        return ["game": game, "live": live]
    }

    private static func fallbackGameProfile(universeID: Int) -> [String: Any]? {
        RobloxKnownGames.profile(universeID: universeID)
    }

    private func directRobloxRequest(
        urlString: String,
        method: String,
        body: [String: Any]?,
        cookie: String,
        csrfRetry: Bool = true
    ) async throws -> Any {
        guard let url = URL(string: urlString) else {
            throw PresenceError.requestFailed
        }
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
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PresenceError.requestFailed
        }
        if http.statusCode == 401 {
            if let updated = Self.rotatedCookie(from: http), updated != robloxCookie {
                robloxCookie = updated
                _ = ApiKeyManager.shared.set(key: Self.cookieKey, value: updated)
            }
            throw PresenceError.invalidCookie
        }
        if http.statusCode == 403,
           csrfRetry,
           let token = http.value(forHTTPHeaderField: "x-csrf-token")
               ?? http.value(forHTTPHeaderField: "X-CSRF-TOKEN"),
           !token.isEmpty {
            var retryRequest = request
            retryRequest.setValue(token, forHTTPHeaderField: "X-CSRF-TOKEN")
            let (retryData, retryResponse) = try await session.data(for: retryRequest)
            guard let retryHttp = retryResponse as? HTTPURLResponse,
                  (200..<300).contains(retryHttp.statusCode) else {
                throw PresenceError.requestFailed
            }
            if let updated = Self.rotatedCookie(from: retryHttp), updated != robloxCookie {
                robloxCookie = updated
                _ = ApiKeyManager.shared.set(key: Self.cookieKey, value: updated)
            }
            return try JSONSerialization.jsonObject(with: retryData)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw PresenceError.requestFailed
        }
        if let updated = Self.rotatedCookie(from: http), updated != robloxCookie {
            robloxCookie = updated
            _ = ApiKeyManager.shared.set(key: Self.cookieKey, value: updated)
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func rotatedCookie(from response: HTTPURLResponse) -> String? {
        let marker = ".ROBLOSECURITY="
        for (key, value) in response.allHeaderFields {
            guard let key = key as? String,
                  key.caseInsensitiveCompare("Set-Cookie") == .orderedSame,
                  let header = value as? String,
                  let range = header.range(of: marker, options: .caseInsensitive) else {
                continue
            }
            let remainder = header[range.upperBound...]
            let end = remainder.firstIndex(where: {
                $0 == ";" || $0 == "," || $0.isWhitespace || $0.isNewline
            }) ?? remainder.endIndex
            var cookieValue = String(remainder[..<end])
            if cookieValue.hasPrefix("\""), cookieValue.hasSuffix("\""), cookieValue.count >= 2 {
                cookieValue = String(cookieValue.dropFirst().dropLast())
            }
            cookieValue = cookieValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cookieValue.isEmpty, cookieValue.lowercased() != "deleted" {
                return cookieValue
            }
        }
        return nil
    }
}
