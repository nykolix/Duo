import Combine
import Foundation

/// Channels and DMs pinned to the top of the sidebar, saved on the device.
@MainActor
final class DiscordPinnedConversationsStore: ObservableObject {
    static let shared = DiscordPinnedConversationsStore()

    @Published private(set) var pinnedIDs: [String] = []

    private let defaultsKey = "uno.pinnedConversations"
    private let defaults = UserDefaults.standard

    private init() {
        load()
    }

    func isPinned(_ id: String) -> Bool {
        pinnedIDs.contains(id)
    }

    func pin(_ id: String) {
        guard !id.isEmpty, !pinnedIDs.contains(id) else { return }
        pinnedIDs.append(id)
        persist()
    }

    func unpin(_ id: String) {
        let updated = pinnedIDs.filter { $0 != id }
        guard updated.count != pinnedIDs.count else { return }
        pinnedIDs = updated
        persist()
    }

    func toggle(_ id: String) {
        if isPinned(id) {
            unpin(id)
        } else {
            pin(id)
        }
    }

    private func load() {
        pinnedIDs = defaults.stringArray(forKey: defaultsKey) ?? []
    }

    private func persist() {
        defaults.set(pinnedIDs, forKey: defaultsKey)
    }
}
