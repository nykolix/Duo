import Combine
import Foundation

/// A Discord account remembered on this device, with its token kept in Keychain.
struct DiscordSavedAccount: Codable, Identifiable, Equatable {
    let user: DiscordUser
    let savedAt: Date
    let platformIndicatorRaw: String?
    let webLoginPropertiesJSON: String?

    var id: String {
        user.id
    }
}

/// Keeps signed-in accounts' tokens and profiles in Keychain so they can be
/// switched between from the Account sheet.
@MainActor
final class DiscordSavedAccountsStore: ObservableObject {
    static let shared = DiscordSavedAccountsStore()

    @Published private(set) var accounts: [DiscordSavedAccount] = []

    private let accountsKey = "DISCORD_SAVED_ACCOUNTS"
    private let tokenKeyPrefix = "DISCORD_ACCOUNT_TOKEN_"
    private let removedDefaultsKey = "uno.removedSavedAccountIDs"

    private init() {
        load()
    }

    func token(for userID: String) -> String? {
        guard let raw = ApiKeyManager.shared.get(key: tokenKey(userID)) else {
            return nil
        }
        let normalized = DiscordConfig.normalizedToken(raw)
        return normalized.isEmpty ? nil : normalized
    }

    func isSaved(_ userID: String) -> Bool {
        accounts.contains { $0.id == userID }
    }

    /// Whether the account was explicitly removed while still signed in, so a
    /// later restore doesn't add it back to the saved list on its own.
    func wasRemoved(_ userID: String) -> Bool {
        let removed = UserDefaults.standard.stringArray(
            forKey: removedDefaultsKey
        ) ?? []
        return removed.contains(userID)
    }

    func remember(
        user: DiscordUser,
        token: String,
        platformIndicator: DiscordPlatformIndicator,
        webLoginProperties: [String: Any]?
    ) {
        let normalized = DiscordConfig.normalizedToken(token)
        guard !normalized.isEmpty else { return }
        guard ApiKeyManager.shared.set(
            key: tokenKey(user.id),
            value: normalized
        ) else {
            return
        }

        clearRemovedFlag(for: user.id)

        let saved = DiscordSavedAccount(
            user: user,
            savedAt: Date(),
            platformIndicatorRaw: platformIndicator.rawValue,
            webLoginPropertiesJSON: Self.encodeWebLoginProperties(webLoginProperties)
        )

        if let index = accounts.firstIndex(where: { $0.id == user.id }) {
            accounts[index] = saved
        } else {
            accounts.append(saved)
        }
        persist()
    }

    func updateToken(for userID: String, token: String) {
        guard isSaved(userID) else { return }
        let normalized = DiscordConfig.normalizedToken(token)
        guard !normalized.isEmpty else { return }
        _ = ApiKeyManager.shared.set(
            key: tokenKey(userID),
            value: normalized
        )
    }

    func updateUser(_ user: DiscordUser) {
        guard let index = accounts.firstIndex(where: { $0.id == user.id }) else {
            return
        }
        let current = accounts[index]
        accounts[index] = DiscordSavedAccount(
            user: user,
            savedAt: current.savedAt,
            platformIndicatorRaw: current.platformIndicatorRaw,
            webLoginPropertiesJSON: current.webLoginPropertiesJSON
        )
        persist()
    }

    func updatePlatformIndicator(
        for userID: String,
        indicator: DiscordPlatformIndicator
    ) {
        guard let index = accounts.firstIndex(where: { $0.id == userID }) else {
            return
        }
        let current = accounts[index]
        guard current.platformIndicatorRaw != indicator.rawValue else { return }
        accounts[index] = DiscordSavedAccount(
            user: current.user,
            savedAt: current.savedAt,
            platformIndicatorRaw: indicator.rawValue,
            webLoginPropertiesJSON: current.webLoginPropertiesJSON
        )
        persist()
    }

    func webLoginProperties(
        for account: DiscordSavedAccount
    ) -> [String: Any]? {
        guard let json = account.webLoginPropertiesJSON,
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    /// Forgets a saved account on this device without touching Discord itself.
    func remove(userID: String) {
        ApiKeyManager.shared.remove(key: tokenKey(userID))
        markRemoved(userID)
        let updated = accounts.filter { $0.id != userID }
        guard updated.count != accounts.count else { return }
        accounts = updated
        persist()
    }

    private func markRemoved(_ userID: String) {
        var removed = Set(
            UserDefaults.standard.stringArray(forKey: removedDefaultsKey) ?? []
        )
        removed.insert(userID)
        UserDefaults.standard.set(Array(removed), forKey: removedDefaultsKey)
    }

    private func clearRemovedFlag(for userID: String) {
        var removed = Set(
            UserDefaults.standard.stringArray(forKey: removedDefaultsKey) ?? []
        )
        guard removed.remove(userID) != nil else { return }
        UserDefaults.standard.set(Array(removed), forKey: removedDefaultsKey)
    }

    private func load() {
        guard let json = ApiKeyManager.shared.get(key: accountsKey),
              let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(
                  [DiscordSavedAccount].self,
                  from: data
              ) else {
            return
        }
        accounts = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(accounts),
              let json = String(data: data, encoding: .utf8) else {
            return
        }
        _ = ApiKeyManager.shared.set(key: accountsKey, value: json)
    }

    private func tokenKey(_ userID: String) -> String {
        "\(tokenKeyPrefix)\(userID)"
    }

    private static func encodeWebLoginProperties(
        _ properties: [String: Any]?
    ) -> String? {
        guard let properties,
              JSONSerialization.isValidJSONObject(properties),
              let data = try? JSONSerialization.data(withJSONObject: properties) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
