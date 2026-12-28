import AppIntents
import Combine
import Foundation

/// The Instagram screens Uno can show on Discord.
enum DiscordInstagramActivity: String, CaseIterable, Identifiable {
    case reels
    case messages
    case home
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reels:
            return "Watching Reels"
        case .messages:
            return "Messaging People"
        case .home:
            return "Home Screen"
        case .settings:
            return "Settings"
        }
    }

    var urlString: String {
        switch self {
        case .reels:
            return "https://www.instagram.com/reels/"
        case .messages:
            return "https://www.instagram.com/direct/inbox/"
        case .home:
            return "https://www.instagram.com/"
        case .settings:
            return "https://www.instagram.com/accounts/edit/"
        }
    }

    var buttonLabel: String {
        switch self {
        case .reels:
            return "Open Reels"
        case .messages:
            return "Open Messages"
        case .home:
            return "Open Instagram"
        case .settings:
            return "Open Settings"
        }
    }
}

/// Holds the chosen Instagram activity and keeps Discord's presence updated
/// with it while a Gateway connection is available.
@MainActor
final class DiscordInstagramPresence: ObservableObject {
    static let shared = DiscordInstagramPresence()

    /// Public Discord application ID for an Instagram presence (PreMiD).
    private static let applicationID = "547436289960574977"
    private static let defaultsKey = "UnoInstagramPresenceActivity"
    private static let logoURL = "https://cdn.rcd.gg/PreMiD/websites/I/Instagram/assets/logo.png"

    @Published private(set) var activity: DiscordInstagramActivity?

    private var startedAt: Date?
    private var assetPath: String?
    private var assetFetchStarted = false
    private var assetTask: Task<Void, Never>?

    var isActive: Bool {
        activity != nil
    }

    private init() {
        if let raw = UserDefaults.standard.string(forKey: Self.defaultsKey),
           let stored = DiscordInstagramActivity(rawValue: raw) {
            activity = stored
            startedAt = Date()
        }
    }

    func set(_ newActivity: DiscordInstagramActivity?) {
        if newActivity == activity {
            if newActivity != nil {
                applyPresence()
            }
            return
        }

        activity = newActivity
        if let newActivity {
            startedAt = Date()
            UserDefaults.standard.set(newActivity.rawValue, forKey: Self.defaultsKey)
            applyPresence()
            scheduleAssetFetchIfNeeded()
        } else {
            startedAt = nil
            UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
            applyPresence()
        }
    }

    /// Re-sends the persisted activity after a Gateway restart cleared it.
    func reapplyActivityIfNeeded() {
        guard activity != nil else { return }
        if startedAt == nil {
            startedAt = Date()
        }
        applyPresence()
    }

    private func applyPresence() {
        guard let activity else {
            DiscordSpotifyPresence.shared.setInstagramActivity(
                payload: nil,
                displayed: nil
            )
            return
        }

        let start = startedAt ?? Date()
        if startedAt == nil {
            startedAt = start
        }
        let urlString = activity.urlString

        var payload: [String: Any] = [
            "name": "Instagram",
            "type": 0,
            "application_id": Self.applicationID,
            "platform": DiscordPlatformIndicator.current.activityPlatform,
            "details": activity.title,
            "state": "On Instagram",
            "details_url": urlString,
            "state_url": urlString,
            "status_display_type": 2,
            "timestamps": [
                "start": Int(start.timeIntervalSince1970 * 1000)
            ],
            "buttons": [activity.buttonLabel],
            "metadata": ["button_urls": [urlString]]
        ]

        if let assetPath {
            payload["assets"] = [
                "large_image": assetPath,
                "large_text": "Instagram"
            ]
        }

        let displayed = DiscordPresenceActivity(
            name: "Instagram",
            details: activity.title,
            state: "On Instagram",
            album: nil,
            startedAt: start,
            endsAt: nil
        )
        DiscordSpotifyPresence.shared.setInstagramActivity(
            payload: payload,
            displayed: displayed
        )
    }

    private func scheduleAssetFetchIfNeeded() {
        guard assetPath == nil, !assetFetchStarted else { return }
        assetFetchStarted = true
        assetTask = Task { @MainActor [weak self] in
            let path = await Self.fetchExternalAsset()
            guard let self else { return }
            if let path {
                self.assetPath = path
                if self.activity != nil {
                    self.applyPresence()
                }
            }
        }
    }

    /// Asks Discord to proxy the Instagram logo so it can appear on the
    /// activity card. Returns nil when the request fails; the activity is then
    /// sent without an image.
    private static func fetchExternalAsset() async -> String? {
        guard let raw = ApiKeyManager.shared.get(key: DiscordConfig.userTokenKey) else {
            return nil
        }
        let token = DiscordConfig.normalizedToken(raw)
        guard !token.isEmpty,
              let url = URL(
                  string: "https://discord.com/api/v9/applications/\(applicationID)/external-assets"
              ),
              let body = try? JSONSerialization.data(
                  withJSONObject: ["urls": [logoURL]]
              ) else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(token, forHTTPHeaderField: "Authorization")
        request.setValue(DiscordClientProperties.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(DiscordClientProperties.header, forHTTPHeaderField: "X-Super-Properties")
        request.setValue("en-US", forHTTPHeaderField: "X-Discord-Locale")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let array = try JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let path = array.first?["external_asset_path"] as? String,
                  !path.isEmpty else {
                return nil
            }
            return "mp:\(path)"
        } catch {
            return nil
        }
    }
}

enum InstagramPresenceIntentOption: String, AppEnum {
    case reels
    case messages
    case home
    case settings
    case off

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Instagram Activity")
    }

    static var caseDisplayRepresentations: [InstagramPresenceIntentOption: DisplayRepresentation] {
        [
            .reels: DisplayRepresentation(title: "Watching Reels"),
            .messages: DisplayRepresentation(title: "Messaging People"),
            .home: DisplayRepresentation(title: "Home Screen"),
            .settings: DisplayRepresentation(title: "Settings"),
            .off: DisplayRepresentation(title: "Off")
        ]
    }

    var activity: DiscordInstagramActivity? {
        switch self {
        case .reels:
            return .reels
        case .messages:
            return .messages
        case .home:
            return .home
        case .settings:
            return .settings
        case .off:
            return nil
        }
    }
}

/// Lets a Shortcuts automation switch the Instagram activity shown on Discord,
/// and wakes Uno in the background when needed.
struct SetInstagramPresenceIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Instagram Presence"
    static let description = IntentDescription(
        "Shows on Discord what you are doing on Instagram (Reels, Messaging, Home Screen or Settings)."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Activity")
    var activity: InstagramPresenceIntentOption

    init() {}

    init(activity: InstagramPresenceIntentOption) {
        self.activity = activity
    }

    func perform() async throws -> some IntentResult {
        let selected = activity
        await MainActor.run {
            DiscordInstagramPresence.shared.set(selected.activity)
        }
        if selected.activity != nil {
            await DiscordWakeBridge.wakeFromShortcut()
        }
        return .result()
    }
}
