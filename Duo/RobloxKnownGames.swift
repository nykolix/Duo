import Foundation

struct RobloxKnownGame {
    let universeID: Int
    let rootPlaceID: Int
    let slug: String
    let displayName: String
    let tagline: String
    let developer: String
    let modes: [String]
}

enum RobloxKnownGames {
    static let all: [RobloxKnownGame] = [
        RobloxKnownGame(
            universeID: 372226183,
            rootPlaceID: 893973440,
            slug: "flee-the-facility",
            displayName: "Flee the Facility",
            tagline: "Run, hide, escape the beast",
            developer: "A.W. Apps",
            modes: ["Survivor", "Beast"]
        ),
        RobloxKnownGame(
            universeID: 3647333358,
            rootPlaceID: 9872472334,
            slug: "evade",
            displayName: "Evade",
            tagline: "Outrun the nextbots",
            developer: "Hexagon Development Community",
            modes: [
                "Classic", "Big Team", "Social Space", "Casual",
                "VC Only", "Pro", "Freeze Tag", "Legacy", "Custom Servers"
            ]
        ),
        RobloxKnownGame(
            universeID: 3717264063,
            rootPlaceID: 10118559731,
            slug: "nicos-nextbots",
            displayName: "Nico's Nextbots",
            tagline: "Escape the nextbots",
            developer: "nico's stu",
            modes: ["Arcade", "Open World", "Social Space", "VC"]
        ),
        RobloxKnownGame(
            universeID: 2440500124,
            rootPlaceID: 6516141723,
            slug: "doors",
            displayName: "DOORS",
            tagline: "Open the door, survive what's behind it",
            developer: "LSPLASH",
            modes: ["Hotel", "Lobby Voice", "Party"]
        ),
        RobloxKnownGame(
            universeID: 994732206,
            rootPlaceID: 2753915549,
            slug: "blox-fruits",
            displayName: "Blox Fruits",
            tagline: "Become a master swordsman or fruit user",
            developer: "Gamer Robot Inc",
            modes: []
        ),
        RobloxKnownGame(
            universeID: 703124385,
            rootPlaceID: 1962086868,
            slug: "tower-of-hell",
            displayName: "Tower of Hell",
            tagline: "Climb a randomly generated obby with no checkpoints",
            developer: "YXceptional Studios",
            modes: []
        ),
        RobloxKnownGame(
            universeID: 1686885941,
            rootPlaceID: 4924922222,
            slug: "brookhaven-rp",
            displayName: "Brookhaven RP",
            tagline: "Build your life in a roleplay city",
            developer: "Brookhaven by Voldex",
            modes: []
        ),
        RobloxKnownGame(
            universeID: 383310974,
            rootPlaceID: 920587237,
            slug: "adopt-me",
            displayName: "Adopt Me!",
            tagline: "Adopt pets, trade and build your home",
            developer: "Uplift Games",
            modes: []
        ),
        RobloxKnownGame(
            universeID: 66654135,
            rootPlaceID: 142823291,
            slug: "murder-mystery-2",
            displayName: "Murder Mystery 2",
            tagline: "Find the murderer before it's too late",
            developer: "Nikilis",
            modes: []
        ),
        RobloxKnownGame(
            universeID: 4367208330,
            rootPlaceID: 12411473842,
            slug: "pressure",
            displayName: "Pressure",
            tagline: "Descend into the Hadal Blacksite",
            developer: "Urbanshade: Hadal Division",
            modes: ["Hadal Blacksite"]
        )
    ]

    private static let byUniverseID: [Int: RobloxKnownGame] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.universeID, $0) }
    )
    private static let byRootPlaceID: [Int: RobloxKnownGame] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.rootPlaceID, $0) }
    )

    static func game(universeID: Int?) -> RobloxKnownGame? {
        guard let universeID else { return nil }
        return byUniverseID[universeID]
    }

    static func game(rootPlaceID: Int?) -> RobloxKnownGame? {
        guard let rootPlaceID else { return nil }
        return byRootPlaceID[rootPlaceID]
    }

    static func profile(universeID: Int) -> [String: Any]? {
        guard let game = byUniverseID[universeID] else { return nil }
        return [
            "slug": game.slug,
            "displayName": game.displayName,
            "tagline": game.tagline
        ]
    }

    /// Turns a Roblox sub-place name into a short mode/map label for a known
    /// game, or nil when the place is just the game's own root place.
    static func modeLabel(
        placeName: String?,
        gameTitle: String,
        knownGame: RobloxKnownGame?
    ) -> String? {
        guard let raw = placeName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }

        let allowed = CharacterSet.alphanumerics.union(
            CharacterSet(charactersIn: " '-&:!?+.,/")
        )
        var value = String(raw.unicodeScalars.filter { allowed.contains($0) })
            .replacingOccurrences(
                of: "\\s+",
                with: " ",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let title = gameTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty {
            let lower = value.lowercased()
            let lowerTitle = title.lowercased()
            if lower == lowerTitle {
                return nil
            }
            if lower.hasPrefix(lowerTitle) {
                let remainder = value.dropFirst(title.count)
                if let first = remainder.first, " :-–—".contains(first) {
                    value = remainder
                        .trimmingCharacters(in: CharacterSet(charactersIn: " :-–—"))
                }
            } else if lower.hasSuffix(" " + lowerTitle) {
                value = String(value.dropLast(title.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: " :-–—"))
            }
        }

        if knownGame?.slug == "flee-the-facility" {
            if value.lowercased().hasPrefix("ftf ") {
                value = String(value.dropFirst(4))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        guard !value.isEmpty else { return nil }
        if value.lowercased() == "game" { return nil }
        if value.caseInsensitiveCompare(title) == .orderedSame {
            return nil
        }

        let acronyms: Set<String> = ["vc", "ffa", "pvp", "rp", "ftf", "dti"]
        let words = value.split(separator: " ").map { word -> String in
            let text = String(word)
            let lower = text.lowercased()
            if acronyms.contains(lower) { return lower.uppercased() }
            if text.count > 1, text == text.uppercased(),
               text != text.lowercased() {
                return text.capitalized
            }
            if let first = text.first, first.isLowercase {
                return first.uppercased() + text.dropFirst()
            }
            return text
        }
        let cleaned = words.joined(separator: " ")
        return cleaned.isEmpty ? nil : cleaned
    }
}
