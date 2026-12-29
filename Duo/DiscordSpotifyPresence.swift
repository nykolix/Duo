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
    private var lastSpotifyStart: Date?
    private var isPolling = false
    private var isFrozen = false
    private var pollGeneration = 0
    private var activityOverrides: [String: ActivityOverride] = [:]
    private var overrideOrder: [String] = []
    private var customStatusActivity: [String: Any]?

    private struct ActivityOverride {
        let payload: [String: Any]
        let displayed: DiscordPresenceActivity?
        let priority: DiscordPresencePriority
    }

    private var activeOverride: ActivityOverride? {
        for source in overrideOrder.reversed() {
            if let override = activityOverrides[source] {
                return override
            }
        }
        return nil
    }

    var onActivityChange: ((DiscordPresenceActivity?) -> Void)?

    private init() {}

    func configure(userID: String) {
        self.userID = userID
    }

    func setPreferredStatus(_ status: String) {
        guard preferredStatus != status else { return }
        preferredStatus = status
        lastSignature = nil
        if !isFrozen {
            pushPresence()
        }
    }

    /// The activity list sent with every presence update: the custom status
    /// first, then whatever Spotify or Roblox activity is showing.
    private func activities(main: [String: Any]?) -> [[String: Any]] {
        var list: [[String: Any]] = []
        if let customStatusActivity {
            list.append(customStatusActivity)
        }
        if let main {
            list.append(main)
        }
        return list
    }

    /// Sends a new custom status right away. Returns false when the Gateway
    /// isn't ready to take the update.
    @discardableResult
    func setCustomStatus(_ activity: [String: Any]?) -> Bool {
        customStatusActivity = activity
        guard let gateway else { return false }
        return gateway.updatePresence(
            activities: activities(main: currentActivityPayload),
            status: preferredStatus
        )
    }

    func start(gateway: DiscordGatewayClient) {
        if self.gateway === gateway, timer != nil {
            return
        }
        if self.gateway === gateway, isFrozen {
            return
        }

        stop()
        self.gateway = gateway
        customStatusActivity = DiscordCustomStatusStore.load()?.activityPayload
        lastSignature = nil
        lastDiscordSignature = nil
        lastSpotifyStart = nil
        gateway.updatePresence(
            activities: activities(main: currentActivityPayload),
            status: preferredStatus
        )

        startTimer()
        poll()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        gateway = nil
        lastSignature = nil
        lastDiscordSignature = nil
        lastSpotifyStart = nil
        currentActivityPayload = nil
        activityOverrides = [:]
        overrideOrder = []
        isPolling = false
        isFrozen = false
        pollGeneration += 1
        setDisplayedActivity(nil)
    }

    /// Holds the presence exactly as it was when the app left the screen:
    /// the Gateway stays open but no new presence is sent.
    func freeze() {
        guard !isFrozen else { return }
        pushPresence()
        isFrozen = true
        timer?.invalidate()
        timer = nil
        isPolling = false
        pollGeneration += 1
    }

    private func startTimer() {
        timer?.invalidate()

        let timer = Timer(timeInterval: 8, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func gatewayDidBecomeReady() {
        onActivityChange?(displayedActivity)
        if isFrozen {
            gateway?.updatePresence(
                activities: activities(main: currentActivityPayload),
                status: preferredStatus
            )
            return
        }

        lastSignature = nil
        if activeOverride != nil {
            pushPresence()
            return
        }
        gateway?.updatePresence(
            activities: activities(main: currentActivityPayload),
            status: preferredStatus
        )
        poll()
    }

    func refresh() {
        isFrozen = false
        if gateway != nil, timer == nil {
            startTimer()
        }
        lastSignature = nil
        isPolling = false
        pollGeneration += 1
        pushPresence()
        poll()
    }

    private func poll() {
        guard gateway != nil, !isPolling, !isFrozen else { return }
        isPolling = true

        pollGeneration += 1
        let generation = pollGeneration

        Task { @MainActor [weak self] in
            var snapshot: DiscordNowPlayingSnapshot?
            var clearWhenEmpty = false

            switch await DiscordSpotifyWeb.shared.currentTrack() {
            case .track(let spotify):
                snapshot = Self.snapshot(from: spotify)
            case .noPlayback:
                snapshot = nil
                clearWhenEmpty = true
            case .unavailable, .unauthorized:
                snapshot = await DiscordNowPlayingReader.read()

                if snapshot == nil, SpotifyAuthManager.shared.isConnected {
                    let spotify = await SpotifyAuthManager.shared.nowPlaying()
                    snapshot = Self.snapshot(from: spotify)
                }
                if snapshot == nil {
                    clearWhenEmpty = true
                }
            }

            guard let self, self.pollGeneration == generation else { return }
            self.isPolling = false
            self.handle(snapshot: snapshot, clearWhenEmpty: clearWhenEmpty)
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
            sourceHints: hints,
            albumID: spotify.albumID,
            artistIDs: spotify.artistIDs,
            artistNames: spotify.artistNames,
            albumType: spotify.albumType,
            contentType: spotify.contentType,
            albumImageURL: spotify.albumArtURL
        )
    }

    private func handle(
        snapshot: DiscordNowPlayingSnapshot?,
        clearWhenEmpty: Bool = false
    ) {
        guard !isFrozen else { return }
        guard activeOverride == nil else { return }
        guard let snapshot, snapshot.playbackRate > 0 else {
            if clearWhenEmpty {
                clearCurrentActivity()
            }
            return
        }
        guard isSpotify(snapshot) else {
            clearCurrentActivity()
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
            String(Int(snapshot.duration))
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

        if let gateway, gateway.isReady, signature == lastSignature,
           let sentStart = lastSpotifyStart,
           abs(sentStart.timeIntervalSince(start)) < 5 {
            return
        }

        var activity: [String: Any] = [
            "name": "Spotify",
            "type": 2,
            "platform": DiscordPlatformIndicator.current.activityPlatform,
            "flags": 48
        ]

        let details = snapshot.title.count > 128
            ? String(snapshot.title.prefix(125)) + "..."
            : snapshot.title
        activity["details"] = details

        let stateArtists = snapshot.artistNames.isEmpty
            ? snapshot.artist
            : snapshot.artistNames.prefix(5)
                .map { $0.replacingOccurrences(of: ";", with: "") }
                .joined(separator: "; ")
        activity["state"] = String(stateArtists.prefix(128))

        var metadata: [String: Any] = [
            "type": snapshot.contentType,
            "button_urls": []
        ]
        if let albumID = snapshot.albumID, !albumID.isEmpty {
            metadata["album_id"] = albumID
        }
        if !snapshot.artistIDs.isEmpty {
            metadata["artist_ids"] = Array(snapshot.artistIDs.prefix(5))
        }
        activity["metadata"] = metadata

        if let syncID = syncIdentifier(snapshot) {
            activity["sync_id"] = syncID
        }

        if !userID.isEmpty {
            activity["party"] = ["id": "spotify:\(userID)"]
        }

        var timestamps: [String: Any] = [
            "start": Int(start.timeIntervalSince1970 * 1000),
            "end": Int((end ?? Date().addingTimeInterval(86_400)).timeIntervalSince1970 * 1000)
        ]
        activity["timestamps"] = timestamps

        var assets: [String: Any] = [:]
        if let imageID = spotifyArtworkID(snapshot) {
            assets["large_image"] = "spotify:\(imageID)"
        }
        if !snapshot.album.isEmpty,
           snapshot.albumType?.lowercased() != "single" {
            assets["large_text"] = String(snapshot.album.prefix(128))
        }
        if !assets.isEmpty {
            activity["assets"] = assets
        }

        currentActivityPayload = activity

        guard let gateway else { return }
        if gateway.updatePresence(
            activities: activities(main: activity),
            status: preferredStatus
        ) {
            lastSignature = signature
            lastSpotifyStart = start
        }
    }

    private func syncIdentifier(
        _ snapshot: DiscordNowPlayingSnapshot
    ) -> String? {
        guard let external = snapshot.externalIdentifier, !external.isEmpty else {
            return nil
        }

        if external.lowercased().hasPrefix("spotify:track:") {
            let id = String(external.dropFirst("spotify:track:".count))
            return id.isEmpty ? nil : id
        }

        if external.range(of: "^[A-Za-z0-9]{22}$", options: .regularExpression) != nil {
            return external
        }

        return nil
    }

    private func spotifyArtworkID(
        _ snapshot: DiscordNowPlayingSnapshot
    ) -> String? {
        guard let url = snapshot.albumImageURL?.absoluteString else { return nil }

        let prefix = "https://i.scdn.co/image/"
        guard url.hasPrefix(prefix) else { return nil }

        let id = String(url.dropFirst(prefix.count))
        guard !id.isEmpty else { return nil }
        return id.split(separator: "?").first.map(String.init)
    }

    func acceptDiscordActivity(
        details: String,
        state: String,
        album: String?,
        startedAt: Date?,
        endsAt: Date?
    ) {
        guard !isFrozen else { return }
        guard activeOverride == nil else { return }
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
    }

    /// Replaces the Spotify activity with a game activity (for example Roblox),
    /// or removes the override and resumes Spotify when `payload` is nil.
    func setRobloxActivity(
        payload: [String: Any]?,
        displayed: DiscordPresenceActivity?,
        priority: DiscordPresencePriority = .high
    ) {
        setOverrideActivity(
            source: "roblox",
            payload: payload,
            displayed: displayed,
            priority: priority
        )
    }

    /// Replaces the Spotify activity with a selected app's activity, or removes
    /// the override and resumes Spotify when `payload` is nil.
    func setAppActivity(
        payload: [String: Any]?,
        displayed: DiscordPresenceActivity?
    ) {
        setOverrideActivity(source: "app", payload: payload, displayed: displayed)
    }

    /// Replaces the Spotify activity with Fall Guys' activity, or removes the
    /// override and resumes Spotify when `payload` is nil.
    func setFallGuysActivity(
        payload: [String: Any]?,
        displayed: DiscordPresenceActivity?,
        priority: DiscordPresencePriority = .high
    ) {
        setOverrideActivity(
            source: "fallguys",
            payload: payload,
            displayed: displayed,
            priority: priority
        )
    }

    private func setOverrideActivity(
        source: String,
        payload: [String: Any]?,
        displayed: DiscordPresenceActivity?,
        priority: DiscordPresencePriority = .high
    ) {
        if let payload {
            activityOverrides[source] = ActivityOverride(
                payload: payload,
                displayed: displayed,
                priority: priority
            )
            overrideOrder.removeAll { $0 == source }
            overrideOrder.append(source)
            applyActiveOverride()
            return
        }

        guard activityOverrides[source] != nil else { return }
        activityOverrides.removeValue(forKey: source)
        overrideOrder.removeAll { $0 == source }
        applyActiveOverride()
        if activeOverride == nil {
            poll()
        }
    }

    private func applyActiveOverride() {
        let override = activeOverride
        currentActivityPayload = override?.payload
        lastSignature = nil
        lastSpotifyStart = nil
        setDisplayedActivity(override?.displayed)

        guard let gateway else { return }
        gateway.updatePresence(
            activities: activities(main: override?.payload),
            status: preferredStatus,
            priority: override?.priority ?? .high
        )
    }

    /// Sends the current activity again, for when Discord is missing the RPC.
    func resendPresence() {
        lastSignature = nil
        lastSpotifyStart = nil
        pushPresence(force: true)
        if activeOverride == nil {
            poll()
        }
    }

    private func clearCurrentActivity() {
        guard activeOverride == nil else { return }
        guard currentActivityPayload != nil || displayedActivity != nil else {
            return
        }

        currentActivityPayload = nil
        lastSignature = nil
        lastSpotifyStart = nil
        setDisplayedActivity(nil)

        if let gateway {
            gateway.updatePresence(
                activities: activities(main: nil),
                status: preferredStatus
            )
        }
    }

    private func setDisplayedActivity(_ activity: DiscordPresenceActivity?) {
        guard displayedActivity != activity else { return }
        displayedActivity = activity
        onActivityChange?(activity)
    }

    private func pushPresence(force: Bool = false) {
        guard let gateway else { return }
        gateway.updatePresence(
            activities: activities(main: currentActivityPayload),
            status: preferredStatus,
            force: force
        )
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
