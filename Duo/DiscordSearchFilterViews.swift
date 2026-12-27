import SwiftUI

struct DiscordSearchChannelFilter: Identifiable, Hashable {
    let id: String
    let name: String
}

struct DiscordSearchAuthorFilter: Identifiable, Hashable {
    let id: String
    let displayName: String
}

/// Picks one channel to narrow a server message search to.
struct DiscordSearchChannelPickerSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guild: DiscordGuild
    let selectedChannelID: String?
    let onSelect: (DiscordSearchChannelFilter?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var channels: [DiscordConversation] {
        let all = session.guildConversations
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        return all.filter { conversation in
            conversation.title.range(
                of: trimmed,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                List {
                    Button {
                        onSelect(nil)
                        dismiss()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "number")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)
                                .frame(width: 22)

                            Text("Any Channel")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(DiscordTheme.text)

                            Spacer(minLength: 0)

                            if selectedChannelID == nil {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(DiscordTheme.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(DiscordTheme.sidebar)
                    .listRowSeparatorTint(DiscordTheme.divider)

                    if channels.isEmpty {
                        Text("No channels found.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .listRowBackground(DiscordTheme.sidebar)
                            .listRowSeparator(.hidden)
                    } else {
                        ForEach(channels) { conversation in
                            Button {
                                onSelect(
                                    DiscordSearchChannelFilter(
                                        id: conversation.id,
                                        name: conversation.title
                                    )
                                )
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "number")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(DiscordTheme.subtle)
                                        .frame(width: 22)

                                    Text(conversation.title)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(DiscordTheme.text)
                                        .lineLimit(1)

                                    Spacer(minLength: 0)

                                    if selectedChannelID == conversation.id {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(DiscordTheme.accent)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(DiscordTheme.sidebar)
                            .listRowSeparatorTint(DiscordTheme.divider)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(DiscordTheme.sidebar)
            }
            .navigationTitle("Channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                }
            }
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search channels"
            )
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .task {
            if session.selectedGuildID == guild.id, session.guildConversations.isEmpty {
                await session.loadGuildChannels(id: guild.id)
            }
        }
    }
}

/// Picks one member to narrow a server message search to messages from them.
struct DiscordSearchAuthorPickerSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guild: DiscordGuild
    let selectedAuthorID: String?
    let onSelect: (DiscordSearchAuthorFilter?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var members: [DiscordGuildMember] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var filteredMembers: [DiscordGuildMember] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return members }
        return members.filter { member in
            member.displayName.range(
                of: trimmed,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || member.user.username.range(
                of: trimmed,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                content
            }
            .navigationTitle("Author")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                }
            }
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search members"
            )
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
        if isLoading, members.isEmpty {
            ProgressView("Loading members")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
        } else if let errorMessage, members.isEmpty {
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
        } else {
            List {
                Button {
                    onSelect(nil)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "person")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)
                            .frame(width: 22)

                        Text("Any Author")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(DiscordTheme.text)

                        Spacer(minLength: 0)

                        if selectedAuthorID == nil {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(DiscordTheme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(DiscordTheme.sidebar)
                .listRowSeparatorTint(DiscordTheme.divider)

                if filteredMembers.isEmpty {
                    Text(
                        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "No members to show."
                            : "No members found."
                    )
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .listRowBackground(DiscordTheme.sidebar)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(filteredMembers) { member in
                        Button {
                            onSelect(
                                DiscordSearchAuthorFilter(
                                    id: member.user.id,
                                    displayName: member.displayName
                                )
                            )
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                DiscordAvatar(
                                    url: member.user.avatarURL,
                                    name: member.displayName,
                                    size: 36
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(member.displayName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(DiscordTheme.text)
                                        .lineLimit(1)

                                    Text("@\(member.user.username)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(DiscordTheme.subtle)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 0)

                                if selectedAuthorID == member.user.id {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(DiscordTheme.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(DiscordTheme.sidebar)
                        .listRowSeparatorTint(DiscordTheme.divider)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(DiscordTheme.sidebar)
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil

        do {
            let firstPage = try await session.guildMembers(guildID: guild.id)
            var loaded: [String: DiscordGuildMember] = [:]
            for member in firstPage {
                loaded[member.id] = member
            }

            var page = firstPage
            var pages = 1
            while page.count >= 100, pages < 10, let lastID = page.last?.id {
                let nextPage = try await session.guildMembers(
                    guildID: guild.id,
                    after: lastID
                )
                guard !nextPage.isEmpty else { break }

                for member in nextPage {
                    loaded[member.id] = member
                }
                page = nextPage
                pages += 1
            }

            members = loaded.values.sorted { lhs, rhs in
                lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                    == .orderedAscending
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}
