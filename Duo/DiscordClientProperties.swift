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

    /// Discord picks the platform indicator from the IDENTIFY `browser` field.
    /// Only this field changes between platforms; the rest of the client
    /// identity stays on the mobile profile that already connects cleanly.
    var browserMarker: String {
        switch self {
        case .desktop:
            return "Discord Client"
        case .web:
            return "Chrome"
        case .console:
            return "Discord Embedded"
        case .mobile:
            return "Discord iOS"
        case .vr:
            return "Discord VR"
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
    // The browser fingerprint used for REST requests. This stays fixed so token
    // authentication does not see a changing client.
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

    // The Gateway fingerprint that already reaches READY. Platform indicator
    // changes only alter `browser` in the IDENTIFY properties below.
    static let gatewayUserAgent = "Discord/268.0 CFNetwork/1474 Darwin/23.0.0"

    private static let launchID = UUID().uuidString.lowercased()
    private static let heartbeatSessionID = UUID().uuidString.lowercased()

    private static let sharedProperties: [String: Any] = [
        "release_channel": "stable",
        "client_build_number": 396_858,
        "has_client_mods": false,
        "client_launch_id": launchID,
        "client_heartbeat_session_id": heartbeatSessionID,
        "client_app_state": "focused"
    ]

    private static let base: [String: Any] = {
        var properties: [String: Any] = [
            "os": "iOS",
            "browser": "Mobile Safari",
            "device": "iPhone",
            "system_locale": "en-US",
            "browser_user_agent": userAgent,
            "browser_version": "26.0",
            "os_version": "26.0"
        ]
        for (key, value) in sharedProperties {
            properties[key] = value
        }
        return properties
    }()

    private static let gatewayBase: [String: Any] = {
        var properties: [String: Any] = [
            "os": "iOS",
            "browser": "Discord iOS",
            "device": "iPhone16,2",
            "system_locale": "en-US",
            "browser_user_agent": gatewayUserAgent,
            "browser_version": "268.0",
            "os_version": "17.4.1",
            "referrer": "",
            "referring_domain": ""
        ]
        for (key, value) in sharedProperties {
            properties[key] = value
        }
        return properties
    }()

    static let header: String = encodeHeader(base)
    static let gatewayHeader: String = encodeHeader(gatewayBase)

    static func gatewayProperties(
        platformOverride: Bool = true
    ) -> [String: Any] {
        var properties = platformOverride ? gatewayBase : base
        if platformOverride {
            properties["browser"] = DiscordPlatformIndicator.current.browserMarker
        }
        let nanoseconds = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
        properties["launch_signature"] = String(nanoseconds)
        return properties
    }

    private static func encodeHeader(_ properties: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: properties
        ) else {
            return ""
        }
        return data.base64EncodedString()
    }
}
