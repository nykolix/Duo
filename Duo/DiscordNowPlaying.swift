import Darwin
import Foundation
import MediaPlayer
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
}

@MainActor
enum DiscordNowPlayingReader {
    private typealias GetNowPlayingInfoFunction = @convention(c) (
        DispatchQueue,
        @escaping ([String: Any]) -> Void
    ) -> Void

    private typealias RegisterNotificationsFunction = @convention(c) (DispatchQueue) -> Void

    private static let mediaRemoteHandle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",
        RTLD_NOW | RTLD_GLOBAL
    )

    private static let getNowPlayingInfo: GetNowPlayingInfoFunction? = {
        guard let mediaRemoteHandle,
              let pointer = dlsym(mediaRemoteHandle, "MRMediaRemoteGetNowPlayingInfo") else {
            return nil
        }
        return unsafeBitCast(pointer, to: GetNowPlayingInfoFunction.self)
    }()

    private static let registerForNotifications: RegisterNotificationsFunction? = {
        guard let mediaRemoteHandle,
              let pointer = dlsym(
                  mediaRemoteHandle,
                  "MRMediaRemoteRegisterForNowPlayingNotifications"
              ) else {
            return nil
        }
        return unsafeBitCast(pointer, to: RegisterNotificationsFunction.self)
    }()

    private static var didPrepare = false

    static func prepare() {
        guard !didPrepare else { return }
        didPrepare = true
        _ = mediaRemoteHandle
        registerForNotifications?(DispatchQueue.main)
    }

    static func current(
        completion: @escaping (DiscordNowPlayingSnapshot?) -> Void
    ) {
        prepare()

        if let info = MPNowPlayingInfoCenter.default().nowPlayingInfo,
           let snapshot = snapshot(fromPlaybackInfo: info) {
            completion(snapshot)
            return
        }

        if let snapshot = snapshotFromNowPlayingRequest() {
            completion(snapshot)
            return
        }

        guard let getNowPlayingInfo else {
            completion(nil)
            return
        }

        var finished = false
        let finish: (DiscordNowPlayingSnapshot?) -> Void = { snapshot in
            guard !finished else { return }
            finished = true
            completion(snapshot)
        }

        // Never leave a poll hanging if the private framework does not answer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            finish(nil)
        }

        getNowPlayingInfo(DispatchQueue.main) { information in
            DispatchQueue.main.async {
                finish(snapshot(fromMediaRemoteInfo: information))
            }
        }
    }

    // New MediaRemote API used by iOS 26/27: MRNowPlayingRequest.
    private static func snapshotFromNowPlayingRequest() -> DiscordNowPlayingSnapshot? {
        guard let requestClass = NSClassFromString("MRNowPlayingRequest") else {
            return nil
        }

        var extraHints: [String] = []
        var bundleIdentifier: String?

        if let path = callClassMethod(requestClass, "localNowPlayingPlayerPath"),
           let client = value(path, "client") {
            if let name = value(client, "displayName") as? String, !name.isEmpty {
                extraHints.append(name)
            }
            if let bundle = value(client, "bundleIdentifier") as? String, !bundle.isEmpty {
                bundleIdentifier = bundle
                extraHints.append(bundle)
            }
        }

        guard let item = callClassMethod(requestClass, "localNowPlayingItem") else {
            return nil
        }

        if let info = value(item, "nowPlayingInfo") as? [String: Any],
           var snapshot = snapshot(
               fromMediaRemoteInfo: info,
               extraHints: extraHints,
               bundleIdentifier: bundleIdentifier
           ) {
            return snapshot
        }

        return snapshot(fromContentItem: item, extraHints: extraHints)
    }

    private static func snapshot(
        fromContentItem item: AnyObject,
        extraHints: [String]
    ) -> DiscordNowPlayingSnapshot? {
        guard let metadata = value(item, "metadata") else { return nil }

        var info: [String: Any] = [:]
        if let title = value(metadata, "title") as? String {
            info["kMRMediaRemoteNowPlayingInfoTitle"] = title
        }
        if let artist = value(metadata, "trackArtistName") as? String {
            info["kMRMediaRemoteNowPlayingInfoArtist"] = artist
        }
        if let album = value(metadata, "albumName") as? String {
            info["kMRMediaRemoteNowPlayingInfoAlbum"] = album
        }
        if let duration = value(metadata, "duration") {
            info["kMRMediaRemoteNowPlayingInfoDuration"] = duration
        }
        if let elapsed = value(metadata, "elapsedTime") {
            info["kMRMediaRemoteNowPlayingInfoElapsedTime"] = elapsed
        }
        if let rate = value(metadata, "playbackRate") {
            info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] = rate
        }

        return snapshot(fromMediaRemoteInfo: info, extraHints: extraHints)
    }

    private static func snapshot(
        fromPlaybackInfo info: [String: Any]
    ) -> DiscordNowPlayingSnapshot? {
        guard let title = info[MPMediaItemPropertyTitle] as? String,
              let artist = info[MPMediaItemPropertyArtist] as? String,
              !title.isEmpty,
              !artist.isEmpty else {
            return nil
        }

        let album = info[MPMediaItemPropertyAlbumTitle] as? String ?? ""
        let duration = doubleValue(info[MPMediaItemPropertyPlaybackDuration]) ?? 0
        let elapsed = doubleValue(info[MPNowPlayingInfoPropertyElapsedPlaybackTime]) ?? 0
        let rate = doubleValue(info[MPNowPlayingInfoPropertyPlaybackRate]) ?? 1
        let external = info[MPNowPlayingInfoPropertyExternalContentIdentifier] as? String

        var hints: [String] = []
        for value in info.values {
            if let string = value as? String {
                hints.append(string)
            } else if let url = value as? URL {
                hints.append(url.absoluteString)
            }
        }

        return DiscordNowPlayingSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsed: elapsed,
            playbackRate: rate,
            externalIdentifier: external,
            bundleIdentifier: nil,
            isMusicApp: false,
            sourceHints: hints
        )
    }

    private static func snapshot(
        fromMediaRemoteInfo info: [String: Any],
        extraHints: [String] = [],
        bundleIdentifier: String? = nil
    ) -> DiscordNowPlayingSnapshot? {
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
        let bundle = bundleIdentifier ?? (
            info["kMRMediaRemoteNowPlayingInfoClientBundleIdentifier"] as? String
        )

        var isMusicApp = false
        if let number = info["kMRMediaRemoteNowPlayingInfoIsMusicApp"] as? NSNumber {
            isMusicApp = number.boolValue
        } else if let flag = info["kMRMediaRemoteNowPlayingInfoIsMusicApp"] as? Bool {
            isMusicApp = flag
        }

        var hints = extraHints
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

    private static func callClassMethod(
        _ cls: AnyClass,
        _ name: String
    ) -> AnyObject? {
        let selector = NSSelectorFromString(name)
        guard let method = class_getClassMethod(cls, selector) else { return nil }
        let imp = method_getImplementation(method)
        typealias Function = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
        let receiver = unsafeBitCast(cls, to: AnyObject.self)
        return unsafeBitCast(imp, to: Function.self)(receiver, selector)?.takeUnretainedValue()
    }

    private static func value(_ object: AnyObject?, _ key: String) -> AnyObject? {
        guard let object, let ns = object as? NSObject else { return nil }
        guard ns.responds(to: NSSelectorFromString(key)) else { return nil }
        return ns.value(forKey: key) as AnyObject?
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
