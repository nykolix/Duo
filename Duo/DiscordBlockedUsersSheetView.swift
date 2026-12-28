import SwiftUI

/// Lists the people you have blocked and lets you unblock them.
struct DiscordBlockedUsersSheet: View {
    @ObservedObject var session: DiscordSession

    @Environment(\.dismiss) private var dismiss
    @State private var blockedUsers: [DiscordUser] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var unblockingID: String?
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredBlockedUsers: [DiscordUser] {
        guard !trimmedQuery.isEmpty else { return blockedUsers }

        let text = trimmedQuery
        return blockedUsers.filter { user in
            user.displayName.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || user.username.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                VStack(spacing: 0) {
                    if let actionError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.danger)

                            Text(actionError)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(DiscordTheme.danger)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .accessibilityLabel(actionError)
                    }

                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Blocked Users")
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
                prompt: "Search blocked users"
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
        if isLoading, blockedUsers.isEmpty {
            ProgressView("Loading blocked users")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
        } else if let loadError, blockedUsers.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(DiscordTheme.danger)

                Text(loadError)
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
        } else if blockedUsers.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "nosign")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)

                Text("No blocked users.")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)

                Text("People you block will show up here.")
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.subtle)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filteredBlockedUsers.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)

                Text("No blocked users match that search.")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filteredBlockedUsers) { user in
                        blockedUserRow(user)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
        }
    }

    private func blockedUserRow(_ user: DiscordUser) -> some View {
        HStack(spacing: 10) {
            DiscordAvatar(
                url: user.avatarURL,
                name: user.displayName,
                size: 40
            )

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(user.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    if let tag = user.primaryGuild?.displayTag {
                        DiscordTagBadge(tag: tag)
                    }
                }

                Text("@\(user.username)")
                    .font(.system(size: 12))
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button("Unblock") {
                unblock(user)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(
                DiscordTheme.accent,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .buttonStyle(.plain)
            .disabled(unblockingID != nil)
            .accessibilityLabel("Unblock \(user.displayName)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        loadError = nil

        do {
            blockedUsers = try await session.loadBlockedUsers()
        } catch {
            loadError = "Couldn’t load blocked users."
        }

        isLoading = false
    }

    private func unblock(_ user: DiscordUser) {
        guard unblockingID == nil else { return }

        actionError = nil
        let removedIndex = blockedUsers.firstIndex(where: { $0.id == user.id })
        blockedUsers.removeAll { $0.id == user.id }
        unblockingID = user.id

        Task { @MainActor in
            let succeeded = await session.unblockUser(user.id)
            unblockingID = nil
            if !succeeded {
                if let removedIndex {
                    blockedUsers.insert(
                        user,
                        at: min(removedIndex, blockedUsers.count)
                    )
                } else {
                    blockedUsers.append(user)
                }
                actionError = "Couldn’t unblock that user."
            }
        }
    }
}
