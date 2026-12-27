import Foundation

/// Unsent draft text saved on the device, one per channel or DM.
final class DiscordDraftStore {
    static let shared = DiscordDraftStore()

    private let defaults = UserDefaults.standard
    private let legacyDefaultsKey = "uno.chatDrafts"
    private let keyPrefix = "uno.draft."
    private let lock = NSLock()
    private var didMigrate = false

    private init() {}

    func draft(for channelID: String) -> String {
        guard !channelID.isEmpty else { return "" }
        migrateIfNeeded()
        return defaults.string(forKey: keyPrefix + channelID) ?? ""
    }

    /// Stores the draft, or removes it when the text is empty. Each chat gets
    /// its own key so typing only writes that draft, not every draft at once.
    func setDraft(_ text: String, for channelID: String) {
        guard !channelID.isEmpty else { return }
        migrateIfNeeded()

        let key = keyPrefix + channelID
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if isEmpty {
            guard defaults.object(forKey: key) != nil else { return }
            defaults.removeObject(forKey: key)
        } else {
            guard defaults.string(forKey: key) != text else { return }
            defaults.set(text, forKey: key)
        }
    }

    /// Moves drafts saved in the old single-dictionary format to their own keys.
    private func migrateIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard !didMigrate else { return }
        didMigrate = true

        guard let legacy = defaults.dictionary(forKey: legacyDefaultsKey) else { return }

        for (channelID, value) in legacy {
            guard !channelID.isEmpty, let text = value as? String else { continue }
            let key = keyPrefix + channelID
            if defaults.object(forKey: key) == nil {
                defaults.set(text, forKey: key)
            }
        }
        defaults.removeObject(forKey: legacyDefaultsKey)
    }
}
