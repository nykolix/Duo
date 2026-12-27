import Foundation

enum DiscordSpotifyWebResult {
    case track(SpotifyNowPlayingSnapshot)
    case noPlayback
    case unauthorized
    case unavailable
}

@MainActor
final class DiscordSpotifyWeb {
    static let shared = DiscordSpotifyWeb()

    private var accessToken: String?
    private var tokenExpiry: Date = .distantPast
    private var spotifyAccountID: String?

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    private init() {}

    func reset() {
        accessToken = nil
        tokenExpiry = .distantPast
        spotifyAccountID = nil
    }

    func currentTrack() async -> DiscordSpotifyWebResult {
        guard let userToken = ApiKeyManager.shared.get(
            key: DiscordConfig.userTokenKey
        ) else {
            return .unavailable
        }

        let normalizedUserToken = DiscordConfig.normalizedToken(userToken)
        guard !normalizedUserToken.isEmpty else { return .unavailable }

        guard let token = await accessTokenValue(
            userToken: normalizedUserToken
        ) else {
            return .unavailable
        }

        let result = await fetchPlayer(token: token)

        if case .unauthorized = result {
            self.accessToken = nil
            tokenExpiry = .distantPast
            if let freshToken = await accessTokenValue(
                userToken: normalizedUserToken,
                forceRefresh: true
            ) {
                return await fetchPlayer(token: freshToken)
            }
            return .unavailable
        }

        switch result {
        case .track(let snapshot):
            SpotifyAuthManager.shared.setExternalError(nil)
            return .track(snapshot)
        case .noPlayback:
            SpotifyAuthManager.shared.setExternalError(nil)
            return .noPlayback
        case .unauthorized:
            return .unavailable
        case .unavailable:
            return .unavailable
        }
    }

    private func accessTokenValue(
        userToken: String,
        forceRefresh: Bool = false
    ) async -> String? {
        if !forceRefresh,
           let accessToken,
           Date() < tokenExpiry.addingTimeInterval(-60) {
            return accessToken
        }

        let client = DiscordAPIClient(token: userToken, session: session)

        do {
            var accountID = spotifyAccountID
            if accountID == nil {
                let connections = try await client.connections()
                guard let spotify = connections.first(where: {
                    $0.type.lowercased() == "spotify" && $0.revoked != true
                }) else {
                    SpotifyAuthManager.shared.setExternalError(
                        "Connect Spotify in Discord Settings → Connections first."
                    )
                    return nil
                }
                accountID = spotify.id
                spotifyAccountID = spotify.id
            }

            guard let accountID else { return nil }

            do {
                let token = try await client.spotifyAccessToken(
                    accountID: accountID
                )
                accessToken = token
                tokenExpiry = Date().addingTimeInterval(45 * 60)
                return token
            } catch DiscordAPIError.http(404, _) {
                spotifyAccountID = nil
                return nil
            } catch DiscordAPIError.http(401, _) {
                return nil
            }
        } catch {
            return nil
        }
    }

    private func fetchPlayer(token: String) async -> DiscordSpotifyWebResult {
        guard let url = URL(string: "https://api.spotify.com/v1/me/player") else {
            return .unavailable
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .unavailable
            }

            if http.statusCode == 204 {
                return .noPlayback
            }
            if http.statusCode == 401 {
                return .unauthorized
            }
            if http.statusCode == 403 {
                SpotifyAuthManager.shared.setExternalError(
                    "Spotify refused the Discord Spotify token (403). Reconnect Spotify in Discord Settings → Connections."
                )
                return .unavailable
            }
            guard (200..<300).contains(http.statusCode) else {
                SpotifyAuthManager.shared.setExternalError(
                    "Spotify returned \(http.statusCode)."
                )
                return .unavailable
            }

            let state = try JSONDecoder().decode(
                SpotifyPlayerState.self,
                from: data
            )

            guard state.isPlaying == true, let item = state.item else {
                return .noPlayback
            }

            let artist: String
            if let artists = item.artists, !artists.isEmpty {
                artist = artists.map(\.name).joined(separator: ", ")
            } else if let showName = item.show?.name {
                artist = showName
            } else {
                artist = ""
            }

            guard !item.name.isEmpty, !artist.isEmpty else {
                return .noPlayback
            }

            let artURL = item.album?.images?.first?.url.flatMap(URL.init(string:))

            return .track(
                SpotifyNowPlayingSnapshot(
                    title: item.name,
                    artist: artist,
                    album: item.album?.name ?? "",
                    duration: Double(item.durationMs ?? 0) / 1000,
                    elapsed: Double(state.progressMs ?? 0) / 1000,
                    trackID: item.id,
                    albumArtURL: artURL,
                    albumID: item.album?.id,
                    artistIDs: item.artists?.compactMap(\.id) ?? [],
                    artistNames: item.artists?.map(\.name) ?? [],
                    albumType: item.album?.albumType,
                    contentType: item.type ?? "track"
                )
            )
        } catch {
            return .unavailable
        }
    }
}

private struct SpotifyPlayerState: Decodable {
    let isPlaying: Bool?
    let progressMs: Int?
    let item: SpotifyWebItem?

    private enum CodingKeys: String, CodingKey {
        case isPlaying = "is_playing"
        case progressMs = "progress_ms"
        case item
    }
}

private struct SpotifyWebItem: Decodable {
    let name: String
    let id: String?
    let type: String?
    let durationMs: Int?
    let artists: [SpotifyWebArtist]?
    let album: SpotifyWebAlbum?
    let show: SpotifyWebShow?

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

private struct SpotifyWebArtist: Decodable {
    let id: String?
    let name: String
}

private struct SpotifyWebAlbum: Decodable {
    let id: String?
    let name: String?
    let albumType: String?
    let images: [SpotifyWebImage]?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case albumType = "album_type"
        case images
    }
}

private struct SpotifyWebImage: Decodable {
    let url: String?
}

private struct SpotifyWebShow: Decodable {
    let name: String?
}
