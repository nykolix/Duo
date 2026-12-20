import Foundation

enum DiscordPlatformIndicator: String, CaseIterable, Identifiable {
    case web

    static var current: DiscordPlatformIndicator {
        .web
    }

    var id: String {
        rawValue
    }

    var title: String {
        "Web"
    }

    var subtitle: String {
        "Chrome on Windows · globe icon"
    }

    var iconName: String {
        "globe"
    }

    var activityPlatform: String {
        "web"
    }
}

enum DiscordClientProperties {
    // Uno identifies as the Discord web client in Chrome on Windows. Discord
    // revokes user tokens that identify with mobile/console-style properties
    // (close code 4004), while the web identity stays accepted.
    private static let chromeMajor = "159"
    private static let fallbackBuildNumber = 685_495

    static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/\(chromeMajor).0.0.0 Safari/537.36"

    private static let launchID = UUID().uuidString.lowercased()
    private static let heartbeatSessionID = UUID().uuidString.lowercased()

    private static let base: [String: Any] = [
        "os": "Windows",
        "browser": "Chrome",
        "device": "",
        "device_model_name": "",
        "system_locale": "en-US",
        "has_client_mods": false,
        "browser_user_agent": userAgent,
        "browser_version": "\(chromeMajor).0.0.0",
        "os_version": "10",
        "referrer": "",
        "referring_domain": "",
        "referrer_current": "",
        "referring_domain_current": "",
        "release_channel": "stable",
        "client_build_number": fallbackBuildNumber,
        "client_event_source": NSNull(),
        "client_launch_id": launchID,
        "client_heartbeat_session_id": heartbeatSessionID,
        "client_app_state": "focused"
    ]

    static let header: String = encodeHeader(base)

    static func gatewayProperties() -> [String: Any] {
        base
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
