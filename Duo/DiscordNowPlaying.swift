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
            fetchViaController(completion: completion)
            return
        }

        var finished = false
        let finish: (DiscordNowPlayingSnapshot?) -> Void = { snapshot in
            guard !finished else { return }
            finished = true
            if let snapshot {
                completion(snapshot)
            } else {
                fetchViaController(completion: completion)
            }
        }

        // Never leave a poll hanging if the private framework does not answer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            finish(nil)
        }

        getNowPlayingInfo(DispatchQueue.main) { information in
            DispatchQueue.main.async {
                finish(snapshot(fromMediaRemoteInfo: information))
            }
        }
    }

    // Newest MediaRemote controller API, used by iOS 26/27 clients.
    private static func fetchViaController(
        completion: @escaping (DiscordNowPlayingSnapshot?) -> Void
    ) {
        guard let destinationClass = NSClassFromString("MRDestination"),
              let configClass = NSClassFromString("MRNowPlayingControllerConfiguration"),
              let controllerClass = NSClassFromString("MRNowPlayingController"),
              let destination = callClassMethod(
                  destinationClass,
                  "userSelectedDestination"
              ),
              let configAlloc = callClassMethod(configClass, "alloc") else {
            completion(nil)
            return
        }

        guard let config = callObjectMethod(
            configAlloc,
            "initWithDestination:",
            destination
        ) else {
            releaseObject(configAlloc)
            completion(nil)
            return
        }

        setValue(config, key: "singleShot", value: false)
        setValue(config, key: "requestPlaybackState", value: true)
        setValue(config, key: "requestPlaybackQueue", value: true)

        guard let controllerAlloc = callClassMethod(controllerClass, "alloc") else {
            releaseObject(configAlloc)
            completion(nil)
            return
        }

        guard let controller = callObjectMethod(
            controllerAlloc,
            "initWithConfiguration:",
            config
        ) else {
            releaseObject(controllerAlloc)
            releaseObject(configAlloc)
            completion(nil)
            return
        }

        callObjectMethodVoid(controller, "beginLoadingUpdates")

        var attempts = 0
        var finished = false

        func finish(_ snapshot: DiscordNowPlayingSnapshot?) {
            guard !finished else { return }
            finished = true
            callObjectMethodVoid(controller, "endLoadingUpdates")
            releaseObject(controllerAlloc)
            releaseObject(configAlloc)
            completion(snapshot)
        }

        func pollResponse() {
            guard !finished else { return }

            if let response = value(controller, "response"),
               let snapshot = snapshot(fromControllerResponse: response) {
                finish(snapshot)
                return
            }

            attempts += 1
            if attempts >= 12 {
                finish(nil)
                return
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                pollResponse()
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            pollResponse()
        }
    }

    private static func snapshot(
        fromControllerResponse response: AnyObject
    ) -> DiscordNowPlayingSnapshot? {
        guard let queue = value(response, "playbackQueue"),
              let items = value(queue, "contentItems") as? [AnyObject],
              !items.isEmpty else {
            return nil
        }

        let location = (value(queue, "location") as? NSNumber)?.intValue ?? 0
        let item = (location >= 0 && location < items.count)
            ? items[location]
            : items[0]

        guard let metadata = value(item, "metadata") else { return nil }

        let title = value(metadata, "title") as? String ?? ""
        let artist = value(metadata, "trackArtistName") as? String ?? ""
        guard !title.isEmpty, !artist.isEmpty else { return nil }

        let album = value(metadata, "albumName") as? String ?? ""
        let duration = doubleValue(value(metadata, "duration")) ?? 0
        let elapsed = doubleValue(value(metadata, "elapsedTime")) ?? 0

        var rate = doubleValue(value(response, "playbackRate")) ?? 1
        if rate == 0,
           let state = (value(response, "playbackState") as? NSNumber)?.intValue,
           state == 1 {
            rate = 1
        }

        var info: [String: Any] = [
            "kMRMediaRemoteNowPlayingInfoTitle": title,
            "kMRMediaRemoteNowPlayingInfoArtist": artist,
            "kMRMediaRemoteNowPlayingInfoAlbum": album,
            "kMRMediaRemoteNowPlayingInfoDuration": duration,
            "kMRMediaRemoteNowPlayingInfoElapsedTime": elapsed,
            "kMRMediaRemoteNowPlayingInfoPlaybackRate": rate
        ]

        var extraHints: [String] = []
        if let nowPlayingInfo = value(metadata, "nowPlayingInfo") as? [String: Any] {
            for (key, value) in nowPlayingInfo where info[key] == nil {
                info[key] = value
            }
        }
        for value in info.values {
            if let string = value as? String {
                extraHints.append(string)
            }
        }

        return snapshot(fromMediaRemoteInfo: info, extraHints: extraHints)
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

    private static func callObjectMethod(
        _ object: AnyObject,
        _ name: String,
        _ argument: AnyObject? = nil
    ) -> AnyObject? {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(object_getClass(object), selector) else {
            return nil
        }
        let imp = method_getImplementation(method)

        if let argument {
            typealias Function = @convention(c) (
                AnyObject,
                Selector,
                AnyObject?
            ) -> Unmanaged<AnyObject>?
            return unsafeBitCast(imp, to: Function.self)(
                object,
                selector,
                argument
            )?.takeUnretainedValue()
        }

        typealias Function = @convention(c) (
            AnyObject,
            Selector
        ) -> Unmanaged<AnyObject>?
        return unsafeBitCast(imp, to: Function.self)(
            object,
            selector
        )?.takeUnretainedValue()
    }

    private static func callObjectMethodVoid(
        _ object: AnyObject,
        _ name: String
    ) {
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(object_getClass(object), selector) else {
            return
        }
        let imp = method_getImplementation(method)
        typealias Function = @convention(c) (AnyObject, Selector) -> Void
        unsafeBitCast(imp, to: Function.self)(object, selector)
    }

    private static func setValue(
        _ object: AnyObject,
        key: String,
        value: Any
    ) {
        guard let ns = object as? NSObject else { return }
        let setter = "set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
        guard ns.responds(to: NSSelectorFromString(setter)) else { return }
        ns.setValue(value, forKey: key)
    }

    private static func releaseObject(_ object: AnyObject) {
        Unmanaged.passUnretained(object).release()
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
