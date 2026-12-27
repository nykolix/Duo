import SwiftUI

/// Picks a channel or DM to forward a message to.
struct DiscordForwardMessageView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let onSelect: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var searchQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var channels: [DiscordForwardChannel] {
        let loaded = session.loadedForwardChannels()
        guard !searchQuery.isEmpty else { return loaded }

        return loaded.filter { entry in
            entry.conversation.title.range(
                of: searchQuery,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || entry.guildName.range(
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
        !channels.isEmpty || !directMessages.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !channels.isEmpty {
                        sectionHeader("Server Channels")

                        VStack(spacing: 6) {
                            ForEach(channels) { entry in
                                channelRow(entry)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                    }

                    if !directMessages.isEmpty {
                        sectionHeader("Direct Messages")

                        VStack(spacing: 6) {
                            ForEach(directMessages) { conversation in
                                directMessageRow(conversation)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                    }

                    if !hasResults {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.title3)
                                .foregroundStyle(DiscordTheme.subtle)

                            Text(
                                searchQuery.isEmpty
                                    ? "No channels or DMs loaded yet."
                                    : "No channels or DMs match “\(searchQuery)”."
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
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 80_000_000)
                searchFocused = true
            }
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
                    prompt: Text("Forward to a channel or DM")
                        .foregroundStyle(DiscordTheme.subtle)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .foregroundStyle(DiscordTheme.text)
                .tint(DiscordTheme.accent)
                .focused($searchFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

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
            .padding(.bottom, 6)
    }

    private func channelRow(_ entry: DiscordForwardChannel) -> some View {
        Button {
            choose(entry.conversation)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(DiscordTheme.selected)

                    Image(systemName: "number")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.conversation.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    Text(entry.guildName)
                        .font(.system(size: 12))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: "arrowshape.turn.up.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                DiscordTheme.surface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(DiscordTheme.divider, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Forward to \(entry.guildName), \(entry.conversation.title)")
    }

    private func directMessageRow(_ conversation: DiscordConversation) -> some View {
        Button {
            choose(conversation)
        } label: {
            HStack(spacing: 10) {
                DiscordAvatar(
                    url: conversation.avatarURL,
                    name: conversation.title,
                    size: 36
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(conversation.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    if conversation.kind == .groupDM {
                        Text("Group DM")
                            .font(.system(size: 12))
                            .foregroundStyle(DiscordTheme.muted)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)

                Image(systemName: "arrowshape.turn.up.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                DiscordTheme.surface,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(DiscordTheme.divider, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Forward to \(conversation.title)")
    }

    private func choose(_ conversation: DiscordConversation) {
        onSelect(conversation)
        dismiss()
    }
}
