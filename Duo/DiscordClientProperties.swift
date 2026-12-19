import Foundation

enum DiscordClientProperties {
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

    static var gatewayProperties: [String: Any] {
        var properties = base
        let nanoseconds = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
        properties["launch_signature"] = String(nanoseconds)
        return properties
    }
}
