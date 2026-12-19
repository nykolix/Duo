import SwiftUI

struct DiscordHomeView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var notificationRouter = DiscordNotificationRouter.shared
    @State private var path: [DiscordConversation] = []

    var body: some View {
        NavigationStack(path: $path) {
            HStack(spacing: 0) {
                DiscordServerRailView(session: session)
                DiscordConversationListView(session: session)
            }
            .background(DiscordTheme.rail.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DiscordConversation.self) { conversation in
                DiscordChatView(session: session, conversation: conversation)
            }
            .task(id: session.selectedGuildID) {
                if let id = session.selectedGuildID {
                    await session.loadGuildChannels(id: id)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await openPendingNotificationRoute()
        }
        .onChange(of: notificationRouter.pendingRoute) { _, route in
            guard route != nil else { return }
            Task { @MainActor in
                await openPendingNotificationRoute()
            }
        }
    }

    @MainActor
    private func openPendingNotificationRoute() async {
        guard let route = notificationRouter.takePendingRoute() else { return }

        if let conversation = await session.openConversation(for: route) {
            path = [conversation]
        }
    }
}

private struct DiscordServerRailView: View {
    @ObservedObject var session: DiscordSession

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                homeButton

                if !session.guilds.isEmpty {
                    Rectangle()
                        .fill(DiscordTheme.divider)
                        .frame(width: 32, height: 1)
                        .padding(.vertical, 2)
                }

                ForEach(session.guilds) { guild in
                    Button {
                        session.selectGuild(guild.id)
                    } label: {
                        DiscordGuildIcon(
                            guild: guild,
                            selected: session.selectedGuildID == guild.id
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(guild.name)
                }
            }
            .padding(.vertical, 10)
        }
        .frame(width: 72)
        .background(DiscordTheme.rail)
    }

    private var homeButton: some View {
        Button {
            session.selectGuild(nil)
        } label: {
            ZStack {
                Circle()
                    .fill(session.selectedGuildID == nil ? DiscordTheme.accent : DiscordTheme.sidebar)
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(session.selectedGuildID == nil ? Color.white : DiscordTheme.text)
            }
            .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Direct Messages")
    }
}

private struct DiscordGuildIcon: View {
    let guild: DiscordGuild
    let selected: Bool

    var body: some View {
        ZStack {
            if let url = guild.iconURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: 48, height: 48)
        .background(selected ? DiscordTheme.accent : DiscordTheme.sidebar)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(selected ? Color.white : Color.clear, lineWidth: 2)
        )
    }

    private var fallback: some View {
        Text(guild.name.discordInitials)
            .font(.headline.weight(.semibold))
            .foregroundStyle(DiscordTheme.text)
    }
}

private struct DiscordConversationListView: View {
    @ObservedObject var session: DiscordSession

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)
            content
            if let user = session.user {
                userFooter(user)
            }
        }
        .background(DiscordTheme.sidebar)
    }

    private var header: some View {
        HStack {
            Text(session.selectedGuildID == nil ? "Messages" : (session.selectedGuildName ?? "Channels"))
                .font(.title2.bold())
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var content: some View {
        if session.isLoadingChannels {
            VStack {
                ProgressView()
                    .tint(DiscordTheme.accent)
                Spacer()
            }
            .padding(.top, 28)
        } else if let error = session.channelError {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(DiscordTheme.danger)
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
                Button("Retry") {
                    if let id = session.selectedGuildID {
                        Task {
                            await session.loadGuildChannels(id: id)
                        }
                    }
                }
                .buttonStyle(.bordered)
                .tint(DiscordTheme.accent)
                Spacer()
            }
            .padding(24)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(session.visibleConversations) { conversation in
                        NavigationLink(value: conversation) {
                            DiscordConversationRow(conversation: conversation)
                        }
                        .buttonStyle(.plain)
                    }

                    if session.visibleConversations.isEmpty {
                        Text(session.selectedGuildID == nil ? "No direct messages yet." : "No text channels here.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.top, 18)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
        }
    }

    private func userFooter(_ user: DiscordUser) -> some View {
        HStack(spacing: 10) {
            DiscordAvatar(url: user.avatarURL, name: user.displayName, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(user.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)
                Text("@\(user.username)")
                    .font(.caption)
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.18))
    }
}

private struct DiscordConversationRow: View {
    let conversation: DiscordConversation

    var body: some View {
        HStack(spacing: 12) {
            if conversation.kind == .textChannel {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(DiscordTheme.chat)
                    Image(systemName: "number")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)
                }
                .frame(width: 40, height: 40)
            } else {
                DiscordAvatar(
                    url: conversation.avatarURL,
                    name: conversation.title,
                    size: 40
                )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(conversation.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)
                if !conversation.detail.isEmpty {
                    Text(conversation.detail)
                        .font(.caption)
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

struct DiscordAvatar: View {
    let url: URL?
    let name: String
    let size: CGFloat

    var body: some View {
        ZStack {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .background(Circle().fill(DiscordTheme.input))
    }

    private var fallback: some View {
        Text(name.discordInitials)
            .font(.system(size: max(11, size * 0.36), weight: .semibold))
            .foregroundStyle(DiscordTheme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DiscordTheme.accent.opacity(0.35))
    }
}
