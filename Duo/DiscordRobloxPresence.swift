import Foundation

/// Polls Roblox's public presence API for the configured username and turns
/// "in game" presence into Discord rich presence while Uno is connected.
@MainActor
final class DiscordRobloxPresence {
    static let shared = DiscordRobloxPresence()

    private struct RobloxPresence {
        let active: Bool
        let inGame: Bool
        let gameName: String?
        let placeKey: String?
    }

    private(set) var isActive = false

    private var timer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var isPolling = false
    private var csrfToken: String?
    private var username = ""
    private var resolvedUserID: Int?
    private var resolvedUsername: String?
    private var currentGame: String?
    private var currentPlaceKey: String?
    private var gameStartedAt: Date?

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
        clearGameActivity()
    }

    private func clearGameActivity() {
        guard currentGame != nil || currentPlaceKey != nil else { return }
        currentGame = nil
        currentPlaceKey = nil
        gameStartedAt = nil
        DiscordSpotifyPresence.shared.setRobloxActivity(
            payload: nil,
            displayed: nil
        )
    }

    private func poll() {
        guard !isPolling else { return }

        let raw = (UserDefaults.standard.string(forKey: "UnoRobloxUsername") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = raw.hasPrefix("@") ? String(raw.dropFirst()) : raw
        guard !name.isEmpty else {
            username = ""
            resolvedUserID = nil
            resolvedUsername = nil
            clearActivity()
            return
        }

        if username.caseInsensitiveCompare(name) != .orderedSame {
            username = name
            resolvedUserID = nil
            resolvedUsername = nil
        }

        isPolling = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isPolling = false }

            do {
                let userID = try await self.resolveUserID(name)
                let presence = try await self.fetchPresence(userID: userID)
                self.apply(presence)
            } catch {
                // Keep the last presence through transient Roblox API errors.
            }
        }
    }

    private func resolveUserID(_ name: String) async throws -> Int {
        if let resolvedUserID,
           resolvedUsername?.caseInsensitiveCompare(name) == .orderedSame {
            return resolvedUserID
        }

        guard let url = URL(string: "https://users.roblox.com/v1/usernames/users") else {
            throw URLError(.badURL)
        }

        let body: [String: Any] = [
            "usernames": [name],
            "excludeBannedUsers": false
        ]
        let json = try await post(url: url, body: body)

        guard let data = json["data"] as? [[String: Any]],
              let first = data.first,
              let id = first["id"] as? Int else {
            throw URLError(.cannotParseResponse)
        }

        resolvedUserID = id
        resolvedUsername = name
        return id
    }

    private func fetchPresence(userID: Int) async throws -> RobloxPresence {
        guard let url = URL(string: "https://presence.roblox.com/v1/presence/users") else {
            throw URLError(.badURL)
        }

        let json = try await post(url: url, body: ["userIds": [userID]])
        guard let presences = json["userPresences"] as? [[String: Any]] else {
            return RobloxPresence(active: false, inGame: false, gameName: nil, placeKey: nil)
        }
        guard let first = presences.first else {
            return RobloxPresence(active: false, inGame: false, gameName: nil, placeKey: nil)
        }

        let type = (first["userPresenceType"] as? Int) ?? 0
        let gameName = (first["lastLocation"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let placeKey: String? = {
            if let place = first["rootPlaceId"] as? Int {
                return String(place)
            }
            if let place = first["placeId"] as? Int {
                return String(place)
            }
            if let universe = first["universeId"] as? Int {
                return "u\(universe)"
            }
            return nil
        }()

        let active = type == 1 || type == 2 || type == 3
        let inGame = type == 2 && !(gameName ?? "").isEmpty
        return RobloxPresence(
            active: active,
            inGame: inGame,
            gameName: inGame ? gameName : nil,
            placeKey: placeKey
        )
    }

    private func apply(_ presence: RobloxPresence) {
        isActive = presence.active

        guard presence.inGame, let rawName = presence.gameName else {
            clearGameActivity()
            return
        }

        let gameName = rawName.count > 128
            ? String(rawName.prefix(125)) + "..."
            : rawName

        if currentGame == gameName, currentPlaceKey == presence.placeKey {
            return
        }

        let startedAt = Date()
        currentGame = gameName
        currentPlaceKey = presence.placeKey
        gameStartedAt = startedAt

        var activity: [String: Any] = [
            "name": "Roblox",
            "type": 0,
            "details": gameName,
            "state": "Playing Roblox",
            "timestamps": [
                "start": Int(startedAt.timeIntervalSince1970 * 1000)
            ],
            "assets": [
                "large_image": "roblox",
                "large_text": "Roblox"
            ]
        ]
        if let placeKey = presence.placeKey, !placeKey.isEmpty {
            activity["party"] = ["id": "roblox:\(placeKey)"]
        }

        let displayed = DiscordPresenceActivity(
            name: "Roblox",
            details: gameName,
            state: "Playing Roblox",
            album: nil,
            startedAt: startedAt,
            endsAt: nil
        )
        DiscordSpotifyPresence.shared.setRobloxActivity(
            payload: activity,
            displayed: displayed
        )
    }

    private func post(
        url: URL,
        body: [String: Any],
        canRetry: Bool = true
    ) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://www.roblox.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.roblox.com/", forHTTPHeaderField: "Referer")
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )

        if let cookie = ApiKeyManager.shared.get(key: "ROBLOX_SECURITY_COOKIE")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !cookie.isEmpty {
            request.setValue(".ROBLOSECURITY=\(cookie)", forHTTPHeaderField: "Cookie")
        }
        if let csrfToken, !csrfToken.isEmpty {
            request.setValue(csrfToken, forHTTPHeaderField: "X-CSRF-TOKEN")
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        if http.statusCode == 403,
           canRetry,
           let fresh = http.value(forHTTPHeaderField: "x-csrf-token") ??
               http.value(forHTTPHeaderField: "X-CSRF-TOKEN"),
           !fresh.isEmpty {
            csrfToken = fresh
            return try await post(url: url, body: body, canRetry: false)
        }

        guard (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.badServerResponse)
        }
        return json
    }
}
