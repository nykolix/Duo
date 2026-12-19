import Foundation
import UIKit

@MainActor
final class DiscordSpotifyPresence {
    static let shared = DiscordSpotifyPresence()

    private var gateway: DiscordGatewayClient?
    private var timer: Timer?
    private var lastSignature: String?
    private var preferredStatus = "online"
    private var userID = ""
    private var currentActivityPayload: [String: Any]?
    private var displayedActivity: DiscordPresenceActivity?
    private var lastDiscordSignature: String?
    private var isPolling = false
    private var pollGeneration = 0

    var onActivityChange: ((DiscordPresenceActivity?) -> Void)?

    private init() {}

    func configure(userID: String) {
        self.userID = userID
    }

    func setPreferredStatus(_ status: String) {
        guard preferredStatus != status else { return }
        preferredStatus = status
        lastSignature = nil
        pushPresence()
    }

    func start(gateway: DiscordGatewayClient) {
        if self.gateway === gateway, timer != nil {
            return
        }

        stop()
        self.gateway = gateway
        lastSignature = nil
        lastDiscordSignature = nil

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        poll()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        gateway = nil
        lastSignature = nil
        lastDiscordSignature = nil
        currentActivityPayload = nil
        isPolling = false
        pollGeneration += 1
        setDisplayedActivity(nil)
    }

    func gatewayDidBecomeReady() {
        lastSignature = nil
        if currentActivityPayload == nil {
            gateway?.updatePresence(activity: nil, status: preferredStatus)
        }
        poll()
    }

    func refresh() {
        lastSignature = nil
        isPolling = false
        pollGeneration += 1
        pushPresence()
        poll()
    }

    private func poll() {
        guard gateway != nil, !isPolling else { return }
        isPolling = true

        pollGeneration += 1
        let generation = pollGeneration

        Task { @MainActor [weak self] in
            var snapshot: DiscordNowPlayingSnapshot?

            switch await DiscordSpotifyWeb.shared.currentTrack() {
            case .track(let spotify):
                snapshot = Self.snapshot(from: spotify)
            case .noPlayback:
                snapshot = nil
            case .unavailable:
                snapshot = await DiscordNowPlayingReader.read()

                if snapshot == nil, SpotifyAuthManager.shared.isConnected {
                    let spotify = await SpotifyAuthManager.shared.nowPlaying()
                    snapshot = Self.snapshot(from: spotify)
                }
            case .unauthorized:
                snapshot = await DiscordNowPlayingReader.read()
            }

            guard let self, self.pollGeneration == generation else { return }
            self.isPolling = false
            self.handle(snapshot: snapshot)
        }
    }

    private static func snapshot(
        from spotify: SpotifyNowPlayingSnapshot?
    ) -> DiscordNowPlayingSnapshot? {
        guard let spotify else { return nil }

        var hints = ["Spotify", "com.spotify.client"]
        if let art = spotify.albumArtURL?.absoluteString {
            hints.append(art)
        }

        return DiscordNowPlayingSnapshot(
            title: spotify.title,
            artist: spotify.artist,
            album: spotify.album,
            duration: spotify.duration,
            elapsed: spotify.elapsed,
            playbackRate: 1,
            externalIdentifier: spotify.trackID.map { "spotify:track:\($0)" },
            bundleIdentifier: "com.spotify.client",
            isMusicApp: false,
            sourceHints: hints
        )
    }

    private func handle(snapshot: DiscordNowPlayingSnapshot?) {
        guard let snapshot,
              snapshot.playbackRate > 0,
              isSpotify(snapshot) else {
            return
        }

        let start = Date().addingTimeInterval(-snapshot.elapsed)
        let end = snapshot.duration > 0
            ? start.addingTimeInterval(snapshot.duration)
            : nil

        let signature = [
            snapshot.title,
            snapshot.artist,
            snapshot.album,
            String(Int(snapshot.duration)),
            String(Int(start.timeIntervalSince1970) / 10)
        ].joined(separator: "|")

        setDisplayedActivity(
            DiscordPresenceActivity(
                name: "Spotify",
                details: snapshot.title,
                state: snapshot.artist,
                album: snapshot.album.isEmpty ? nil : snapshot.album,
                startedAt: start,
                endsAt: end
            )
        )

        guard let gateway, gateway.isReady else { return }
        guard signature != lastSignature else { return }

        var activity: [String: Any] = [
            "id": "spotify:1",
            "name": "Spotify",
            "type": 2,
            "details": snapshot.title,
            "state": snapshot.artist,
            "flags": 48,
            "sync_id": "6l7PqWKsgm4NLomOE7Veou",
            "created_at": 1561389854174,
            "secrets": [
                "join": "025ed05c71f639de8bfaa0d679d7c94b2fdce12f",
                "spectate": "e7eb30d2ee025ed05c71ea495f770b76454ee4e0",
                "match": "4b2fdce12f639de8bfa7e3591b71a0d679d7c93f"
            ]
        ]

        if !userID.isEmpty {
            activity["party"] = ["id": "spotify:\(userID)"]
        }
        if let sessionID = gateway.sessionID, !sessionID.isEmpty {
            activity["session_id"] = sessionID
        }

        var timestamps: [String: Any] = [
            "start": Int(start.timeIntervalSince1970 * 1000),
            "end": Int((end ?? Date().addingTimeInterval(86_400)).timeIntervalSince1970 * 1000)
        ]
        activity["timestamps"] = timestamps

        if !snapshot.album.isEmpty {
            activity["assets"] = ["large_text": snapshot.album]
        }

        currentActivityPayload = activity
        if gateway.updatePresence(activity: activity, status: preferredStatus) {
            lastSignature = signature
        }
    }

    func acceptDiscordActivity(
        details: String,
        state: String,
        album: String?,
        startedAt: Date?,
        endsAt: Date?
    ) {
        let start = startedAt ?? Date()
        setDisplayedActivity(
            DiscordPresenceActivity(
                name: "Spotify",
                details: details,
                state: state,
                album: album,
                startedAt: start,
                endsAt: endsAt
            )
        )
        SpotifyAuthManager.shared.clearError()

        let signature = "\(details)|\(state)|\(album ?? "")|\(Int(start.timeIntervalSince1970) / 10)"
        guard signature != lastDiscordSignature else { return }
        lastDiscordSignature = signature

        guard let gateway, gateway.isReady else { return }

        var activity: [String: Any] = [
            "id": "spotify:1",
            "name": "Spotify",
            "type": 2,
            "details": details,
            "state": state,
            "flags": 48,
            "sync_id": "6l7PqWKsgm4NLomOE7Veou",
            "created_at": 1561389854174,
            "secrets": [
                "join": "025ed05c71f639de8bfaa0d679d7c94b2fdce12f",
                "spectate": "e7eb30d2ee025ed05c71ea495f770b76454ee4e0",
                "match": "4b2fdce12f639de8bfa7e3591b71a0d679d7c93f"
            ]
        ]

        if !userID.isEmpty {
            activity["party"] = ["id": "spotify:\(userID)"]
        }
        if let sessionID = gateway.sessionID, !sessionID.isEmpty {
            activity["session_id"] = sessionID
        }

        let end = endsAt ?? Date().addingTimeInterval(86_400)
        activity["timestamps"] = [
            "start": Int(start.timeIntervalSince1970 * 1000),
            "end": Int(end.timeIntervalSince1970 * 1000)
        ]

        if let album, !album.isEmpty {
            activity["assets"] = ["large_text": album]
        }

        currentActivityPayload = activity
        gateway.updatePresence(activity: activity, status: preferredStatus)
    }

    private func setDisplayedActivity(_ activity: DiscordPresenceActivity?) {
        guard displayedActivity != activity else { return }
        displayedActivity = activity
        onActivityChange?(activity)
    }

    private func pushPresence() {
        guard let gateway, gateway.isReady else { return }
        gateway.updatePresence(activity: currentActivityPayload, status: preferredStatus)
    }

    private func isSpotify(_ snapshot: DiscordNowPlayingSnapshot) -> Bool {
        var hints: [String] = snapshot.sourceHints
        hints.append(snapshot.title)
        hints.append(snapshot.artist)
        hints.append(snapshot.album)
        if let bundle = snapshot.bundleIdentifier {
            hints.append(bundle)
        }
        if let external = snapshot.externalIdentifier {
            hints.append(external)
        }

        let normalized = hints.map { $0.lowercased() }

        if normalized.contains(where: { $0.contains("spotify") }) {
            return true
        }

        if snapshot.isMusicApp {
            return false
        }

        if normalized.contains(where: { value in
            value.contains("com.apple.music") ||
            value.contains("applemusic") ||
            value.contains("apple music") ||
            value.contains("music:")
        }) {
            return false
        }

        return true
    }

    private func spotifyTrackID(_ snapshot: DiscordNowPlayingSnapshot) -> String? {
        guard let raw = snapshot.externalIdentifier, !raw.isEmpty else {
            return nil
        }

        if raw.lowercased().hasPrefix("spotify:track:") {
            let id = String(raw.dropFirst("spotify:track:".count))
            return id.isEmpty ? nil : id
        }

        if raw.range(of: "^[A-Za-z0-9]{22}$", options: .regularExpression) != nil {
            return raw
        }

        return nil
    }
}
