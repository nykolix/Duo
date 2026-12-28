import Combine
import Foundation

/// Collapsed channel categories, remembered per server on the device.
@MainActor
final class DiscordCollapsedCategoriesStore: ObservableObject {
    static let shared = DiscordCollapsedCategoriesStore()

    @Published private(set) var collapsedByGuild: [String: Set<String>] = [:]

    private let defaultsKey = "uno.collapsedChannelCategories"
    private let defaults = UserDefaults.standard

    private init() {
        load()
    }

    func isCollapsed(_ categoryID: String, in guildID: String) -> Bool {
        collapsedByGuild[guildID]?.contains(categoryID) ?? false
    }

    func toggle(_ categoryID: String, in guildID: String) {
        var categories = collapsedByGuild[guildID] ?? []
        if categories.contains(categoryID) {
            categories.remove(categoryID)
        } else {
            categories.insert(categoryID)
        }

        if categories.isEmpty {
            collapsedByGuild.removeValue(forKey: guildID)
        } else {
            collapsedByGuild[guildID] = categories
        }
        persist()
    }

    private func load() {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(
                  [String: [String]].self,
                  from: data
              ) else {
            return
        }
        collapsedByGuild = decoded.mapValues(Set.init)
    }

    private func persist() {
        let encoded = collapsedByGuild.mapValues { Array($0).sorted() }
        guard let data = try? JSONEncoder().encode(encoded) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}
