import Foundation
import UIKit

struct DiscordNowPlayingSnapshot {
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let elapsed: Double
    let playbackRate: Double
    let externalIdentifier: String?
    let bundleIdentifier: String?
    let isMusicApp: Bool
    let sourceHints: [String]
    var albumID: String? = nil
    var artistIDs: [String] = []
    var artistNames: [String] = []
    var albumType: String? = nil
    var contentType: String = "track"
    var albumImageURL: URL? = nil
}

@MainActor
enum DiscordNowPlayingReader {
    private typealias MediaRemoteCallback = @convention(block) (
        [String: Any]?,
        String?
    ) -> Void

    @_silgen_name("uno_mediaremote_fetch")
    private static func fetchMediaRemote(
        _ completion: @escaping MediaRemoteCallback
    )

    static func read() async -> DiscordNowPlayingSnapshot? {
        await withCheckedContinuation { continuation in
            current { snapshot in
                continuation.resume(returning: snapshot)
            }
        }
    }

    static func current(
        completion: @escaping (DiscordNowPlayingSnapshot?) -> Void
    ) {
        var finished = false
        let finish: (DiscordNowPlayingSnapshot?) -> Void = { snapshot in
            guard !finished else { return }
            finished = true
            completion(snapshot)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            finish(nil)
        }

        fetchMediaRemote { information, appName in
            DispatchQueue.main.async {
                finish(snapshot(from: information, appName: appName))
            }
        }
    }

    private static func snapshot(
        from info: [String: Any]?,
        appName: String?
    ) -> DiscordNowPlayingSnapshot? {
        guard let info else { return nil }

        guard let title = info["kMRMediaRemoteNowPlayingInfoTitle"] as? String,
              let artist = info["kMRMediaRemoteNowPlayingInfoArtist"] as? String,
              !title.isEmpty,
              !artist.isEmpty else {
            return nil
        }

        let album = info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String ?? ""
        let duration = doubleValue(info["kMRMediaRemoteNowPlayingInfoDuration"]) ?? 0
        let elapsed = doubleValue(info["kMRMediaRemoteNowPlayingInfoElapsedTime"]) ?? 0
        let rate = doubleValue(info["kMRMediaRemoteNowPlayingInfoPlaybackRate"]) ?? 1
        let external = info[
            "kMRMediaRemoteNowPlayingInfoExternalContentIdentifier"
        ] as? String
        let bundle = info["kMRMediaRemoteNowPlayingInfoClientBundleIdentifier"] as? String
            ?? appName

        var isMusicApp = false
        if let number = info["kMRMediaRemoteNowPlayingInfoIsMusicApp"] as? NSNumber {
            isMusicApp = number.boolValue
        } else if let flag = info["kMRMediaRemoteNowPlayingInfoIsMusicApp"] as? Bool {
            isMusicApp = flag
        }

        var hints: [String] = []
        if let appName, !appName.isEmpty {
            hints.append(appName)
        }
        for value in info.values {
            if let string = value as? String {
                hints.append(string)
            }
        }
        if let clientData = info[
            "kMRMediaRemoteNowPlayingInfoClientPropertiesData"
        ] as? Data {
            hints.append(contentsOf: printableStrings(from: clientData))
        }

        return DiscordNowPlayingSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsed: elapsed,
            playbackRate: rate,
            externalIdentifier: external,
            bundleIdentifier: bundle,
            isMusicApp: isMusicApp,
            sourceHints: hints
        )
    }

    private static func printableStrings(from data: Data) -> [String] {
        var results: [String] = []
        var current: [UInt8] = []

        func flush() {
            if current.count >= 4,
               let string = String(bytes: current, encoding: .utf8) {
                results.append(string)
            }
            current.removeAll(keepingCapacity: true)
        }

        for byte in data {
            if byte >= 32 && byte < 127 {
                current.append(byte)
            } else {
                flush()
            }
        }
        flush()

        return results
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let double = value as? Double {
            return double
        }
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let int = value as? Int {
            return Double(int)
        }
        if let string = value as? String {
            return Double(string)
        }
        return nil
    }
}
