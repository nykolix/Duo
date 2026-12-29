import Combine
import Foundation

struct DiscordFallGuysPresencePreview: Equatable {
    let title: String
    let state: String
    let iconURL: URL?
    let statusLine: String?
    let startedAt: Date?
    let countdownEndsAt: Date?
    let linkURL: URL?
}

/// Polls Steam and the Uno PC bridge for Fall Guys and shows an enhanced
/// rich presence while it is running on PC.
@MainActor
final class DiscordFallGuysPresence: ObservableObject {
    static let shared = DiscordFallGuysPresence()

    private static let profileDefaultsKey = "UnoSteamProfile"
    private static let pcCodeDefaultsKey = "UnoPCBridgeCode"
    private static let sessionStartDefaultsKey = "UnoFallGuysSessionStart"
    private static let apiKeyName = "STEAM_API_KEY"
    private static let apiBaseURL = "https://uno-api-yymr.freemilk.app"
    private static let fallGuysAppID = "1097150"
    private static let fallGuysApplicationID = "742897755160313986"
    private static let fallGuysStoreURL = "https://store.steampowered.com/app/1097150/"
    private static let epicStoreURL = "https://store.epicgames.com/p/fall-guys"
    private static let fallGuysImageURL = "https://cdn.cloudflare.steamstatic.com/steam/apps/1097150/header.jpg"
    private static let pollInterval: TimeInterval = 2
    private static let playerCountTTL: TimeInterval = 15
    private static let statsTTL: TimeInterval = 300

    private enum FallGuysError: LocalizedError {
        case missingProfile
        case missingKey
        case invalidKey
        case profileNotFound
        case requestFailed

        var errorDescription: String? {
            switch self {
            case .missingProfile:
                return "Add your PC code or Steam profile to show Fall Guys."
            case .missingKey:
                return "Add your Steam Web API key in API keys."
            case .invalidKey:
                return "Steam API key is invalid."
            case .profileNotFound:
                return "Couldn't find that Steam profile."
            case .requestFailed:
                return "Couldn't load Fall Guys presence."
            }
        }
    }

    private struct PlayerStats {
        let playtimeMinutes: Int?
        let achievementsUnlocked: Int?
        let achievementsTotal: Int?
    }

    private enum MatchPhase: String {
        case lobby
        case matchmaking
        case joining
        case preparing
        case playing
        case leaderboard
        case picking
        case results
    }

    private struct PCBridgeState {
        let online: Bool
        let playing: Bool
        let phase: MatchPhase?
        let map: String?
        let players: Int?
        let alive: Int?
        let qualified: Int?
        let qualify: Int?
        let final: Bool
        let round: Int?
        let timeLeft: Int?
        let localResult: String?
        let position: Int?
    }

    @Published private(set) var status = ""
    @Published private(set) var preview: DiscordFallGuysPresencePreview?
    private(set) var isActive = false
    var onActiveChange: ((Bool) -> Void)?

    var isConfigured: Bool {
        !Self.pcCode.isEmpty || !Self.profileInput.isEmpty
    }

    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var pollGeneration = 0
    private var isPolling = false
    private var pendingPoll = false
    private var resolvedInput: String?
    private var resolvedSteamID: String?
    private var personaName: String?
    private var profileURLString: String?
    private var currentActivitySignature: String?
    private var sessionStartedAt: Date?
    private var playerCount: Int?
    private var playerCountFetchedAt: Date?
    private var matchPhase: MatchPhase?
    private var matchMap: String?
    private var matchPlayers: Int?
    private var matchAlive: Int?
    private var matchQualified: Int?
    private var matchQualify: Int?
    private var matchFinal = false
    private var matchRound: Int?
    private var matchTimeLeft: Int?
    private var matchLocalResult: String?
    private var matchPosition: Int?
    private var roundEndsAt: Date?
    private var statsSteamID: String?
    private var stats: PlayerStats?
    private var statsFetchedAt: Date?

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    private init() {}

    private static var profileInput: String {
        (UserDefaults.standard.string(forKey: profileDefaultsKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static var pcCode: String {
        (UserDefaults.standard.string(forKey: pcCodeDefaultsKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
    }

    func start() {
        guard timer == nil else { return }
        startTimer()
        poll()
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        refreshTask?.cancel()
        refreshTask = nil
        pollGeneration += 1
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
        pendingPoll = false
        clearActivity(clearSession: true)
        setStatus("")
    }

    func refreshNow() {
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
            self?.refreshNow()
        }
    }

    func resendActivity() {
        guard currentActivitySignature != nil || preview != nil else { return }
        currentActivitySignature = nil
        applyCurrentActivity()
        if isPolling {
            pendingPoll = true
        } else {
            poll()
        }
    }

    private func poll() {
        guard !isPolling else { return }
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
                let code = Self.pcCode
                let steamInput = Self.profileInput
                guard !code.isEmpty || !steamInput.isEmpty else {
                    self.clearActivity(clearSession: true)
                    self.setStatus(FallGuysError.missingProfile.errorDescription ?? "")
                    return
                }
                if !code.isEmpty {
                    if let bridge = try? await self.fetchPCBridge(
                        code: code,
                        generation: generation
                    ) {
                        guard self.pollGeneration == generation else { return }
                        if bridge.playing {
                            await self.applyPCBridgeState(bridge, generation: generation)
                            return
                        }
                        self.clearMatchInfo()
                        if steamInput.isEmpty {
                            self.clearActivity(clearSession: true)
                            self.setStatus(
                                bridge.online
                                    ? "PC bridge connected. Launch Fall Guys to go live."
                                    : "Start the Uno Fall Guys bridge on your PC."
                            )
                            return
                        }
                    } else if steamInput.isEmpty {
                        guard self.pollGeneration == generation else { return }
                        self.clearMatchInfo()
                        self.clearActivity(clearSession: true)
                        self.setStatus("Couldn't reach the Uno PC bridge. Check your connection.")
                        return
                    } else {
                        self.clearMatchInfo()
                    }
                }
                let key = (ApiKeyManager.shared.get(key: Self.apiKeyName) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if key.isEmpty {
                    try await self.pollPublicProfile(
                        input: steamInput,
                        generation: generation
                    )
                } else {
                    try await self.pollSteamAPI(
                        input: steamInput,
                        key: key,
                        generation: generation
                    )
                }
            } catch let error as FallGuysError {
                guard self.pollGeneration == generation else { return }
                if case .requestFailed = error {
                    self.setStatus(error.errorDescription ?? "Couldn't load Fall Guys presence.")
                } else {
                    self.clearActivity(clearSession: true)
                    self.setStatus(error.errorDescription ?? "Couldn't load Fall Guys presence.")
                }
            } catch {
                guard self.pollGeneration == generation else { return }
                self.setStatus("Couldn't load Fall Guys presence.")
            }
        }
    }

    private func fetchPCBridge(code: String, generation: Int) async throws -> PCBridgeState {
        guard var components = URLComponents(string: "\(Self.apiBaseURL)/v1/pc/presence") else {
            throw FallGuysError.requestFailed
        }
        components.queryItems = [URLQueryItem(name: "code", value: code)]
        guard let url = components.url else { throw FallGuysError.requestFailed }
        let json = try await fetchJSON(url: url, key: nil)
        guard pollGeneration == generation else { throw FallGuysError.requestFailed }
        let online = (json["online"] as? NSNumber)?.boolValue ?? false
        let playing = (json["playing"] as? NSNumber)?.boolValue ?? false
        let map = (json["map"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let phaseRaw = (json["phase"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let resultRaw = (json["localResult"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return PCBridgeState(
            online: online,
            playing: playing,
            phase: phaseRaw.flatMap(MatchPhase.init(rawValue:)),
            map: (map?.isEmpty == false) ? map : nil,
            players: Self.intValue(json["players"]),
            alive: Self.intValue(json["alive"]),
            qualified: Self.intValue(json["qualified"]),
            qualify: Self.intValue(json["qualify"]),
            final: (json["final"] as? NSNumber)?.boolValue ?? false,
            round: Self.intValue(json["round"]),
            timeLeft: Self.intValue(json["timeLeft"]),
            localResult: (resultRaw == "qualified" || resultRaw == "eliminated") ? resultRaw : nil,
            position: Self.intValue(json["position"])
        )
    }

    private func applyPCBridgeState(
        _ bridge: PCBridgeState,
        generation: Int
    ) async {
        matchPhase = bridge.phase
        matchMap = bridge.map
        matchPlayers = bridge.players
        matchAlive = bridge.alive
        matchQualified = bridge.qualified
        matchQualify = bridge.qualify
        matchFinal = bridge.final
        matchRound = bridge.round
        matchTimeLeft = bridge.timeLeft
        matchLocalResult = bridge.localResult
        matchPosition = bridge.position
        if bridge.phase == .playing, let timeLeft = bridge.timeLeft, timeLeft > 0 {
            let candidate = Date().addingTimeInterval(TimeInterval(timeLeft))
            if let existing = roundEndsAt,
               abs(existing.timeIntervalSince(candidate)) <= 12 {
                // Keep the anchored countdown to avoid drifting between polls.
            } else {
                roundEndsAt = candidate
            }
        } else {
            roundEndsAt = nil
        }
        let startedAt = beginSessionIfNeeded()
        await refreshPlayerCountIfNeeded()
        guard pollGeneration == generation else { return }
        applyFallGuysActivity(startedAt: startedAt)
    }

    private func clearMatchInfo() {
        matchPhase = nil
        matchMap = nil
        matchPlayers = nil
        matchAlive = nil
        matchQualified = nil
        matchQualify = nil
        matchFinal = false
        matchRound = nil
        matchTimeLeft = nil
        matchLocalResult = nil
        matchPosition = nil
        roundEndsAt = nil
    }

    private func pollSteamAPI(
        input: String,
        key: String,
        generation: Int
    ) async throws {
        let steamID = try await resolveSteamID(input: input, key: key)
        guard pollGeneration == generation else { return }
        let player = try await fetchPlayerSummary(steamID: steamID, key: key)
        guard pollGeneration == generation else { return }
        let visibility = (player["communityvisibilitystate"] as? NSNumber)?.intValue ?? 3
        let profileURL = player["profileurl"] as? String
        if let profileURL, !profileURL.isEmpty {
            profileURLString = profileURL
        }
        try await applyGameState(
            steamID: steamID,
            personaName: player["personaname"] as? String,
            profileURL: profileURL,
            gameID: Self.stringValue(player["gameid"]),
            gameName: (player["gameextrainfo"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            profilePrivate: visibility != 3,
            key: key,
            generation: generation
        )
    }

    private func pollPublicProfile(
        input: String,
        generation: Int
    ) async throws {
        guard let urlString = Self.xmlProfileURLString(from: input),
              let url = URL(string: urlString) else {
            throw FallGuysError.profileNotFound
        }
        let xml = try await fetchXML(url: url)
        guard pollGeneration == generation else { return }
        guard let steamID = Self.xmlTag("steamID64", in: xml) else {
            throw FallGuysError.profileNotFound
        }
        resolvedInput = input
        resolvedSteamID = steamID
        let game = Self.xmlInGame(from: xml)
        let persona = Self.xmlTag("steamID", in: xml)
        let profileURL = "https://steamcommunity.com/profiles/\(steamID)"
        profileURLString = profileURL
        try await applyGameState(
            steamID: steamID,
            personaName: persona,
            profileURL: profileURL,
            gameID: game.gameID,
            gameName: game.gameName,
            profilePrivate: (Self.xmlTag("privacyState", in: xml) ?? "public") != "public",
            key: nil,
            generation: generation
        )
    }

    private func applyGameState(
        steamID: String,
        personaName: String?,
        profileURL: String?,
        gameID: String?,
        gameName: String?,
        profilePrivate: Bool,
        key: String?,
        generation: Int
    ) async throws {
        let playingFallGuys = gameID == Self.fallGuysAppID ||
            (gameName?.lowercased().contains("fall guys") == true)

        if !playingFallGuys {
            clearActivity(clearSession: true)
            if let gameName, !gameName.isEmpty {
                setStatus("Playing \(gameName) on Steam.")
            } else if profilePrivate {
                setStatus("Make your Steam profile public to show Fall Guys.")
            } else {
                setStatus("Not playing Fall Guys.")
            }
            return
        }

        self.personaName = personaName
        if let profileURL, !profileURL.isEmpty {
            profileURLString = profileURL
        }
        resolvedSteamID = steamID
        let startedAt = beginSessionIfNeeded()
        await refreshLiveStats(steamID: steamID, key: key)
        guard pollGeneration == generation else { return }
        applyFallGuysActivity(startedAt: startedAt)
    }

    private func resolveSteamID(input: String, key: String) async throws -> String {
        if resolvedInput == input, let resolvedSteamID, !resolvedSteamID.isEmpty {
            return resolvedSteamID
        }
        resolvedInput = input
        resolvedSteamID = nil

        if let direct = Self.directSteamID(from: input) {
            resolvedSteamID = direct
            return direct
        }
        guard let vanity = Self.vanityName(from: input) else {
            throw FallGuysError.profileNotFound
        }
        guard var components = URLComponents(
            string: "https://api.steampowered.com/ISteamUser/ResolveVanityURL/v1/"
        ) else {
            throw FallGuysError.requestFailed
        }
        components.queryItems = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "vanityurl", value: vanity)
        ]
        guard let url = components.url else { throw FallGuysError.requestFailed }
        let json = try await fetchJSON(url: url, key: key)
        guard let response = json["response"] as? [String: Any],
              let success = (response["success"] as? NSNumber)?.intValue,
              success == 1,
              let steamID = response["steamid"] as? String,
              !steamID.isEmpty else {
            throw FallGuysError.profileNotFound
        }
        resolvedSteamID = steamID
        return steamID
    }

    private func fetchPlayerSummary(
        steamID: String,
        key: String
    ) async throws -> [String: Any] {
        guard var components = URLComponents(
            string: "https://api.steampowered.com/ISteamUser/GetPlayerSummaries/v2/"
        ) else {
            throw FallGuysError.requestFailed
        }
        components.queryItems = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "steamids", value: steamID)
        ]
        guard let url = components.url else { throw FallGuysError.requestFailed }
        let json = try await fetchJSON(url: url, key: key)
        guard let response = json["response"] as? [String: Any],
              let players = response["players"] as? [[String: Any]],
              let player = players.first else {
            throw FallGuysError.profileNotFound
        }
        return player
    }

    private func refreshLiveStats(steamID: String, key: String?) async {
        await refreshPlayerCountIfNeeded()

        guard let key, !key.isEmpty else { return }
        let now = Date()
        let statsFresh = statsSteamID == steamID &&
            statsFetchedAt != nil &&
            now.timeIntervalSince(statsFetchedAt ?? .distantPast) < Self.statsTTL
        if statsFresh { return }

        let owned = try? await fetchPlaytimeMinutes(steamID: steamID, key: key)
        let achievements = try? await fetchAchievements(steamID: steamID, key: key)
        if owned != nil || achievements != nil {
            stats = PlayerStats(
                playtimeMinutes: owned ?? stats?.playtimeMinutes,
                achievementsUnlocked: achievements?.unlocked ?? stats?.achievementsUnlocked,
                achievementsTotal: achievements?.total ?? stats?.achievementsTotal
            )
            statsSteamID = steamID
            statsFetchedAt = Date()
        }
    }

    private func refreshPlayerCountIfNeeded() async {
        let now = Date()
        if playerCount == nil ||
            playerCountFetchedAt == nil ||
            now.timeIntervalSince(playerCountFetchedAt ?? .distantPast) >= Self.playerCountTTL {
            if let count = try? await fetchPlayerCount() {
                playerCount = count
                playerCountFetchedAt = Date()
            }
        }
    }

    private func fetchPlayerCount() async throws -> Int {
        guard let url = URL(
            string: "https://api.steampowered.com/ISteamUserStats/GetNumberOfCurrentPlayers/v1/?appid=\(Self.fallGuysAppID)"
        ) else {
            throw FallGuysError.requestFailed
        }
        let json = try await fetchJSON(url: url, key: nil)
        guard let response = json["response"] as? [String: Any],
              let count = (response["player_count"] as? NSNumber)?.intValue else {
            throw FallGuysError.requestFailed
        }
        return count
    }

    private func fetchPlaytimeMinutes(
        steamID: String,
        key: String
    ) async throws -> Int? {
        guard var components = URLComponents(
            string: "https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/"
        ) else {
            throw FallGuysError.requestFailed
        }
        components.queryItems = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "steamid", value: steamID),
            URLQueryItem(name: "include_appinfo", value: "0"),
            URLQueryItem(name: "include_played_free_games", value: "1"),
            URLQueryItem(name: "appids_filter[0]", value: Self.fallGuysAppID)
        ]
        guard let url = components.url else { throw FallGuysError.requestFailed }
        let json = try await fetchJSON(url: url, key: key)
        guard let response = json["response"] as? [String: Any],
              let games = response["games"] as? [[String: Any]],
              let game = games.first(where: {
                  (($0["appid"] as? NSNumber)?.intValue) == Int(Self.fallGuysAppID)
              }) ?? games.first else {
            return nil
        }
        return (game["playtime_forever"] as? NSNumber)?.intValue
    }

    private func fetchAchievements(
        steamID: String,
        key: String
    ) async throws -> (unlocked: Int, total: Int)? {
        guard var components = URLComponents(
            string: "https://api.steampowered.com/ISteamUserStats/GetPlayerAchievements/v1/"
        ) else {
            throw FallGuysError.requestFailed
        }
        components.queryItems = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "steamid", value: steamID),
            URLQueryItem(name: "appid", value: Self.fallGuysAppID),
            URLQueryItem(name: "l", value: "english")
        ]
        guard let url = components.url else { throw FallGuysError.requestFailed }
        let json = try await fetchJSON(url: url, key: key)
        guard let statsObject = json["playerstats"] as? [String: Any],
              let achievements = statsObject["achievements"] as? [[String: Any]],
              !achievements.isEmpty else {
            return nil
        }
        let unlocked = achievements.filter {
            (($0["achieved"] as? NSNumber)?.intValue ?? 0) == 1
        }.count
        return (unlocked, achievements.count)
    }

    private func fetchXML(url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue("Uno/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FallGuysError.requestFailed
        }
        if http.statusCode == 404 {
            throw FallGuysError.profileNotFound
        }
        guard (200..<300).contains(http.statusCode) else {
            throw FallGuysError.requestFailed
        }
        guard let xml = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            throw FallGuysError.requestFailed
        }
        return xml
    }

    private func fetchJSON(url: URL, key: String?) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Uno/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FallGuysError.requestFailed
        }
        if http.statusCode == 403 || http.statusCode == 401 {
            throw key == nil ? FallGuysError.requestFailed : FallGuysError.invalidKey
        }
        guard (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FallGuysError.requestFailed
        }
        return json
    }

    private func beginSessionIfNeeded() -> Date {
        if let sessionStartedAt { return sessionStartedAt }
        if let stored = UserDefaults.standard.object(forKey: Self.sessionStartDefaultsKey) as? Double,
           stored > 0 {
            let date = Date(timeIntervalSince1970: stored)
            if Date().timeIntervalSince(date) < 12 * 60 * 60 {
                sessionStartedAt = date
                return date
            }
        }
        let now = Date()
        sessionStartedAt = now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.sessionStartDefaultsKey)
        return now
    }

    private func clearSession() {
        sessionStartedAt = nil
        UserDefaults.standard.removeObject(forKey: Self.sessionStartDefaultsKey)
    }

    private func applyFallGuysActivity(startedAt: Date) {
        let text = Self.presenceText(
            phase: matchPhase,
            map: matchMap,
            players: matchPlayers,
            alive: matchAlive,
            qualified: matchQualified,
            qualify: matchQualify,
            isFinal: matchFinal,
            round: matchRound,
            localResult: matchLocalResult,
            position: matchPosition,
            playerCount: playerCount,
            stats: stats
        )
        let details = text.details
        let state = text.state
        let now = Date()
        let activeCountdownEnd: Date? = {
            guard matchPhase == .playing, let end = roundEndsAt, end > now else { return nil }
            return end
        }()
        let profileURL = profileURLString
            ?? resolvedSteamID.map { "https://steamcommunity.com/profiles/\($0)" }
        let timerSignature: String
        if let activeCountdownEnd {
            timerSignature = "end:\(Int(activeCountdownEnd.timeIntervalSince1970))"
        } else {
            timerSignature = "start:\(Int(startedAt.timeIntervalSince1970))"
        }
        let signatureParts: [String] = [
            details,
            state,
            profileURL ?? "",
            personaName ?? "",
            timerSignature
        ]
        let signature = signatureParts.joined(separator: "|")

        if isActive, signature == currentActivitySignature {
            setStatus(Self.statusText(details: details, state: state, personaName: personaName))
            return
        }
        updateActiveState(true)

        var timestamps: [String: Int] = [:]
        if let activeCountdownEnd {
            timestamps["end"] = Int(activeCountdownEnd.timeIntervalSince1970 * 1000)
        } else {
            timestamps["start"] = Int(startedAt.timeIntervalSince1970 * 1000)
        }
        var activity: [String: Any] = [
            "name": "Fall Guys",
            "type": 0,
            "application_id": Self.fallGuysApplicationID,
            "platform": DiscordPlatformIndicator.current.activityPlatform,
            "details": details,
            "state": state,
            "status_display_type": 2,
            "timestamps": timestamps
        ]
        if let profileURL, !profileURL.isEmpty {
            activity["details_url"] = profileURL
            activity["state_url"] = Self.fallGuysStoreURL
            activity["buttons"] = ["View Steam Profile", "Fall Guys on Steam"]
            activity["metadata"] = ["button_urls": [profileURL, Self.fallGuysStoreURL]]
        } else {
            activity["details_url"] = Self.epicStoreURL
            activity["state_url"] = Self.epicStoreURL
            activity["buttons"] = ["Fall Guys on Epic"]
            activity["metadata"] = ["button_urls": [Self.epicStoreURL]]
        }
        currentActivitySignature = signature

        let displayed = DiscordPresenceActivity(
            name: "Fall Guys",
            details: details,
            state: state,
            album: nil,
            startedAt: startedAt,
            endsAt: nil
        )
        DiscordSpotifyPresence.shared.setFallGuysActivity(
            payload: activity,
            displayed: displayed
        )

        let newPreview = DiscordFallGuysPresencePreview(
            title: "Fall Guys",
            state: details,
            iconURL: URL(string: Self.fallGuysImageURL),
            statusLine: state,
            startedAt: startedAt,
            countdownEndsAt: activeCountdownEnd,
            linkURL: URL(string: profileURL ?? Self.epicStoreURL)
        )
        if preview != newPreview {
            preview = newPreview
        }
        setStatus(Self.statusText(details: details, state: state, personaName: personaName))
    }

    private func applyCurrentActivity() {
        guard let startedAt = sessionStartedAt, isActive else { return }
        applyFallGuysActivity(startedAt: startedAt)
    }

    private func clearActivity(clearSession: Bool) {
        updateActiveState(false)
        preview = nil
        clearMatchInfo()
        if clearSession {
            self.clearSession()
        }
        guard currentActivitySignature != nil else { return }
        currentActivitySignature = nil
        DiscordSpotifyPresence.shared.setFallGuysActivity(
            payload: nil,
            displayed: nil
        )
    }

    private func updateActiveState(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        onActiveChange?(active)
    }

    private func setStatus(_ value: String) {
        guard status != value else { return }
        status = value
    }

    private static func activityParts(
        alive: Int?,
        players: Int?,
        qualified: Int?,
        playerCount: Int?,
        stats: PlayerStats?
    ) -> String? {
        var parts: [String] = []
        if let alive {
            if let players, players > 0 {
                parts.append("\(alive)/\(players) alive")
            } else {
                parts.append("\(alive) alive")
            }
        }
        if let qualified, qualified > 0 {
            parts.append("\(qualified) qualified")
        }
        if let count = playerCount, count > 0 {
            parts.append("\(compactCount(count)) playing on Steam")
        }
        if let minutes = stats?.playtimeMinutes, minutes > 0 {
            parts.append("\(formatPlaytime(minutes)) played")
        }
        if let unlocked = stats?.achievementsUnlocked,
           let total = stats?.achievementsTotal,
           total > 0 {
            parts.append("\(unlocked)/\(total) achievements")
        }
        guard !parts.isEmpty else { return nil }
        return clamped(parts.joined(separator: " · "), 128)
    }

    private static func presenceText(
        phase: MatchPhase?,
        map: String?,
        players: Int?,
        alive: Int?,
        qualified: Int?,
        qualify: Int?,
        isFinal: Bool,
        round: Int?,
        localResult: String?,
        position: Int?,
        playerCount: Int?,
        stats: PlayerStats?
    ) -> (details: String, state: String) {
        let steamPart: String? = {
            guard let count = playerCount, count > 0 else { return nil }
            return "\(compactCount(count)) playing on Steam"
        }()

        if let phase {
            switch phase {
            case .lobby:
                return (
                    "In Lobby",
                    joined(["Main Menu", steamPart])
                )
            case .matchmaking:
                return (
                    "Matchmaking",
                    joined(["Searching for a show", steamPart])
                )
            case .joining:
                return (
                    "Matchmaking",
                    joined(["Joining show", steamPart])
                )
            case .preparing:
                let title = map ?? "Fall Guys"
                var parts: [String] = []
                if isFinal { parts.append("Final Round") }
                parts.append("Preparing")
                if let round, round > 0, !isFinal { parts.append("Round \(round)") }
                return (title, parts.joined(separator: " · "))
            case .picking:
                var parts: [String] = []
                if let round, round > 0 {
                    parts.append("Round \(round) next")
                } else {
                    parts.append("Waiting for the next round")
                }
                return ("Picking Next Map", parts.joined(separator: " · "))
            case .leaderboard:
                let title = map ?? "Round Results"
                var parts: [String] = []
                if let localResult {
                    parts.append(localResult == "qualified" ? "Qualified" : "Eliminated")
                }
                parts.append("Leaderboard")
                return (title, parts.joined(separator: " · "))
            case .results:
                var parts: [String] = []
                if localResult == "qualified", isFinal {
                    parts.append("Crown Winner")
                } else if let position, position > 0 {
                    parts.append("Show Complete")
                    parts.append("\(ordinal(position)) place")
                } else if localResult == "eliminated" {
                    parts.append("Eliminated")
                } else {
                    parts.append("Show Complete")
                }
                return ("Show Results", parts.joined(separator: " · "))
            case .playing:
                let title = map ?? "Fall Guys"
                var parts: [String] = []
                if isFinal { parts.append("Final Round") }
                if let alive {
                    if let players, players > 0 {
                        parts.append("\(alive)/\(players) alive")
                    } else {
                        parts.append("\(alive) alive")
                    }
                }
                if let qualify, qualify > 0 {
                    if isFinal {
                        parts.append("1 to win")
                    } else if let qualified, qualified > 0 {
                        parts.append("\(min(qualified, qualify))/\(qualify) qualified")
                    } else {
                        parts.append("\(qualify) qualify")
                    }
                } else if let qualified, qualified > 0 {
                    parts.append("\(qualified) qualified")
                }
                if let steamPart { parts.append(steamPart) }
                return (title, parts.isEmpty ? "Playing on PC" : joined(parts))
            }
        }

        let details = map.map { clamped($0, 128) } ?? "Playing on PC"
        let legacy = activityParts(
            alive: alive,
            players: players,
            qualified: qualified,
            playerCount: playerCount,
            stats: stats
        )
        return (details, legacy ?? "Playing on PC")
    }

    private static func joined(_ parts: [String?]) -> String {
        let values = parts.compactMap { value -> String? in
            guard let value, !value.isEmpty else { return nil }
            return value
        }
        return values.isEmpty ? "Fall Guys" : clamped(values.joined(separator: " · "), 128)
    }

    private static func joined(_ parts: [String]) -> String {
        clamped(parts.joined(separator: " · "), 128)
    }

    private static func ordinal(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static func statusText(
        details: String,
        state: String,
        personaName: String?
    ) -> String {
        if let personaName, !personaName.isEmpty {
            return "\(personaName) is playing Fall Guys · \(state)"
        }
        if details != "Playing on PC" {
            return "\(details) · \(state)"
        }
        return "Playing Fall Guys · \(state)"
    }

    private static func xmlProfileURLString(from input: String) -> String? {
        if input.lowercased().contains("steamcommunity.com") {
            var url = input
            if !url.lowercased().hasPrefix("http") {
                url = "https://" + url
            }
            if let query = url.firstIndex(of: "?") {
                url = String(url[..<query])
            }
            if let hash = url.firstIndex(of: "#") {
                url = String(url[..<hash])
            }
            while url.hasSuffix("/") {
                url.removeLast()
            }
            if url.contains("/id/") || url.contains("/profiles/") {
                return url + "/?xml=1"
            }
            return nil
        }
        if let direct = directSteamID(from: input) {
            return "https://steamcommunity.com/profiles/\(direct)/?xml=1"
        }
        if let vanity = vanityName(from: input) {
            return "https://steamcommunity.com/id/\(vanity)/?xml=1"
        }
        return nil
    }

    private static func xmlInGame(from xml: String) -> (gameID: String?, gameName: String?) {
        guard let start = xml.range(of: "<inGameInfo>"),
              let end = xml.range(of: "</inGameInfo>", range: start.upperBound..<xml.endIndex) else {
            return (nil, nil)
        }
        let block = String(xml[start.upperBound..<end.lowerBound])
        let name = xmlTag("gameName", in: block)
        var gameID: String?
        if let link = xmlTag("gameLink", in: block),
           let range = link.range(of: "steamcommunity.com/app/") {
            let digits = link[range.upperBound...].prefix { $0.isNumber }
            if !digits.isEmpty {
                gameID = String(digits)
            }
        }
        if gameID == nil,
           let name,
           name.lowercased().contains("fall guys") {
            gameID = fallGuysAppID
        }
        return (gameID, name)
    }

    private static func xmlTag(_ tag: String, in xml: String) -> String? {
        guard let start = xml.range(of: "<\(tag)>"),
              let end = xml.range(of: "</\(tag)>", range: start.upperBound..<xml.endIndex) else {
            return nil
        }
        var value = String(xml[start.upperBound..<end.lowerBound])
        if let cdataStart = value.range(of: "<![CDATA["),
           let cdataEnd = value.range(of: "]]>", range: cdataStart.upperBound..<value.endIndex) {
            value = String(value[cdataStart.upperBound..<cdataEnd.lowerBound])
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func directSteamID(from input: String) -> String? {
        if input.count == 17, input.allSatisfy(\.isNumber) {
            return input
        }
        if let range = input.range(of: "/profiles/") {
            let rest = input[range.upperBound...]
            let digits = rest.prefix { $0.isNumber }
            if digits.count == 17 {
                return String(digits)
            }
        }
        return nil
    }

    private static func vanityName(from input: String) -> String? {
        if let range = input.range(of: "/id/") {
            let rest = input[range.upperBound...]
            let value = rest
                .split(whereSeparator: { $0 == "/" || $0 == "?" || $0 == "#" || $0.isWhitespace })
                .first
                .map(String.init) ?? ""
            return value.isEmpty ? nil : value
        }
        var value = input
        if value.hasPrefix("@") { value.removeFirst() }
        if !value.isEmpty,
           !value.contains("/"),
           !value.contains(" "),
           value.count <= 64 {
            return value
        }
        return nil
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

    private static func intValue(_ raw: Any?) -> Int? {
        if let number = raw as? NSNumber {
            return number.intValue
        }
        if let string = raw as? String {
            return Int(string.trimmingCharacters(in: .whitespacesAndNewlines))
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

    private static func formatPlaytime(_ minutes: Int) -> String {
        let total = max(0, minutes)
        let hours = total / 60
        if hours >= 100 {
            return "\(hours)h"
        }
        if hours >= 1 {
            let remainingMinutes = total % 60
            return remainingMinutes > 0 ? "\(hours)h \(remainingMinutes)m" : "\(hours)h"
        }
        return "\(total)m"
    }
}
