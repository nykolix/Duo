import Combine
import Foundation
import UIKit

struct DiscordPresenceAppActivity: Identifiable, Hashable {
    let id: String
    let title: String
    let link: String?
}

struct DiscordPresenceApp: Identifiable, Hashable {
    let id: String
    let name: String
    let systemImage: String
    let schemeURL: String
    let webURL: String
    let activities: [DiscordPresenceAppActivity]
}

enum DiscordAppPresenceCatalog {
    static let apps: [DiscordPresenceApp] = [
        DiscordPresenceApp(
            id: "instagram",
            name: "Instagram",
            systemImage: "camera.fill",
            schemeURL: "instagram://app",
            webURL: "https://www.instagram.com/",
            activities: [
                DiscordPresenceAppActivity(
                    id: "reels",
                    title: "Watching Reels",
                    link: "https://www.instagram.com/reels/"
                ),
                DiscordPresenceAppActivity(
                    id: "messages",
                    title: "Messaging People",
                    link: "https://www.instagram.com/direct/inbox/"
                ),
                DiscordPresenceAppActivity(id: "home", title: "Home Screen", link: nil),
                DiscordPresenceAppActivity(
                    id: "settings",
                    title: "Settings",
                    link: "https://www.instagram.com/accounts/edit/"
                )
            ]
        ),
        DiscordPresenceApp(
            id: "tiktok",
            name: "TikTok",
            systemImage: "music.note",
            schemeURL: "snssdk1233://",
            webURL: "https://www.tiktok.com/",
            activities: [
                DiscordPresenceAppActivity(id: "videos", title: "Watching Videos", link: nil),
                DiscordPresenceAppActivity(id: "messages", title: "Messaging People", link: nil),
                DiscordPresenceAppActivity(id: "home", title: "Home Screen", link: nil),
                DiscordPresenceAppActivity(id: "settings", title: "Settings", link: nil)
            ]
        ),
        DiscordPresenceApp(
            id: "youtube",
            name: "YouTube",
            systemImage: "play.rectangle.fill",
            schemeURL: "youtube://",
            webURL: "https://www.youtube.com/",
            activities: [
                DiscordPresenceAppActivity(id: "videos", title: "Watching Videos", link: nil),
                DiscordPresenceAppActivity(id: "shorts", title: "Watching Shorts", link: nil),
                DiscordPresenceAppActivity(id: "home", title: "Home Screen", link: nil),
                DiscordPresenceAppActivity(id: "search", title: "Searching", link: nil)
            ]
        ),
        DiscordPresenceApp(
            id: "snapchat",
            name: "Snapchat",
            systemImage: "camera.viewfinder",
            schemeURL: "snapchat://",
            webURL: "https://www.snapchat.com/",
            activities: [
                DiscordPresenceAppActivity(id: "chats", title: "Chatting", link: nil),
                DiscordPresenceAppActivity(id: "camera", title: "Using Camera", link: nil),
                DiscordPresenceAppActivity(id: "stories", title: "Viewing Stories", link: nil),
                DiscordPresenceAppActivity(id: "home", title: "Home Screen", link: nil)
            ]
        ),
        DiscordPresenceApp(
            id: "reddit",
            name: "Reddit",
            systemImage: "bubble.left.and.bubble.right.fill",
            schemeURL: "reddit://",
            webURL: "https://www.reddit.com/",
            activities: [
                DiscordPresenceAppActivity(id: "browsing", title: "Browsing Posts", link: nil),
                DiscordPresenceAppActivity(id: "reading", title: "Reading a Post", link: nil),
                DiscordPresenceAppActivity(id: "messages", title: "Messages", link: nil),
                DiscordPresenceAppActivity(id: "home", title: "Home Screen", link: nil)
            ]
        ),
        DiscordPresenceApp(
            id: "netflix",
            name: "Netflix",
            systemImage: "tv.fill",
            schemeURL: "nflx://",
            webURL: "https://www.netflix.com/",
            activities: [
                DiscordPresenceAppActivity(id: "watching", title: "Watching a Show", link: nil),
                DiscordPresenceAppActivity(id: "browsing", title: "Browsing", link: nil),
                DiscordPresenceAppActivity(id: "search", title: "Searching", link: nil),
                DiscordPresenceAppActivity(id: "settings", title: "Settings", link: nil)
            ]
        ),
        DiscordPresenceApp(
            id: "x",
            name: "X",
            systemImage: "at",
            schemeURL: "twitter://",
            webURL: "https://x.com/",
            activities: [
                DiscordPresenceAppActivity(id: "timeline", title: "Home Timeline", link: nil),
                DiscordPresenceAppActivity(id: "messages", title: "Messages", link: nil),
                DiscordPresenceAppActivity(id: "notifications", title: "Notifications", link: nil),
                DiscordPresenceAppActivity(id: "settings", title: "Settings", link: nil)
            ]
        ),
        DiscordPresenceApp(
            id: "twitch",
            name: "Twitch",
            systemImage: "video.fill",
            schemeURL: "twitch://",
            webURL: "https://www.twitch.tv/",
            activities: [
                DiscordPresenceAppActivity(id: "watching", title: "Watching a Stream", link: nil),
                DiscordPresenceAppActivity(id: "browsing", title: "Browsing", link: nil),
                DiscordPresenceAppActivity(id: "messages", title: "Messages", link: nil),
                DiscordPresenceAppActivity(id: "settings", title: "Settings", link: nil)
            ]
        ),
        DiscordPresenceApp(
            id: "facebook",
            name: "Facebook",
            systemImage: "person.2.fill",
            schemeURL: "fb://",
            webURL: "https://www.facebook.com/",
            activities: [
                DiscordPresenceAppActivity(id: "feed", title: "Home Feed", link: nil),
                DiscordPresenceAppActivity(id: "messages", title: "Messaging People", link: nil),
                DiscordPresenceAppActivity(id: "notifications", title: "Notifications", link: nil),
                DiscordPresenceAppActivity(id: "settings", title: "Settings", link: nil)
            ]
        ),
        DiscordPresenceApp(
            id: "messenger",
            name: "Messenger",
            systemImage: "message.fill",
            schemeURL: "fb-messenger://",
            webURL: "https://www.messenger.com/",
            activities: [
                DiscordPresenceAppActivity(id: "chats", title: "Messaging People", link: nil),
                DiscordPresenceAppActivity(id: "stories", title: "Viewing Stories", link: nil),
                DiscordPresenceAppActivity(id: "settings", title: "Settings", link: nil)
            ]
        )
    ]

    static func app(id: String) -> DiscordPresenceApp? {
        apps.first { $0.id == id }
    }

    static func app(named name: String) -> DiscordPresenceApp? {
        apps.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

/// Holds the selected app presence and keeps Discord's presence updated with it
/// while a Gateway connection is available. Selecting an app can also open it
/// straight away so its RPC launches when the app opens.
@MainActor
final class DiscordAppPresence: ObservableObject {
    static let shared = DiscordAppPresence()

    private static let appDefaultsKey = "UnoAppPresenceApp"
    private static let activityDefaultsKey = "UnoAppPresenceActivity"
    private static let legacyInstagramDefaultsKey = "UnoInstagramPresenceActivity"

    @Published private(set) var app: DiscordPresenceApp?
    @Published private(set) var activity: DiscordPresenceAppActivity?

    private var startedAt: Date?
    private let defaults = UserDefaults.standard

    var isActive: Bool {
        app != nil && activity != nil
    }

    private init() {
        if let appID = defaults.string(forKey: Self.appDefaultsKey),
           let savedApp = DiscordAppPresenceCatalog.app(id: appID) {
            self.app = savedApp
            if let activityID = defaults.string(forKey: Self.activityDefaultsKey),
               let savedActivity = savedApp.activities.first(where: { $0.id == activityID })
                ?? savedApp.activities.first {
                self.activity = savedActivity
            }
            self.startedAt = Date()
        } else if let legacyActivityID = defaults.string(
            forKey: Self.legacyInstagramDefaultsKey
        ),
                  let instagram = DiscordAppPresenceCatalog.app(id: "instagram"),
                  let legacyActivity = instagram.activities.first(where: {
                      $0.id == legacyActivityID
                  }) ?? instagram.activities.first {
            self.app = instagram
            self.activity = legacyActivity
            self.startedAt = Date()
            defaults.set(instagram.id, forKey: Self.appDefaultsKey)
            defaults.set(legacyActivity.id, forKey: Self.activityDefaultsKey)
            defaults.removeObject(forKey: Self.legacyInstagramDefaultsKey)
        }
    }

    func select(app newApp: DiscordPresenceApp) {
        guard let firstActivity = newApp.activities.first else { return }
        set(app: newApp, activity: firstActivity)
    }

    func select(activity newActivity: DiscordPresenceAppActivity) {
        guard let app else { return }
        set(app: app, activity: newActivity)
    }

    func clear() {
        set(app: nil, activity: nil)
    }

    private func set(
        app newApp: DiscordPresenceApp?,
        activity newActivity: DiscordPresenceAppActivity?
    ) {
        if newApp?.id == app?.id && newActivity?.id == activity?.id {
            if newApp != nil {
                applyPresence()
            }
            return
        }

        app = newApp
        activity = newActivity

        if let newApp, let newActivity {
            startedAt = Date()
            defaults.set(newApp.id, forKey: Self.appDefaultsKey)
            defaults.set(newActivity.id, forKey: Self.activityDefaultsKey)
            defaults.removeObject(forKey: Self.legacyInstagramDefaultsKey)
            applyPresence()
        } else {
            startedAt = nil
            defaults.removeObject(forKey: Self.appDefaultsKey)
            defaults.removeObject(forKey: Self.activityDefaultsKey)
            defaults.removeObject(forKey: Self.legacyInstagramDefaultsKey)
            applyPresence()
        }
    }

    /// Opens the selected app, falling back to its website when the app is not
    /// installed.
    func openSelectedApp() {
        guard let app else { return }

        guard let scheme = URL(string: app.schemeURL) else {
            openWebURL(for: app)
            return
        }

        UIApplication.shared.open(scheme, options: [:]) { [weak self] opened in
            guard !opened else { return }
            Task { @MainActor in
                self?.openWebURL(for: app)
            }
        }
    }

    private func openWebURL(for app: DiscordPresenceApp) {
        guard let url = URL(string: app.webURL) else { return }
        UIApplication.shared.open(url)
    }

    /// Re-sends the persisted activity after a Gateway restart cleared it.
    func reapplyActivityIfNeeded() {
        guard app != nil, activity != nil else { return }
        if startedAt == nil {
            startedAt = Date()
        }
        applyPresence()
    }

    private func applyPresence() {
        guard let app, let activity else {
            DiscordSpotifyPresence.shared.setAppActivity(
                payload: nil,
                displayed: nil
            )
            return
        }

        let start = startedAt ?? Date()
        if startedAt == nil {
            startedAt = start
        }
        let urlString = activity.link ?? app.webURL

        let payload: [String: Any] = [
            "name": app.name,
            "type": 0,
            "platform": DiscordPlatformIndicator.current.activityPlatform,
            "details": activity.title,
            "state": "On \(app.name)",
            "details_url": urlString,
            "state_url": urlString,
            "status_display_type": 2,
            "timestamps": [
                "start": Int(start.timeIntervalSince1970 * 1000)
            ],
            "buttons": ["Open \(app.name)"],
            "metadata": ["button_urls": [urlString]]
        ]

        let displayed = DiscordPresenceActivity(
            name: app.name,
            details: activity.title,
            state: "On \(app.name)",
            album: nil,
            startedAt: start,
            endsAt: nil
        )
        DiscordSpotifyPresence.shared.setAppActivity(
            payload: payload,
            displayed: displayed
        )
    }
}
