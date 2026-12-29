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
    let bundleIDs: [String]

    init(
        id: String,
        name: String,
        systemImage: String,
        schemeURL: String,
        webURL: String,
        activities: [DiscordPresenceAppActivity],
        isGame: Bool = false,
        bundleIDs: [String] = []
    ) {
        self.id = id
        self.name = name
        self.systemImage = systemImage
        self.schemeURL = schemeURL
        self.webURL = webURL
        self.activities = activities
        self.isGame = isGame
        self.bundleIDs = bundleIDs
    }

    var canOpen: Bool {
        !schemeURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !webURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
            ],
            bundleIDs: ["com.burbn.instagram"]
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
            ],
            bundleIDs: ["com.zhiliaoapp.musically"]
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
            ],
            bundleIDs: ["com.google.ios.youtube"]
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
            ],
            bundleIDs: ["com.toyopagroup.picaboo"]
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
            ],
            bundleIDs: ["com.reddit.Reddit"]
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
            ],
            bundleIDs: ["com.netflix.Netflix"]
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
            ],
            bundleIDs: ["com.atebits.Tweetie2"]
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
            ],
            bundleIDs: ["tv.twitch"]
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
            ],
            bundleIDs: ["com.facebook.Facebook"]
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
            ],
            bundleIDs: ["com.facebook.Messenger"]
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
            isGame: true,
            bundleIDs: ["com.mojang.minecraftpe"]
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
            isGame: true,
            bundleIDs: ["com.epicgames.FortniteGame"]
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
            isGame: true,
            bundleIDs: ["com.innersloth.amongus"]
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
            isGame: true,
            bundleIDs: ["com.supercell.brawlstars"]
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
            isGame: true,
            bundleIDs: ["com.supercell.clashroyale"]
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
            isGame: true,
            bundleIDs: ["com.supercell.magic"]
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
            isGame: true,
            bundleIDs: ["com.miHoYo.GenshinImpact"]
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
            isGame: true,
            bundleIDs: ["com.activision.callofduty.shooter"]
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
            isGame: true,
            bundleIDs: ["com.tencent.ig"]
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
            isGame: true,
            bundleIDs: ["com.nianticlabs.pokemongo"]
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
            isGame: true,
            bundleIDs: ["com.robtop.geometryjump"]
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
            isGame: true,
            bundleIDs: ["com.kitkagames.fallbuddies"]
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

    static func app(bundleID: String) -> DiscordPresenceApp? {
        apps.first { $0.bundleIDs.contains(bundleID) }
    }

    /// Builds a presence entry for an app that is not in the catalog.
    static func detectedApp(
        name: String,
        bundleID: String,
        isGame: Bool
    ) -> DiscordPresenceApp {
        DiscordPresenceApp(
            id: "detected-\(bundleID)",
            name: name,
            systemImage: isGame ? "gamecontroller.fill" : "square.grid.2x2.fill",
            schemeURL: "",
            webURL: "",
            activities: [
                DiscordPresenceAppActivity(
                    id: "auto",
                    title: isGame ? "Playing" : "Using",
                    link: nil
                )
            ],
            isGame: isGame,
            bundleIDs: [bundleID]
        )
    }
}

/// Watches which app is open and shows it on Discord automatically. Uno stays
/// awake in the background while automatic presence is on, detects the app on
/// screen and sends its activity until you come back to Uno.
@MainActor
final class DiscordAppPresence: ObservableObject {
    static let shared = DiscordAppPresence()

    private static let autoDefaultsKey = "UnoAppPresenceAutomatic"
    private static let appDefaultsKey = "UnoAppPresenceApp"
    private static let activityDefaultsKey = "UnoAppPresenceActivity"
    private static let legacyInstagramDefaultsKey = "UnoInstagramPresenceActivity"
    private static let robloxBundleID = "com.roblox.robloxmobile"

    /// Bundle IDs that should not show their own activity, either because they
    /// are the home screen or because another part of Uno handles them.
    private static let ignoredBundleIDs: Set<String> = [
        "com.apple.springboard",
        "com.spotify.client",
        "com.hammerandchisel.discord"
    ]

    @Published private(set) var autoDetect: Bool
    @Published private(set) var app: DiscordPresenceApp?
    @Published private(set) var activity: DiscordPresenceAppActivity?
    @Published private(set) var detectionAvailable = false

    var onActiveChange: ((Bool) -> Void)?

    private var startedAt: Date?
    private let defaults = UserDefaults.standard
    private let monitor = DiscordForegroundAppMonitor.shared
    private var availabilityCancellable: AnyCancellable?

    var isActive: Bool {
        app != nil && activity != nil
    }

    /// Whether Uno should keep watching in the background for apps opening.
    var isWatching: Bool {
        autoDetect
    }

    private init() {
        if defaults.object(forKey: Self.autoDefaultsKey) == nil {
            autoDetect = true
            defaults.set(true, forKey: Self.autoDefaultsKey)
        } else {
            autoDetect = defaults.bool(forKey: Self.autoDefaultsKey)
        }
        // Automatic presence replaced the manual app and activity pickers.
        defaults.removeObject(forKey: Self.appDefaultsKey)
        defaults.removeObject(forKey: Self.activityDefaultsKey)
        defaults.removeObject(forKey: Self.legacyInstagramDefaultsKey)
        defaults.removeObject(forKey: "UnoCustomAppPresences")

        monitor.onChange = { [weak self] bundleID in
            MainActor.assumeIsolated {
                self?.handleForegroundChange(bundleID)
            }
        }
        availabilityCancellable = monitor.$isAvailable
            .receive(on: RunLoop.main)
            .sink { [weak self] available in
                self?.detectionAvailable = available
            }
    }

    /// Starts watching the foreground app when automatic presence is on.
    func startMonitoringIfNeeded() {
        guard autoDetect else { return }
        monitor.start()
    }

    func setAutoDetect(_ enabled: Bool) {
        guard autoDetect != enabled else { return }
        autoDetect = enabled
        defaults.set(enabled, forKey: Self.autoDefaultsKey)

        if enabled {
            startMonitoringIfNeeded()
        } else {
            monitor.stop()
            set(app: nil, activity: nil)
        }
    }

    /// Clears the detected app when Uno itself is back on screen.
    func clearForForeground() {
        guard autoDetect else { return }
        set(app: nil, activity: nil)
    }

    private func handleForegroundChange(_ bundleID: String?) {
        guard autoDetect else { return }
        guard let bundleID, !bundleID.isEmpty else {
            set(app: nil, activity: nil)
            return
        }

        if bundleID == Bundle.main.bundleIdentifier ||
            Self.ignoredBundleIDs.contains(bundleID) {
            set(app: nil, activity: nil)
            return
        }

        if bundleID == Self.robloxBundleID,
           DiscordRobloxPresence.shared.isConfigured {
            // Roblox presence shows the game being played inside Roblox.
            set(app: nil, activity: nil)
            return
        }

        if let catalogApp = DiscordAppPresenceCatalog.app(bundleID: bundleID),
           let option = catalogApp.activities.first {
            set(app: catalogApp, activity: option)
            return
        }

        let info = DiscordInstalledAppLookup.info(for: bundleID)
        let name = info.name ?? Self.fallbackName(forBundleID: bundleID)
        let isGame = info.isGame ?? Self.defaultIsGame(bundleID: bundleID)
        let detected = DiscordAppPresenceCatalog.detectedApp(
            name: name,
            bundleID: bundleID,
            isGame: isGame
        )
        guard let option = detected.activities.first else { return }
        set(app: detected, activity: option)
    }

    private static func fallbackName(forBundleID bundleID: String) -> String {
        let raw = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        var result = ""
        for character in raw {
            if character.isUppercase && !result.isEmpty && !result.hasSuffix(" ") {
                result.append(" ")
            }
            result.append(character)
        }
        return result.capitalized
    }

    private static func defaultIsGame(bundleID: String) -> Bool {
        if bundleID.hasPrefix("com.apple.") {
            return false
        }
        return true
    }

    private func set(
        app newApp: DiscordPresenceApp?,
        activity newActivity: DiscordPresenceAppActivity?
    ) {
        let sameApp = newApp?.id == app?.id
        let sameActivity = newActivity?.id == activity?.id
        if sameApp && sameActivity {
            if newApp != nil {
                applyPresence()
            }
            return
        }

        let wasActive = isActive
        app = newApp
        activity = newActivity

        if newApp != nil, newActivity != nil {
            if !sameApp || startedAt == nil {
                startedAt = Date()
            }
            applyPresence()
        } else {
            startedAt = nil
            applyPresence()
        }

        let nowActive = isActive
        if wasActive != nowActive {
            onActiveChange?(nowActive)
        }
    }

    /// Re-sends the current activity after a Gateway restart cleared it.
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
