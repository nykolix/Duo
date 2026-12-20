import Foundation

/// Where the user's token came from.
///
/// Discord ties a user token to the client that created it: when REST or the
/// Gateway presents another client's identity (the super-properties `browser`
/// field, or `os` together with a new IP), Discord revokes the token and the
/// Gateway closes with 4004. Every request must therefore use the identity of
/// the client the token was copied from.
enum DiscordPlatformIndicator: String, CaseIterable, Identifiable {
    case discordMobile
    case safariMobile
    case discordDesktop
    case chromeWeb

    private static let storageKey = "UnoPlatformIndicator"

    static var current: DiscordPlatformIndicator {
        get {
            guard let raw = UserDefaults.standard.string(forKey: storageKey),
                  let saved = DiscordPlatformIndicator(rawValue: raw) else {
                return .discordMobile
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
        case .discordMobile:
            return "Discord app"
        case .safariMobile:
            return "Safari"
        case .discordDesktop:
            return "Discord desktop"
        case .chromeWeb:
            return "Chrome"
        }
    }

    var subtitle: String {
        switch self {
        case .discordMobile:
            return "Discord app on iPhone · phone indicator"
        case .safariMobile:
            return "Safari on iPhone · web indicator"
        case .discordDesktop:
            return "Discord for Windows · desktop indicator"
        case .chromeWeb:
            return "Chrome on Windows · web indicator"
        }
    }

    var iconName: String {
        switch self {
        case .discordMobile:
            return "iphone"
        case .safariMobile:
            return "safari"
        case .discordDesktop:
            return "desktopcomputer"
        case .chromeWeb:
            return "globe"
        }
    }

    var activityPlatform: String {
        switch self {
        case .discordMobile:
            return "ios"
        case .safariMobile, .chromeWeb:
            return "web"
        case .discordDesktop:
            return "desktop"
        }
    }

    /// The identity whose client properties match the ones Discord's own web
    /// page used when it created the token during the built-in login.
    static func matching(
        superProperties: [String: Any]
    ) -> DiscordPlatformIndicator? {
        let browser = (superProperties["browser"] as? String ?? "").lowercased()
        let os = (superProperties["os"] as? String ?? "").lowercased()

        if browser.contains("discord ios") {
            return .discordMobile
        }
        if browser.contains("discord") {
            return .discordDesktop
        }
        if browser.contains("chrome") {
            return .chromeWeb
        }
        if browser.contains("safari") {
            return .safariMobile
        }
        if os.contains("ios") {
            return .safariMobile
        }
        return nil
    }
}

enum DiscordClientProperties {
    // The official desktop client's capabilities value (includes
    // AUTH_TOKEN_REFRESH at bit 8).
    static let capabilities = 1_734_653

    private static let launchID = UUID().uuidString.lowercased()
    private static let heartbeatSessionID = UUID().uuidString.lowercased()
    private static let launchSignature = UUID().uuidString.lowercased()
    private static let mobileLaunchSignature = String(
        UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
    )

    private static let deviceVendorID: String = {
        let key = "UnoDeviceVendorID"
        if let stored = UserDefaults.standard.string(forKey: key),
           !stored.isEmpty {
            return stored
        }

        let identifier = UUID().uuidString
        UserDefaults.standard.set(identifier, forKey: key)
        return identifier
    }()

    private static var indicator: DiscordPlatformIndicator {
        DiscordPlatformIndicator.current
    }

    private static let webLoginKey = "UnoWebLoginProperties"

    /// The super properties captured from the built-in Discord login page. When
    /// a token was made there, Uno sends these exact properties (and its
    /// browser user agent) so every request presents the client that created
    /// the token.
    static var webLoginProperties: [String: Any]? {
        get {
            guard let data = UserDefaults.standard.data(forKey: webLoginKey),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            return json
        }
        set {
            guard let newValue,
                  let data = try? JSONSerialization.data(withJSONObject: newValue) else {
                UserDefaults.standard.removeObject(forKey: webLoginKey)
                return
            }
            UserDefaults.standard.set(data, forKey: webLoginKey)
        }
    }

    static var usesWebLogin: Bool {
        webLoginProperties != nil
    }

    static var userAgent: String {
        if let override = webLoginProperties,
           let userAgent = override["browser_user_agent"] as? String,
           !userAgent.isEmpty {
            return userAgent
        }

        switch indicator {
        case .discordMobile:
            return "Discord/58755 CFNetwork/1494.0.7 Darwin/23.4.0"
        case .safariMobile:
            return "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"
        case .discordDesktop:
            return "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) discord/1.0.9275 Chrome/152.0.7977.169 Electron/44.13.2 Safari/537.36"
        case .chromeWeb:
            return "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Safari/537.36"
        }
    }

    private static var base: [String: Any] {
        if let override = webLoginProperties {
            return override
        }

        switch indicator {
        case .discordMobile:
            return [
                "os": "iOS",
                "browser": "Discord iOS",
                "device": "iPhone14,5",
                "system_locale": "en-US",
                "has_client_mods": false,
                "client_version": "227.0",
                "release_channel": "stable",
                "device_vendor_id": deviceVendorID,
                "design_id": 2,
                "browser_user_agent": "",
                "browser_version": "",
                "os_version": "17.4.1",
                "client_build_number": 58_755,
                "client_event_source": NSNull(),
                "client_launch_id": launchID,
                "launch_signature": mobileLaunchSignature,
                "client_heartbeat_session_id": heartbeatSessionID,
                "client_app_state": "focused"
            ]
        case .safariMobile:
            return [
                "os": "iOS",
                "browser": "Mobile Safari",
                "device": "iPhone",
                "system_locale": "en-US",
                "browser_user_agent": userAgent,
                "browser_version": "26.0",
                "os_version": "26.0",
                "release_channel": "stable",
                "client_build_number": 685_495,
                "client_event_source": NSNull(),
                "has_client_mods": false,
                "client_launch_id": launchID,
                "launch_signature": launchSignature,
                "client_heartbeat_session_id": heartbeatSessionID,
                "client_app_state": "focused"
            ]
        case .discordDesktop:
            return [
                "os": "Windows",
                "browser": "Discord Client",
                "release_channel": "stable",
                "client_version": "1.0.9275",
                "os_version": "10.0.26100",
                "os_arch": "x64",
                "app_arch": "x64",
                "system_locale": "en-US",
                "has_client_mods": false,
                "client_launch_id": launchID,
                "launch_signature": launchSignature,
                "browser_user_agent": userAgent,
                "browser_version": "44.13.2",
                "os_sdk_version": "26100",
                "client_build_number": 685_495,
                "native_build_number": 101_989,
                "client_event_source": NSNull(),
                "client_heartbeat_session_id": heartbeatSessionID,
                "client_app_state": "focused"
            ]
        case .chromeWeb:
            return [
                "os": "Windows",
                "browser": "Chrome",
                "device": "",
                "system_locale": "en-US",
                "browser_user_agent": userAgent,
                "browser_version": "159.0.0.0",
                "os_version": "10",
                "referrer": "",
                "referring_domain": "",
                "referrer_current": "",
                "referring_domain_current": "",
                "release_channel": "stable",
                "client_build_number": 685_495,
                "client_event_source": NSNull(),
                "has_client_mods": false,
                "client_launch_id": launchID,
                "launch_signature": launchSignature,
                "client_heartbeat_session_id": heartbeatSessionID,
                "client_app_state": "focused"
            ]
        }
    }

    static var header: String {
        encodeHeader(base)
    }

    static func gatewayProperties() -> [String: Any] {
        var properties = base
        if webLoginProperties == nil {
            properties["is_fast_connect"] = false
            properties["gateway_connect_reasons"] = "AppSkeleton"
        }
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
