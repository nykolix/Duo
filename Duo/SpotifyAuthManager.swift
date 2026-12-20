import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

struct SpotifyNowPlayingSnapshot {
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let elapsed: Double
    let trackID: String?
    let albumArtURL: URL?
    let albumID: String?
    let artistIDs: [String]
    let artistNames: [String]
    let albumType: String?
    let contentType: String
}

@MainActor
final class SpotifyAuthManager: NSObject, ObservableObject {
    static let shared = SpotifyAuthManager()

    @Published private(set) var isConnected: Bool
    @Published private(set) var accountName: String?
    @Published var lastError: String?

    private let clientIDKey = "SPOTIFY_CLIENT_ID"
    private let accessTokenKey = "SPOTIFY_ACCESS_TOKEN"
    private let refreshTokenKey = "SPOTIFY_REFRESH_TOKEN"
    private let expiryKey = "SPOTIFY_TOKEN_EXPIRY"
    private let accountNameKey = "SPOTIFY_ACCOUNT_NAME"
    private let redirectURI = "uno-spotify://callback"
    private let callbackScheme = "uno-spotify"

    private var authSession: ASWebAuthenticationSession?

    override init() {
        isConnected = !(
            ApiKeyManager.shared.get(key: "SPOTIFY_REFRESH_TOKEN") ?? ""
        ).isEmpty
        accountName = ApiKeyManager.shared.get(key: "SPOTIFY_ACCOUNT_NAME")
        super.init()
    }

    var hasClientID: Bool {
        !(ApiKeyManager.shared.get(key: clientIDKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
    }

    func saveClientID(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ApiKeyManager.shared.set(key: clientIDKey, value: trimmed)
        lastError = nil
        objectWillChange.send()
    }

    func clearError() {
        setError(nil)
    }

    func setExternalError(_ message: String?) {
        setError(message)
    }

    func connect() {
        guard authSession == nil else { return }
        lastError = nil

        guard let rawClientID = ApiKeyManager.shared.get(key: clientIDKey) else {
            lastError = "Add your Spotify Client ID first."
            return
        }
        let clientID = rawClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            lastError = "Add your Spotify Client ID first."
            return
        }

        let verifier = Self.randomCodeVerifier()
        let challenge = Self.codeChallenge(for: verifier)

        var components = URLComponents(
            string: "https://accounts.spotify.com/authorize"
        )
        components?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(
                name: "scope",
                value: "user-read-currently-playing user-read-playback-state user-read-private"
            ),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "show_dialog", value: "true")
        ]

        guard let url = components?.url else {
            lastError = "Could not build the Spotify sign-in link."
            return
        }

        let session = ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: callbackScheme
        ) { [weak self] callbackURL, error in
            Task { @MainActor in
                guard let self else { return }
                self.authSession = nil

                if let error {
                    let nsError = error as NSError
                    if nsError.code != ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        self.lastError = error.localizedDescription
                    }
                    return
                }

                guard let callbackURL,
                      let code = URLComponents(
                          url: callbackURL,
                          resolvingAgainstBaseURL: false
                      )?.queryItems?.first(where: { $0.name == "code" })?.value else {
                    self.lastError = "Spotify didn’t return an authorization code."
                    return
                }

                await self.exchangeCode(
                    code,
                    verifier: verifier,
                    clientID: clientID
                )
            }
        }

        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        authSession = session

        if !session.start() {
            authSession = nil
            lastError = "Couldn’t open Spotify sign-in."
        }
    }

    func disconnect() {
        authSession?.cancel()
        authSession = nil
        ApiKeyManager.shared.remove(key: accessTokenKey)
        ApiKeyManager.shared.remove(key: refreshTokenKey)
        ApiKeyManager.shared.remove(key: expiryKey)
        ApiKeyManager.shared.remove(key: accountNameKey)
        accountName = nil
        isConnected = false
        lastError = nil
    }

    func nowPlaying(retrying: Bool = true) async -> SpotifyNowPlayingSnapshot? {
        guard let token = await validAccessToken() else {
            return nil
        }

        guard var components = URLComponents(
            string: "https://api.spotify.com/v1/me/player/currently-playing"
        ) else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "additional_types", value: "episode")
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return nil
            }

            if http.statusCode == 204 {
                setError(nil)
                return nil
            }

            if http.statusCode == 401, retrying {
                _ = await refreshAccessToken()
                return await nowPlaying(retrying: false)
            }

            guard (200..<300).contains(http.statusCode) else {
                reportHTTPError(status: http.statusCode, data: data)
                return nil
            }

            let playing = try JSONDecoder().decode(
                SpotifyCurrentlyPlaying.self,
                from: data
            )

            guard playing.isPlaying == true, let item = playing.item else {
                setError(nil)
                return nil
            }

            let artist: String
            if let artists = item.artists, !artists.isEmpty {
                artist = artists.map(\.name).joined(separator: ", ")
            } else if let showName = item.show?.name {
                artist = showName
            } else {
                artist = ""
            }

            guard !item.name.isEmpty, !artist.isEmpty else { return nil }

            let duration = Double(item.durationMs ?? 0) / 1000
            let elapsed = Double(playing.progressMs ?? 0) / 1000
            let album = item.album?.name ?? ""
            let artURLString = item.album?.images?.first?.url
            let artURL = artURLString.flatMap(URL.init(string:))
            setError(nil)

            return SpotifyNowPlayingSnapshot(
                title: item.name,
                artist: artist,
                album: album,
                duration: duration,
                elapsed: elapsed,
                trackID: item.id,
                albumArtURL: artURL,
                albumID: item.album?.id,
                artistIDs: item.artists?.compactMap(\.id) ?? [],
                artistNames: item.artists?.map(\.name) ?? [],
                albumType: item.album?.albumType,
                contentType: item.type ?? "track"
            )
        } catch {
            setError("Spotify returned data Uno couldn’t read.")
            return nil
        }
    }

    private func reportHTTPError(status: Int, data: Data) {
        let envelope = try? JSONDecoder().decode(
            SpotifyErrorEnvelope.self,
            from: data
        )
        let message = envelope?.error?.message ?? ""
        let reason = envelope?.error?.reason ?? ""

        if status == 403 {
            let detail = message.isEmpty ? "" : " \(message)"
            setError(
                "Spotify refused access (403).\(detail) Check that the app owner has Premium, and that your account is allowed in the app’s User Management."
            )
        } else if status == 429 {
            setError(
                reason == "QUOTA_EXCEEDED"
                    ? "Spotify quota exceeded. Try again later."
                    : "Spotify is rate limiting requests."
            )
        } else {
            let detail = message.isEmpty ? "" : " \(message)"
            setError("Spotify error (\(status)).\(detail)")
        }
    }

    private func setError(_ message: String?) {
        if lastError != message {
            lastError = message
        }
    }

    private func exchangeCode(
        _ code: String,
        verifier: String,
        clientID: String
    ) async {
        let body = formEncoded([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "client_id": clientID,
            "code_verifier": verifier
        ])

        var request = URLRequest(
            url: URL(string: "https://accounts.spotify.com/api/token")!
        )
        request.httpMethod = "POST"
        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                lastError = "Spotify didn’t respond."
                return
            }

            guard (200..<300).contains(http.statusCode) else {
                lastError = "Spotify rejected the sign-in. Check the Redirect URI is uno-spotify://callback."
                return
            }

            let token = try JSONDecoder().decode(
                SpotifyTokenResponse.self,
                from: data
            )
            save(token)
            setError(nil)
            await loadAccountName()
        } catch {
            setError(error.localizedDescription)
        }
    }

    private func validAccessToken() async -> String? {
        if let token = ApiKeyManager.shared.get(key: accessTokenKey),
           let expiryString = ApiKeyManager.shared.get(key: expiryKey),
           let expiry = Double(expiryString),
           Date().timeIntervalSince1970 < expiry - 60 {
            return token
        }

        return await refreshAccessToken()
    }

    private func refreshAccessToken() async -> String? {
        guard let refresh = ApiKeyManager.shared.get(key: refreshTokenKey),
              !refresh.isEmpty,
              let rawClientID = ApiKeyManager.shared.get(key: clientIDKey) else {
            return nil
        }
        let clientID = rawClientID.trimmingCharacters(in: .whitespacesAndNewlines)

        let body = formEncoded([
            "grant_type": "refresh_token",
            "refresh_token": refresh,
            "client_id": clientID
        ])

        var request = URLRequest(
            url: URL(string: "https://accounts.spotify.com/api/token")!
        )
        request.httpMethod = "POST"
        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                return nil
            }

            let token = try JSONDecoder().decode(
                SpotifyTokenResponse.self,
                from: data
            )
            save(token)
            return token.accessToken
        } catch {
            return nil
        }
    }

    private func loadAccountName() async {
        guard let token = await validAccessToken() else { return }

        var request = URLRequest(
            url: URL(string: "https://api.spotify.com/v1/me")!
        )
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return
            }

            guard (200..<300).contains(http.statusCode) else {
                reportHTTPError(status: http.statusCode, data: data)
                return
            }

            let me = try JSONDecoder().decode(SpotifyMe.self, from: data)
            if let name = me.displayName, !name.isEmpty {
                accountName = name
                ApiKeyManager.shared.set(key: accountNameKey, value: name)
            }
        } catch {
            // Account name is optional.
        }
    }

    private func save(_ token: SpotifyTokenResponse) {
        ApiKeyManager.shared.set(key: accessTokenKey, value: token.accessToken)
        ApiKeyManager.shared.set(
            key: expiryKey,
            value: String(
                Date().timeIntervalSince1970 + Double(token.expiresIn ?? 3600)
            )
        )
        if let refresh = token.refreshToken, !refresh.isEmpty {
            ApiKeyManager.shared.set(key: refreshTokenKey, value: refresh)
        }
        isConnected = !(
            ApiKeyManager.shared.get(key: refreshTokenKey) ?? ""
        ).isEmpty
    }

    private func formEncoded(_ params: [String: String]) -> Data? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")

        let pairs = params.map { key, value -> String in
            let encodedKey = key.addingPercentEncoding(
                withAllowedCharacters: allowed
            ) ?? key
            let encodedValue = value.addingPercentEncoding(
                withAllowedCharacters: allowed
            ) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }

        return pairs.joined(separator: "&").data(using: .utf8)
    }

    private static func randomCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URL(Data(digest))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension SpotifyAuthManager: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(
        for session: ASWebAuthenticationSession
    ) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)
                ?? ASPresentationAnchor()
        }
    }
}

private struct SpotifyErrorEnvelope: Decodable {
    let error: SpotifyAPIError?

    struct SpotifyAPIError: Decodable {
        let status: Int?
        let message: String?
        let reason: String?
    }
}

private struct SpotifyTokenResponse: Decodable {
    let accessToken: String
    let tokenType: String?
    let expiresIn: Int?
    let refreshToken: String?
    let scope: String?

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case scope
    }
}

private struct SpotifyMe: Decodable {
    let displayName: String?

    private enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
    }
}

private struct SpotifyCurrentlyPlaying: Decodable {
    let isPlaying: Bool?
    let progressMs: Int?
    let item: SpotifyItem?

    private enum CodingKeys: String, CodingKey {
        case isPlaying = "is_playing"
        case progressMs = "progress_ms"
        case item
    }
}

private struct SpotifyItem: Decodable {
    let name: String
    let id: String?
    let type: String?
    let durationMs: Int?
    let artists: [SpotifyArtist]?
    let album: SpotifyAlbum?
    let show: SpotifyShow?

    private enum CodingKeys: String, CodingKey {
        case name
        case id
        case type
        case durationMs = "duration_ms"
        case artists
        case album
        case show
    }
}

private struct SpotifyArtist: Decodable {
    let id: String?
    let name: String
}

private struct SpotifyAlbum: Decodable {
    let id: String?
    let name: String?
    let albumType: String?
    let images: [SpotifyImage]?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case albumType = "album_type"
        case images
    }
}

private struct SpotifyImage: Decodable {
    let url: String?
}

private struct SpotifyShow: Decodable {
    let name: String?
}
