import Foundation

struct DiscordCustomStatus: Codable, Equatable {
    static let maxLength = 128

    var emoji: String?
    var text: String

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEmpty: Bool {
        trimmedText.isEmpty && (emoji ?? "").isEmpty
    }

    /// The Gateway activity Discord reads as a custom status.
    var activityPayload: [String: Any] {
        var payload: [String: Any] = [
            "name": "Custom Status",
            "type": 4
        ]
        if !trimmedText.isEmpty {
            payload["state"] = String(trimmedText.prefix(Self.maxLength))
        }
        if let emojiPayload = Self.emojiPayload(from: emoji) {
            payload["emoji"] = emojiPayload
        }
        return payload
    }

    func normalized() -> DiscordCustomStatus? {
        var copy = self
        copy.text = String(trimmedText.prefix(Self.maxLength))

        if let rawEmoji = emoji {
            let trimmed = rawEmoji.trimmingCharacters(in: .whitespacesAndNewlines)
            copy.emoji = trimmed.isEmpty ? nil : trimmed
        }

        return copy.isEmpty ? nil : copy
    }

    private static func emojiPayload(from raw: String?) -> [String: Any]? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }

        let parts = raw.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2 {
            let name = String(parts[0])
            let id = String(parts[1])
            if !name.isEmpty, UInt64(id) != nil {
                return ["name": name, "id": id, "animated": false]
            }
        }

        return ["name": raw]
    }
}

enum DiscordCustomStatusStore {
    private static let defaultsKey = "uno.customStatus"

    static func load() -> DiscordCustomStatus? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let status = try? JSONDecoder().decode(
                  DiscordCustomStatus.self,
                  from: data
              ) else {
            return nil
        }
        return status.normalized()
    }

    static func save(_ status: DiscordCustomStatus?) {
        guard let status = status?.normalized(),
              let data = try? JSONEncoder().encode(status) else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
            return
        }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }
}
