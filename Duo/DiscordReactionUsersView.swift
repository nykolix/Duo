import SwiftUI

struct DiscordReactionUsersTarget: Identifiable {
    let messageID: String
    let reaction: DiscordReaction

    var id: String {
        "\(messageID)-\(reaction.id)"
    }
}

/// Lists the members who reacted to a message with one emoji.
struct DiscordReactionUsersSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let channelID: String
    let messageID: String
    let reaction: DiscordReaction

    @Environment(\.dismiss) private var dismiss
    @State private var users: [DiscordUser] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                content
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        DiscordReactionTitleEmoji(emoji: reaction.emoji)

                        Text("\(reaction.count)")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(DiscordTheme.text)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(
                        "\(reaction.emoji.display), \(reaction.count) reactions"
                    )
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .task {
            await load()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading, users.isEmpty {
            ProgressView("Loading reactions")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
        } else if let errorMessage, users.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(DiscordTheme.danger)

                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)

                Button("Retry") {
                    Task {
                        await load()
                    }
                }
                .buttonStyle(.bordered)
                .tint(DiscordTheme.accent)
            }
            .padding(.horizontal, 28)
        } else if users.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "person.2")
                    .font(.title3)
                    .foregroundStyle(DiscordTheme.subtle)

                Text("No one to show for this reaction.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(users) { user in
                        DiscordReactionUserRow(user: user)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil

        do {
            users = try await session.reactionUsers(
                channelID: channelID,
                messageID: messageID,
                emoji: reaction.emoji.apiValue
            )
        } catch {
            users = []
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}

private struct DiscordReactionUserRow: View {
    let user: DiscordUser

    var body: some View {
        HStack(spacing: 10) {
            DiscordAvatar(
                url: user.avatarURL,
                name: user.displayName,
                size: 36
            )

            Text(user.displayName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(user.displayName)
    }
}

private struct DiscordReactionTitleEmoji: View {
    let emoji: DiscordEmoji

    var body: some View {
        if let url = emoji.imageURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                } else {
                    Text(emoji.display)
                        .font(.system(size: 18))
                }
            }
            .frame(width: 22, height: 22)
        } else {
            Text(emoji.display)
                .font(.system(size: 18))
        }
    }
}
