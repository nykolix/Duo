import Foundation
import MediaPlayer
import UIKit

@MainActor
final class DiscordSpotifyPresence {
    static let shared = DiscordSpotifyPresence()

    private var gateway: DiscordGatewayClient?
    private var timer: Timer?
    private var lastSignature: String?
    private var preferredStatus = "online"

    private init() {}

    func setPreferredStatus(_ status: String) {
        guard preferredStatus != status else { return }
        preferredStatus = status
        lastSignature = nil
    }

    func start(gateway: DiscordGatewayClient) {
        if self.gateway === gateway, timer != nil {
            return
        }

        stop()
        self.gateway = gateway
        lastSignature = nil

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
    }

    func gatewayDidBecomeReady() {
        lastSignature = nil
        poll()
    }

    private func poll() {
        guard let gateway, gateway.isReady else { return }

        guard let info = MPNowPlayingInfoCenter.default().nowPlayingInfo,
              let title = info[MPMediaItemPropertyTitle] as? String,
              let artist = info[MPMediaItemPropertyArtist] as? String,
              !title.isEmpty,
              !artist.isEmpty else {
            return
        }

        guard doubleValue(info[MPNowPlayingInfoPropertyPlaybackRate]) ?? 1 > 0 else {
            return
        }
        guard isSpotify(info) else { return }

        let album = info[MPMediaItemPropertyAlbumTitle] as? String ?? ""
        let duration = doubleValue(info[MPMediaItemPropertyPlaybackDuration]) ?? 0
        let elapsed = doubleValue(info[MPNowPlayingInfoPropertyElapsedPlaybackTime]) ?? 0

        let start = Int((Date().timeIntervalSince1970 - elapsed) * 1000)
        let end = duration > 0 ? start + Int(duration * 1000) : nil

        let signature = "\(title)|\(artist)|\(album)|\(Int(duration))|\(start / 10_000)"
        guard signature != lastSignature else { return }

        var activity: [String: Any] = [
            "name": "Spotify",
            "type": 2,
            "details": title,
            "state": artist,
            "flags": 48
        ]

        if let syncID = externalIdentifier(info) {
            activity["sync_id"] = syncID
        }

        var timestamps: [String: Any] = ["start": start]
        if let end {
            timestamps["end"] = end
        }
        activity["timestamps"] = timestamps

        if !album.isEmpty {
            activity["assets"] = ["large_text": album]
        }

        guard gateway.setPresenceActivity(activity, status: preferredStatus) else {
            return
        }

        lastSignature = signature
    }

    private func doubleValue(_ value: Any?) -> Double? {
        if let double = value as? Double {
            return double
        }
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let int = value as? Int {
            return Double(int)
        }
        return nil
    }

    private func isSpotify(_ info: [String: Any]) -> Bool {
        let strings = info.values
            .compactMap { $0 as? String }
            .map { $0.lowercased() }

        if strings.contains(where: { $0.contains("spotify") }) {
            return true
        }

        if strings.contains(where: { value in
            value.contains("applemusic") ||
            value.contains("apple music") ||
            value.contains("com.apple.music") ||
            value.contains("music:")
        }) {
            return false
        }

        return true
    }

    private func externalIdentifier(_ info: [String: Any]) -> String? {
        if let value = info[MPNowPlayingInfoPropertyExternalContentIdentifier] as? String,
           !value.isEmpty {
            return value
        }

        return info.values
            .compactMap { $0 as? String }
            .first { $0.lowercased().contains("spotify") }
    }
}
