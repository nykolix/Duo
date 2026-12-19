import Foundation
import UserNotifications

enum DiscordSnowflake {
    static func isNewer(_ candidate: String, than baseline: String) -> Bool {
        if let candidateValue = UInt64(candidate), let baselineValue = UInt64(baseline) {
            return candidateValue > baselineValue
        }
        return candidate > baseline
    }
}

final class DiscordUnreadStore {
    static let shared = DiscordUnreadStore()

    private let defaults = UserDefaults.standard
    private let lock = NSLock()
    private let baselinesKey = "discord.unread.baselines"
    private let unreadCountsKey = "discord.unread.counts"
    private let currentUserIDKey = "discord.unread.currentUserID"

    private init() {}

    var currentUserID: String? {
        lock.lock()
        defer { lock.unlock() }
        return defaults.string(forKey: currentUserIDKey)
    }

    var totalUnread: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedCounts().values.reduce(0, +)
    }

    private func storedBaselines() -> [String: String] {
        let raw = defaults.dictionary(forKey: baselinesKey) ?? [:]
        return raw.compactMapValues { $0 as? String }
    }

    private func storedCounts() -> [String: Int] {
        let raw = defaults.dictionary(forKey: unreadCountsKey) ?? [:]
        return raw.compactMapValues { value in
            if let int = value as? Int {
                return int
            }
            if let number = value as? NSNumber {
                return number.intValue
            }
            return nil
        }
    }

    @discardableResult
    func activate(userID: String) -> Bool {
        var changedAccount = false

        lock.lock()
        let previous = defaults.string(forKey: currentUserIDKey)
        if let previous, previous != userID {
            defaults.removeObject(forKey: baselinesKey)
            defaults.removeObject(forKey: unreadCountsKey)
            changedAccount = true
        }
        defaults.set(userID, forKey: currentUserIDKey)
        lock.unlock()

        if changedAccount {
            updateBadge()
        }
        return changedAccount
    }

    func baseline(for channelID: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storedBaselines()[channelID]
    }

    func seedBaselineIfMissing(_ lastMessageID: String, for channelID: String) {
        guard !lastMessageID.isEmpty else { return }

        lock.lock()
        var values = storedBaselines()
        if values[channelID] == nil {
            values[channelID] = lastMessageID
            defaults.set(values, forKey: baselinesKey)
        }
        lock.unlock()
    }

    func setBaseline(_ lastMessageID: String, for channelID: String) {
        guard !lastMessageID.isEmpty else { return }

        lock.lock()
        var values = storedBaselines()
        values[channelID] = lastMessageID
        defaults.set(values, forKey: baselinesKey)
        lock.unlock()
    }

    func addUnread(count: Int, channelID: String) {
        guard count > 0 else { return }

        lock.lock()
        var counts = storedCounts()
        counts[channelID, default: 0] += count
        defaults.set(counts, forKey: unreadCountsKey)
        lock.unlock()
    }

    func markSeen(channelID: String, lastMessageID: String?) {
        lock.lock()

        if let lastMessageID, !lastMessageID.isEmpty {
            var values = storedBaselines()
            values[channelID] = lastMessageID
            defaults.set(values, forKey: baselinesKey)
        }

        var counts = storedCounts()
        counts.removeValue(forKey: channelID)
        defaults.set(counts, forKey: unreadCountsKey)
        lock.unlock()

        updateBadge()
    }

    func updateBadge() {
        let count = totalUnread
        UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
    }
}
