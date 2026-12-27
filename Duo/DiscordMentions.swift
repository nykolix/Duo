import Foundation
import SwiftUI

/// Who counts as "you" when looking for message mentions.
struct DiscordMentionIdentity: Equatable {
    let userID: String
    let username: String
    let displayName: String

    init(userID: String, username: String?, displayName: String?) {
        self.userID = userID
        self.username = username ?? ""
        self.displayName = displayName ?? ""
    }

    init?(user: DiscordUser?) {
        guard let user, !user.id.isEmpty else { return nil }
        self.userID = user.id
        self.username = user.username
        self.displayName = user.displayName
    }
}

/// Finds messages that mention the signed-in user by raw Discord mention,
/// @username, display name, @everyone or @here.
enum DiscordMentionDetector {
    static func mentions(
        _ message: DiscordMessage,
        identity: DiscordMentionIdentity?
    ) -> Bool {
        guard let identity, !identity.userID.isEmpty else { return false }
        guard message.author.id != identity.userID else { return false }
        return content(message.content, mentions: identity)
    }

    static func content(
        _ content: String,
        mentions identity: DiscordMentionIdentity
    ) -> Bool {
        guard !content.isEmpty, !identity.userID.isEmpty else { return false }

        if content.contains("<@\(identity.userID)>") ||
            content.contains("<@!\(identity.userID)>") {
            return true
        }

        let lowered = content.lowercased()

        if containsAtToken("everyone", in: lowered) ||
            containsAtToken("here", in: lowered) {
            return true
        }

        if containsAtToken(identity.username, in: lowered) {
            return true
        }

        let displayName = identity.displayName
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !displayName.isEmpty {
            if displayName.count >= 2 {
                if containsToken(displayName, in: lowered) {
                    return true
                }
            } else if containsAtToken(displayName, in: lowered) {
                return true
            }
        }

        return false
    }

    /// Matches "@name" as a whole word.
    private static func containsAtToken(_ name: String, in lowered: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return containsRange("@\(trimmed.lowercased())", in: lowered)
    }

    /// Matches a name as a whole word, with or without a leading "@".
    private static func containsToken(_ name: String, in lowered: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return containsRange(trimmed.lowercased(), in: lowered)
    }

    private static func containsRange(_ needle: String, in lowered: String) -> Bool {
        var searchStart = lowered.startIndex

        while let range = lowered.range(
            of: needle,
            range: searchStart..<lowered.endIndex
        ) {
            let beforeOK: Bool = {
                guard range.lowerBound > lowered.startIndex else { return true }
                let character = lowered[lowered.index(before: range.lowerBound)]
                return !(character.isLetter || character.isNumber || character == "_")
            }()
            let afterOK: Bool = {
                guard range.upperBound < lowered.endIndex else { return true }
                let character = lowered[range.upperBound]
                return !(character.isLetter || character.isNumber || character == "_")
            }()

            if beforeOK && afterOK { return true }

            guard let nextStart = lowered.index(
                range.lowerBound,
                offsetBy: 1,
                limitedBy: lowered.endIndex
            ) else {
                return false
            }
            searchStart = nextStart
        }

        return false
    }
}

/// Small accent badge shown on a message that mentions you.
struct DiscordMentionBadge: View {
    var body: some View {
        Text("@")
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(DiscordTheme.accent)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(
                DiscordTheme.accent.opacity(0.18),
                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
            )
            .accessibilityLabel("Mentions you")
    }
}

/// Small indicator shown beside an unread badge when a channel has an unread
/// mention.
struct DiscordMentionIndicator: View {
    var body: some View {
        Text("@")
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 15, height: 15)
            .background(DiscordTheme.badge, in: Circle())
            .accessibilityLabel("Unread mention")
    }
}
