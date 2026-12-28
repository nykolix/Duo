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
    let isGame: Bool

    init(
        id: String,
        name: String,
        systemImage: String,
        schemeURL: String,
        webURL: String,
        activities: [DiscordPresenceAppActivity],
        isGame: Bool = false
    ) {
        self.id = id
        self.name = name
        self.systemImage = systemImage
        self.schemeURL = schemeURL
        self.webURL = webURL
        self.activities = activities
        self.isGame = isGame
    }

    var canOpen: Bool {
        !schemeURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !webURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// A user-made app or game RPC, saved on the device.
struct DiscordCustomPresence: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var activity: String
    var isGame: Bool
    var openURL: String

    var presenceApp: DiscordPresenceApp {
        let trimmedLink = openURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmedLink.lowercased()
        let isWebLink = lowered.hasPrefix("http://") || lowered.hasPrefix("https://")

        return DiscordPresenceApp(
            id: id,
            name: name,
            systemImage: isGame ? "gamecontroller.fill" : "square.grid.2x2.fill",
            schemeURL: isWebLink ? "" : trimmedLink,
            webURL: isWebLink ? trimmedLink : "",
            activities: [
                DiscordPresenceAppActivity(id: "main", title: activity, link: nil)
            ],
            isGame: isGame
        )
    }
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
        ),
        DiscordPresenceApp(
            id: "minecraft",
            name: "Minecraft",
            systemImage: "gamecontroller.fill",
            schemeURL: "minecraft://",
            webURL: "https://www.minecraft.net/",
            activities: [
                DiscordPresenceAppActivity(id: "world", title: "Playing a World", link: nil),
                DiscordPresenceAppActivity(id: "mining", title: "Mining", link: nil),
                DiscordPresenceAppActivity(id: "building", title: "Building", link: nil),
                DiscordPresenceAppActivity(id: "server", title: "In a Server", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "fortnite",
            name: "Fortnite",
            systemImage: "gamecontroller.fill",
            schemeURL: "fortnite://",
            webURL: "https://www.fortnite.com/mobile",
            activities: [
                DiscordPresenceAppActivity(id: "match", title: "In a Match", link: nil),
                DiscordPresenceAppActivity(id: "lobby", title: "In the Lobby", link: nil),
                DiscordPresenceAppActivity(id: "shop", title: "Item Shop", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "among-us",
            name: "Among Us",
            systemImage: "gamecontroller.fill",
            schemeURL: "amongus://",
            webURL: "https://www.innersloth.com/games/among-us/",
            activities: [
                DiscordPresenceAppActivity(id: "match", title: "In a Match", link: nil),
                DiscordPresenceAppActivity(id: "lobby", title: "In the Lobby", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil),
                DiscordPresenceAppActivity(id: "settings", title: "Settings", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "brawl-stars",
            name: "Brawl Stars",
            systemImage: "gamecontroller.fill",
            schemeURL: "brawlstars://",
            webURL: "https://supercell.com/en/games/brawlstars/",
            activities: [
                DiscordPresenceAppActivity(id: "match", title: "In a Match", link: nil),
                DiscordPresenceAppActivity(id: "lobby", title: "In the Lobby", link: nil),
                DiscordPresenceAppActivity(id: "brawler", title: "Choosing a Brawler", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "clash-royale",
            name: "Clash Royale",
            systemImage: "gamecontroller.fill",
            schemeURL: "clashroyale://",
            webURL: "https://supercell.com/en/games/clashroyale/",
            activities: [
                DiscordPresenceAppActivity(id: "battle", title: "In a Battle", link: nil),
                DiscordPresenceAppActivity(id: "lobby", title: "In the Lobby", link: nil),
                DiscordPresenceAppActivity(id: "chests", title: "Opening Chests", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "clash-of-clans",
            name: "Clash of Clans",
            systemImage: "gamecontroller.fill",
            schemeURL: "clashofclans://",
            webURL: "https://supercell.com/en/games/clashofclans/",
            activities: [
                DiscordPresenceAppActivity(id: "attacking", title: "Attacking", link: nil),
                DiscordPresenceAppActivity(id: "village", title: "In the Village", link: nil),
                DiscordPresenceAppActivity(id: "clan", title: "Clan Chat", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "genshin-impact",
            name: "Genshin Impact",
            systemImage: "gamecontroller.fill",
            schemeURL: "yuanshen://",
            webURL: "https://genshin.hoyoverse.com/",
            activities: [
                DiscordPresenceAppActivity(id: "exploring", title: "Exploring", link: nil),
                DiscordPresenceAppActivity(id: "combat", title: "In Combat", link: nil),
                DiscordPresenceAppActivity(id: "coop", title: "In Co-Op", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "cod-mobile",
            name: "Call of Duty: Mobile",
            systemImage: "gamecontroller.fill",
            schemeURL: "codmobile://",
            webURL: "https://www.callofduty.com/mobile",
            activities: [
                DiscordPresenceAppActivity(id: "match", title: "In a Match", link: nil),
                DiscordPresenceAppActivity(id: "lobby", title: "In the Lobby", link: nil),
                DiscordPresenceAppActivity(id: "loadout", title: "Loadout", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "pubg-mobile",
            name: "PUBG Mobile",
            systemImage: "gamecontroller.fill",
            schemeURL: "pubgmobile://",
            webURL: "https://www.pubgmobile.com/",
            activities: [
                DiscordPresenceAppActivity(id: "match", title: "In a Match", link: nil),
                DiscordPresenceAppActivity(id: "lobby", title: "In the Lobby", link: nil),
                DiscordPresenceAppActivity(id: "loadout", title: "Loadout", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "pokemon-go",
            name: "Pokémon GO",
            systemImage: "gamecontroller.fill",
            schemeURL: "pokemongo://",
            webURL: "https://pokemongolive.com/",
            activities: [
                DiscordPresenceAppActivity(id: "catching", title: "Catching Pokémon", link: nil),
                DiscordPresenceAppActivity(id: "gym", title: "At a Gym", link: nil),
                DiscordPresenceAppActivity(id: "exploring", title: "Exploring", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "geometry-dash",
            name: "Geometry Dash",
            systemImage: "gamecontroller.fill",
            schemeURL: "geometrydash://",
            webURL: "https://www.robtopgames.com/",
            activities: [
                DiscordPresenceAppActivity(id: "level", title: "Playing a Level", link: nil),
                DiscordPresenceAppActivity(id: "practice", title: "Practicing", link: nil),
                DiscordPresenceAppActivity(id: "create", title: "Creating a Level", link: nil),
                DiscordPresenceAppActivity(id: "browse", title: "Browsing Levels", link: nil)
            ],
            isGame: true
        ),
        DiscordPresenceApp(
            id: "stumble-guys",
            name: "Stumble Guys",
            systemImage: "gamecontroller.fill",
            schemeURL: "stumbleguys://",
            webURL: "https://www.stumbleguys.com/",
            activities: [
                DiscordPresenceAppActivity(id: "match", title: "In a Match", link: nil),
                DiscordPresenceAppActivity(id: "lobby", title: "In the Lobby", link: nil),
                DiscordPresenceAppActivity(id: "menu", title: "Main Menu", link: nil),
                DiscordPresenceAppActivity(id: "settings", title: "Settings", link: nil)
            ],
            isGame: true
        )
    ]

    static var nonGameApps: [DiscordPresenceApp] {
        apps.filter { !$0.isGame }
    }

    static var games: [DiscordPresenceApp] {
        apps.filter(\.isGame)
    }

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
    private static let customPresetsDefaultsKey = "UnoCustomAppPresences"

    @Published private(set) var app: DiscordPresenceApp?
    @Published private(set) var activity: DiscordPresenceAppActivity?
    @Published private(set) var customPresets: [DiscordCustomPresence] = []

    private var startedAt: Date?
    private let defaults = UserDefaults.standard

    var isActive: Bool {
        app != nil && activity != nil
    }

    var nonGameApps: [DiscordPresenceApp] {
        DiscordAppPresenceCatalog.nonGameApps +
            customPresets.filter { !$0.isGame }.map(\.presenceApp)
    }

    var games: [DiscordPresenceApp] {
        DiscordAppPresenceCatalog.games +
            customPresets.filter(\.isGame).map(\.presenceApp)
    }

    func app(forActivityName name: String) -> DiscordPresenceApp? {
        if let known = DiscordAppPresenceCatalog.app(named: name) {
            return known
        }
        return customPresets.map(\.presenceApp).first {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    private init() {
        if let data = defaults.data(forKey: Self.customPresetsDefaultsKey),
           let decoded = try? JSONDecoder().decode(
               [DiscordCustomPresence].self,
               from: data
           ) {
            self.customPresets = decoded
        }

        let allApps = DiscordAppPresenceCatalog.apps +
            customPresets.map(\.presenceApp)

        if let appID = defaults.string(forKey: Self.appDefaultsKey),
           let savedApp = allApps.first(where: { $0.id == appID }) {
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

    func addCustomPreset(
        name: String,
        activity: String,
        isGame: Bool,
        openURL: String
    ) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let trimmedActivity = activity.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = DiscordCustomPresence(
            id: "custom-\(UUID().uuidString)",
            name: trimmedName,
            activity: trimmedActivity.isEmpty
                ? (isGame ? "Playing" : "Home Screen")
                : trimmedActivity,
            isGame: isGame,
            openURL: openURL.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        customPresets.append(preset)
        persistCustomPresets()
        select(app: preset.presenceApp)
    }

    func removeCustomPreset(id: String) {
        let updated = customPresets.filter { $0.id != id }
        guard updated.count != customPresets.count else { return }
        customPresets = updated
        persistCustomPresets()
        if app?.id == id {
            clear()
        }
    }

    private func persistCustomPresets() {
        guard let data = try? JSONEncoder().encode(customPresets) else { return }
        defaults.set(data, forKey: Self.customPresetsDefaultsKey)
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

        let schemeString = app.schemeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !schemeString.isEmpty, let scheme = URL(string: schemeString) {
            UIApplication.shared.open(scheme, options: [:]) { [weak self] opened in
                guard !opened else { return }
                Task { @MainActor in
                    self?.openWebURL(for: app)
                }
            }
        } else {
            openWebURL(for: app)
        }
    }

    private func openWebURL(for app: DiscordPresenceApp) {
        let webString = app.webURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !webString.isEmpty, let url = URL(string: webString) else { return }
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
        let urlString = (activity.link ?? app.webURL)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let presenceState = app.isGame ? "Playing \(app.name)" : "On \(app.name)"

        var payload: [String: Any] = [
            "name": app.name,
            "type": 0,
            "platform": DiscordPlatformIndicator.current.activityPlatform,
            "details": activity.title,
            "state": presenceState,
            "status_display_type": 2,
            "timestamps": [
                "start": Int(start.timeIntervalSince1970 * 1000)
            ]
        ]
        if !urlString.isEmpty {
            payload["details_url"] = urlString
            payload["state_url"] = urlString
            payload["buttons"] = ["Open \(app.name)"]
            payload["metadata"] = ["button_urls": [urlString]]
        }

        let displayed = DiscordPresenceActivity(
            name: app.name,
            details: activity.title,
            state: presenceState,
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
