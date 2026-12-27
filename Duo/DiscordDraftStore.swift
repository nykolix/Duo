import Foundation

/// Unsent draft text saved on the device, one per channel or DM.
final class DiscordDraftStore {
    static let shared = DiscordDraftStore()

    private let defaults = UserDefaults.standard
    private let defaultsKey = "uno.chatDrafts"

    private init() {}

    func draft(for channelID: String) -> String {
        guard !channelID.isEmpty else { return "" }
        return storedDrafts()[channelID] ?? ""
    }

    /// Stores the draft, or removes it when the text is empty.
    func setDraft(_ text: String, for channelID: String) {
        guard !channelID.isEmpty else { return }

        var drafts = storedDrafts()
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if isEmpty {
            guard drafts[channelID] != nil else { return }
            drafts.removeValue(forKey: channelID)
        } else {
            guard drafts[channelID] != text else { return }
            drafts[channelID] = text
        }

        defaults.set(drafts, forKey: defaultsKey)
    }

    private func storedDrafts() -> [String: String] {
        let raw = defaults.dictionary(forKey: defaultsKey) ?? [:]
        return raw.compactMapValues { $0 as? String }
    }
}
