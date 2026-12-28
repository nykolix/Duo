import SwiftUI

struct DiscordFriendsSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var pinnedFriends = DiscordPinnedFriendsStore.shared
    let onOpen: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var friends: [DiscordUser] = []
    @State private var query = ""
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var openError: String?
    @State private var openingID: String?
    @State private var selectedFriend: DiscordUser?
    @State private var pendingConversation: DiscordConversation?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredFriends: [DiscordUser] {
        guard !trimmedQuery.isEmpty else { return friends }

        let text = trimmedQuery
        return friends.filter { friend in
            friend.displayName.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || friend.username.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    private var pinnedFriendList: [DiscordUser] {
        let byID = Dictionary(
            filteredFriends.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return pinnedFriends.pinnedIDs.compactMap { byID[$0] }
    }

    private var onlineFriends: [DiscordUser] {
        filteredFriends
            .filter { isOnline($0) && !pinnedFriends.isPinned($0.id) }
            .sorted(by: byName)
    }

    private var offlineFriends: [DiscordUser] {
        filteredFriends
            .filter { !isOnline($0) && !pinnedFriends.isPinned($0.id) }
            .sorted(by: byName)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                VStack(spacing: 0) {
                    if let openError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.danger)

                            Text(openError)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(DiscordTheme.danger)
                                .fixedSize(horizontal: false, vertical: true)

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .accessibilityLabel(openError)
                    }

                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Friends")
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
        .sheet(
            item: $selectedFriend,
            onDismiss: {
                guard let conversation = pendingConversation else { return }
                pendingConversation = nil
                onOpen(conversation)
                dismiss()
            }
        ) { friend in
            DiscordMemberProfileSheet(
                session: session,
                guildID: nil,
                user: friend,
                onOpenConversation: { conversation in
                    pendingConversation = conversation
                    selectedFriend = nil
                }
            )
        }
        .task {
            await load()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading, friends.isEmpty {
            ProgressView("Loading friends")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
        } else if let loadError, friends.isEmpty {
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
        } else if friends.isEmpty {
            emptyState(
                icon: "person.2",
                title: "No friends yet.",
                detail: "Add friends with their Discord username from the home screen."
            )
        } else if filteredFriends.isEmpty {
            emptyState(
                icon: "magnifyingglass",
                title: "No friends match that search.",
                detail: nil
            )
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !pinnedFriendList.isEmpty {
                        sectionHeader("Pinned")
                        ForEach(pinnedFriendList) { friend in
                            friendRow(friend)
                        }
                    }

                    if !onlineFriends.isEmpty {
                        sectionHeader("Online")
                        ForEach(onlineFriends) { friend in
                            friendRow(friend)
                        }
                    }

                    if !offlineFriends.isEmpty {
                        sectionHeader("Offline")
                        ForEach(offlineFriends) { friend in
                            friendRow(friend)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DiscordTheme.muted)
            .padding(.horizontal, 10)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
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
        let presence = session.presence(for: friend.id)
        let status = presence?.status ?? .offline

        return HStack(spacing: 4) {
            Button {
                open(friend)
            } label: {
                HStack(spacing: 10) {
                    DiscordAvatar(
                        url: friend.avatarURL,
                        name: friend.displayName,
                        size: 40,
                        status: status
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(friend.displayName)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(DiscordTheme.text)
                                .lineLimit(1)

                            if let tag = friend.primaryGuild?.displayTag {
                                DiscordTagBadge(tag: tag)
                            }
                        }

                        Text("@\(friend.username)")
                            .font(.system(size: 13))
                            .foregroundStyle(DiscordTheme.muted)
                            .lineLimit(1)

                        if let statusText = presence?.statusText, !statusText.isEmpty {
                            Text(statusText)
                                .font(.system(size: 12))
                                .foregroundStyle(DiscordTheme.muted)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)

                    if openingID == friend.id {
                        ProgressView()
                            .tint(DiscordTheme.accent)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(openingID != nil)

            Button {
                showProfile(friend)
            } label: {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 38, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile, \(friend.displayName)")
        }
        .contextMenu {
            Button {
                pinnedFriends.toggle(friend.id)
            } label: {
                Label(
                    pinnedFriends.isPinned(friend.id) ? "Unpin" : "Pin Friend",
                    systemImage: pinnedFriends.isPinned(friend.id)
                        ? "pin.slash"
                        : "pin"
                )
            }
        }
    }

    private func showProfile(_ friend: DiscordUser) {
        selectedFriend = friend
    }

    private func status(for friend: DiscordUser) -> DiscordPresenceStatus {
        session.presence(for: friend.id)?.status ?? .offline
    }

    private func isOnline(_ friend: DiscordUser) -> Bool {
        status(for: friend) != .offline
    }

    private func byName(_ lhs: DiscordUser, _ rhs: DiscordUser) -> Bool {
        lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
    }

    @MainActor
    private func load() async {
        isLoading = true
        loadError = nil

        do {
            friends = try await session.loadFriends()
        } catch {
            loadError = "Couldn’t load friends."
        }

        isLoading = false
    }

    private func open(_ friend: DiscordUser) {
        guard openingID == nil else { return }

        openingID = friend.id
        openError = nil

        Task { @MainActor in
            do {
                let conversation = try await session.startDirectMessage(with: friend)
                onOpen(conversation)
                dismiss()
            } catch {
                openError = error.localizedDescription
            }
            openingID = nil
        }
    }
}
