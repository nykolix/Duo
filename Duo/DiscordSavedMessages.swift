import Combine
import Foundation

/// One message kept on the device for later.
struct DiscordSavedMessage: Codable, Identifiable, Hashable {
    let id: String
    let channelID: String
    let guildID: String?
    let guildName: String?
    let channelName: String
    let kind: String
    let authorName: String
    let authorAvatarURL: String?
    let timestamp: String
    let preview: String
    let savedAt: Date
}

/// Saved messages stored on the device, newest saved first.
@MainActor
final class DiscordSavedMessagesStore: ObservableObject {
    static let shared = DiscordSavedMessagesStore()

    @Published private(set) var messages: [DiscordSavedMessage] = []

    private let defaultsKey = "uno.savedMessages"
    private let defaults = UserDefaults.standard

    private init() {
        load()
    }

    func save(_ message: DiscordSavedMessage) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else {
            messages.insert(message, at: 0)
        }
        persist()
    }

    func remove(messageID: String) {
        let updated = messages.filter { $0.id != messageID }
        guard updated.count != messages.count else { return }
        messages = updated
        persist()
    }

    func clearAll() {
        guard !messages.isEmpty else { return }
        messages = []
        persist()
    }

    private func load() {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(
                  [DiscordSavedMessage].self,
                  from: data
              ) else {
            return
        }
        messages = decoded.sorted { $0.savedAt > $1.savedAt }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(messages) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}
