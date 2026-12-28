import Foundation

/// Recent server message searches saved on the device, newest first.
enum DiscordRecentSearchStore {
    private static let defaultsKey = "uno.recentServerSearches"
    private static let maxCount = 8

    static func load() -> [String] {
        let stored = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        var seen = Set<String>()
        var result: [String] = []

        for value in stored {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
            if result.count == maxCount { break }
        }

        return result
    }

    static func save(_ queries: [String]) {
        UserDefaults.standard.set(queries, forKey: defaultsKey)
    }

    static func recording(_ query: String, in existing: [String]) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return existing }

        var updated = existing.filter {
            $0.caseInsensitiveCompare(trimmed) != .orderedSame
        }
        updated.insert(trimmed, at: 0)
        return Array(updated.prefix(maxCount))
    }
}
