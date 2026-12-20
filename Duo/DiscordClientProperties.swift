import Foundation

enum DiscordPlatformIndicator: String, CaseIterable, Identifiable {
    case desktop
    case web
    case console
    case mobile
    case vr

    private static let storageKey = "UnoPlatformIndicator"

    static var current: DiscordPlatformIndicator {
        get {
            guard let raw = UserDefaults.standard.string(forKey: storageKey),
                  let saved = DiscordPlatformIndicator(rawValue: raw) else {
                return .mobile
            }
            return saved
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: storageKey)
        }
    }

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .desktop:
            return "PC"
        case .web:
            return "Web"
        case .console:
            return "Console"
        case .mobile:
            return "Mobile"
        case .vr:
            return "VR"
        }
    }

    var subtitle: String {
        switch self {
        case .desktop:
            return "Desktop app · green circle"
        case .web:
            return "Browser · web icon"
        case .console:
            return "Game console · controller icon"
        case .mobile:
            return "Phone app · phone icon"
        case .vr:
            return "VR headset · VR icon"
        }
    }

    var iconName: String {
        switch self {
        case .desktop:
            return "circle.fill"
        case .web:
            return "globe"
        case .console:
            return "gamecontroller.fill"
        case .mobile:
            return "iphone"
        case .vr:
            return "visionpro"
        }
    }

    var gatewayIdentity: [String: String] {
        switch self {
        case .desktop:
            return [
                "os": "Windows",
                "browser": "Discord Client",
                "device": ""
            ]
        case .web:
            return [
                "os": "Linux",
                "browser": "Chrome",
                "device": ""
            ]
        case .console:
            return [
                "os": "Console",
                "browser": "Discord Embedded",
                "device": "Xbox Series X"
            ]
        case .mobile:
            return [
                "os": "iOS",
                "browser": "Discord iOS",
                "device": "iPhone16,2"
            ]
        case .vr:
            return [
                "os": "Console",
                "browser": "Discord VR",
                "device": "VR-Headset"
            ]
        }
    }

    var activityPlatform: String {
        switch self {
        case .desktop:
            return "desktop"
        case .web:
            return "web"
        case .console:
            return "console"
        case .mobile:
            return "ios"
        case .vr:
            return "android"
        }
    }
}

enum DiscordClientProperties {
    // The browser fingerprint that Discord already accepts for REST and the
    // Gateway handshake. Platform spoofing only changes os/browser/device in
    // the Gateway IDENTIFY properties, the same fields Discord uses for its
    // platform indicator.
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

    private static let launchID = UUID().uuidString.lowercased()
    private static let heartbeatSessionID = UUID().uuidString.lowercased()

    private static let base: [String: Any] = [
        "os": "iOS",
        "browser": "Mobile Safari",
        "device": "iPhone",
        "system_locale": "en-US",
        "browser_user_agent": userAgent,
        "browser_version": "26.0",
        "os_version": "26.0",
        "release_channel": "stable",
        "client_build_number": 396_858,
        "has_client_mods": false,
        "client_launch_id": launchID,
        "client_heartbeat_session_id": heartbeatSessionID,
        "client_app_state": "focused"
    ]

    static let header: String = {
        guard let data = try? JSONSerialization.data(withJSONObject: base) else {
            return ""
        }
        return data.base64EncodedString()
    }()

    static func gatewayProperties(
        platformOverride: Bool = true
    ) -> [String: Any] {
        var properties = base
        if platformOverride {
            for (key, value) in DiscordPlatformIndicator.current.gatewayIdentity {
                properties[key] = value
            }
        }
        let nanoseconds = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
        properties["launch_signature"] = String(nanoseconds)
        return properties
    }
}
