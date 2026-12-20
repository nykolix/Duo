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

    fileprivate var gatewayProfile: [String: Any] {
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
                "os": "Android",
                "browser": "Discord VR",
                "device": "Meta Quest 3",
                "system_locale": "en-US",
                "browser_user_agent": "Discord-Android/247116;ROM:12;Device:Meta Quest 3",
                "browser_version": "247.116",
                "os_version": "12",
                "referrer": "",
                "referring_domain": ""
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

enum DiscordClientIdentity: String, CaseIterable {
    case legacy
    case desktop
    case web
    case mobile
    case console
    case vr

    private static let storageKey = "UnoRESTIdentity"

    static var active: DiscordClientIdentity {
        get {
            guard let raw = UserDefaults.standard.string(forKey: storageKey),
                  let saved = DiscordClientIdentity(rawValue: raw) else {
                return .legacy
            }
            return saved
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: storageKey)
        }
    }

    static var fallbackOrder: [DiscordClientIdentity] {
        [.legacy, .web, .desktop, .mobile, .console, .vr]
    }

    var platform: DiscordPlatformIndicator? {
        DiscordPlatformIndicator(rawValue: rawValue)
    }
}

enum DiscordClientProperties {
    // The browser fingerprint that Discord originally accepted for REST
    // requests. REST can also fall back through the other identities below
    // when Discord rejects a fingerprint.
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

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

    static let header: String = encodeHeader(base)

    static var activeUserAgent: String {
        userAgent(for: DiscordClientIdentity.active)
    }

    static var activeHeader: String {
        header(for: DiscordClientIdentity.active)
    }

    static var platformUserAgent: String {
        platformProfile["browser_user_agent"] as? String ?? userAgent
    }

    static var platformHeader: String {
        encodeHeader(platformProfile)
    }

    private static var platformProfile: [String: Any] {
        var properties = DiscordPlatformIndicator.current.gatewayProfile
        for (key, value) in sharedProperties {
            properties[key] = value
        }
        return properties
    }

    static func userAgent(for identity: DiscordClientIdentity) -> String {
        profile(for: identity)["browser_user_agent"] as? String ?? userAgent
    }

    static func header(for identity: DiscordClientIdentity) -> String {
        encodeHeader(profile(for: identity))
    }

    private static func profile(
        for identity: DiscordClientIdentity
    ) -> [String: Any] {
        if identity == .legacy {
            return base
        }
        guard let platform = identity.platform else {
            return base
        }
        var properties = platform.gatewayProfile
        for (key, value) in sharedProperties {
            properties[key] = value
        }
        return properties
    }

    static func gatewayProperties(
        platformOverride: Bool = true
    ) -> [String: Any] {
        var properties = platformOverride
            ? platformProfile
            : profile(for: DiscordClientIdentity.active)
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
