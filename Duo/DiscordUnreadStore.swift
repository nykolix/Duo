import Foundation
import UserNotifications

enum DiscordSnowflake {
    static func isNewer(_ candidate: String, than baseline: String) -> Bool {
        if let candidateValue = UInt64(candidate), let baselineValue = UInt64(baseline) {
            return candidateValue > baselineValue
        }
        return candidate > baseline
    }

    static func sortKey(_ id: String) -> UInt64 {
        UInt64(id) ?? 0
    }

    /// The creation time encoded in a Discord snowflake, used to show roughly
    /// when a thread was last active.
    static func timestamp(_ id: String) -> Date? {
        guard let value = UInt64(id), value > 0 else { return nil }
        let milliseconds = (value >> 22) + 1_420_070_400_000
        return Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    }
}

final class DiscordUnreadStore {
    static let shared = DiscordUnreadStore()

    private let defaults = UserDefaults.standard
    private let lock = NSLock()
    private let baselinesKey = "discord.unread.baselines"
    private let unreadCountsKey = "discord.unread.counts"
    private let currentUserIDKey = "discord.unread.currentUserID"
    private let currentUsernameKey = "discord.unread.currentUsername"
    private let currentDisplayNameKey = "discord.unread.currentDisplayName"
    private let channelGuildsKey = "discord.unread.channelGuilds"
    private let mutedChannelsKey = "discord.unread.mutedChannels"
    private let mutedGuildsKey = "discord.unread.mutedGuilds"
    private let channelMuteEndsKey = "discord.unread.channelMuteEnds"
    private let guildMuteEndsKey = "discord.unread.guildMuteEnds"
    private let mentionChannelsKey = "discord.unread.mentions"
    private let friendRequestBaselineKey = "discord.friendRequests.notified"
    private let incomingFriendRequestsKey = "discord.friendRequests.pending"

    private init() {}

    var currentUserID: String? {
        lock.lock()
        defer { lock.unlock() }
        return defaults.string(forKey: currentUserIDKey)
    }

    var currentUsername: String? {
        lock.lock()
        defer { lock.unlock() }
        return defaults.string(forKey: currentUsernameKey)
    }

    var currentDisplayName: String? {
        lock.lock()
        defer { lock.unlock() }
        return defaults.string(forKey: currentDisplayNameKey)
    }

    var totalUnread: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedCounts().values.reduce(0, +)
    }

    var dmUnread: Int {
        lock.lock()
        defer { lock.unlock() }
        let counts = storedCounts()
        let guilds = storedChannelGuilds()
        return counts.reduce(0) { result, entry in
            result + (guilds[entry.key] == nil ? entry.value : 0)
        }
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

    private func storedChannelGuilds() -> [String: String] {
        let raw = defaults.dictionary(forKey: channelGuildsKey) ?? [:]
        return raw.compactMapValues { $0 as? String }
    }

    private func storedMutedChannels() -> Set<String> {
        Set(defaults.stringArray(forKey: mutedChannelsKey) ?? [])
    }

    private func storedMutedGuilds() -> Set<String> {
        Set(defaults.stringArray(forKey: mutedGuildsKey) ?? [])
    }

    private func storedMuteEnds(_ key: String) -> [String: Double] {
        let raw = defaults.dictionary(forKey: key) ?? [:]
        return raw.compactMapValues { value in
            if let double = value as? Double {
                return double
            }
            if let number = value as? NSNumber {
                return number.doubleValue
            }
            return nil
        }
    }

    private func purgeExpiredMutesLocked(now: Date = Date()) {
        let nowValue = now.timeIntervalSince1970

        for key in [channelMuteEndsKey, guildMuteEndsKey] {
            let ends = storedMuteEnds(key)
            let active = ends.filter { $0.value > nowValue }
            if active.count != ends.count {
                defaults.set(active, forKey: key)
            }
        }
    }

    private func effectiveMutedChannelsLocked(now: Date = Date()) -> Set<String> {
        purgeExpiredMutesLocked(now: now)
        var values = storedMutedChannels()
        for channelID in storedMuteEnds(channelMuteEndsKey).keys {
            values.insert(channelID)
        }
        return values
    }

    private func effectiveMutedGuildsLocked(now: Date = Date()) -> Set<String> {
        purgeExpiredMutesLocked(now: now)
        var values = storedMutedGuilds()
        for guildID in storedMuteEnds(guildMuteEndsKey).keys {
            values.insert(guildID)
        }
        return values
    }

    private func storedMentionChannels() -> Set<String> {
        Set(defaults.stringArray(forKey: mentionChannelsKey) ?? [])
    }

    func mentionChannels() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return storedMentionChannels()
    }

    func hasUnreadMention(channelID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return storedMentionChannels().contains(channelID)
    }

    func addUnreadMention(channelID: String) {
        guard !channelID.isEmpty else { return }

        lock.lock()
        var values = storedMentionChannels()
        if !values.contains(channelID) {
            values.insert(channelID)
            defaults.set(Array(values).sorted(), forKey: mentionChannelsKey)
        }
        lock.unlock()
    }

    func mutedChannels() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return effectiveMutedChannelsLocked()
    }

    func mutedGuilds() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return effectiveMutedGuildsLocked()
    }

    func isMuted(channelID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()
        purgeExpiredMutesLocked(now: now)

        if storedMutedChannels().contains(channelID) ||
            storedMuteEnds(channelMuteEndsKey)[channelID] != nil {
            return true
        }
        if let guildID = storedChannelGuilds()[channelID] {
            return storedMutedGuilds().contains(guildID) ||
                storedMuteEnds(guildMuteEndsKey)[guildID] != nil
        }
        return false
    }

    func isGuildMuted(_ guildID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        purgeExpiredMutesLocked()
        return storedMutedGuilds().contains(guildID) ||
            storedMuteEnds(guildMuteEndsKey)[guildID] != nil
    }

    func setChannelMuted(_ muted: Bool, for channelID: String) {
        guard !channelID.isEmpty else { return }

        lock.lock()
        var values = storedMutedChannels()
        var ends = storedMuteEnds(channelMuteEndsKey)
        if muted {
            values.insert(channelID)
        } else {
            values.remove(channelID)
        }
        ends.removeValue(forKey: channelID)
        defaults.set(Array(values).sorted(), forKey: mutedChannelsKey)
        defaults.set(ends, forKey: channelMuteEndsKey)
        lock.unlock()

        updateBadge()
    }

    func setGuildMuted(_ muted: Bool, for guildID: String) {
        guard !guildID.isEmpty else { return }

        lock.lock()
        var values = storedMutedGuilds()
        var ends = storedMuteEnds(guildMuteEndsKey)
        if muted {
            values.insert(guildID)
        } else {
            values.remove(guildID)
        }
        ends.removeValue(forKey: guildID)
        defaults.set(Array(values).sorted(), forKey: mutedGuildsKey)
        defaults.set(ends, forKey: guildMuteEndsKey)
        lock.unlock()

        updateBadge()
    }

    /// Mutes a channel until the given time; when the time passes it is no
    /// longer muted without any further action.
    func muteChannel(_ channelID: String, until end: Date) {
        guard !channelID.isEmpty else { return }

        lock.lock()
        var values = storedMutedChannels()
        var ends = storedMuteEnds(channelMuteEndsKey)
        values.remove(channelID)
        if end.timeIntervalSinceNow > 0 {
            ends[channelID] = end.timeIntervalSince1970
        } else {
            ends.removeValue(forKey: channelID)
        }
        defaults.set(Array(values).sorted(), forKey: mutedChannelsKey)
        defaults.set(ends, forKey: channelMuteEndsKey)
        lock.unlock()

        updateBadge()
    }

    func muteGuild(_ guildID: String, until end: Date) {
        guard !guildID.isEmpty else { return }

        lock.lock()
        var values = storedMutedGuilds()
        var ends = storedMuteEnds(guildMuteEndsKey)
        values.remove(guildID)
        if end.timeIntervalSinceNow > 0 {
            ends[guildID] = end.timeIntervalSince1970
        } else {
            ends.removeValue(forKey: guildID)
        }
        defaults.set(Array(values).sorted(), forKey: mutedGuildsKey)
        defaults.set(ends, forKey: guildMuteEndsKey)
        lock.unlock()

        updateBadge()
    }

    /// The next moment a timed channel or server mute ends, if any.
    func nextMuteExpiry() -> Date? {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()
        purgeExpiredMutesLocked(now: now)
        let channelEnds = Array(storedMuteEnds(channelMuteEndsKey).values)
        let guildEnds = Array(storedMuteEnds(guildMuteEndsKey).values)
        guard let earliest = (channelEnds + guildEnds).min() else { return nil }
        return Date(timeIntervalSince1970: earliest)
    }

    @discardableResult
    func activate(
        userID: String,
        username: String? = nil,
        displayName: String? = nil
    ) -> Bool {
        var changedAccount = false

        lock.lock()
        let previous = defaults.string(forKey: currentUserIDKey)
        if let previous, previous != userID {
            defaults.removeObject(forKey: baselinesKey)
            defaults.removeObject(forKey: unreadCountsKey)
            defaults.removeObject(forKey: channelGuildsKey)
            defaults.removeObject(forKey: mentionChannelsKey)
            defaults.removeObject(forKey: currentUsernameKey)
            defaults.removeObject(forKey: currentDisplayNameKey)
            changedAccount = true
        }
        defaults.set(userID, forKey: currentUserIDKey)
        if let username, !username.isEmpty {
            defaults.set(username, forKey: currentUsernameKey)
        }
        if let displayName, !displayName.isEmpty {
            defaults.set(displayName, forKey: currentDisplayNameKey)
        }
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

    func unreadCount(for channelID: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return storedCounts()[channelID] ?? 0
    }

    func hasUnread(channelID: String) -> Bool {
        unreadCount(for: channelID) > 0
    }

    func guildUnreadCount(_ guildID: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let counts = storedCounts()
        let guilds = storedChannelGuilds()
        return counts.reduce(0) { result, entry in
            result + (guilds[entry.key] == guildID ? entry.value : 0)
        }
    }

    func guildID(forChannel channelID: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storedChannelGuilds()[channelID]
    }

    func setGuildID(_ guildID: String?, for channelID: String) {
        guard !channelID.isEmpty else { return }

        lock.lock()
        var values = storedChannelGuilds()
        if let guildID, !guildID.isEmpty {
            if values[channelID] != guildID {
                values[channelID] = guildID
                defaults.set(values, forKey: channelGuildsKey)
            }
        } else if values[channelID] != nil {
            values.removeValue(forKey: channelID)
            defaults.set(values, forKey: channelGuildsKey)
        }
        lock.unlock()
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

        var mentions = storedMentionChannels()
        if mentions.remove(channelID) != nil {
            defaults.set(Array(mentions).sorted(), forKey: mentionChannelsKey)
        }
        lock.unlock()

        updateBadge()
    }

    func snapshot() -> DiscordUnreadSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return DiscordUnreadSnapshot(
            counts: storedCounts(),
            channelGuilds: storedChannelGuilds()
        )
    }

    var totalUnreadExcludingMuted: Int {
        lock.lock()
        defer { lock.unlock() }

        let counts = storedCounts()
        let guilds = storedChannelGuilds()
        let mutedChannels = effectiveMutedChannelsLocked()
        let mutedGuilds = effectiveMutedGuildsLocked()

        return counts.reduce(0) { result, entry in
            let channelID = entry.key
            if mutedChannels.contains(channelID) {
                return result
            }
            if let guildID = guilds[channelID], mutedGuilds.contains(guildID) {
                return result
            }
            return result + entry.value
        }
    }

    func updateBadge() {
        let count = totalUnreadExcludingMuted + incomingFriendRequestCount()
        UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
    }

    func friendRequestNotificationBaseline() -> Set<String>? {
        lock.lock()
        defer { lock.unlock() }
        guard let stored = defaults.stringArray(forKey: friendRequestBaselineKey) else {
            return nil
        }
        return Set(stored)
    }

    func setFriendRequestNotificationBaseline(_ ids: Set<String>) {
        lock.lock()
        defaults.set(ids.sorted(), forKey: friendRequestBaselineKey)
        lock.unlock()
    }

    private func storedIncomingFriendRequestIDs() -> Set<String> {
        Set(defaults.stringArray(forKey: incomingFriendRequestsKey) ?? [])
    }

    func incomingFriendRequestCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return storedIncomingFriendRequestIDs().count
    }

    func setIncomingFriendRequestIDs(_ ids: Set<String>) {
        lock.lock()
        let current = storedIncomingFriendRequestIDs()
        if current != ids {
            defaults.set(Array(ids).sorted(), forKey: incomingFriendRequestsKey)
        }
        lock.unlock()
        updateBadge()
    }

    func removeIncomingFriendRequest(_ userID: String) {
        guard !userID.isEmpty else { return }

        lock.lock()
        var ids = storedIncomingFriendRequestIDs()
        let removed = ids.remove(userID) != nil
        if removed {
            defaults.set(Array(ids).sorted(), forKey: incomingFriendRequestsKey)
        }
        lock.unlock()

        if removed {
            updateBadge()
        }
    }

    func clearUnreadData() {
        lock.lock()
        defaults.removeObject(forKey: baselinesKey)
        defaults.removeObject(forKey: unreadCountsKey)
        defaults.removeObject(forKey: channelGuildsKey)
        defaults.removeObject(forKey: mentionChannelsKey)
        defaults.removeObject(forKey: friendRequestBaselineKey)
        defaults.removeObject(forKey: incomingFriendRequestsKey)
        lock.unlock()

        updateBadge()
    }
}

struct DiscordUnreadSnapshot {
    let counts: [String: Int]
    let channelGuilds: [String: String]

    var dmUnread: Int {
        counts.reduce(0) { result, entry in
            result + (channelGuilds[entry.key] == nil ? entry.value : 0)
        }
    }

    func guildUnread(_ guildID: String) -> Int {
        counts.reduce(0) { result, entry in
            result + (channelGuilds[entry.key] == guildID ? entry.value : 0)
        }
    }
}
