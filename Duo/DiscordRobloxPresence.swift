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

        var active: Bool {
            type == 1 || type == 2 || type == 3
        }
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
    private var currentActivitySignature: String?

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
        guard currentActivitySignature != nil else { return }
        currentActivitySignature = nil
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
                self.apply(presence, accountName: account.name)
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
            return RobloxPresence(type: 0, gameName: nil, placeKey: nil)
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

        return RobloxPresence(type: type, gameName: gameName, placeKey: placeKey)
    }

    private func apply(_ presence: RobloxPresence, accountName: String) {
        isActive = presence.active

        guard presence.active else {
            clearDisplayedActivity()
            setStatus("\(accountName) is offline on Roblox")
            return
        }

        let details: String
        let state: String?
        switch presence.type {
        case 2:
            if let gameName = presence.gameName, !gameName.isEmpty {
                details = gameName.count > 128
                    ? String(gameName.prefix(125)) + "..."
                    : gameName
            } else {
                details = "In a Roblox game"
            }
            state = "Playing Roblox"
        case 3:
            details = "In Roblox Studio"
            state = "Creating on Roblox"
        default:
            details = "Online on Roblox"
            state = nil
        }

        switch presence.type {
        case 2:
            setStatus("\(accountName) is playing \(details)")
        case 3:
            setStatus("\(accountName) is in Roblox Studio")
        default:
            setStatus("\(accountName) is online in Roblox")
        }

        let signature = "\(presence.type)|\(details)|\(presence.placeKey ?? "")"
        if signature == currentActivitySignature {
            return
        }

        let startedAt = Date()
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
        if presence.type == 2,
           let placeKey = presence.placeKey,
           !placeKey.isEmpty {
            activity["party"] = ["id": "roblox:\(placeKey)"]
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

    private func requestJSON(
        url: URL,
        method: String,
        body: [String: Any]?,
        cookie: String,
        canRetry: Bool = true
    ) async throws -> [String: Any] {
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
            return try await requestJSON(
                url: url,
                method: method,
                body: body,
                cookie: cookie,
                canRetry: false
            )
        }

        guard (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PresenceError.requestFailed
        }
        return json
    }
}
