import Foundation

enum DiscordPlatformIndicator: String, CaseIterable, Identifiable {
    case mobile

    static var current: DiscordPlatformIndicator {
        .mobile
    }

    var id: String {
        rawValue
    }

    var title: String {
        "Phone"
    }

    var subtitle: String {
        "Phone app · phone icon"
    }

    var iconName: String {
        "iphone"
    }

    var activityPlatform: String {
        "ios"
    }
}

enum DiscordClientProperties {
    // REST uses the browser fingerprint that Discord already accepts.
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

    // The Gateway always uses the mobile Discord identity. This is the profile
    // that reaches READY without switching to any other platform.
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

    static func gatewayProperties() -> [String: Any] {
        var properties = gatewayBase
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
