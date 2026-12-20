import Foundation

enum DiscordPlatformIndicator: String, CaseIterable, Identifiable {
    case desktop

    static var current: DiscordPlatformIndicator {
        .desktop
    }

    var id: String {
        rawValue
    }

    var title: String {
        "Desktop"
    }

    var subtitle: String {
        "Discord desktop app · desktop icon"
    }

    var iconName: String {
        "desktopcomputer"
    }

    var activityPlatform: String {
        "desktop"
    }
}

enum DiscordClientProperties {
    // Uno identifies as the official Discord desktop client (Windows,
    // 0.0.421, build 663810). Its IDENTIFY sends capabilities 1734653
    // (which includes AUTH_TOKEN_REFRESH) and echoes READY's qos_token.
    private static let clientVersion = "0.0.421"
    private static let buildNumber = 663_810
    private static let electronVersion = "37.6.0"
    private static let chromeVersion = "138.0.7204.251"

    static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) discord/\(clientVersion) Chrome/\(chromeVersion) Electron/\(electronVersion) Safari/537.36"

    static let capabilities = 1_734_653

    private static let launchID = UUID().uuidString.lowercased()

    static let installationID: String = {
        let key = "UnoInstallationID"
        if let stored = UserDefaults.standard.string(forKey: key),
           !stored.isEmpty {
            return stored
        }

        let identifier = UUID().uuidString.lowercased()
        UserDefaults.standard.set(identifier, forKey: key)
        return identifier
    }()

    private static let base: [String: Any] = [
        "os": "Windows",
        "browser": "Discord Client",
        "device": "",
        "device_model_name": "",
        "system_locale": "en-US",
        "has_client_mods": false,
        "client_version": clientVersion,
        "os_version": "10.0.22631",
        "os_sdk_version": "10",
        "os_arch": "x64",
        "app_arch": "x64",
        "release_channel": "stable",
        "client_build_number": buildNumber,
        "native_build_number": 0,
        "client_event_source": NSNull(),
        "client_launch_id": launchID,
        "browser_user_agent": userAgent,
        "browser_version": electronVersion
    ]

    static let header: String = encodeHeader(base)

    static func gatewayProperties() -> [String: Any] {
        var properties = base
        properties["client_app_state"] = "focused"
        properties["is_fast_connect"] = false
        properties["gateway_connect_reasons"] = "COLD_START"
        properties["installation_id"] = installationID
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
