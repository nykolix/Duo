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

    fileprivate var properties: [String: Any] {
        switch self {
        case .desktop:
            return [
                "os": "Windows",
                "browser": "Discord Client",
                "device": "",
                "system_locale": "en-US",
                "browser_user_agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
                "browser_version": "124.0.0.0",
                "os_version": "10",
                "referrer": "",
                "referring_domain": ""
            ]
        case .web:
            return [
                "os": "Linux",
                "browser": "Chrome",
                "device": "",
                "system_locale": "en-US",
                "browser_user_agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
                "browser_version": "124.0.0.0",
                "os_version": "",
                "referrer": "",
                "referring_domain": ""
            ]
        case .console:
            return [
                "os": "Console",
                "browser": "Discord Embedded",
                "device": "Xbox Series X",
                "system_locale": "en-US",
                "browser_user_agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64; Xbox; Xbox Series X) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/46.0.2486.0 Safari/537.36 Edge/13.10586",
                "browser_version": "",
                "os_version": "",
                "referrer": "",
                "referring_domain": ""
            ]
        case .mobile:
            return [
                "os": "iOS",
                "browser": "Discord iOS",
                "device": "iPhone16,2",
                "system_locale": "en-US",
                "browser_user_agent": "Discord/268.0 CFNetwork/1474 Darwin/23.0.0",
                "browser_version": "268.0",
                "os_version": "17.4.1",
                "referrer": "",
                "referring_domain": ""
            ]
        case .vr:
            return [
                "os": "Console",
                "browser": "Discord VR",
                "device": "VR-Headset",
                "system_locale": "en-US",
                "browser_user_agent": "DiscordVR/12.45",
                "browser_version": "23.7.91",
                "os_version": "10.0.45",
                "referrer": "",
                "referring_domain": ""
            ]
        }
    }
}

enum DiscordClientProperties {
    static var userAgent: String {
        indicator.properties["browser_user_agent"] as? String ?? ""
    }

    private static let launchID = UUID().uuidString.lowercased()
    private static let heartbeatSessionID = UUID().uuidString.lowercased()

    private static var indicator: DiscordPlatformIndicator {
        DiscordPlatformIndicator.current
    }

    private static var base: [String: Any] {
        var properties = indicator.properties
        properties["release_channel"] = "stable"
        properties["client_build_number"] = 396_858
        properties["has_client_mods"] = false
        properties["client_launch_id"] = launchID
        properties["client_heartbeat_session_id"] = heartbeatSessionID
        properties["client_app_state"] = "focused"
        return properties
    }

    static var header: String {
        guard let data = try? JSONSerialization.data(withJSONObject: base) else {
            return ""
        }
        return data.base64EncodedString()
    }

    static var gatewayProperties: [String: Any] {
        var properties = base
        let nanoseconds = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
        properties["launch_signature"] = String(nanoseconds)
        return properties
    }
}
