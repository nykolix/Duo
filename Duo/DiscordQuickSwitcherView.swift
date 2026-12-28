import SwiftUI

struct DiscordQuickSwitcherView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let onOpenConversation: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var recentConversations: [DiscordRecentConversation] = DiscordRecentConversationStore.load()
    @State private var openingRecentID: String?
    @State private var openTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    private var searchQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var servers: [DiscordGuild] {
        guard !searchQuery.isEmpty else { return session.guilds }
        return session.guilds.filter { guild in
            guild.name.range(
                of: searchQuery,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    private var channels: [DiscordConversation] {
        guard !searchQuery.isEmpty else { return session.guildConversations }
        return session.guildConversations.filter { conversation in
            conversation.title.range(
                of: searchQuery,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    private var directMessages: [DiscordConversation] {
        guard !searchQuery.isEmpty else { return session.dmConversations }
        return session.dmConversations.filter { conversation in
            conversation.title.range(
                of: searchQuery,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    private var hasResults: Bool {
        !servers.isEmpty || !channels.isEmpty || !directMessages.isEmpty
    }

    private var showsRecent: Bool {
        searchQuery.isEmpty && !recentConversations.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if showsRecent {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Recent")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            Spacer(minLength: 0)

                            Button("Clear") {
                                clearRecentConversations()
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear recent conversations")
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 14)
                        .padding(.bottom, 4)

                        ForEach(recentConversations) { recent in
                            recentRow(recent)
                        }
                    }

                    if !servers.isEmpty {
                        sectionHeader("Servers")
                        ForEach(servers) { guild in
                            serverRow(guild)
                        }
                    }

                    if !channels.isEmpty {
                        sectionHeader("Channels")
                        ForEach(channels) { conversation in
                            channelRow(conversation)
                        }
                    }

                    if !directMessages.isEmpty {
                        sectionHeader("Direct Messages")
                        ForEach(directMessages) { conversation in
                            directMessageRow(conversation)
                        }
                    }

                    if !hasResults, !showsRecent {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.title3)
                                .foregroundStyle(DiscordTheme.subtle)

                            Text(
                                searchQuery.isEmpty
                                    ? "Nothing loaded yet."
                                    : "No results for “\(searchQuery)”."
                            )
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 24)
                        .padding(.top, 36)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(DiscordTheme.sidebar.ignoresSafeArea())
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .onAppear {
            recentConversations = DiscordRecentConversationStore.load()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 80_000_000)
                searchFocused = true
            }
        }
        .onDisappear {
            openTask?.cancel()
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)

                TextField(
                    "",
                    text: $query,
                    prompt: Text("Jump to a server, channel or DM")
                        .foregroundStyle(DiscordTheme.subtle)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .foregroundStyle(DiscordTheme.text)
                .tint(DiscordTheme.accent)
                .focused($searchFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.go)

                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(DiscordTheme.subtle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(
                DiscordTheme.input,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )

            Button("Cancel") {
                dismiss()
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(DiscordTheme.text)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DiscordTheme.subtle)
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }

    private func clearRecentConversations() {
        DiscordRecentConversationStore.clear()
        recentConversations = []
    }

    private func serverRow(_ guild: DiscordGuild) -> some View {
        Button {
            session.selectGuild(guild.id)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                DiscordGuildIconView(
                    url: guild.iconURL,
                    name: guild.name,
                    size: 30,
                    cornerRadius: 9
                )

                Text(guild.name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if session.selectedGuildID == guild.id {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(DiscordTheme.accent)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(guild.name)
    }

    private func channelRow(_ conversation: DiscordConversation) -> some View {
        Button {
            onOpenConversation(conversation)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(DiscordTheme.surface)
                        .frame(width: 30, height: 30)

                    Image(systemName: conversation.symbol ?? "number")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(conversation.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    if let guildName = serverName(for: conversation) {
                        Text(guildName)
                            .font(.system(size: 11))
                            .foregroundStyle(DiscordTheme.subtle)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(conversation.title)
    }

    private func directMessageRow(_ conversation: DiscordConversation) -> some View {
        Button {
            onOpenConversation(conversation)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                DiscordAvatar(
                    url: conversation.avatarURL,
                    name: conversation.title,
                    size: 30
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(conversation.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    if conversation.kind == .groupDM {
                        Text("Group DM")
                            .font(.system(size: 11))
                            .foregroundStyle(DiscordTheme.subtle)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(conversation.title)
    }

    private func serverName(for conversation: DiscordConversation) -> String? {
        guard let guildID = conversation.guildID else { return nil }
        return session.guilds.first(where: { $0.id == guildID })?.name
    }

    private func serverName(for recent: DiscordRecentConversation) -> String? {
        guard let guildID = recent.guildID else { return nil }
        return session.guilds.first(where: { $0.id == guildID })?.name
    }

    private func recentRow(_ recent: DiscordRecentConversation) -> some View {
        Button {
            openRecent(recent)
        } label: {
            HStack(spacing: 10) {
                if recent.kind == .textChannel {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(DiscordTheme.surface)
                            .frame(width: 30, height: 30)

                        Image(systemName: recent.symbol ?? "number")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(recent.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(DiscordTheme.text)
                            .lineLimit(1)

                        if let guildName = serverName(for: recent) {
                            Text(guildName)
                                .font(.system(size: 11))
                                .foregroundStyle(DiscordTheme.subtle)
                                .lineLimit(1)
                        }
                    }
                } else {
                    DiscordAvatar(
                        url: recent.avatar,
                        name: recent.title,
                        size: 30
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(recent.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(DiscordTheme.text)
                            .lineLimit(1)

                        if recent.kind == .groupDM {
                            Text("Group DM")
                                .font(.system(size: 11))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                    }
                }

                Spacer(minLength: 0)

                if openingRecentID == recent.id {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(DiscordTheme.accent)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(openingRecentID != nil)
        .accessibilityLabel(recent.title)
    }

    private func liveConversation(
        for recent: DiscordRecentConversation
    ) -> DiscordConversation? {
        if recent.kind == .textChannel {
            guard let guildID = recent.guildID else { return nil }
            return session.loadedTextChannels(guildID: guildID)
                .first(where: { $0.id == recent.id })
        }

        return session.dmConversations.first(where: { $0.id == recent.id })
    }

    private func openRecent(_ recent: DiscordRecentConversation) {
        guard openingRecentID == nil else { return }

        if let conversation = liveConversation(for: recent) {
            onOpenConversation(conversation)
            dismiss()
            return
        }

        openingRecentID = recent.id
        openTask?.cancel()
        openTask = Task { @MainActor in
            let conversation: DiscordConversation

            if let guildID = recent.guildID {
                conversation = await session.conversationForDiscordLink(
                    guildID: guildID,
                    channelID: recent.id
                ) ?? recent.fallbackConversation()
            } else if recent.kind == .textChannel {
                conversation = recent.fallbackConversation()
            } else {
                conversation = await session.conversationForDiscordLink(
                    guildID: "@me",
                    channelID: recent.id
                ) ?? recent.fallbackConversation()
            }

            guard !Task.isCancelled else { return }
            openingRecentID = nil
            onOpenConversation(conversation)
            dismiss()
        }
    }
}
