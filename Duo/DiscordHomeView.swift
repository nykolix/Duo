import SwiftUI
import UIKit
import UserNotifications

struct DiscordHomeView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var notificationRouter = DiscordNotificationRouter.shared
    @ObservedObject private var theme = DiscordThemeManager.shared
    @State private var path: [DiscordConversation] = []
    @State private var showJoinSheet = false
    @State private var showCreateServerSheet = false
    @State private var openCreateServerAfterJoinSheet = false
    @State private var showAccountSheet = false
    @State private var showNotificationsSheet = false
    @State private var showQuickSwitcher = false
    @State private var showSavedMessagesSheet = false
    @State private var showAddFriend = false

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                DiscordTheme.rail.ignoresSafeArea()

                HStack(spacing: 0) {
                    DiscordServerRailView(
                        session: session,
                        onAddServer: { showJoinSheet = true }
                    )
                    .frame(width: 72)

                    DiscordConversationPanel(
                        session: session,
                        openConversation: { conversation in
                            path.append(conversation)
                        },
                        showAddFriend: $showAddFriend
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DiscordTheme.sidebar)
                    .clipShape(DiscordPanelShape())
                }
                .ignoresSafeArea(edges: .bottom)

                if let user = session.user {
                    DiscordYouBar(
                        session: session,
                        user: user,
                        onAccount: { showAccountSheet = true },
                        onNotifications: { showNotificationsSheet = true },
                        onQuickSwitch: { showQuickSwitcher = true },
                        onSaved: { showSavedMessagesSheet = true }
                    )
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
                }

                if let readActionError = session.readActionError ?? session.guildActionError {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DiscordTheme.danger)

                        Text(readActionError)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DiscordTheme.text)
                            .lineLimit(2)

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        DiscordTheme.elevated,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 72)
                    .accessibilityLabel(readActionError)
                } else if let confirmation = session.actionConfirmation {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DiscordTheme.green)

                        Text(confirmation)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DiscordTheme.text)
                            .lineLimit(2)

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        DiscordTheme.elevated,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 72)
                    .accessibilityLabel(confirmation)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DiscordConversation.self) { conversation in
                DiscordChatView(
                    session: session,
                    conversation: conversation,
                    onOpenConversation: { target in
                        path.append(target)
                    }
                )
            }
            .task(id: session.selectedGuildID) {
                if let id = session.selectedGuildID {
                    await session.loadGuildChannels(id: id)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .task {
            await openPendingNotificationRoute()
        }
        .task {
            await session.loadRelationships()
        }
        .onChange(of: path) { _, newPath in
            guard let conversation = newPath.last else { return }
            recordRecentConversation(conversation)
        }
        .onChange(of: notificationRouter.pendingRoute) { _, route in
            guard route != nil else { return }
            Task { @MainActor in
                await openPendingNotificationRoute()
            }
        }
        .onChange(of: notificationRouter.pendingOpenAddFriend) { _, shouldOpen in
            guard shouldOpen else { return }
            Task { @MainActor in
                await openPendingNotificationRoute()
            }
        }
        .sheet(
            isPresented: $showJoinSheet,
            onDismiss: {
                if openCreateServerAfterJoinSheet {
                    openCreateServerAfterJoinSheet = false
                    showCreateServerSheet = true
                }
            }
        ) {
            DiscordJoinServerSheet(session: session) {
                openCreateServerAfterJoinSheet = true
                showJoinSheet = false
            }
        }
        .sheet(isPresented: $showCreateServerSheet) {
            DiscordCreateServerSheet(session: session)
        }
        .sheet(isPresented: $showAccountSheet) {
            if let user = session.user {
                DiscordAccountSheet(session: session, user: user)
            }
        }
        .sheet(isPresented: $showNotificationsSheet) {
            DiscordNotificationsSheet()
        }
        .sheet(isPresented: $showQuickSwitcher) {
            DiscordQuickSwitcherView(session: session) { conversation in
                path.append(conversation)
            }
        }
        .sheet(isPresented: $showSavedMessagesSheet) {
            DiscordSavedMessagesView(session: session) { conversation in
                path.append(conversation)
            }
        }
        .sheet(
            isPresented: $showAddFriend,
            onDismiss: {
                Task { @MainActor in
                    await session.loadRelationships()
                }
            }
        ) {
            DiscordAddFriendSheet(session: session)
        }
    }

    @MainActor
    private func openPendingNotificationRoute() async {
        if notificationRouter.takePendingOpenAddFriend() {
            showAddFriend = true
        }

        guard let route = notificationRouter.takePendingRoute() else { return }

        if let conversation = await session.openConversation(for: route) {
            path = [conversation]
        }
    }

    private func recordRecentConversation(_ conversation: DiscordConversation) {
        let existing = DiscordRecentConversationStore.load()
        let updated = DiscordRecentConversationStore.recording(
            conversation,
            in: existing
        )
        guard updated != existing else { return }
        DiscordRecentConversationStore.save(updated)
    }
}

private struct DiscordServerRailView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var folders = DiscordServerFolders.shared
    @ObservedObject private var pinnedServers = DiscordPinnedServersStore.shared
    let onAddServer: () -> Void

    @State private var openFolder: DiscordServerFolder?
    @State private var editorTarget: DiscordFolderEditorTarget?
    @State private var leavingGuild: DiscordGuild?
    @State private var nicknameGuild: DiscordGuild?
    @State private var detailsGuild: DiscordGuild?
    @State private var shareTarget: DiscordServerShareTarget?

    private var pinnedGuilds: [DiscordGuild] {
        let grouped = folders.groupedGuildIDs
        let available = session.guilds.filter { !grouped.contains($0.id) }
        return pinnedServers.pinnedIDs.compactMap { id in
            available.first { $0.id == id }
        }
    }

    private var ungroupedGuilds: [DiscordGuild] {
        let grouped = folders.groupedGuildIDs
        let available = session.guilds.filter { !grouped.contains($0.id) }
        let pinned = pinnedGuilds
        let unpinned = available.filter { !pinnedServers.isPinned($0.id) }
        return pinned + unpinned
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 8) {
                DiscordRailButton(
                    selected: session.selectedGuildID == nil,
                    unreadCount: session.dmUnread,
                    label: "Direct Messages",
                    action: { session.selectGuild(nil) }
                ) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(
                                LinearGradient(
                                    gradient: Gradient(colors: [
                                        Color(hex: 0x5865F2),
                                        Color(hex: 0x7C5CFF)
                                    ]),
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        UnoLogoMark(size: 46)
                    }
                    .frame(width: 48, height: 48)
                }

                ForEach(folders.folders) { folder in
                    DiscordRailButton(
                        selected: isFolderSelected(folder),
                        unreadCount: folderUnreadCount(folder),
                        hasMention: folderHasUnreadMention(folder),
                        label: folder.name,
                        action: { openFolder = folder }
                    ) {
                        DiscordFolderRailTile()
                    }
                    .contextMenu {
                        Button {
                            editorTarget = DiscordFolderEditorTarget(folder: folder)
                        } label: {
                            Label("Edit Folder", systemImage: "pencil")
                        }

                        Button(role: .destructive) {
                            folders.delete(id: folder.id)
                        } label: {
                            Label("Delete Folder", systemImage: "trash")
                        }
                    }
                }

                ForEach(ungroupedGuilds) { guild in
                    DiscordRailButton(
                        selected: session.selectedGuildID == guild.id,
                        unreadCount: session.guildUnreadCount(guild.id),
                        isMuted: session.isGuildMuted(guild.id),
                        hasMention: session.guildHasUnreadMention(guild.id),
                        label: guild.name,
                        action: { session.selectGuild(guild.id) }
                    ) {
                        DiscordGuildIconView(
                            url: guild.iconURL,
                            name: guild.name,
                            size: 48,
                            cornerRadius: 15
                        )
                    }
                    .contextMenu {
                        Button {
                            detailsGuild = guild
                        } label: {
                            Label("Server Details", systemImage: "info.circle")
                        }

                        Button {
                            session.markGuildAsRead(guild.id)
                        } label: {
                            Label("Mark as Read", systemImage: "checkmark.circle")
                        }

                        Button {
                            session.setGuildMuted(
                                !session.isGuildMuted(guild.id),
                                for: guild.id
                            )
                        } label: {
                            Label(
                                session.isGuildMuted(guild.id)
                                    ? "Unmute Server"
                                    : "Mute Server",
                                systemImage: session.isGuildMuted(guild.id)
                                    ? "bell.fill"
                                    : "bell.slash.fill"
                            )
                        }

                        Button {
                            session.muteGuild(guild.id, for: 60 * 60)
                        } label: {
                            Label("Mute for 1 Hour", systemImage: "clock")
                        }

                        Button {
                            session.muteGuild(guild.id, for: 8 * 60 * 60)
                        } label: {
                            Label("Mute for 8 Hours", systemImage: "clock")
                        }

                        Button {
                            session.muteGuild(guild.id, for: 24 * 60 * 60)
                        } label: {
                            Label("Mute for 24 Hours", systemImage: "clock")
                        }

                        Button {
                            nicknameGuild = guild
                        } label: {
                            Label("Change Nickname", systemImage: "pencil")
                        }

                        Button {
                            shareServerInvite(guild)
                        } label: {
                            Label("Share Server", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            pinnedServers.toggle(guild.id)
                        } label: {
                            Label(
                                pinnedServers.isPinned(guild.id)
                                    ? "Unpin Server"
                                    : "Pin Server",
                                systemImage: pinnedServers.isPinned(guild.id)
                                    ? "pin.slash"
                                    : "pin"
                            )
                        }

                        if pinnedServers.isPinned(guild.id) {
                            Button {
                                movePinnedServer(guild.id, by: -1)
                            } label: {
                                Label("Move Up", systemImage: "arrow.up")
                            }
                            .disabled(!canMovePinnedServer(guild.id, by: -1))

                            Button {
                                movePinnedServer(guild.id, by: 1)
                            } label: {
                                Label("Move Down", systemImage: "arrow.down")
                            }
                            .disabled(!canMovePinnedServer(guild.id, by: 1))
                        }

                        Divider()

                        Button(role: .destructive) {
                            leavingGuild = guild
                        } label: {
                            Label(
                                "Leave Server",
                                systemImage: "rectangle.portrait.and.arrow.right"
                            )
                        }
                    }
                }

                Button {
                    editorTarget = DiscordFolderEditorTarget(folder: nil)
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)
                        .frame(width: 48, height: 48)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                        )
                        .frame(width: 72, height: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New Folder")

                Button(action: onAddServer) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)
                        .frame(width: 48, height: 48)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                        )
                        .frame(width: 72, height: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add a Server")
            }
            .padding(.top, 8)
            .padding(.bottom, 104)
        }
        .background(DiscordTheme.rail)
        .sheet(item: $openFolder) { folder in
            DiscordFolderServersSheet(session: session, folderID: folder.id)
        }
        .sheet(item: $editorTarget) { target in
            DiscordFolderEditorSheet(session: session, folder: target.folder)
        }
        .sheet(item: $nicknameGuild) { guild in
            DiscordChangeNicknameSheet(session: session, guild: guild)
        }
        .sheet(item: $detailsGuild) { guild in
            DiscordServerDetailsSheet(session: session, guild: guild)
        }
        .sheet(item: $shareTarget) { target in
            DiscordServerShareSheet(url: target.url)
        }
        .confirmationDialog(
            "Leave Server?",
            isPresented: Binding(
                get: { leavingGuild != nil },
                set: { if !$0 { leavingGuild = nil } }
            ),
            titleVisibility: .visible,
            presenting: leavingGuild
        ) { guild in
            Button("Leave Server", role: .destructive) {
                session.leaveGuild(guild.id)
            }

            Button("Cancel", role: .cancel) {}
        } message: { guild in
            Text("You’ll be removed from \(guild.name) and won’t see its channels unless you’re invited back.")
        }
    }

    private func isFolderSelected(_ folder: DiscordServerFolder) -> Bool {
        guard let selected = session.selectedGuildID else { return false }
        return folder.guildIDs.contains(selected)
    }

    private func movePinnedServer(_ id: String, by offset: Int) {
        pinnedServers.move(id, within: pinnedGuilds.map(\.id), by: offset)
    }

    private func canMovePinnedServer(_ id: String, by offset: Int) -> Bool {
        pinnedServers.canMove(id, within: pinnedGuilds.map(\.id), by: offset)
    }

    private func folderUnreadCount(_ folder: DiscordServerFolder) -> Int {
        folder.guildIDs.reduce(0) { total, guildID in
            total + session.guildUnreadCount(guildID)
        }
    }

    private func folderHasUnreadMention(_ folder: DiscordServerFolder) -> Bool {
        folder.guildIDs.contains { guildID in
            session.guildHasUnreadMention(guildID)
        }
    }

    private func shareServerInvite(_ guild: DiscordGuild) {
        Task { @MainActor in
            guard let url = await session.createShareInviteURL(
                forGuildID: guild.id
            ) else {
                return
            }
            shareTarget = DiscordServerShareTarget(url: url)
        }
    }
}

private struct DiscordServerShareTarget: Identifiable {
    let id = UUID()
    let url: URL
}

private struct DiscordServerShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: [url],
            applicationActivities: nil
        )
    }

    func updateUIViewController(
        _ controller: UIActivityViewController,
        context: Context
    ) {}
}

private struct DiscordRailButton<Content: View>: View {
    let selected: Bool
    let unreadCount: Int
    let isMuted: Bool
    let hasMention: Bool
    let label: String
    let action: () -> Void
    let content: Content

    init(
        selected: Bool,
        unreadCount: Int,
        isMuted: Bool = false,
        hasMention: Bool = false,
        label: String,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.selected = selected
        self.unreadCount = unreadCount
        self.isMuted = isMuted
        self.hasMention = hasMention
        self.label = label
        self.action = action
        self.content = content()
    }

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .leading) {
                content
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        if unreadCount > 0 {
                            Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 20, minHeight: 20)
                                .background(DiscordTheme.badge, in: Capsule())
                                .offset(x: 6, y: 6)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if hasMention {
                            DiscordMentionIndicator()
                                .overlay {
                                    Circle()
                                        .stroke(DiscordTheme.rail, lineWidth: 2)
                                }
                                .offset(x: 4, y: -4)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if isMuted {
                            Image(systemName: "bell.slash.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(DiscordTheme.text.opacity(0.9))
                                .frame(width: 18, height: 18)
                                .background(DiscordTheme.rail, in: Circle())
                                .overlay {
                                    Circle()
                                        .stroke(DiscordTheme.divider, lineWidth: 1)
                                }
                                .offset(x: -4, y: 4)
                                .accessibilityLabel("Muted")
                        }
                    }
                    .frame(width: 72, height: 52)

                if selected {
                    Capsule()
                        .fill(Color.white)
                        .frame(width: 4, height: 36)
                } else if unreadCount > 0 {
                    Capsule()
                        .fill(Color.white)
                        .frame(width: 4, height: 10)
                }
            }
            .frame(width: 72, height: 52)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hasMention ? "\(label), unread mention" : label)
    }
}

private struct DiscordFolderRailTile: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(DiscordTheme.surface)

            Image(systemName: "folder.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)
        }
        .frame(width: 48, height: 48)
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
    }
}

struct DiscordGuildIconView: View {
    let url: URL?
    let name: String
    let size: CGFloat
    let cornerRadius: CGFloat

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
        .background(DiscordTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var fallback: some View {
        Text(name.discordInitials)
            .font(.system(size: max(13, size * 0.32), weight: .bold))
            .foregroundStyle(DiscordTheme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DiscordTheme.surface)
    }
}

private struct DiscordConversationPanel: View {
    @ObservedObject var session: DiscordSession
    let openConversation: (DiscordConversation) -> Void
    @Binding var showAddFriend: Bool

    var body: some View {
        Group {
            if let guild = session.selectedGuild {
                DiscordGuildSidebarView(
                    session: session,
                    guild: guild,
                    openConversation: openConversation
                )
            } else {
                DiscordDirectMessagesSidebarView(
                    session: session,
                    openConversation: openConversation,
                    showAddFriend: $showAddFriend
                )
            }
        }
        .background(DiscordTheme.sidebar)
    }
}

private struct DiscordDirectMessagesSidebarView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var pinnedStore = DiscordPinnedConversationsStore.shared
    @ObservedObject private var draftStore = DiscordDraftStore.shared
    let openConversation: (DiscordConversation) -> Void
    @Binding var showAddFriend: Bool

    @State private var isSearching = false
    @State private var query = ""
    @State private var showFriends = false
    @State private var showNewMessage = false
    @State private var leavingGroup: DiscordConversation?
    @State private var renamingGroup: DiscordConversation?
    @State private var addingPeopleToGroup: DiscordConversation?
    @FocusState private var searchFocused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var incomingRequestBadgeText: String {
        let count = session.incomingFriendRequestIDs.count
        return count > 99 ? "99+" : "\(count)"
    }

    private var incomingRequestsAccessibilityLabel: String {
        let count = session.incomingFriendRequestIDs.count
        guard count > 0 else { return "Add Friends" }
        let noun = count == 1 ? "friend request" : "friend requests"
        return "Add Friends, \(count) incoming \(noun)"
    }

    private var displayedConversations: [DiscordConversation] {
        guard !trimmedQuery.isEmpty else { return session.dmConversations }

        return session.dmConversations.filter { conversation in
            if conversation.title.localizedCaseInsensitiveContains(trimmedQuery) {
                return true
            }

            if let preview = session.preview(for: conversation) {
                let text = preview.listPreview(
                    currentUserID: session.user?.id,
                    conversation: conversation
                )
                if text.localizedCaseInsensitiveContains(trimmedQuery) {
                    return true
                }
            }

            return conversation.detail.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var pinnedConversations: [DiscordConversation] {
        let pinned = displayedConversations.filter { pinnedStore.isPinned($0.id) }
        let order = Dictionary(
            uniqueKeysWithValues: pinnedStore.pinnedIDs.enumerated().map {
                index,
                element in
                (element, index)
            }
        )
        return pinned.sorted { lhs, rhs in
            (order[lhs.id] ?? Int.max) < (order[rhs.id] ?? Int.max)
        }
    }

    private func movePinnedConversation(_ id: String, by offset: Int) {
        pinnedStore.move(id, within: pinnedConversations.map(\.id), by: offset)
    }

    private func canMovePinnedConversation(_ id: String, by offset: Int) -> Bool {
        pinnedStore.canMove(id, within: pinnedConversations.map(\.id), by: offset)
    }

    private var unpinnedConversations: [DiscordConversation] {
        displayedConversations.filter { !pinnedStore.isPinned($0.id) }
    }

    private var pinnedSectionHeader: some View {
        HStack(spacing: 5) {
            Image(systemName: "pin.fill")
                .font(.system(size: 10, weight: .bold))

            Text("Pinned")
                .font(.system(size: 12, weight: .semibold))

            Spacer(minLength: 0)
        }
        .foregroundStyle(DiscordTheme.muted)
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .accessibilityLabel("Pinned")
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                LazyVStack(spacing: 2) {
                    if !pinnedConversations.isEmpty {
                        pinnedSectionHeader

                        ForEach(pinnedConversations) { conversation in
                            dmRow(conversation)
                        }
                    }

                    ForEach(unpinnedConversations) { conversation in
                        dmRow(conversation)
                    }

                    if displayedConversations.isEmpty {
                        Text(trimmedQuery.isEmpty ? "No direct messages yet." : "No results found.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.top, 24)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 2)
                .padding(.bottom, 96)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(isPresented: $showFriends) {
            DiscordFriendsSheet(session: session) { conversation in
                openConversation(conversation)
            }
        }
        .sheet(isPresented: $showNewMessage) {
            DiscordNewMessageSheet(session: session) { conversation in
                openConversation(conversation)
            }
        }
        .sheet(item: $renamingGroup) { conversation in
            DiscordRenameGroupSheet(session: session, conversation: conversation)
        }
        .sheet(item: $addingPeopleToGroup) { conversation in
            DiscordAddPeopleSheet(session: session, conversation: conversation)
        }
        .confirmationDialog(
            "Leave Group?",
            isPresented: Binding(
                get: { leavingGroup != nil },
                set: { if !$0 { leavingGroup = nil } }
            ),
            titleVisibility: .visible,
            presenting: leavingGroup
        ) { conversation in
            Button("Leave Group", role: .destructive) {
                session.leaveGroupDM(conversation)
            }

            Button("Cancel", role: .cancel) {}
        } message: { conversation in
            Text("You’ll be removed from \(conversation.title) and won’t see its messages anymore.")
        }
    }

    private func dmRow(_ conversation: DiscordConversation) -> some View {
        let isPinned = pinnedStore.isPinned(conversation.id)

        return NavigationLink(value: conversation) {
            DiscordDMRow(
                session: session,
                conversation: conversation,
                unread: session.effectiveUnreadCount(for: conversation.id),
                hasUnreadMention: session.hasUnreadMention(
                    for: conversation.id
                ),
                isMuted: session.isChannelMuted(conversation.id),
                hasDraft: draftStore.hasDraft(for: conversation.id)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                session.markConversationAsRead(conversation)
            } label: {
                Label("Mark as Read", systemImage: "checkmark.circle")
            }

            Button {
                session.markConversationUnread(conversation)
            } label: {
                Label("Mark as Unread", systemImage: "envelope.fill")
            }

            Button {
                pinnedStore.toggle(conversation.id)
            } label: {
                Label(
                    isPinned ? "Unpin" : "Pin to Top",
                    systemImage: isPinned ? "pin.slash" : "pin"
                )
            }

            if isPinned {
                Button {
                    movePinnedConversation(conversation.id, by: -1)
                } label: {
                    Label("Move Up", systemImage: "arrow.up")
                }
                .disabled(!canMovePinnedConversation(conversation.id, by: -1))

                Button {
                    movePinnedConversation(conversation.id, by: 1)
                } label: {
                    Label("Move Down", systemImage: "arrow.down")
                }
                .disabled(!canMovePinnedConversation(conversation.id, by: 1))
            }

            Button {
                session.setChannelMuted(
                    !session.isChannelMuted(conversation.id),
                    for: conversation.id
                )
            } label: {
                Label(
                    session.isChannelMuted(conversation.id)
                        ? "Unmute Channel"
                        : "Mute Channel",
                    systemImage: session.isChannelMuted(conversation.id)
                        ? "bell.fill"
                        : "bell.slash.fill"
                )
            }

            Button {
                session.muteChannel(conversation.id, for: 60 * 60)
            } label: {
                Label("Mute for 1 Hour", systemImage: "clock")
            }

            Button {
                session.muteChannel(conversation.id, for: 8 * 60 * 60)
            } label: {
                Label("Mute for 8 Hours", systemImage: "clock")
            }

            Button {
                session.muteChannel(conversation.id, for: 24 * 60 * 60)
            } label: {
                Label("Mute for 24 Hours", systemImage: "clock")
            }

            Button {
                UIPasteboard.general.string = conversation.channelLink
                session.showConfirmation("Channel link copied")
            } label: {
                Label("Copy Channel Link", systemImage: "link")
            }

            if conversation.kind == .groupDM {
                Divider()

                Button {
                    addingPeopleToGroup = conversation
                } label: {
                    Label("Add People", systemImage: "person.fill.badge.plus")
                }

                Button {
                    renamingGroup = conversation
                } label: {
                    Label("Rename Group", systemImage: "pencil")
                }

                Button(role: .destructive) {
                    leavingGroup = conversation
                } label: {
                    Label(
                        "Leave Group",
                        systemImage: "rectangle.portrait.and.arrow.right"
                    )
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Messages")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(DiscordTheme.text)

                Spacer(minLength: 0)

                Button {
                    showFriends = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 12, weight: .semibold))

                        Text("Friends")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(DiscordTheme.text)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Friends")
            }

            if isSearching {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)

                        TextField("Search", text: $query)
                            .textFieldStyle(.plain)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($searchFocused)
                            .foregroundStyle(DiscordTheme.text)
                            .tint(DiscordTheme.accent)

                        if !query.isEmpty {
                            Button {
                                query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(DiscordTheme.subtle)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 40)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )

                    Button("Cancel") {
                        query = ""
                        isSearching = false
                        searchFocused = false
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        isSearching = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 60_000_000)
                            searchFocused = true
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(DiscordTheme.text)
                            .frame(width: 40, height: 40)
                            .background(
                                DiscordTheme.surface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Search messages")

                    Button {
                        showAddFriend = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "person.fill.badge.plus")
                                .font(.system(size: 15, weight: .semibold))
                            Text("Add Friends")
                                .font(.system(size: 15, weight: .semibold))

                            if !session.incomingFriendRequestIDs.isEmpty {
                                Text(incomingRequestBadgeText)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .frame(minWidth: 18, minHeight: 18)
                                    .background(DiscordTheme.danger, in: Capsule())
                                    .accessibilityHidden(true)
                            }
                        }
                        .foregroundStyle(DiscordTheme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(incomingRequestsAccessibilityLabel)

                    Button {
                        showNewMessage = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(
                                DiscordTheme.accent,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New Message")
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }
}

private struct DiscordDMRow: View {
    @ObservedObject var session: DiscordSession
    let conversation: DiscordConversation
    let unread: Int
    let hasUnreadMention: Bool
    let isMuted: Bool
    let hasDraft: Bool

    private var previewText: String {
        if let preview = session.preview(for: conversation) {
            let text = preview.listPreview(
                currentUserID: session.user?.id,
                conversation: conversation
            )
            if !text.isEmpty {
                return text
            }
        }
        return conversation.detail
    }

    private var timestamp: String {
        guard let preview = session.preview(for: conversation) else { return "" }
        return DiscordTimestamp.relativeShort(preview.timestamp)
    }

    private var isTyping: Bool {
        !session.typingUsers(for: conversation.id).isEmpty
    }

    private var presence: DiscordUserPresence? {
        session.presence(for: conversation)
    }

    private var avatarStatus: DiscordPresenceStatus? {
        guard conversation.kind == .directMessage,
              conversation.recipientID != nil else {
            return nil
        }
        return presence?.status ?? .offline
    }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                if unread > 0 {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)
                }

                if unread > 0, hasUnreadMention {
                    DiscordMentionIndicator()
                }
            }
            .frame(minWidth: 8, alignment: .leading)

            DiscordAvatar(
                url: conversation.avatarURL,
                name: conversation.title,
                size: 40,
                status: avatarStatus
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(conversation.title)
                        .font(.system(size: 16, weight: unread > 0 ? .bold : .medium))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    if let tag = conversation.primaryTag {
                        DiscordTagBadge(tag: tag)
                    }

                    if hasDraft {
                        Image(systemName: "pencil")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)
                            .accessibilityLabel("Draft")
                    }

                    if isMuted {
                        Image(systemName: "bell.slash.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)
                            .accessibilityLabel("Muted")
                    }

                    Spacer(minLength: 4)

                    if !timestamp.isEmpty {
                        Text(timestamp)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(
                                unread > 0
                                    ? DiscordTheme.text.opacity(0.85)
                                    : DiscordTheme.subtle
                            )
                    }
                }

                if let statusText = presence?.statusText, !statusText.isEmpty {
                    Text(statusText)
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }

                if isTyping {
                    Text("typing…")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(
                            unread > 0
                                ? DiscordTheme.text.opacity(0.85)
                                : DiscordTheme.muted
                        )
                        .lineLimit(1)
                } else if !previewText.isEmpty {
                    Text(previewText)
                        .font(.system(size: 15))
                        .foregroundStyle(
                            unread > 0
                                ? DiscordTheme.text.opacity(0.85)
                                : DiscordTheme.muted
                        )
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct DiscordTagBadge: View {
    let tag: String

    var body: some View {
        Text(tag)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(DiscordTheme.muted)
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(
                DiscordTheme.selected,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .lineLimit(1)
    }
}

private struct DiscordGuildSidebarView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var pinnedStore = DiscordPinnedConversationsStore.shared
    @ObservedObject private var draftStore = DiscordDraftStore.shared
    @ObservedObject private var collapsedCategories = DiscordCollapsedCategoriesStore.shared
    let guild: DiscordGuild
    let openConversation: (DiscordConversation) -> Void

    @State private var isSearching = false
    @State private var query = ""
    @State private var showInviteSheet = false
    @State private var showEventsSheet = false
    @State private var showMessageSearch = false
    @State private var showCreateChannelSheet = false
    @State private var showCreateCategorySheet = false
    @State private var editingTopicConversation: DiscordConversation?
    @State private var slowModeConversation: DiscordConversation?
    @State private var boostInfo: DiscordGuildBoostInfo?
    @State private var bannerURL: URL?
    @FocusState private var searchFocused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var memberSummary: String? {
        if let count = guild.approximateMemberCount {
            let members = "\(count.formatted(.number.grouping(.automatic))) Members"
            return guild.isCommunity ? "\(members) • Community" : members
        }
        if guild.isCommunity {
            return "Community"
        }
        return nil
    }

    private var searchResults: [DiscordChannelEntry] {
        guard !trimmedQuery.isEmpty else { return [] }

        return session.guildSections
            .flatMap(\.channels)
            .filter { entry in
                entry.conversation.title.localizedCaseInsensitiveContains(trimmedQuery)
            }
    }

    private var pinnedEntries: [DiscordChannelEntry] {
        let pinned = session.guildSections
            .flatMap(\.channels)
            .filter { entry in
                entry.isText && pinnedStore.isPinned(entry.conversation.id)
            }
        let order = Dictionary(
            uniqueKeysWithValues: pinnedStore.pinnedIDs.enumerated().map {
                index,
                element in
                (element, index)
            }
        )
        return pinned.sorted { lhs, rhs in
            (order[lhs.id] ?? Int.max) < (order[rhs.id] ?? Int.max)
        }
    }

    private func movePinnedChannel(_ id: String, by offset: Int) {
        pinnedStore.move(id, within: pinnedEntries.map(\.id), by: offset)
    }

    private func canMovePinnedChannel(_ id: String, by offset: Int) -> Bool {
        pinnedStore.canMove(id, within: pinnedEntries.map(\.id), by: offset)
    }

    private var pinnedSectionHeader: some View {
        HStack(spacing: 5) {
            Image(systemName: "pin.fill")
                .font(.system(size: 10, weight: .bold))

            Text("Pinned")
                .font(.system(size: 15, weight: .medium))

            Spacer(minLength: 0)
        }
        .foregroundStyle(DiscordTheme.muted)
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .accessibilityLabel("Pinned")
    }

    var body: some View {
        VStack(spacing: 0) {
            banner

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(guild.name)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    if guild.isVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DiscordTheme.text)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(DiscordTheme.subtle)

                    Spacer(minLength: 0)
                }

                if let memberSummary {
                    Text(memberSummary)
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }

                if let boostInfo, boostInfo.count > 0 {
                    boostBlock(boostInfo)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)

            controls
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if session.isLoadingChannels && session.guildSections.isEmpty {
                        ProgressView()
                            .tint(DiscordTheme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 32)
                    } else if let error = session.channelError {
                        channelErrorView(error)
                    } else if isSearching {
                        if searchResults.isEmpty {
                            emptyLabel(trimmedQuery.isEmpty ? "Search channels" : "No channels found.")
                        } else {
                            ForEach(searchResults) { entry in
                                channelRow(entry, showsThreads: false)
                            }
                        }
                    } else if session.guildSections.isEmpty {
                        emptyLabel("No text channels here.")
                    } else {
                        if !pinnedEntries.isEmpty {
                            pinnedSectionHeader

                            ForEach(pinnedEntries) { entry in
                                channelRow(entry)
                            }
                        }

                        ForEach(session.guildSections) { section in
                            sectionView(section)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 2)
                .padding(.bottom, 96)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(isPresented: $showInviteSheet) {
            DiscordInviteSheet(session: session, guild: guild)
        }
        .sheet(isPresented: $showEventsSheet) {
            DiscordEventsSheet(session: session, guild: guild)
        }
        .sheet(isPresented: $showMessageSearch) {
            DiscordServerSearchView(
                session: session,
                guild: guild,
                onOpenConversation: openConversation
            )
        }
        .sheet(isPresented: $showCreateChannelSheet) {
            DiscordCreateChannelSheet(session: session, guild: guild) { conversation in
                openConversation(conversation)
            }
        }
        .sheet(isPresented: $showCreateCategorySheet) {
            DiscordCreateCategorySheet(session: session, guild: guild)
        }
        .sheet(item: $editingTopicConversation) { conversation in
            DiscordEditTopicSheet(session: session, conversation: conversation)
        }
        .sheet(item: $slowModeConversation) { conversation in
            DiscordSlowModeSheet(session: session, conversation: conversation)
        }
        .task(id: guild.id) {
            await loadBanner()
            await loadBoostInfo()
        }
        .onChange(of: guild.id) { _, _ in
            boostInfo = nil
            bannerURL = nil
        }
    }

    private func boostBlock(_ info: DiscordGuildBoostInfo) -> some View {
        let tier = min(max(info.tier, 0), 3)
        let required = nextBoostRequirement(for: tier)
        let previous = previousBoostRequirement(for: tier)
        let remaining = required.map { max(0, $0 - info.count) }
        let progress: Double = {
            guard let required else { return 1 }
            let span = Double(required - previous)
            guard span > 0 else { return 0 }
            return min(max(Double(info.count - previous) / span, 0), 1)
        }()

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DiscordTheme.accent)

                Text("Level \(tier)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)

                Text("· \(info.count) \(info.count == 1 ? "Boost" : "Boosts")")
                    .font(.system(size: 12))
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let required, let remaining {
                    Text(remaining > 0 ? "\(remaining) to Level \(tier + 1)" : "Level \(tier + 1)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                } else {
                    Text("Max level")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(DiscordTheme.selected)

                    Capsule()
                        .fill(DiscordTheme.accent)
                        .frame(width: max(4, geometry.size.width * progress))
                }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Server boost level \(tier), \(info.count) boosts" +
                (remaining.map { $0 > 0 ? ", \($0) to level \(tier + 1)" : "" } ?? ", max level")
        )
    }

    private func nextBoostRequirement(for tier: Int) -> Int? {
        switch tier {
        case 0:
            return 2
        case 1:
            return 7
        case 2:
            return 14
        default:
            return nil
        }
    }

    private func previousBoostRequirement(for tier: Int) -> Int {
        switch tier {
        case 1:
            return 2
        case 2:
            return 7
        case 3:
            return 14
        default:
            return 0
        }
    }

    @MainActor
    private func loadBanner() async {
        bannerURL = guild.bannerURL

        do {
            let loaded = try await session.guildBannerURL(guildID: guild.id)
            guard !Task.isCancelled else { return }
            bannerURL = loaded
        } catch {
            // Keep the header we already have when Discord doesn't return a banner.
        }
    }

    @MainActor
    private func loadBoostInfo() async {
        boostInfo = nil

        do {
            let info = try await session.guildBoostInfo(guildID: guild.id)
            guard !Task.isCancelled else { return }
            boostInfo = info
        } catch {
            boostInfo = nil
        }
    }

    private var banner: some View {
        ZStack {
            if let url = bannerURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        fallbackBanner
                    }
                }
            } else {
                fallbackBanner
            }

            DiscordGuildIconView(
                url: guild.iconURL,
                name: guild.name,
                size: 64,
                cornerRadius: 22
            )
            .shadow(color: Color.black.opacity(0.35), radius: 8, y: 4)
        }
        .frame(height: 104)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    private var fallbackBanner: some View {
        LinearGradient(
            colors: bannerColors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var bannerColors: [Color] {
        let palettes: [[UInt32]] = [
            [0x5865F2, 0x3B45B5],
            [0x2D8C6F, 0x1B4F41],
            [0x9A55D6, 0x4E2C74],
            [0xD0663F, 0x6E3220],
            [0x3E8BC4, 0x1F4562],
            [0xC64C7A, 0x5C2338]
        ]

        let hash = guild.id.unicodeScalars.reduce(0) { partial, scalar in
            (partial &* 31) &+ Int(scalar.value)
        }
        let palette = palettes[abs(hash) % palettes.count]

        return [Color(hex: palette[0]), Color(hex: palette[1])]
    }

    @ViewBuilder
    private var controls: some View {
        if isSearching {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)

                    TextField("Search", text: $query)
                        .textFieldStyle(.plain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($searchFocused)
                        .foregroundStyle(DiscordTheme.text)
                        .tint(DiscordTheme.accent)

                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )

                Button("Cancel") {
                    query = ""
                    isSearching = false
                    searchFocused = false
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DiscordTheme.text)
            }
        } else {
            HStack(spacing: 8) {
                Button {
                    isSearching = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 60_000_000)
                        searchFocused = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Search")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(DiscordTheme.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    showMessageSearch = true
                } label: {
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .frame(width: 40, height: 40)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search messages")

                Button {
                    showInviteSheet = true
                } label: {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .frame(width: 40, height: 40)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Invite People")

                Button {
                    showEventsSheet = true
                } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .frame(width: 40, height: 40)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Events")

                Menu {
                    Button {
                        showCreateChannelSheet = true
                    } label: {
                        Label("Create Channel", systemImage: "number")
                    }

                    Button {
                        showCreateCategorySheet = true
                    } label: {
                        Label("Create Category", systemImage: "folder.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .frame(width: 40, height: 40)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
                .accessibilityLabel("Create Channel or Category")
            }
        }
    }

    private func emptyLabel(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(DiscordTheme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.top, 24)
    }

    private func channelErrorView(_ error: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(DiscordTheme.danger)

            Text(error)
                .font(.footnote)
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
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 28)
    }

    @ViewBuilder
    private func sectionView(_ section: DiscordChannelSection) -> some View {
        let entries = section.channels.filter { entry in
            !(entry.isText && pinnedStore.isPinned(entry.conversation.id))
        }
        let isCollapsed = collapsedCategories.isCollapsed(section.id, in: guild.id)
        let showsEmptyCategory = entries.isEmpty && section.channels.isEmpty && section.title != nil

        if !entries.isEmpty || showsEmptyCategory {
            if let title = section.title {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        collapsedCategories.toggle(section.id, in: guild.id)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(DiscordTheme.muted)

                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(DiscordTheme.muted)
                            .rotationEffect(.degrees(isCollapsed ? -90 : 0))

                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title), \(isCollapsed ? "collapsed" : "expanded")")
            }

            if !isCollapsed {
                ForEach(entries) { entry in
                    channelRow(entry)
                }
            }
        }
    }

    @ViewBuilder
    private func channelRow(
        _ entry: DiscordChannelEntry,
        showsThreads: Bool = true
    ) -> some View {
        if entry.isText {
            VStack(alignment: .leading, spacing: 0) {
                NavigationLink(value: entry.conversation) {
                    DiscordChannelRowContent(
                        entry: entry,
                        unread: session.effectiveUnreadCount(for: entry.conversation.id),
                        hasUnreadMention: session.hasUnreadMention(
                            for: entry.conversation.id
                        ),
                        isMuted: session.isChannelMuted(entry.conversation.id),
                        isTyping: !session.typingUsers(
                            for: entry.conversation.id
                        ).isEmpty,
                        hasDraft: draftStore.hasDraft(for: entry.conversation.id)
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        session.markConversationAsRead(entry.conversation)
                    } label: {
                        Label("Mark as Read", systemImage: "checkmark.circle")
                    }

                    Button {
                        session.markConversationUnread(entry.conversation)
                    } label: {
                        Label("Mark as Unread", systemImage: "envelope.fill")
                    }

                    Button {
                        pinnedStore.toggle(entry.conversation.id)
                    } label: {
                        Label(
                            pinnedStore.isPinned(entry.conversation.id)
                                ? "Unpin"
                                : "Pin to Top",
                            systemImage: pinnedStore.isPinned(entry.conversation.id)
                                ? "pin.slash"
                                : "pin"
                        )
                    }

                    if pinnedStore.isPinned(entry.conversation.id) {
                        Button {
                            movePinnedChannel(entry.conversation.id, by: -1)
                        } label: {
                            Label("Move Up", systemImage: "arrow.up")
                        }
                        .disabled(!canMovePinnedChannel(entry.conversation.id, by: -1))

                        Button {
                            movePinnedChannel(entry.conversation.id, by: 1)
                        } label: {
                            Label("Move Down", systemImage: "arrow.down")
                        }
                        .disabled(!canMovePinnedChannel(entry.conversation.id, by: 1))
                    }

                    Button {
                        session.setChannelMuted(
                            !session.isChannelMuted(entry.conversation.id),
                            for: entry.conversation.id
                        )
                    } label: {
                        Label(
                            session.isChannelMuted(entry.conversation.id)
                                ? "Unmute Channel"
                                : "Mute Channel",
                            systemImage: session.isChannelMuted(entry.conversation.id)
                                ? "bell.fill"
                                : "bell.slash.fill"
                        )
                    }

                    Button {
                        session.muteChannel(entry.conversation.id, for: 60 * 60)
                    } label: {
                        Label("Mute for 1 Hour", systemImage: "clock")
                    }

                    Button {
                        session.muteChannel(entry.conversation.id, for: 8 * 60 * 60)
                    } label: {
                        Label("Mute for 8 Hours", systemImage: "clock")
                    }

                    Button {
                        session.muteChannel(entry.conversation.id, for: 24 * 60 * 60)
                    } label: {
                        Label("Mute for 24 Hours", systemImage: "clock")
                    }

                    Button {
                        UIPasteboard.general.string = entry.conversation.channelLink
                        session.showConfirmation("Channel link copied")
                    } label: {
                        Label("Copy Channel Link", systemImage: "link")
                    }

                    Button {
                        editingTopicConversation = entry.conversation
                    } label: {
                        Label("Edit Topic", systemImage: "pencil")
                    }

                    Button {
                        slowModeConversation = entry.conversation
                    } label: {
                        Label("Slow Mode", systemImage: "hourglass")
                    }

                    Button {
                        session.createAndCopyInviteLink(for: entry.conversation)
                    } label: {
                        Label("Create Invite Link", systemImage: "envelope.badge")
                    }
                }

                if showsThreads {
                    let threads = session.activeThreadsByParent[
                        entry.conversation.id
                    ] ?? []

                    ForEach(threads) { thread in
                        threadRow(thread)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                DiscordChannelRowContent(
                    entry: entry,
                    unread: 0,
                    hasUnreadMention: false,
                    isMuted: session.isChannelMuted(entry.conversation.id),
                    isTyping: false,
                    hasDraft: false
                )

                let members = entry.isVoice
                    ? session.voiceMembers(for: entry.conversation.id)
                    : []

                if !members.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(members) { member in
                            HStack(spacing: 8) {
                                DiscordAvatar(
                                    url: member.avatarURL,
                                    name: member.displayName,
                                    size: 22
                                )

                                Text(member.displayName)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(DiscordTheme.muted)
                                    .lineLimit(1)

                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 38)
                            .padding(.trailing, 10)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(member.displayName), in voice")
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
        }
    }

    private func threadRow(_ thread: DiscordChannel) -> some View {
        let conversation = DiscordConversation(
            thread: thread,
            fallbackGuildID: guild.id
        )
        let trimmedName = thread.name?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = trimmedName.isEmpty ? "Thread" : trimmedName
        let replyCount = thread.messageCount ?? 0
        let replyLabel = replyCount == 1 ? "1 reply" : "\(replyCount) replies"

        return NavigationLink(value: conversation) {
            HStack(spacing: 6) {
                Image(systemName: DiscordConversation.threadSymbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)
                    .frame(width: 18)

                Text(name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DiscordTheme.text.opacity(0.88))
                    .lineLimit(1)

                Spacer(minLength: 0)

                Text("\(replyCount)")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(DiscordTheme.subtle)
                    .lineLimit(1)
            }
            .padding(.leading, 22)
            .padding(.trailing, 10)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(replyLabel)")
    }
}

private struct DiscordChannelRowContent: View {
    let entry: DiscordChannelEntry
    let unread: Int
    let hasUnreadMention: Bool
    let isMuted: Bool
    let isTyping: Bool
    let hasDraft: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: entry.iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(
                    entry.isVoice
                        ? DiscordTheme.subtle
                        : (unread > 0 ? DiscordTheme.text : DiscordTheme.subtle)
                )
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 1) {
                Text(entry.conversation.title)
                    .font(.system(size: 16, weight: unread > 0 ? .semibold : .medium))
                    .foregroundStyle(
                        entry.isVoice
                            ? DiscordTheme.subtle
                            : (unread > 0 ? DiscordTheme.text : DiscordTheme.text.opacity(0.88))
                    )
                    .lineLimit(1)

                if isTyping, entry.isText {
                    Text("typing…")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if hasDraft, entry.isText {
                Image(systemName: "pencil")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)
                    .accessibilityLabel("Draft")
            }

            if isMuted {
                Image(systemName: "bell.slash.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)
                    .accessibilityLabel("Muted")
            }

            if unread > 0 && entry.isText {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 8, height: 8)

                    if hasUnreadMention {
                        DiscordMentionIndicator()
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct DiscordYouBar: View {
    @ObservedObject var session: DiscordSession
    let user: DiscordUser
    let onAccount: () -> Void
    let onNotifications: () -> Void
    let onQuickSwitch: () -> Void
    let onSaved: () -> Void

    private var totalUnread: Int {
        session.unreadSnapshot.counts.values.reduce(0, +)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onAccount) {
                HStack(spacing: 10) {
                    DiscordAvatar(
                        url: user.avatarURL,
                        name: user.displayName,
                        size: 40
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(user.displayName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)
                                .lineLimit(1)

                            if let tag = user.primaryGuild?.displayTag {
                                DiscordTagBadge(tag: tag)
                            }

                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(DiscordTheme.muted)
                        }

                        HStack(spacing: 5) {
                            Circle()
                                .fill(session.effectivePresenceStatus.color)
                                .frame(width: 7, height: 7)

                            if let activity = session.presenceActivity,
                               let details = activity.details,
                               !details.isEmpty {
                                Image(systemName: "music.note")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.accent)

                                Text(details)
                                    .font(.system(size: 13))
                                    .foregroundStyle(DiscordTheme.accent)
                                    .lineLimit(1)
                            } else {
                                Text(session.effectivePresenceStatus.label)
                                    .font(.system(size: 13))
                                    .foregroundStyle(DiscordTheme.muted)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Account")

            Button(action: onQuickSwitch) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .frame(width: 40, height: 40)
                    .background(
                        DiscordTheme.selected.opacity(0.7),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quick switcher")

            Button(action: onSaved) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .frame(width: 40, height: 40)
                    .background(
                        DiscordTheme.selected.opacity(0.7),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Saved messages")

            Button(action: onNotifications) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)

                    if totalUnread > 0 {
                        Circle()
                            .fill(DiscordTheme.badge)
                            .frame(width: 9, height: 9)
                            .offset(x: 3, y: -2)
                    }
                }
                .frame(width: 40, height: 40)
                .background(
                    DiscordTheme.selected.opacity(0.7),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Notifications")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            DiscordTheme.elevated,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 14, y: 6)
    }
}

struct DiscordAvatar: View {
    let url: URL?
    let name: String
    let size: CGFloat
    var status: DiscordPresenceStatus? = nil

    private var statusDotSize: CGFloat {
        min(max(10, size * 0.3), 26)
    }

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
        .overlay(alignment: .bottomTrailing) {
            if let status {
                ZStack {
                    Circle()
                        .fill(DiscordTheme.sidebar)

                    Circle()
                        .fill(status.color)
                        .padding(max(1.5, statusDotSize * 0.14))
                }
                .frame(width: statusDotSize, height: statusDotSize)
                .accessibilityLabel(status.label)
            }
        }
    }

    private var fallback: some View {
        Text(name.discordInitials)
            .font(.system(size: max(11, size * 0.36), weight: .semibold))
            .foregroundStyle(DiscordTheme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DiscordTheme.accent.opacity(0.35))
    }
}

private struct DiscordJoinServerSheet: View {
    @ObservedObject var session: DiscordSession
    let onCreateServer: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var isJoining = false
    @State private var errorMessage: String?
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Enter an invite link or code to join a server.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("discord.gg/invite", text: $input)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .focused($fieldFocused)
                    .foregroundStyle(DiscordTheme.text)
                    .tint(DiscordTheme.accent)
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(DiscordTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: join) {
                    HStack(spacing: 8) {
                        if isJoining {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(isJoining ? "Joining…" : "Join Server")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        DiscordTheme.accent,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isJoining || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)

                Button(action: onCreateServer) {
                    Text("Create a Server")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(DiscordTheme.divider, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .disabled(isJoining)

                Spacer()
            }
            .padding(20)
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Add a Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            fieldFocused = true
        }
    }

    private func join() {
        guard !isJoining else { return }

        isJoining = true
        errorMessage = nil

        Task { @MainActor in
            do {
                _ = try await session.joinInvite(input)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isJoining = false
        }
    }
}

private struct DiscordCreateServerSheet: View {
    @ObservedObject var session: DiscordSession
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isCreating = false
    @State private var errorMessage: String?
    @FocusState private var fieldFocused: Bool

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Give your new server a name. You can invite people once it’s ready.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("Server Name", text: $name)
                    .focused($fieldFocused)
                    .foregroundStyle(DiscordTheme.text)
                    .tint(DiscordTheme.accent)
                    .disabled(isCreating)
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .submitLabel(.done)
                    .onSubmit(create)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(DiscordTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: create) {
                    HStack(spacing: 8) {
                        if isCreating {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(isCreating ? "Creating…" : "Create Server")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        DiscordTheme.accent,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isCreating || trimmedName.isEmpty)
                .opacity(trimmedName.isEmpty ? 0.5 : 1)

                Spacer()
            }
            .padding(20)
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Create a Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            fieldFocused = true
        }
    }

    private func create() {
        guard !isCreating else { return }
        let trimmed = trimmedName
        guard !trimmed.isEmpty else { return }

        isCreating = true
        errorMessage = nil

        Task { @MainActor in
            do {
                try await session.createServer(named: trimmed)
                dismiss()
            } catch {
                errorMessage = "Couldn’t create that server."
            }
            isCreating = false
        }
    }
}

private struct DiscordAddFriendSheet: View {
    @ObservedObject var session: DiscordSession
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var isSending = false
    @State private var resultMessage: String?
    @State private var isError = false
    @State private var incomingRequests: [DiscordUser] = []
    @State private var outgoingRequests: [DiscordUser] = []
    @State private var isLoadingRequests = true
    @State private var requestError: String?
    @State private var busyRequestUserID: String?
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("You can add friends with their Discord username.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    TextField("Username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($fieldFocused)
                        .foregroundStyle(DiscordTheme.text)
                        .tint(DiscordTheme.accent)
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )

                    Button(action: send) {
                        Group {
                            if isSending {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text("Send")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                        }
                        .foregroundStyle(.white)
                        .frame(width: 70, height: 46)
                        .background(
                            DiscordTheme.accent,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(
                        isSending ||
                        username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    .opacity(
                        username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? 0.5
                            : 1
                    )
                }

                if let resultMessage {
                    Text(resultMessage)
                        .font(.footnote)
                        .foregroundStyle(isError ? DiscordTheme.danger : DiscordTheme.green)
                        .fixedSize(horizontal: false, vertical: true)
                }

                friendRequestsSection
            }
            .padding(20)
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Add Friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            fieldFocused = true
        }
        .task {
            await loadRequests()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .discordFriendRequestAnswered)
        ) { notification in
            guard let userID = notification.userInfo?["userID"] as? String else {
                return
            }
            incomingRequests.removeAll { $0.id == userID }
        }
    }

    @ViewBuilder
    private var friendRequestsSection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if isLoadingRequests {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(DiscordTheme.accent)

                        Text("Loading friend requests…")
                            .font(.system(size: 13))
                            .foregroundStyle(DiscordTheme.muted)

                        Spacer(minLength: 0)
                    }
                    .padding(.top, 4)
                } else {
                    if let requestError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.danger)

                            Text(requestError)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(DiscordTheme.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityLabel(requestError)
                    }

                    if incomingRequests.isEmpty && outgoingRequests.isEmpty {
                        if requestError == nil {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("No friend requests")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(DiscordTheme.muted)

                                Text("Incoming and outgoing requests will show up here.")
                                    .font(.system(size: 13))
                                    .foregroundStyle(DiscordTheme.subtle)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.top, 4)
                        }
                    } else {
                        if !incomingRequests.isEmpty {
                            requestSectionHeader("Incoming")
                            VStack(spacing: 8) {
                                ForEach(incomingRequests) { user in
                                    incomingRequestRow(user)
                                }
                            }
                        }

                        if !outgoingRequests.isEmpty {
                            requestSectionHeader("Outgoing")
                            VStack(spacing: 8) {
                                ForEach(outgoingRequests) { user in
                                    outgoingRequestRow(user)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func requestSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DiscordTheme.subtle)
            .padding(.top, 4)
    }

    private func requestRow<Actions: View>(
        _ user: DiscordUser,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(spacing: 10) {
            DiscordAvatar(
                url: user.avatarURL,
                name: user.displayName,
                size: 36
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(user.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)

                Text("@\(user.username)")
                    .font(.system(size: 12))
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            actions()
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

    private func incomingRequestRow(_ user: DiscordUser) -> some View {
        requestRow(user) {
            HStack(spacing: 6) {
                Button("Accept") {
                    acceptRequest(user)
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
                .disabled(busyRequestUserID != nil)
                .accessibilityLabel("Accept request from \(user.displayName)")

                Button("Decline") {
                    declineRequest(user)
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(
                    DiscordTheme.selected,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .buttonStyle(.plain)
                .disabled(busyRequestUserID != nil)
                .accessibilityLabel("Decline request from \(user.displayName)")
            }
        }
    }

    private func outgoingRequestRow(_ user: DiscordUser) -> some View {
        requestRow(user) {
            Button("Ignore") {
                ignoreRequest(user)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DiscordTheme.muted)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(
                DiscordTheme.selected,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .buttonStyle(.plain)
            .disabled(busyRequestUserID != nil)
            .accessibilityLabel("Ignore request from \(user.displayName)")
        }
    }

    @MainActor
    private func loadRequests() async {
        guard isLoadingRequests else { return }

        requestError = nil
        do {
            let requests = try await session.loadFriendRequests()
            incomingRequests = requests.incoming
            outgoingRequests = requests.outgoing
        } catch {
            requestError = "Couldn’t load friend requests."
        }
        isLoadingRequests = false
    }

    private func acceptRequest(_ user: DiscordUser) {
        guard busyRequestUserID == nil else { return }

        let removedIndex = incomingRequests.firstIndex(where: { $0.id == user.id })
        incomingRequests.removeAll { $0.id == user.id }
        busyRequestUserID = user.id
        requestError = nil

        Task { @MainActor in
            let succeeded = await session.acceptFriendRequest(from: user.id)
            busyRequestUserID = nil
            if !succeeded {
                if let removedIndex {
                    incomingRequests.insert(
                        user,
                        at: min(removedIndex, incomingRequests.count)
                    )
                }
                requestError = "Couldn’t accept that request."
            }
        }
    }

    private func declineRequest(_ user: DiscordUser) {
        guard busyRequestUserID == nil else { return }

        let removedIndex = incomingRequests.firstIndex(where: { $0.id == user.id })
        incomingRequests.removeAll { $0.id == user.id }
        busyRequestUserID = user.id
        requestError = nil

        Task { @MainActor in
            let succeeded = await session.removeFriendRequest(with: user.id)
            busyRequestUserID = nil
            if !succeeded {
                if let removedIndex {
                    incomingRequests.insert(
                        user,
                        at: min(removedIndex, incomingRequests.count)
                    )
                }
                requestError = "Couldn’t decline that request."
            }
        }
    }

    private func ignoreRequest(_ user: DiscordUser) {
        guard busyRequestUserID == nil else { return }

        let removedIndex = outgoingRequests.firstIndex(where: { $0.id == user.id })
        outgoingRequests.removeAll { $0.id == user.id }
        busyRequestUserID = user.id
        requestError = nil

        Task { @MainActor in
            let succeeded = await session.removeFriendRequest(with: user.id)
            busyRequestUserID = nil
            if !succeeded {
                if let removedIndex {
                    outgoingRequests.insert(
                        user,
                        at: min(removedIndex, outgoingRequests.count)
                    )
                }
                requestError = "Couldn’t ignore that request."
            }
        }
    }

    private func send() {
        guard !isSending else { return }

        isSending = true
        resultMessage = nil

        Task { @MainActor in
            do {
                try await session.sendFriendRequest(username)
                isError = false
                resultMessage = "Friend request sent."
                username = ""
            } catch {
                isError = true
                resultMessage = error.localizedDescription
            }
            isSending = false
        }
    }
}

private struct DiscordNewMessageSheet: View {
    @ObservedObject var session: DiscordSession
    let onOpen: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var friends: [DiscordUser] = []
    @State private var selectedFriends: [DiscordUser] = []
    @State private var query = ""
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var actionError: String?
    @State private var openingID: String?
    @State private var isStartingSelected = false

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var displayedFriends: [DiscordUser] {
        guard !trimmedQuery.isEmpty else { return friends }

        return friends.filter { friend in
            friend.displayName.localizedCaseInsensitiveContains(trimmedQuery) ||
            friend.username.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)

                    TextField("Search friends", text: $query)
                        .textFieldStyle(.plain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(DiscordTheme.text)
                        .tint(DiscordTheme.accent)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)

                if !selectedFriends.isEmpty {
                    selectedFriendsBar
                }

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
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .accessibilityLabel(actionError)
                }

                if isLoading {
                    ProgressView()
                        .tint(DiscordTheme.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title2)
                            .foregroundStyle(DiscordTheme.danger)

                        Text(errorMessage)
                            .font(.footnote)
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
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if displayedFriends.isEmpty {
                    Text(friends.isEmpty ? "No friends found yet." : "No friends match that search.")
                        .font(.subheadline)
                        .foregroundStyle(DiscordTheme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(displayedFriends) { friend in
                                friendRow(friend)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 24)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !selectedFriends.isEmpty {
                    startSelectedBar
                }
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("New Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .task {
                await load()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }

    private var selectedFriendsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(selectedFriends) { friend in
                    Button {
                        removeSelection(friend)
                    } label: {
                        HStack(spacing: 6) {
                            DiscordAvatar(
                                url: friend.avatarURL,
                                name: friend.displayName,
                                size: 24
                            )

                            Text(friend.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)
                                .lineLimit(1)

                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 8)
                        .frame(height: 34)
                        .background(
                            DiscordTheme.surface,
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .stroke(DiscordTheme.divider, lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(openingID != nil || isStartingSelected)
                    .accessibilityLabel("Remove \(friend.displayName)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private var startSelectedBar: some View {
        let count = selectedFriends.count
        let title = count == 1 ? "Start DM" : "Start Group DM"

        return VStack(spacing: 0) {
            Divider()
                .overlay(DiscordTheme.divider)

            Button {
                startSelected()
            } label: {
                HStack(spacing: 8) {
                    if isStartingSelected {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: count == 1 ? "bubble.left.fill" : "person.2.fill")
                            .font(.system(size: 14, weight: .semibold))
                    }

                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(
                    DiscordTheme.accent,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(isStartingSelected || openingID != nil)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(DiscordTheme.sidebar)
    }

    private func friendRow(_ friend: DiscordUser) -> some View {
        let isSelected = selectedFriends.contains(where: { $0.id == friend.id })

        return HStack(spacing: 4) {
            Button {
                if selectedFriends.isEmpty {
                    open(friend)
                } else {
                    toggleSelection(friend)
                }
            } label: {
                HStack(spacing: 10) {
                    DiscordAvatar(
                        url: friend.avatarURL,
                        name: friend.displayName,
                        size: 40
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
            .disabled(openingID != nil || isStartingSelected)

            Button {
                toggleSelection(friend)
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(
                        isSelected ? DiscordTheme.accent : DiscordTheme.subtle
                    )
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(openingID != nil || isStartingSelected)
            .accessibilityLabel(
                isSelected
                    ? "Remove \(friend.displayName) from selection"
                    : "Select \(friend.displayName)"
            )
        }
    }

    private func toggleSelection(_ friend: DiscordUser) {
        if let index = selectedFriends.firstIndex(where: { $0.id == friend.id }) {
            selectedFriends.remove(at: index)
        } else {
            selectedFriends.append(friend)
        }
    }

    private func removeSelection(_ friend: DiscordUser) {
        selectedFriends.removeAll { $0.id == friend.id }
    }

    private func startSelected() {
        guard !isStartingSelected, openingID == nil, !selectedFriends.isEmpty else {
            return
        }

        actionError = nil
        let targets = selectedFriends

        if targets.count == 1 {
            open(targets[0])
            return
        }

        isStartingSelected = true
        Task { @MainActor in
            do {
                let conversation = try await session.startGroupDM(with: targets)
                isStartingSelected = false
                onOpen(conversation)
                dismiss()
            } catch {
                isStartingSelected = false
                actionError = "Couldn’t create that group."
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil

        do {
            let loaded = try await session.loadFriends()
            friends = loaded
            let validIDs = Set(loaded.map(\.id))
            selectedFriends.removeAll { !validIDs.contains($0.id) }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    private func open(_ friend: DiscordUser) {
        guard openingID == nil else { return }

        openingID = friend.id

        Task { @MainActor in
            do {
                let conversation = try await session.startDirectMessage(with: friend)
                onOpen(conversation)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            openingID = nil
        }
    }
}

private struct DiscordAccountSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var spotify = SpotifyAuthManager.shared
    @ObservedObject private var appPresence = DiscordAppPresence.shared
    @ObservedObject private var theme = DiscordThemeManager.shared
    @ObservedObject private var savedAccounts = DiscordSavedAccountsStore.shared
    let user: DiscordUser
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLogout = false
    @State private var showThemePicker = false
    @State private var showPlatformPicker = false
    @State private var showCustomStatusSheet = false
    @State private var showBlockedUsersSheet = false
    @State private var showOwnProfile = false
    @State private var showNotificationPauseOptions = false
    @State private var switchingAccountID: String?
    @State private var accountSwitchError: String?
    @AppStorage("UnoRobloxUsername") private var robloxUsername = ""
    @AppStorage("UnoPCBridgeCode") private var pcCode = ""
    @State private var pcCodeCopied = false
    @AppStorage(DiscordConfig.appLockEnabledKey) private var faceIDLockEnabled = false
    @AppStorage(DiscordConfig.appAutoLockMinutesKey) private var autoLockMinutes = 0
    @AppStorage(DiscordConfig.friendRequestNotificationsEnabledKey)
    private var friendRequestNotificationsEnabled = true
    @AppStorage(DiscordConfig.notificationsPausedUntilKey)
    private var notificationsPausedUntil = 0.0

    private var notificationsPausedUntilDate: Date? {
        guard notificationsPausedUntil > 0 else { return nil }
        let date = Date(timeIntervalSince1970: notificationsPausedUntil)
        return date > Date() ? date : nil
    }

    private var notificationsPausedSubtitle: String {
        if let until = notificationsPausedUntilDate {
            return "Paused until \(until.formatted(date: .omitted, time: .shortened))."
        }
        return "Silence message and friend request notifications for a while."
    }

    private var selectedAutoLock: DiscordAutoLockDelay {
        DiscordAutoLockDelay(rawValue: autoLockMinutes) ?? .immediately
    }

    private var appPresenceHint: String {
        if !appPresence.autoDetect {
            return "Turn on Automatic to show whatever game or app you open on Discord."
        }
        if let app = appPresence.app, let activity = appPresence.activity {
            return "Showing \(activity.title) on Discord for \(app.name). It clears when you come back to Uno."
        }
        if !appPresence.detectionAvailable {
            return "Waiting for iOS to report which app is open."
        }
        return "Open any game or app and Uno sets its Discord presence automatically."
    }

    private static func makePCBridgeCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in alphabet.randomElement() ?? "A" })
    }

    private var orderedSavedAccounts: [DiscordSavedAccount] {
        savedAccounts.accounts.sorted { lhs, rhs in
            let lhsCurrent = lhs.id == session.user?.id
            let rhsCurrent = rhs.id == session.user?.id
            if lhsCurrent != rhsCurrent { return lhsCurrent }
            if lhs.savedAt != rhs.savedAt { return lhs.savedAt > rhs.savedAt }
            return lhs.user.displayName.localizedCaseInsensitiveCompare(
                rhs.user.displayName
            ) == .orderedAscending
        }
    }

    private var graceClock: String {
        let remaining = max(0, session.graceSecondsRemaining)
        return String(format: "%d:%02d", remaining / 60, remaining % 60)
    }

    private var gatewayFreezeOptions: [Int] {
        [2, 5, 10, 15, 30, 60, 120, 240, 360]
    }

    private func freezeLabel(_ minutes: Int) -> String {
        if minutes >= 60 {
            let hours = minutes / 60
            let remainder = minutes % 60
            if remainder == 0 {
                return "\(hours) hr"
            }
            return "\(hours) hr \(remainder) min"
        }
        return "\(minutes) min"
    }

    private var themeSummary: String {
        if theme.accent == .default {
            return theme.palette.title
        }
        return "\(theme.palette.title) · \(theme.accent.title)"
    }

    private var customStatusSummary: String {
        guard let status = session.customStatus else {
            return "No custom status set"
        }
        if status.trimmedText.isEmpty {
            return "Emoji only"
        }
        return status.trimmedText
    }

    private var buildLabel: String {
        DiscordConfig.buildLabel
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 10) {
                        DiscordAvatar(
                            url: user.avatarURL,
                            name: user.displayName,
                            size: 84
                        )
                        .overlay(alignment: .bottomTrailing) {
                            Circle()
                                .fill(session.effectivePresenceStatus.color)
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle().stroke(
                                        DiscordTheme.sidebar,
                                        lineWidth: 4
                                    )
                                )
                                .offset(x: 3, y: 3)
                        }

                        Text(user.displayName)
                            .font(.title2.bold())
                            .foregroundStyle(DiscordTheme.text)
                            .lineLimit(1)

                        Text("@\(user.username)")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)

                        if let tag = user.primaryGuild?.displayTag {
                            DiscordTagBadge(tag: tag)
                        }

                        Menu {
                            ForEach(DiscordPresenceStatus.allCases) { status in
                                Button {
                                    session.setPresenceStatus(status)
                                } label: {
                                    if session.presenceStatus == status {
                                        Label(status.label, systemImage: "checkmark")
                                    } else {
                                        Text(status.label)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(session.effectivePresenceStatus.color)
                                    .frame(width: 9, height: 9)

                                Text(session.effectivePresenceStatus.label)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(DiscordTheme.muted)

                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(DiscordTheme.subtle)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                DiscordTheme.surface,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)

                    Button {
                        showOwnProfile = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Your Profile")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text("View your bio, banner and badges.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(DiscordTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.04), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Your Profile")

                    savedAccountsSection

                    Button {
                        showCustomStatusSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "face.smiling")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Custom Status")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text(customStatusSummary)
                                    .font(.system(size: 12))
                                    .foregroundStyle(DiscordTheme.muted)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.04), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Custom Status")

                    Button {
                        showBlockedUsersSheet = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "nosign")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Blocked Users")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text("Review and unblock people you’ve blocked.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(DiscordTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.04), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Blocked Users")

                    HStack(spacing: 12) {
                        Image(systemName: "bell.badge")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                            .frame(width: 36, height: 36)
                            .background(
                                DiscordTheme.selected,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Friend Request Notifications")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)

                            Text(
                                friendRequestNotificationsEnabled
                                    ? "Get notified when someone sends you a friend request."
                                    : "New friend requests arrive quietly without a notification."
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        Toggle("", isOn: $friendRequestNotificationsEnabled)
                            .labelsHidden()
                            .tint(DiscordTheme.accent)
                            .accessibilityLabel("Friend Request Notifications")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.04), lineWidth: 1)
                    }

                    Button {
                        showNotificationPauseOptions = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bell.slash")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Pause Notifications")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text(notificationsPausedSubtitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(DiscordTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.04), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Pause Notifications")

                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            Image(systemName: "faceid")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Face ID Lock")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text(
                                    faceIDLockEnabled
                                        ? "Locks Uno on launch and when you return from the background."
                                        : "Require Face ID or your passcode to open Uno."
                                )
                                .font(.system(size: 12))
                                .foregroundStyle(DiscordTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 8)

                            Toggle("", isOn: $faceIDLockEnabled)
                                .labelsHidden()
                                .tint(DiscordTheme.accent)
                                .accessibilityLabel("Face ID Lock")
                        }

                        if faceIDLockEnabled {
                            Rectangle()
                                .fill(DiscordTheme.divider)
                                .frame(height: 1)

                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Auto-Lock")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DiscordTheme.text)

                                    Text("Lock when you return after this much time away.")
                                        .font(.system(size: 12))
                                        .foregroundStyle(DiscordTheme.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer(minLength: 8)

                                Menu {
                                    ForEach(DiscordAutoLockDelay.allCases) { delay in
                                        Button {
                                            autoLockMinutes = delay.rawValue
                                        } label: {
                                            if selectedAutoLock == delay {
                                                Label(delay.title, systemImage: "checkmark")
                                            } else {
                                                Text(delay.title)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(selectedAutoLock.shortTitle)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(DiscordTheme.accent)

                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(DiscordTheme.subtle)
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(height: 32)
                                    .background(
                                        DiscordTheme.selected,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                }
                                .accessibilityLabel("Auto-Lock")
                                .accessibilityValue(selectedAutoLock.title)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.04), lineWidth: 1)
                    }

                    if let activity = session.presenceActivity,
                       let title = activity.details,
                       !title.isEmpty {
                        DiscordProfileActivityCard(activity: activity)
                    }

                    DiscordSpotifyConnectRow(
                        spotify: spotify,
                        hideError: session.presenceActivity?.details != nil
                    )

                    Text("Build \(buildLabel)")
                        .font(.system(size: 11))
                        .foregroundStyle(DiscordTheme.subtle)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .textSelection(.enabled)

                    Text("Gateway: \(session.gatewayStatus)")
                        .font(.system(size: 11))
                        .foregroundStyle(DiscordTheme.subtle)
                        .frame(maxWidth: .infinity, alignment: .center)

                    if session.isInGracePeriod {
                        Text("Away grace: \(graceClock) · Gateway frozen")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(DiscordTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }

                    if !session.gatewayLastClose.isEmpty {
                        Text("Last close: \(session.gatewayLastClose)")
                            .font(.system(size: 10))
                            .foregroundStyle(DiscordTheme.subtle)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .textSelection(.enabled)
                    }

                    Button {
                        showThemePicker = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "paintpalette.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Theme")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text(themeSummary)
                                    .font(.system(size: 12))
                                    .foregroundStyle(DiscordTheme.muted)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.04), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Theme")

                    Button {
                        showPlatformPicker = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: session.platformIndicator.iconName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(
                                    DiscordPlatformStyle.tint(
                                        for: session.platformIndicator
                                    )
                                )
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordPlatformStyle.tint(
                                        for: session.platformIndicator
                                    ).opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Token source")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text(
                                    DiscordClientProperties.usesWebLogin
                                        ? "Discord login · used for every request"
                                        : "\(session.platformIndicator.title) · used for every request"
                                )
                                    .font(.system(size: 12))
                                    .foregroundStyle(DiscordTheme.muted)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Color.white.opacity(0.04), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Token source")

                    HStack(spacing: 12) {
                        Image(systemName: "hourglass")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                            .frame(width: 36, height: 36)
                            .background(
                                DiscordTheme.selected,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Gateway freeze")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)

                            Text("Stay frozen after leaving Uno for \(freezeLabel(session.gatewayFreezeMinutes))")
                                .font(.system(size: 12))
                                .foregroundStyle(DiscordTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 0)

                        Menu {
                            ForEach(gatewayFreezeOptions, id: \.self) { minutes in
                                Button {
                                    session.setGatewayFreezeMinutes(minutes)
                                } label: {
                                    if session.gatewayFreezeMinutes == minutes {
                                        Label(freezeLabel(minutes), systemImage: "checkmark")
                                    } else {
                                        Text(freezeLabel(minutes))
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(freezeLabel(session.gatewayFreezeMinutes))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.accent)

                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(DiscordTheme.subtle)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(
                                DiscordTheme.selected,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                        }
                        .accessibilityLabel("Gateway freeze duration")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.04), lineWidth: 1)
                    }

                    HStack(spacing: 12) {
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                            .frame(width: 36, height: 36)
                            .background(
                                DiscordTheme.selected,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Roblox game presence")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)

                            TextField("Roblox username (optional)", text: $robloxUsername)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(size: 13))
                                .foregroundStyle(DiscordTheme.text)
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .onSubmit {
                                    DiscordRobloxPresence.shared.refreshNow()
                                }
                                .onChange(of: robloxUsername) { _, _ in
                                    DiscordRobloxPresence.shared.scheduleRefresh()
                                }

                            DiscordRobloxPresenceStatusText()

                            DiscordRobloxPresencePreviewCard()

                            Button {
                                if let url = URL(
                                    string: "https://github.com/nykolix/Uno/blob/main/pc/UnoEvadeBridge.bat"
                                ) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "arrow.down.circle.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                    Text("Get the Evade PC bridge")
                                        .font(.system(size: 13, weight: .semibold))
                                    Spacer(minLength: 0)
                                    Image(systemName: "arrow.up.forward.app.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(DiscordTheme.accent)
                                .padding(.horizontal, 10)
                                .frame(height: 34)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)

                            Text("Playing Evade on your PC? Open UnoEvadeBridge.bat and enter the same PC bridge code shown under Fall Guys on PC. While Roblox is in front, it reads the map vote, map, timer and result from the game and Uno shows them live.")
                                .font(.system(size: 11))
                                .foregroundStyle(DiscordTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)

                            Text("If Uno was closed, a Shortcuts automation (App → Roblox → Is Opened → Wake Uno) wakes it in the background.")
                                .font(.system(size: 11))
                                .foregroundStyle(DiscordTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.04), lineWidth: 1)
                    }
                    .onAppear {
                        if pcCode.isEmpty {
                            pcCode = Self.makePCBridgeCode()
                        }
                        DiscordRobloxPresence.shared.refreshNow()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: "gamecontroller.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Fall Guys on PC")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text("Enhanced Epic presence")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(DiscordTheme.subtle)
                            }
                        }

                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("PC bridge code")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.subtle)

                                Text(pcCode.isEmpty ? "------" : pcCode)
                                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                                    .foregroundStyle(DiscordTheme.text)
                                    .textSelection(.enabled)
                            }

                            Spacer(minLength: 8)

                            Button {
                                guard !pcCode.isEmpty else { return }
                                UIPasteboard.general.string = pcCode
                                pcCodeCopied = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    pcCodeCopied = false
                                }
                            } label: {
                                Text(pcCodeCopied ? "Copied" : "Copy")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.accent)
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                    .background(
                                        DiscordTheme.surface,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(pcCode.isEmpty)
                            .accessibilityLabel("Copy PC bridge code")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            DiscordTheme.selected,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )

                        Button {
                            if let url = URL(
                                string: "https://github.com/nykolix/Uno/blob/main/pc/UnoFallGuysBridge.bat"
                            ) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                Text("Get the PC bridge")
                                    .font(.system(size: 13, weight: .semibold))
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.forward.app.fill")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(DiscordTheme.accent)
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .background(
                                DiscordTheme.selected,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)

                        Text("On your PC, open UnoFallGuysBridge.bat and type this code once. Leave its window open while you play — it follows each show, from matchmaking and loading a map through the round, leaderboard and results, and Uno shows it live. No Steam account is needed.")
                            .font(.system(size: 11))
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)

                        DiscordFallGuysPresenceStatusText()

                        DiscordFallGuysPresencePreviewCard()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.04), lineWidth: 1)
                    }
                    .onAppear {
                        if pcCode.isEmpty {
                            pcCode = Self.makePCBridgeCode()
                        }
                        DiscordFallGuysPresence.shared.refreshNow()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: appPresence.app?.systemImage ?? "gamecontroller.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )

                            VStack(alignment: .leading, spacing: 4) {
                                Text("App & game presence")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text("Automatic")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(DiscordTheme.subtle)
                            }

                            Spacer(minLength: 8)

                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { appPresence.autoDetect },
                                    set: { appPresence.setAutoDetect($0) }
                                )
                            )
                            .labelsHidden()
                            .tint(DiscordTheme.accent)
                            .accessibilityLabel("Automatic app and game presence")
                        }

                        Text(appPresenceHint)
                            .font(.system(size: 11))
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.04), lineWidth: 1)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("RPC status")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            Spacer()

                            Button {
                                DiscordSpotifyPresence.shared.resendPresence()
                            } label: {
                                Label("Resend", systemImage: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.accent)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Resend RPC")
                        }

                        if let activity = session.presenceActivity {
                            DiscordProfileActivityCard(activity: activity)
                        } else {
                            Text("No RPC is showing on Discord right now.")
                                .font(.system(size: 12))
                                .foregroundStyle(DiscordTheme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(
                                    DiscordTheme.surface,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                        }
                    }

                    VStack(spacing: 0) {
                        HStack {
                            Text("User ID")
                                .font(.subheadline)
                                .foregroundStyle(DiscordTheme.muted)

                            Spacer()

                            Text(user.id)
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(DiscordTheme.text)
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)

                        Divider()
                            .overlay(DiscordTheme.divider)

                        Button {
                            UIPasteboard.general.string = user.id
                        } label: {
                            HStack {
                                Label("Copy User ID", systemImage: "doc.on.doc")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(DiscordTheme.text)
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )

                    Button {
                        confirmLogout = true
                    } label: {
                        Text("Log Out")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DiscordTheme.danger)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(
                                DiscordTheme.danger.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog(
                "Log out of Uno?",
                isPresented: $confirmLogout,
                titleVisibility: .visible
            ) {
                Button("Log Out", role: .destructive) {
                    dismiss()
                    session.logout()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You’ll be signed out on this device. Saved accounts stay in Keychain.")
            }
            .confirmationDialog(
                "Pause Notifications",
                isPresented: $showNotificationPauseOptions,
                titleVisibility: .visible
            ) {
                if notificationsPausedUntilDate != nil {
                    Button("Resume") {
                        DiscordNotificationPause.resume()
                        notificationsPausedUntil = 0
                    }
                }

                Button("1 Hour") {
                    pauseNotifications(for: 60 * 60)
                }

                Button("8 Hours") {
                    pauseNotifications(for: 8 * 60 * 60)
                }

                Button("24 Hours") {
                    pauseNotifications(for: 24 * 60 * 60)
                }

                Button("Cancel", role: .cancel) {}
            } message: {
                if notificationsPausedUntilDate != nil {
                    Text("Notifications are paused. Choose a new length or resume now.")
                } else {
                    Text("Message and friend request notifications will be paused on this device.")
                }
            }
            .sheet(isPresented: $showThemePicker) {
                DiscordThemePickerView()
            }
            .sheet(isPresented: $showPlatformPicker) {
                DiscordPlatformPickerView(session: session)
            }
            .sheet(isPresented: $showCustomStatusSheet) {
                DiscordCustomStatusSheet(session: session)
            }
            .sheet(isPresented: $showBlockedUsersSheet) {
                DiscordBlockedUsersSheet(session: session)
            }
            .sheet(isPresented: $showOwnProfile) {
                DiscordMemberProfileSheet(
                    session: session,
                    guildID: nil,
                    user: user,
                    onOpenConversation: { _ in }
                )
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }

    private var savedAccountsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Saved Accounts")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            if orderedSavedAccounts.isEmpty {
                Text("Log out and sign in with another account to save it here.")
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 6) {
                    ForEach(orderedSavedAccounts) { account in
                        savedAccountRow(account)
                    }
                }
            }

            if let accountSwitchError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DiscordTheme.danger)

                    Text(accountSwitchError)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DiscordTheme.danger)
                        .lineLimit(2)
                }
                .accessibilityLabel(accountSwitchError)
            }

            Text("Removing an account only forgets it on this device.")
                .font(.system(size: 11))
                .foregroundStyle(DiscordTheme.subtle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.04), lineWidth: 1)
        }
    }

    private func savedAccountRow(_ account: DiscordSavedAccount) -> some View {
        let isCurrent = account.id == session.user?.id
        let isSwitching = switchingAccountID == account.id
        let isBusy = switchingAccountID != nil

        return HStack(spacing: 8) {
            Button {
                switchTo(account)
            } label: {
                HStack(spacing: 10) {
                    DiscordAvatar(
                        url: account.user.avatarURL,
                        name: account.user.displayName,
                        size: 36
                    )

                    VStack(alignment: .leading, spacing: 1) {
                        Text(account.user.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DiscordTheme.text)
                            .lineLimit(1)

                        Text("@\(account.user.username)")
                            .font(.system(size: 12))
                            .foregroundStyle(DiscordTheme.muted)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    if isSwitching {
                        ProgressView()
                            .tint(DiscordTheme.accent)
                    } else if isCurrent {
                        Text("Current")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DiscordTheme.accent)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(
                                DiscordTheme.accent.opacity(0.16),
                                in: Capsule()
                            )
                    } else {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isBusy || isCurrent)
            .accessibilityLabel(
                isCurrent
                    ? "\(account.user.displayName), current account"
                    : "Switch to \(account.user.displayName)"
            )

            Button {
                removeSavedAccount(account)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .accessibilityLabel(
                "Remove \(account.user.displayName) from saved accounts"
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            DiscordTheme.selected.opacity(0.55),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
    }

    private func switchTo(_ account: DiscordSavedAccount) {
        guard account.id != session.user?.id,
              switchingAccountID == nil else {
            return
        }

        switchingAccountID = account.id
        accountSwitchError = nil

        Task { @MainActor in
            let switched = await session.switchAccount(to: account)
            switchingAccountID = nil

            if switched {
                dismiss()
            } else {
                accountSwitchError = session.errorMessage
                    ?? "Couldn’t switch to that account."
                session.errorMessage = nil
            }
        }
    }

    private func removeSavedAccount(_ account: DiscordSavedAccount) {
        DiscordSavedAccountsStore.shared.remove(userID: account.id)
        if account.id != session.user?.id,
           switchingAccountID == account.id {
            switchingAccountID = nil
        }
    }

    private func pauseNotifications(for interval: TimeInterval) {
        DiscordNotificationPause.pause(for: interval)
        notificationsPausedUntil = Date().addingTimeInterval(interval)
            .timeIntervalSince1970
    }
}

private struct DiscordSpotifyConnectRow: View {
    @ObservedObject var spotify: SpotifyAuthManager
    var hideError: Bool = false
    @State private var clientIDInput = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(DiscordTheme.green.opacity(0.16))
                        .frame(width: 44, height: 44)

                    Image(systemName: "music.note")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DiscordTheme.green)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(spotify.isConnected ? "Spotify connected" : "Connect Spotify")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)

                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(DiscordTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                if spotify.isConnected {
                    Button("Disconnect") {
                        spotify.disconnect()
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DiscordTheme.muted)
                    .buttonStyle(.plain)
                } else {
                    Button("Connect") {
                        if spotify.hasClientID {
                            spotify.connect()
                        } else {
                            spotify.saveClientID(clientIDInput)
                            spotify.connect()
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                    .buttonStyle(.plain)
                }
            }

            if !spotify.isConnected && !spotify.hasClientID {
                TextField("Paste Spotify Client ID", text: $clientIDInput)
                    .font(.system(size: 14))
                    .foregroundStyle(DiscordTheme.text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.oneTimeCode)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        DiscordTheme.input,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
            }

            if !hideError,
               let error = spotify.lastError,
               !error.isEmpty {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(DiscordTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .onAppear {
            if clientIDInput.isEmpty {
                clientIDInput = ApiKeyManager.shared.get(
                    key: "SPOTIFY_CLIENT_ID"
                ) ?? ""
            }
        }
    }

    private var subtitle: String {
        if spotify.isConnected {
            if let name = spotify.accountName, !name.isEmpty {
                return "Signed in as \(name). Your song is used for the Discord activity."
            }
            return "Your song is used for the Discord activity."
        }
        if !spotify.hasClientID {
            return "Add your Spotify Client ID first, then connect with Spotify."
        }
        return "Sign in to Spotify so Uno can read the song you’re playing."
    }
}

private struct DiscordFallGuysPresenceStatusText: View {
    @ObservedObject private var fallGuys = DiscordFallGuysPresence.shared

    var body: some View {
        if !fallGuys.status.isEmpty {
            Text(fallGuys.status)
                .font(.system(size: 11))
                .foregroundStyle(DiscordTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct DiscordFallGuysPresencePreviewCard: View {
    @ObservedObject private var fallGuys = DiscordFallGuysPresence.shared

    var body: some View {
        if let preview = fallGuys.preview {
            HStack(spacing: 10) {
                AsyncImage(url: preview.iconURL) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        fallbackIcon
                    }
                }
                .frame(width: 46, height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(preview.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    Text(preview.state)
                        .font(.system(size: 11))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)

                    if let statusLine = preview.statusLine, !statusLine.isEmpty {
                        Text(statusLine)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                            .lineLimit(2)
                    }

                    if let endAt = preview.countdownEndsAt, let tickFrom = preview.startedAt {
                        TimelineView(.periodic(from: tickFrom, by: 1)) { context in
                            Text("Ends in \(countdownText(to: endAt, from: context.date))")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(DiscordTheme.accent)
                        }
                    } else if let startedAt = preview.startedAt {
                        TimelineView(.periodic(from: startedAt, by: 1)) { context in
                            Text("Session \(sessionText(from: startedAt, to: context.date))")
                                .font(.system(size: 10, weight: .medium).monospacedDigit())
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                    }
                }

                Spacer(minLength: 0)

                if let url = preview.linkURL {
                    Button {
                        UIApplication.shared.open(url)
                    } label: {
                        Image(systemName: "arrow.up.forward.app.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                            .frame(width: 30, height: 30)
                            .background(
                                DiscordTheme.surface,
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open Fall Guys link")
                }
            }
            .padding(10)
            .background(
                DiscordTheme.selected,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
    }

    private var fallbackIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DiscordTheme.surface)

            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DiscordTheme.accent)
        }
    }

    private func sessionText(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remaining = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remaining)
        }
        return String(format: "%d:%02d", minutes, remaining)
    }

    private func countdownText(to end: Date, from now: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(now)))
        let minutes = seconds / 60
        let remaining = seconds % 60
        return String(format: "%d:%02d", minutes, remaining)
    }
}

private struct DiscordRobloxPresenceStatusText: View {
    @ObservedObject private var roblox = DiscordRobloxPresence.shared

    var body: some View {
        if !roblox.status.isEmpty {
            Text(roblox.status)
                .font(.system(size: 11))
                .foregroundStyle(DiscordTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct DiscordRobloxPresencePreviewCard: View {
    @ObservedObject private var roblox = DiscordRobloxPresence.shared

    var body: some View {
        if let preview = roblox.preview {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    AsyncImage(url: preview.iconURL ?? preview.avatarURL) { phase in
                        if let image = phase.image {
                            image
                                .resizable()
                                .scaledToFill()
                        } else {
                            fallbackIcon(preview)
                        }
                    }
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(preview.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DiscordTheme.text)
                            .lineLimit(1)

                        if let state = preview.state, !state.isEmpty {
                            Text(state)
                                .font(.system(size: 11))
                                .foregroundStyle(DiscordTheme.muted)
                                .lineLimit(2)
                        }

                        if let serverDetails = preview.serverDetails, !serverDetails.isEmpty {
                            Text(serverDetails)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(DiscordTheme.subtle)
                                .lineLimit(1)
                        }

                        if let gameStats = preview.gameStats, !gameStats.isEmpty {
                            Text(gameStats)
                                .font(.system(size: 10))
                                .foregroundStyle(DiscordTheme.subtle)
                                .lineLimit(2)
                        }

                        if let startedAt = preview.startedAt {
                            TimelineView(.periodic(from: startedAt, by: 1)) { context in
                                Text("Session \(sessionText(from: startedAt, to: context.date))")
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .foregroundStyle(DiscordTheme.subtle)
                            }
                        }
                    }

                    Spacer(minLength: 0)

                    if let url = preview.primaryLinkURL {
                        Button {
                            UIApplication.shared.open(url)
                        } label: {
                            Image(
                                systemName: preview.isGame
                                    ? "arrow.up.forward.app.fill"
                                    : "person.crop.circle"
                            )
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                            .frame(width: 30, height: 30)
                            .background(
                                DiscordTheme.surface,
                                in: Circle()
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            preview.isGame ? "Open game on Roblox" : "Open Roblox profile"
                        )
                    }
                }
            }
            .padding(10)
            .background(
                DiscordTheme.selected,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
    }

    private func fallbackIcon(_ preview: DiscordRobloxPresencePreview) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DiscordTheme.surface)

            Image(systemName: preview.isGame ? "gamecontroller.fill" : "person.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DiscordTheme.accent)
        }
    }

    private func sessionText(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remaining = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remaining)
        }
        return String(format: "%d:%02d", minutes, remaining)
    }
}

private struct DiscordProfileActivityCard: View {
    let activity: DiscordPresenceActivity

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(DiscordTheme.accent.opacity(0.18))
                    .frame(width: 48, height: 48)

                Image(systemName: iconName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(header)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)
                    .lineLimit(1)

                if let details = activity.details, !details.isEmpty {
                    Text(details)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)
                }

                if let state = activity.state, !state.isEmpty {
                    Text(state)
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }

                if let album = activity.album,
                   !album.isEmpty,
                   album != activity.details {
                    Text(album)
                        .font(.system(size: 12))
                        .foregroundStyle(DiscordTheme.subtle)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    private var isSpotify: Bool {
        activity.name.lowercased() == "spotify"
    }

    private var iconName: String {
        if isSpotify { return "waveform" }
        if let app = DiscordAppPresenceCatalog.app(named: activity.name) {
            return app.systemImage
        }
        return "gamecontroller.fill"
    }

    private var header: String {
        isSpotify ? "Listening to Spotify" : "Activity · \(activity.name)"
    }
}

extension DiscordPresenceStatus {
    var color: Color {
        switch self {
        case .online:
            return DiscordTheme.green
        case .idle:
            return DiscordTheme.yellow
        case .dnd:
            return DiscordTheme.danger
        case .offline:
            return DiscordTheme.subtle
        }
    }
}

private struct DiscordNotificationsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var isRequesting = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)

                Text(statusTitle)
                    .font(.title3.bold())
                    .foregroundStyle(DiscordTheme.text)

                Text(statusDetail)
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if status == .notDetermined {
                    Button {
                        requestAuthorization()
                    } label: {
                        HStack(spacing: 8) {
                            if isRequesting {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(isRequesting ? "Requesting…" : "Enable Notifications")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(
                            DiscordTheme.accent,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isRequesting)
                }

                Button {
                    openSettings()
                } label: {
                    Text("Open iOS Settings")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(24)
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task {
                await loadStatus()
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }

    private var statusTitle: String {
        switch status {
        case .authorized:
            return "Notifications are on"
        case .denied:
            return "Notifications are off"
        case .provisional, .ephemeral:
            return "Notifications are quiet"
        case .notDetermined:
            return "Turn on notifications"
        @unknown default:
            return "Notifications"
        }
    }

    private var statusDetail: String {
        switch status {
        case .authorized:
            return "Uno can notify you about new Discord messages when iOS runs a background check. Background checks are best-effort."
        case .denied:
            return "Allow notifications for Uno in iOS Settings to get message alerts and badge counts."
        case .provisional, .ephemeral:
            return "Uno can deliver notifications quietly. Allow them in iOS Settings to see banners and hear sounds."
        case .notDetermined:
            return "Uno alerts you when a background check finds new Discord messages. iOS decides when background checks run."
        @unknown default:
            return ""
        }
    }

    @MainActor
    private func loadStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        status = settings.authorizationStatus
    }

    private func requestAuthorization() {
        guard !isRequesting else { return }

        isRequesting = true

        Task { @MainActor in
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            )
            await loadStatus()
            isRequesting = false
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

private struct DiscordInviteSheet: View {
    @ObservedObject var session: DiscordSession
    let guild: DiscordGuild

    @Environment(\.dismiss) private var dismiss
    @State private var channelID: String?
    @State private var inviteCode: String?
    @State private var isCreating = false
    @State private var errorMessage: String?
    @State private var copied = false

    private var channels: [DiscordConversation] {
        session.guildConversations
    }

    private var selectedChannel: DiscordConversation? {
        channels.first(where: { $0.id == channelID }) ?? channels.first
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                if channels.isEmpty {
                    Text("This server has no text channel to invite to.")
                        .font(.subheadline)
                        .foregroundStyle(DiscordTheme.muted)
                } else {
                    Text("Invite people to \(guild.name)")
                        .font(.subheadline)
                        .foregroundStyle(DiscordTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    Menu {
                        ForEach(channels) { conversation in
                            Button("#\(conversation.title)") {
                                channelID = conversation.id
                                inviteCode = nil
                                copied = false
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "number")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DiscordTheme.muted)

                            Text(selectedChannel?.title ?? "Select a channel")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(DiscordTheme.text)
                                .lineLimit(1)

                            Spacer()

                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.muted)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(DiscordTheme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(action: createInvite) {
                        HStack(spacing: 8) {
                            if isCreating {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(isCreating ? "Creating…" : "Create Invite")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(
                            DiscordTheme.accent,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isCreating || selectedChannel == nil)

                    if let inviteCode {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("https://discord.gg/\(inviteCode)")
                                .font(.system(.subheadline, design: .monospaced))
                                .foregroundStyle(DiscordTheme.text)
                                .textSelection(.enabled)

                            Button {
                                UIPasteboard.general.string = "https://discord.gg/\(inviteCode)"
                                copied = true
                            } label: {
                                Label(
                                    copied ? "Copied" : "Copy Link",
                                    systemImage: copied ? "checkmark" : "doc.on.doc"
                                )
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(
                                    DiscordTheme.selected,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                }

                Spacer()
            }
            .padding(20)
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Invite People")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task {
                if channelID == nil {
                    channelID = channels.first?.id
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }

    private func createInvite() {
        guard !isCreating, let channel = selectedChannel else { return }

        isCreating = true
        errorMessage = nil

        Task { @MainActor in
            do {
                inviteCode = try await session.createInvite(channelID: channel.id)
                copied = false
            } catch {
                errorMessage = error.localizedDescription
            }
            isCreating = false
        }
    }
}

private struct DiscordEventsSheet: View {
    @ObservedObject var session: DiscordSession
    let guild: DiscordGuild

    @Environment(\.dismiss) private var dismiss
    @State private var events: [DiscordScheduledEvent] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .tint(DiscordTheme.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title2)
                            .foregroundStyle(DiscordTheme.danger)

                        Text(errorMessage)
                            .font(.footnote)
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
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if events.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "calendar")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)

                        Text("No upcoming events")
                            .font(.headline)
                            .foregroundStyle(DiscordTheme.text)

                        Text("Events scheduled in this server will show up here.")
                            .font(.footnote)
                            .foregroundStyle(DiscordTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(events) { event in
                                eventRow(event)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task {
                await load()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }

    private func eventRow(_ event: DiscordScheduledEvent) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: event.entityType == 3 ? "mappin.and.ellipse" : "calendar")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(DiscordTheme.accent)
                .frame(width: 32, height: 32)
                .background(
                    DiscordTheme.accent.opacity(0.16),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(event.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(2)

                Text(DiscordTimestamp.eventLabel(event.scheduledStartTime))
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.muted)

                if let location = event.locationText {
                    Text(location)
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }

                if let description = event.description, !description.isEmpty {
                    Text(description)
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil

        do {
            let loaded = try await session.loadScheduledEvents(guildID: guild.id)
            events = loaded.filter { event in
                let status = event.status ?? 1
                return status == 1 || status == 2
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}
