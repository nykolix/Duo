import SwiftUI

/// Adds friends to an existing group DM through Discord.
struct DiscordAddPeopleSheet: View {
    @ObservedObject var session: DiscordSession
    let conversation: DiscordConversation

    @Environment(\.dismiss) private var dismiss
    @State private var currentConversation: DiscordConversation
    @State private var friends: [DiscordUser] = []
    @State private var memberIDs: Set<String> = []
    @State private var addedIDs: Set<String> = []
    @State private var query = ""
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var addingID: String?

    init(session: DiscordSession, conversation: DiscordConversation) {
        self.session = session
        self.conversation = conversation
        _currentConversation = State(initialValue: conversation)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var candidates: [DiscordUser] {
        let ownID = session.user?.id
        return friends.filter { friend in
            friend.id != ownID && !memberIDs.contains(friend.id)
        }
    }

    private var displayedFriends: [DiscordUser] {
        guard !trimmedQuery.isEmpty else { return candidates }

        let text = trimmedQuery
        return candidates.filter { friend in
            friend.displayName.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || friend.username.range(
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
            .navigationTitle("Add People")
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
                prompt: "Search friends"
            )
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .task {
            await load()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView("Loading friends")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
        } else if let loadError {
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
        } else if candidates.isEmpty {
            emptyState(
                icon: "person.badge.plus",
                title: "No one to add.",
                detail: "All of your friends are already in this group."
            )
        } else if displayedFriends.isEmpty {
            emptyState(
                icon: "magnifyingglass",
                title: "No friends match that search.",
                detail: nil
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(displayedFriends) { friend in
                        friendRow(friend)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func emptyState(icon: String, title: String, detail: String?) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)
                .multilineTextAlignment(.center)

            if let detail {
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.subtle)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func friendRow(_ friend: DiscordUser) -> some View {
        let isAdded = addedIDs.contains(friend.id)
        let isAdding = addingID == friend.id

        return HStack(spacing: 10) {
            DiscordAvatar(
                url: friend.avatarURL,
                name: friend.displayName,
                size: 40
            )

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(friend.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    if let tag = friend.primaryGuild?.displayTag {
                        DiscordTagBadge(tag: tag)
                    }
                }

                Text("@\(friend.username)")
                    .font(.system(size: 12))
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if isAdded {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))

                    Text("Added")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(DiscordTheme.green)
                .accessibilityLabel("Added")
            } else if isAdding {
                ProgressView()
                    .tint(DiscordTheme.accent)
            } else {
                Button("Add") {
                    add(friend)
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
                .disabled(addingID != nil)
                .accessibilityLabel("Add \(friend.displayName)")
            }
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
            let group = try await session.loadGroupDM(conversation)
            let allFriends = try await session.loadFriends()
            currentConversation = group.conversation
            memberIDs = group.recipientIDs
            friends = allFriends
        } catch {
            loadError = "Couldn’t load friends."
        }

        isLoading = false
    }

    private func add(_ friend: DiscordUser) {
        guard addingID == nil else { return }

        addingID = friend.id
        actionError = nil

        Task { @MainActor in
            do {
                let updated = try await session.addFriend(
                    friend,
                    toGroupDM: currentConversation
                )
                currentConversation = updated
                addedIDs.insert(friend.id)
            } catch {
                actionError = "Couldn’t add that person."
            }
            addingID = nil
        }
    }
}
