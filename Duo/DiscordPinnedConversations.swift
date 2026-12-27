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

    func canMove(_ id: String, within visibleIDs: [String], by offset: Int) -> Bool {
        let visible = Set(visibleIDs)
        let ordered = pinnedIDs.filter { visible.contains($0) }
        guard let index = ordered.firstIndex(of: id) else { return false }
        return ordered.indices.contains(index + offset)
    }

    /// Moves a pinned conversation one place up or down among the pinned rows
    /// visible in the current sidebar.
    func move(_ id: String, within visibleIDs: [String], by offset: Int) {
        let visible = Set(visibleIDs)
        let ordered = pinnedIDs.filter { visible.contains($0) }
        guard let index = ordered.firstIndex(of: id) else { return }

        let targetIndex = index + offset
        guard ordered.indices.contains(targetIndex) else { return }

        let neighborID = ordered[targetIndex]
        guard let idIndex = pinnedIDs.firstIndex(of: id),
              let neighborIndex = pinnedIDs.firstIndex(of: neighborID) else {
            return
        }

        var updated = pinnedIDs
        updated.swapAt(idIndex, neighborIndex)
        pinnedIDs = updated
        persist()
    }

    private func load() {
        pinnedIDs = defaults.stringArray(forKey: defaultsKey) ?? []
    }

    private func persist() {
        defaults.set(pinnedIDs, forKey: defaultsKey)
    }
}
