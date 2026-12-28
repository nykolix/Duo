import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DiscordChatView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let conversation: DiscordConversation
    let onOpenConversation: (DiscordConversation) -> Void

    @State private var draft = ""
    @State private var draftSelection: TextSelection?
    @State private var isSending = false
    @State private var replyTarget: DiscordMessage?
    @State private var editingTarget: DiscordMessage?
    @StateObject private var voiceRecorder = DiscordVoiceRecorder()
    @State private var isUploadingVoice = false
    @State private var emojiTarget: EmojiPickerTarget?
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var pendingPhotos: [PendingPhoto] = []
    @State private var photoError: String?
    @State private var photoLoadID = UUID()
    @State private var isLoadingPhoto = false
    @State private var showFileImporter = false
    @State private var pendingFiles: [PendingFile] = []
    @State private var fileError: String?
    @State private var isLoadingFile = false
    @State private var hasPositionedInitially = false
    @State private var hasUserScrolledChat = false
    @State private var isNearBottom = true
    @State private var showJumpToPresent = false
    @State private var newMessagesCount = 0
    @State private var isSearching = false
    @State private var searchText = ""
    @State private var showMemberList = false
    @State private var showPinnedMessages = false
    @State private var showThreads = false
    @State private var threadTarget: DiscordMessage?
    @State private var threadNameDraft = ""
    @State private var showStartThreadPrompt = false
    @State private var isCreatingThread = false
    @State private var pendingJumpMessageID: String?
    @State private var highlightedMessageID: String?
    @State private var highlightToken = UUID()
    @State private var jumpError: String?
    @State private var jumpErrorToken = UUID()
    @State private var photoViewerTarget: DiscordPhotoViewerTarget?
    @State private var linkBrowserTarget: DiscordLinkTarget?
    @State private var inviteTarget: DiscordInviteTarget?
    @State private var revealedSpoilers: Set<String> = []
    @State private var profileTarget: DiscordProfileTarget?
    @State private var reactionUsersTarget: DiscordReactionUsersTarget?
    @State private var forwardTarget: DiscordMessage?
    @State private var shareTarget: DiscordMessageShareTarget?
    @State private var pinConfirmation: String?
    @State private var pinConfirmationToken = UUID()
    @State private var blockTarget: DiscordMessage?
    @State private var channelTopic: String?
    @State private var slowModeDelay = 0
    @State private var slowModeRemaining = 0
    @State private var slowModeTimer: Task<Void, Never>?
    @State private var mentionMembers: [DiscordGuildMember] = []
    @State private var guildRolesByID: [String: DiscordRole] = [:]
    @State private var roleColorsByUserID: [String: Color] = [:]
    @State private var showMediaGallery = false
    @State private var hasScrolledToNewMessages = false
    @FocusState private var composerFocused: Bool
    @FocusState private var searchFocused: Bool

    private static let newMessagesDividerScrollID = "uno.newMessagesDivider"

    private var messages: [DiscordMessage] {
        session.messages(for: conversation.id)
    }

    private var quickReactions: [String] {
        Array(DiscordRecentEmojiStore.load().prefix(3))
    }

    private var newMessagesDividerID: String? {
        guard !isFiltering,
              let marker = session.newMessagesMarker(for: conversation.id),
              messages.contains(where: { $0.id == marker.firstUnreadMessageID }) else {
            return nil
        }
        return marker.firstUnreadMessageID
    }

    private var scrollStateKey: DiscordChatScrollKey {
        DiscordChatScrollKey(
            lastMessageID: messages.last?.id,
            newMessagesDividerID: newMessagesDividerID
        )
    }

    private var searchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isFiltering: Bool {
        isSearching && !searchQuery.isEmpty
    }

    private var filteredMessages: [DiscordMessage] {
        guard isFiltering else { return messages }

        let query = searchQuery
        return messages.filter { message in
            message.content.range(
                of: query,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    private var searchResultLabel: String {
        let count = filteredMessages.count
        return count == 1 ? "1 result" : "\(count) results"
    }

    private var typingLabel: String? {
        let names = session.typingUsers(for: conversation.id).map(\.displayName)
        guard !names.isEmpty else { return nil }

        switch names.count {
        case 1:
            return "\(names[0]) is typing…"
        case 2:
            return "\(names[0]) and \(names[1]) are typing…"
        case 3:
            return "\(names[0]), \(names[1]) and \(names[2]) are typing…"
        default:
            return "\(names[0]), \(names[1]) and \(names.count - 2) more are typing…"
        }
    }

    private var messageError: String? {
        session.messageError(for: conversation.id)
    }

    private var isLoadingMessages: Bool {
        session.isLoadingMessages(for: conversation.id)
    }

    private var isLoadingOlderMessages: Bool {
        session.isLoadingOlderMessages(for: conversation.id)
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedThreadName: String {
        threadNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canStartThread: Bool {
        conversation.kind == .textChannel &&
            conversation.guildID != nil &&
            !conversation.isThread
    }

    private var canSend: Bool {
        guard !isSending else { return false }
        if editingTarget != nil {
            return !trimmedDraft.isEmpty
        }
        guard slowModeRemaining == 0 else { return false }
        return !trimmedDraft.isEmpty || !pendingPhotos.isEmpty || !pendingFiles.isEmpty
    }

    private var hasContent: Bool {
        !trimmedDraft.isEmpty || !pendingPhotos.isEmpty || !pendingFiles.isEmpty
    }

    var body: some View {
        ZStack {
            DiscordTheme.chat.ignoresSafeArea()

            VStack(spacing: 0) {
                if let channelTopic {
                    channelTopicBanner(channelTopic)
                }

                if isSearching {
                    searchBar
                }

                messageList

                if let error = messageError, !messages.isEmpty {
                    errorBanner(error)
                }

                composer
            }
        }
        .tint(DiscordTheme.text)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DiscordTheme.chat, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                header
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if conversation.kind == .textChannel,
                   conversation.guildID != nil,
                   !conversation.isThread {
                    Button {
                        showThreads = true
                    } label: {
                        Image(systemName: DiscordConversation.threadSymbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DiscordTheme.muted)
                    }
                    .accessibilityLabel("Threads")
                }

                Button {
                    showPinnedMessages = true
                } label: {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)
                }
                .accessibilityLabel("Pinned messages")

                if conversation.kind == .textChannel,
                   conversation.guildID != nil {
                    Button {
                        showMemberList = true
                    } label: {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DiscordTheme.muted)
                    }
                    .accessibilityLabel("Server members")
                }

                Button {
                    showMediaGallery = true
                } label: {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)
                }
                .accessibilityLabel("Media")

                Button {
                    if isSearching {
                        closeSearch()
                    } else {
                        openSearch()
                    }
                } label: {
                    Image(systemName: isSearching ? "xmark" : "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.muted)
                }
                .accessibilityLabel(
                    isSearching ? "Close search" : "Search messages"
                )
            }
        }
        .task {
            await handlePendingJumpIfNeeded()
            await session.loadMessages(for: conversation)
        }
        .task {
            await loadChannelTopic()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .discordChannelTopicDidChange)
        ) { notification in
            guard let channelID = notification.userInfo?["channelID"] as? String,
                  channelID == conversation.id else {
                return
            }
            let updated = (notification.userInfo?["topic"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            channelTopic = (updated?.isEmpty == false) ? updated : nil
        }
        .task(id: conversation.id) {
            await loadSlowMode()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .discordChannelSlowModeDidChange)
        ) { notification in
            guard let channelID = notification.userInfo?["channelID"] as? String,
                  channelID == conversation.id else {
                return
            }
            let seconds = max(0, (notification.userInfo?["seconds"] as? Int) ?? 0)
            slowModeDelay = seconds
            if seconds == 0 {
                slowModeTimer?.cancel()
                slowModeTimer = nil
                slowModeRemaining = 0
            } else if slowModeRemaining > seconds {
                slowModeRemaining = seconds
            }
        }
        .task {
            await loadMentionMembers()
        }
        .onAppear {
            session.setActiveChannel(conversation)
            session.startLiveGatewayIfNeeded()
            draft = DiscordDraftStore.shared.draft(for: conversation.id)
            revealedSpoilers = []
        }
        .onDisappear {
            voiceRecorder.cancel()
            resetSlowMode()
            session.clearActiveChannel(conversation.id)
            session.clearNewMessagesMarker(for: conversation.id)
        }
        .onChange(of: editingTarget) { previous, current in
            guard previous != nil, current == nil else { return }
            persistDraft(draft)
        }
        .sheet(item: $emojiTarget) { target in
            DiscordEmojiPickerView(
                session: session,
                guildID: conversation.guildID,
                title: target.title,
                allowsCustomEmoji: target.allowsCustomEmoji
            ) { picked in
                selectEmoji(picked, for: target)
            }
        }
        .sheet(isPresented: $showPinnedMessages) {
            DiscordPinnedMessagesView(
                session: session,
                channelID: conversation.id
            ) { message in
                if isSearching {
                    closeSearch()
                }
                session.showMessage(message, in: conversation)
                pendingJumpMessageID = message.id
            }
        }
        .sheet(isPresented: $showThreads) {
            if let guildID = conversation.guildID {
                DiscordThreadsView(
                    session: session,
                    guildID: guildID,
                    channelID: conversation.id,
                    onOpenThread: onOpenConversation
                )
            }
        }
        .sheet(isPresented: $showMediaGallery) {
            DiscordMediaGalleryView(
                session: session,
                channelID: conversation.id
            )
        }
        .sheet(isPresented: $showMemberList) {
            if let guildID = conversation.guildID {
                DiscordMemberListView(
                    session: session,
                    guildID: guildID,
                    onOpenConversation: onOpenConversation
                )
            }
        }
        .sheet(item: $profileTarget) { target in
            DiscordMemberProfileSheet(
                session: session,
                guildID: target.guildID,
                user: target.user,
                onOpenConversation: onOpenConversation
            )
        }
        .sheet(item: $reactionUsersTarget) { target in
            DiscordReactionUsersSheet(
                session: session,
                channelID: conversation.id,
                messageID: target.messageID,
                reaction: target.reaction
            )
        }
        .sheet(item: $forwardTarget) { message in
            DiscordForwardMessageView(session: session) { destination in
                forward(message, to: destination)
            }
        }
        .sheet(item: $shareTarget) { target in
            DiscordMessageShareSheet(items: target.items)
        }
        .sheet(item: $inviteTarget) { target in
            DiscordInviteSheetView(
                session: session,
                target: target,
                onJoined: { conversation in
                    if let conversation {
                        onOpenConversation(conversation)
                    }
                }
            )
        }
        .fullScreenCover(item: $photoViewerTarget) { target in
            if let url = target.attachment.imageURL {
                DiscordPhotoViewerView(
                    attachment: target.attachment,
                    url: url
                )
            }
        }
        .fullScreenCover(item: $linkBrowserTarget) { target in
            DiscordInAppBrowserView(url: target.url)
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }

            photoLoadID = UUID()
            let token = photoLoadID

            Task { @MainActor in
                await loadPhotos(items, token: token)
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            handleFileImport(result)
        }
        .onChange(of: threadNameDraft) { _, value in
            if value.count > 100 {
                threadNameDraft = String(value.prefix(100))
            }
        }
        .alert("Start Thread", isPresented: $showStartThreadPrompt) {
            TextField("Thread name", text: $threadNameDraft)

            Button("Cancel", role: .cancel) {
                threadTarget = nil
                threadNameDraft = ""
            }

            Button("Create") {
                createThread()
            }
            .disabled(trimmedThreadName.isEmpty || isCreatingThread)
        } message: {
            Text("Name the thread. You can send its first reply next.")
        }
        .confirmationDialog(
            "Block \(blockTarget?.author.displayName ?? "this user")?",
            isPresented: Binding(
                get: { blockTarget != nil },
                set: { if !$0 { blockTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: blockTarget
        ) { message in
            Button("Block", role: .destructive) {
                blockAuthor(of: message)
            }

            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("You won’t see each other’s messages or be able to message each other.")
        }
    }

    private func channelTopicBanner(_ topic: String) -> some View {
        let singleLine = topic
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            Text(singleLine)
                .font(.system(size: 12))
                .foregroundStyle(DiscordTheme.muted)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DiscordTheme.sidebar)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Channel topic: \(singleLine)")
    }

    @MainActor
    private func loadChannelTopic() async {
        guard conversation.kind == .textChannel else {
            channelTopic = nil
            return
        }

        channelTopic = nil
        do {
            channelTopic = try await session.channelTopic(channelID: conversation.id)
        } catch {
            channelTopic = nil
        }
    }

    @MainActor
    private func loadSlowMode() async {
        resetSlowMode()
        guard conversation.kind == .textChannel else { return }

        let loaded = (try? await session.channelSlowMode(
            channelID: conversation.id
        )) ?? 0
        guard !Task.isCancelled else { return }
        slowModeDelay = loaded
    }

    private func resetSlowMode() {
        slowModeTimer?.cancel()
        slowModeTimer = nil
        slowModeDelay = 0
        slowModeRemaining = 0
    }

    private func startSlowModeCooldown() {
        guard slowModeDelay > 0 else { return }

        slowModeTimer?.cancel()
        slowModeRemaining = slowModeDelay

        slowModeTimer = Task { @MainActor in
            while slowModeRemaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                slowModeRemaining = max(0, slowModeRemaining - 1)
            }
        }
    }

    @MainActor
    private func loadMentionMembers() async {
        guard conversation.kind == .textChannel,
              let guildID = conversation.guildID else {
            mentionMembers = []
            guildRolesByID = [:]
            roleColorsByUserID = [:]
            return
        }

        async let membersRequest = session.loadMembersForMentions(guildID: guildID)
        async let rolesRequest = session.guildRoles(guildID: guildID)
        mentionMembers = await membersRequest
        let loadedRoles = (try? await rolesRequest) ?? []
        guildRolesByID = Dictionary(
            uniqueKeysWithValues: loadedRoles.map { ($0.id, $0) }
        )

        var colors: [String: Color] = [:]
        for member in mentionMembers {
            let roles = (member.roles ?? []).compactMap { guildRolesByID[$0] }
            if let color = DiscordRoleColor.color(for: roles) {
                colors[member.user.id] = color
            }
        }
        roleColorsByUserID = colors
    }

    /// The "@query", "#query" or ":query" being typed at the end of the
    /// composer, if any.
    private var activeToken: (
        prefix: Character,
        range: Range<String.Index>,
        query: String
    )? {
        let text = draft
        guard let prefixIndex = text.lastIndex(where: {
            $0 == "@" || $0 == "#" || $0 == ":"
        }) else {
            return nil
        }
        let prefix = text[prefixIndex]

        if prefix != ":" {
            guard conversation.kind == .textChannel, conversation.guildID != nil else {
                return nil
            }
        }

        if prefixIndex > text.startIndex {
            let before = text[text.index(before: prefixIndex)]
            if before.isLetter || before.isNumber || before == "_" {
                return nil
            }
            if (prefix == "#" || prefix == ":"), !before.isWhitespace {
                return nil
            }
        }

        let queryStart = text.index(after: prefixIndex)
        let queryText = text[queryStart...]

        if prefix == ":" {
            guard !queryText.isEmpty,
                  queryText.allSatisfy({
                      $0.isLetter || $0.isNumber || $0 == "_" || $0 == "+" || $0 == "-"
                  }) else {
                return nil
            }
        } else {
            guard !queryText.contains(where: {
                $0.isWhitespace || $0 == "@" || $0 == "#" || $0 == ":"
            }) else {
                return nil
            }
        }

        return (prefix, prefixIndex..<text.endIndex, String(queryText))
    }

    private var activeMention: (range: Range<String.Index>, query: String)? {
        guard let token = activeToken, token.prefix == "@" else { return nil }
        return (token.range, token.query)
    }

    private var activeChannelToken: (range: Range<String.Index>, query: String)? {
        guard let token = activeToken, token.prefix == "#" else { return nil }
        return (token.range, token.query)
    }

    private var emojiSuggestions: [DiscordEmojiChoice] {
        guard let token = activeToken, token.prefix == ":" else { return [] }

        let query = token.query.lowercased()
        guard !query.isEmpty else { return [] }

        let ranked = DiscordEmojiPickerView.standardChoices.enumerated().compactMap {
            index,
            choice -> (index: Int, rank: Int, choice: DiscordEmojiChoice)? in
            let rank = emojiSuggestionRank(choice, query: query)
            guard rank < 4 else { return nil }
            return (index, rank, choice)
        }
        let sorted = ranked.sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            return lhs.index < rhs.index
        }
        return Array(sorted.prefix(8).map(\.choice))
    }

    private func emojiSuggestionRank(_ choice: DiscordEmojiChoice, query: String) -> Int {
        let keywords = choice.keywords.lowercased()
        let words = keywords.split(separator: " ").map(String.init)
        if words.contains(query) { return 0 }
        if words.contains(where: { $0.hasPrefix(query) }) { return 1 }
        let compact = keywords.replacingOccurrences(of: " ", with: "")
        if compact.hasPrefix(query) { return 2 }
        if compact.contains(query) { return 3 }
        return 4
    }

    private func insertEmojiSuggestion(_ choice: DiscordEmojiChoice) {
        guard let token = activeToken, token.prefix == ":" else { return }

        var updated = draft
        updated.replaceSubrange(token.range, with: choice.emoji + " ")
        draft = updated
        composerFocused = true
    }

    private func emojiSuggestionsRow(_ choices: [DiscordEmojiChoice]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(choices) { choice in
                    Button {
                        insertEmojiSuggestion(choice)
                    } label: {
                        Text(choice.emoji)
                            .font(.system(size: 19))
                            .frame(minWidth: 46)
                            .frame(height: 34)
                            .padding(.horizontal, 4)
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
                    .accessibilityLabel("Insert \(choice.emoji)")
                }
            }
        }
    }

    private var mentionSuggestions: [DiscordGuildMember] {
        guard let mention = activeMention, !mentionMembers.isEmpty else {
            return []
        }

        let query = mention.query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        if query.isEmpty {
            return Array(mentionMembers.prefix(8))
        }

        let matches = mentionMembers.filter { member in
            member.displayName.lowercased().contains(query) ||
                member.user.username.lowercased().contains(query)
        }

        let sorted = matches.sorted { lhs, rhs in
            let lhsPrefix = mentionHasPrefix(lhs, query: query)
            let rhsPrefix = mentionHasPrefix(rhs, query: query)
            if lhsPrefix != rhsPrefix {
                return lhsPrefix
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                == .orderedAscending
        }

        return Array(sorted.prefix(8))
    }

    private func mentionHasPrefix(_ member: DiscordGuildMember, query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return member.displayName.lowercased().hasPrefix(query) ||
            member.user.username.lowercased().hasPrefix(query)
    }

    private func selectMention(_ member: DiscordGuildMember) {
        guard let mention = activeMention else { return }

        var updated = draft
        updated.replaceSubrange(mention.range, with: "<@\(member.user.id)> ")
        draft = updated
        composerFocused = true
    }

    private var channelSuggestions: [DiscordConversation] {
        guard let channel = activeChannelToken,
              let guildID = conversation.guildID else {
            return []
        }

        let channels = session.loadedTextChannels(guildID: guildID)
        guard !channels.isEmpty else { return [] }

        let query = channel.query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        if query.isEmpty {
            return Array(channels.prefix(8))
        }

        let matches = channels.filter {
            $0.title.lowercased().contains(query)
        }
        let sorted = matches.sorted { lhs, rhs in
            let lhsPrefix = lhs.title.lowercased().hasPrefix(query)
            let rhsPrefix = rhs.title.lowercased().hasPrefix(query)
            if lhsPrefix != rhsPrefix {
                return lhsPrefix
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title)
                == .orderedAscending
        }

        return Array(sorted.prefix(8))
    }

    private func selectChannel(_ channel: DiscordConversation) {
        guard let token = activeChannelToken else { return }

        var updated = draft
        updated.replaceSubrange(token.range, with: "<#\(channel.id)> ")
        draft = updated
        composerFocused = true
    }

    private func channelSuggestionsRow(_ channels: [DiscordConversation]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(channels) { channel in
                    Button {
                        selectChannel(channel)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "number")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DiscordTheme.subtle)

                            Text(channel.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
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
                    .accessibilityLabel("Mention #\(channel.title)")
                }
            }
        }
    }

    private func mentionSuggestionsRow(_ members: [DiscordGuildMember]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(members) { member in
                    Button {
                        selectMention(member)
                    } label: {
                        HStack(spacing: 6) {
                            DiscordAvatar(
                                url: member.user.avatarURL,
                                name: member.displayName,
                                size: 22
                            )

                            Text(member.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)
                                .lineLimit(1)
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 10)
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
                    .accessibilityLabel("Mention \(member.displayName)")
                }
            }
        }
    }

    private var onlineCount: Int? {
        guard let guildID = conversation.guildID else { return nil }
        return session.guilds.first(where: { $0.id == guildID })?.approximatePresenceCount
    }

    private var headerSubtitle: String? {
        switch conversation.kind {
        case .textChannel:
            if conversation.isThread { return "Thread" }
            guard let onlineCount else { return nil }
            return "\(onlineCount.formatted(.number.grouping(.automatic))) Online"
        case .groupDM:
            return "Group DM"
        case .directMessage:
            return "Direct Message"
        }
    }

    private var header: some View {
        VStack(spacing: 1) {
            HStack(spacing: 4) {
                if conversation.kind == .textChannel {
                    Image(systemName: conversation.symbol ?? "number")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(DiscordTheme.subtle)
                } else {
                    DiscordAvatar(
                        url: conversation.avatarURL,
                        name: conversation.title,
                        size: 22
                    )
                }

                Text(conversation.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DiscordTheme.subtle)
            }

            if let subtitle = headerSubtitle {
                HStack(spacing: 4) {
                    if conversation.kind == .textChannel, onlineCount != nil {
                        Circle()
                            .fill(DiscordTheme.green)
                            .frame(width: 7, height: 7)
                    }

                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: 220)
    }

    private var presentations: [DiscordMessagePresentation] {
        let mentionIdentity = DiscordMentionIdentity(user: session.user)

        if isFiltering {
            return filteredMessages.map { message in
                DiscordMessagePresentation(
                    message: message,
                    showsHeader: true,
                    dayLabel: nil,
                    isMentioned: DiscordMentionDetector.mentions(
                        message,
                        identity: mentionIdentity
                    )
                )
            }
        }

        var result: [DiscordMessagePresentation] = []
        var previous: DiscordMessage?

        for message in messages {
            let date = message.date ?? Date()
            let previousDate = previous?.date

            let startsNewDay: Bool = {
                guard let previousDate else { return true }
                return !Calendar.current.isDate(previousDate, inSameDayAs: date)
            }()

            let isReply = message.messageReference != nil ||
                message.referencedMessage != nil

            let grouped: Bool = {
                guard !startsNewDay, !isReply, let previous, let previousDate else {
                    return false
                }
                guard previous.author.id == message.author.id else { return false }
                let interval = date.timeIntervalSince(previousDate)
                return interval >= 0 && interval < 7 * 60
            }()

            let isMentioned = DiscordMentionDetector.mentions(
                message,
                identity: mentionIdentity
            )

            result.append(
                DiscordMessagePresentation(
                    message: message,
                    showsHeader: !grouped || isMentioned,
                    dayLabel: startsNewDay ? DiscordTimestamp.dayLabel(date) : nil,
                    isMentioned: isMentioned
                )
            )

            previous = message
        }

        return result
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if isLoadingMessages && messages.isEmpty {
                        ProgressView()
                            .tint(DiscordTheme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                    } else if let error = messageError, messages.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title2)
                                .foregroundStyle(DiscordTheme.danger)

                            Text(error)
                                .font(.subheadline)
                                .foregroundStyle(DiscordTheme.muted)
                                .multilineTextAlignment(.center)

                            Button("Retry") {
                                Task {
                                    await session.loadMessages(for: conversation)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(DiscordTheme.accent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 28)
                        .padding(.top, 48)
                    } else if messages.isEmpty {
                        Text("No messages yet.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                    } else if isFiltering, filteredMessages.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.title3)
                                .foregroundStyle(DiscordTheme.subtle)

                            Text("No messages match “\(searchQuery)”.")
                                .font(.subheadline)
                                .foregroundStyle(DiscordTheme.muted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 28)
                        .padding(.top, 48)
                    } else {
                        ForEach(presentations) { item in
                            if let dayLabel = item.dayLabel {
                                DiscordDateDivider(label: dayLabel)
                            }

                            if item.message.id == newMessagesDividerID {
                                DiscordNewMessagesDivider()
                                    .id(Self.newMessagesDividerScrollID)
                            }

                            DiscordMessageRow(
                                message: item.message,
                                showsHeader: item.showsHeader,
                                isHighlighted: isFiltering ||
                                    highlightedMessageID == item.message.id,
                                isMentioned: item.isMentioned,
                                isOwnMessage: item.message.author.id == session.user?.id,
                                authorColor: roleColorsByUserID[item.message.author.id],
                                replyAuthorColor: item.message.referencedMessage
                                    .flatMap { roleColorsByUserID[$0.author.id] },
                                onOpenProfile: {
                                    profileTarget = DiscordProfileTarget(
                                        user: item.message.author,
                                        guildID: conversation.guildID
                                    )
                                },
                                onOpenPhoto: { attachment in
                                    photoViewerTarget = DiscordPhotoViewerTarget(
                                        attachment: attachment
                                    )
                                },
                                isPinned: item.message.pinned == true,
                                onTogglePin: {
                                    let message = item.message
                                    let isPinned = message.pinned == true

                                    Task { @MainActor in
                                        let succeeded: Bool
                                        if isPinned {
                                            succeeded = await session.unpinMessage(
                                                message,
                                                in: conversation
                                            )
                                        } else {
                                            succeeded = await session.pinMessage(
                                                message,
                                                in: conversation
                                            )
                                        }

                                        if succeeded {
                                            showPinConfirmation(
                                                isPinned
                                                    ? "Message unpinned"
                                                    : "Message pinned"
                                            )
                                        }
                                    }
                                },
                                onReply: {
                                    if editingTarget != nil {
                                        editingTarget = nil
                                        draft = ""
                                    }
                                    replyTarget = item.message
                                    composerFocused = true
                                },
                                showsStartThread: canStartThread,
                                onStartThread: {
                                    promptStartThread(for: item.message)
                                },
                                onJumpToReply: {
                                    jumpToReply(of: item.message)
                                },
                                onSave: {
                                    saveMessage(item.message)
                                },
                                onEdit: {
                                    replyTarget = nil
                                    editingTarget = item.message
                                    draft = item.message.content
                                    composerFocused = true
                                },
                                onDelete: {
                                    if editingTarget?.id == item.message.id {
                                        editingTarget = nil
                                        if draft == item.message.content {
                                            draft = ""
                                        }
                                    }
                                    let target = item.message
                                    Task { @MainActor in
                                        _ = await session.deleteMessage(
                                            target,
                                            in: conversation
                                        )
                                    }
                                },
                                onOpenReactions: { reaction in
                                    reactionUsersTarget = DiscordReactionUsersTarget(
                                        messageID: item.message.id,
                                        reaction: reaction
                                    )
                                },
                                quickReactions: quickReactions,
                                onQuickReact: { emoji in
                                    Task { @MainActor in
                                        _ = await session.toggleReaction(
                                            emoji,
                                            on: item.message,
                                            in: conversation
                                        )
                                    }
                                },
                                onAddReaction: {
                                    emojiTarget = .reaction(item.message)
                                },
                                onCopyLink: {
                                    copyMessageLink(item.message)
                                },
                                onForward: {
                                    forwardTarget = item.message
                                },
                                onShare: {
                                    shareMessage(item.message)
                                },
                                isAuthorBlocked: session.isUserBlocked(
                                    item.message.author.id
                                ),
                                onBlockAuthor: {
                                    blockTarget = item.message
                                },
                                showsAddFriend: session.user?.id != item.message.author.id &&
                                    !session.isUserFriend(item.message.author.id) &&
                                    !session.isUserBlocked(item.message.author.id) &&
                                    !session.isUserFriendRequestPending(item.message.author.id),
                                onAddFriend: {
                                    addFriend(from: item.message)
                                },
                                onOpenLink: { url in
                                    openLink(url)
                                },
                                channelName: { channelID in
                                    channelName(for: channelID)
                                },
                                onOpenChannel: { channelID in
                                    openChannelMention(channelID)
                                },
                                revealedSpoilers: revealedSpoilers,
                                onRevealSpoiler: { key in
                                    revealedSpoilers = revealedSpoilers.union([key])
                                }
                            )
                            .id(item.message.id)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(DiscordTheme.divider)
                    .frame(height: 1)
            }
            .overlay(alignment: .top) {
                if isLoadingOlderMessages {
                    ProgressView()
                        .controlSize(.small)
                        .tint(DiscordTheme.accent)
                        .padding(8)
                        .background(DiscordTheme.surface, in: Circle())
                        .overlay {
                            Circle()
                                .stroke(DiscordTheme.divider, lineWidth: 1)
                        }
                        .padding(.top, 8)
                        .accessibilityLabel("Loading older messages")
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { _ in
                        if hasPositionedInitially, !hasUserScrolledChat {
                            hasUserScrolledChat = true
                        }
                    }
            )
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height
                return visibleBottom >= geometry.contentSize.height - 140
            } action: { _, atBottom in
                isNearBottom = atBottom
                if atBottom, showJumpToPresent || newMessagesCount > 0 {
                    dismissNewMessagesPill()
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y <= 80
            } action: { wasAtTop, isAtTop in
                guard isAtTop, !wasAtTop, hasUserScrolledChat else { return }
                loadOlderMessagesIfNeeded(using: proxy)
            }
            .onChange(of: scrollStateKey) { previous, current in
                guard let newID = current.lastMessageID, !isFiltering else { return }

                if !hasPositionedInitially {
                    hasPositionedInitially = true
                    dismissNewMessagesPill()

                    if current.newMessagesDividerID != nil {
                        scrollToNewMessages(using: proxy)
                    } else {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(newID, anchor: .bottom)
                        }
                    }
                    return
                }

                if current.lastMessageID != previous.lastMessageID {
                    if current.newMessagesDividerID != nil, !hasScrolledToNewMessages {
                        dismissNewMessagesPill()
                        scrollToNewMessages(using: proxy)
                        return
                    }

                    let lastIsOwn = messages.last?.author.id == session.user?.id

                    if isNearBottom || lastIsOwn {
                        dismissNewMessagesPill()

                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(newID, anchor: .bottom)
                        }
                    } else {
                        let added = newMessageCount(after: previous.lastMessageID)
                        newMessagesCount += max(added, 1)
                        showJumpToPresent = true
                    }
                    return
                }

                if current.newMessagesDividerID != nil, !hasScrolledToNewMessages {
                    dismissNewMessagesPill()
                    scrollToNewMessages(using: proxy)
                }
            }
            .onChange(of: composerFocused) { _, focused in
                guard focused, let lastID = messages.last?.id else { return }

                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
            .onChange(of: pendingJumpMessageID) { _, target in
                guard let target else { return }

                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 180_000_000)

                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo(target, anchor: .center)
                    }

                    if pendingJumpMessageID == target {
                        pendingJumpMessageID = nil
                    }
                }
            }
            .onAppear {
                if newMessagesDividerID != nil {
                    hasPositionedInitially = true
                    dismissNewMessagesPill()
                    scrollToNewMessages(using: proxy)
                } else if let lastID = messages.last?.id {
                    hasPositionedInitially = true
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
            .overlay(alignment: .bottom) {
                if showJumpToPresent,
                   newMessagesCount > 0,
                   let lastID = messages.last?.id {
                    Button {
                        dismissNewMessagesPill()
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 11, weight: .bold))
                            Text(
                                newMessagesCount == 1
                                    ? "1 new message"
                                    : "\(newMessagesCount) new messages"
                            )
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(DiscordTheme.text)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(
                            DiscordTheme.elevated,
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.25), radius: 8, y: 3)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 8)
                }
            }
        }
    }

    private var searchBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)

                    TextField(
                        "",
                        text: $searchText,
                        prompt: Text("Search messages")
                            .foregroundStyle(DiscordTheme.subtle)
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(DiscordTheme.text)
                    .tint(DiscordTheme.accent)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onAppear {
                        DispatchQueue.main.async {
                            searchFocused = true
                        }
                    }

                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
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
                .frame(height: 36)
                .background(
                    DiscordTheme.input,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

                Button("Cancel") {
                    closeSearch()
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(DiscordTheme.accent)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if isFiltering {
                HStack {
                    Text(searchResultLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DiscordTheme.muted)
                        .accessibilityLabel("Search results")

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }

            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)
        }
        .background(DiscordTheme.chat)
    }

    private func openSearch() {
        isSearching = true
    }

    private func closeSearch() {
        searchText = ""
        searchFocused = false
        isSearching = false
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DiscordTheme.danger)

            Text(text)
                .font(.caption)
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(2)

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DiscordTheme.surface)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let pinConfirmation {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DiscordTheme.green)

                    Text(pinConfirmation)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 2)
                .accessibilityLabel(pinConfirmation)
            }

            if let jumpError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DiscordTheme.danger)

                    Text(jumpError)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 2)
                .accessibilityLabel(jumpError)
            }

            if let typingLabel {
                HStack(spacing: 6) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(DiscordTheme.muted)

                    Text(typingLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 2)
                .accessibilityLabel(typingLabel)
            }

            if let editingTarget {
                editingBanner(editingTarget)
                    .padding(.horizontal, 12)
            }

            if let replyTarget {
                replyBanner(replyTarget)
                    .padding(.horizontal, 12)
            }

            if !pendingFiles.isEmpty {
                filePreviewList
                    .padding(.horizontal, 12)
            }

            if !pendingPhotos.isEmpty {
                photoPreviewRow
                    .padding(.horizontal, 12)
            }

            if let photoError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DiscordTheme.danger)
                    Text(photoError)
                        .font(.caption)
                        .foregroundStyle(DiscordTheme.text)
                    Spacer()
                }
                .padding(.horizontal, 12)
            }

            if let fileError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DiscordTheme.danger)
                    Text(fileError)
                        .font(.caption)
                        .foregroundStyle(DiscordTheme.text)
                    Spacer()
                }
                .padding(.horizontal, 12)
            }

            if let voiceError = voiceRecorder.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DiscordTheme.danger)
                    Text(voiceError)
                        .font(.caption)
                        .foregroundStyle(DiscordTheme.text)
                    Spacer()
                }
                .padding(.horizontal, 12)
            }

            if !isUploadingVoice, !voiceRecorder.isRecording {
                if !channelSuggestions.isEmpty {
                    channelSuggestionsRow(channelSuggestions)
                        .padding(.horizontal, 12)
                } else if !mentionSuggestions.isEmpty {
                    mentionSuggestionsRow(mentionSuggestions)
                        .padding(.horizontal, 12)
                } else if !emojiSuggestions.isEmpty {
                    emojiSuggestionsRow(emojiSuggestions)
                        .padding(.horizontal, 12)
                }
            }

            if slowModeRemaining > 0 {
                slowModeCountdown
                    .padding(.horizontal, 12)
            }

            if isUploadingVoice {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(DiscordTheme.accent)

                    Text("Sending voice message…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiscordTheme.muted)

                    Spacer()
                }
                .padding(.horizontal, 12)
                .frame(height: 46)
                .background(
                    DiscordTheme.input,
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                )
                .padding(.horizontal, 12)
            } else if voiceRecorder.isRecording {
                recordingBar
                    .padding(.horizontal, 12)
            } else {
                formattingBar
                    .padding(.horizontal, 12)

                composerBar
                    .padding(.horizontal, 12)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(DiscordTheme.chat.ignoresSafeArea(edges: .bottom))
    }

    private var recordingBar: some View {
        HStack(spacing: 10) {
            Button {
                voiceRecorder.cancel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 28, height: 28)
                    .background(DiscordTheme.selected, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel recording")

            Image(systemName: "record.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(DiscordTheme.danger)
                .symbolEffect(.pulse, options: .repeating)

            Text("Recording \(voiceDurationLabel(voiceRecorder.elapsed))")
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(DiscordTheme.text)

            Spacer(minLength: 0)

            Button {
                stopAndSendVoiceRecording()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(DiscordTheme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send voice message")
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(
            DiscordTheme.input,
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.04), lineWidth: 1)
        }
    }

    private func voiceDurationLabel(_ elapsed: TimeInterval) -> String {
        let seconds = max(0, Int(elapsed))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func stopAndSendVoiceRecording() {
        guard let recording = voiceRecorder.stop() else { return }

        isUploadingVoice = true
        let attachment = DiscordPendingAttachment(
            data: recording.data,
            filename: recording.filename,
            mimeType: recording.mimeType
        )

        Task { @MainActor in
            let sent = await session.sendMessage(
                "",
                in: conversation,
                replyingTo: replyTarget,
                attachments: [attachment]
            )

            isUploadingVoice = false

            if sent {
                replyTarget = nil
                startSlowModeCooldown()
            } else {
                voiceRecorder.setError("Couldn’t send that voice message.")
            }
        }
    }

    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 4) {
            PhotosPicker(
                selection: $photoItems,
                maxSelectionCount: 10,
                matching: .images
            ) {
                Group {
                    if isLoadingPhoto {
                        ProgressView()
                            .tint(DiscordTheme.muted)
                    } else {
                        Image(systemName: "plus")
                            .font(.system(size: 23, weight: .regular))
                            .foregroundStyle(DiscordTheme.muted)
                    }
                }
                .frame(width: 34, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add photo")

            Button {
                showFileImporter = true
            } label: {
                Group {
                    if isLoadingFile {
                        ProgressView()
                            .tint(DiscordTheme.muted)
                    } else {
                        Image(systemName: "paperclip")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(DiscordTheme.muted)
                    }
                }
                .frame(width: 34, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(isSending || isUploadingVoice || isLoadingFile)
            .accessibilityLabel("Attach file")

            TextField(
                "",
                text: $draft,
                selection: $draftSelection,
                prompt: Text(placeholder).foregroundStyle(DiscordTheme.subtle),
                axis: .vertical
            )
            .lineLimit(1...5)
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            .focused($composerFocused)
            .foregroundStyle(DiscordTheme.text)
            .tint(DiscordTheme.accent)
            .padding(.vertical, 11)
            .submitLabel(.send)
            .onSubmit {
                send()
            }
            .onChange(of: draft) { _, newValue in
                handleDraftChange(newValue)
            }
            .onChange(of: draft) { _, newValue in
                persistDraft(newValue)
            }

            if editingTarget == nil {
                Button {
                    Task {
                        await voiceRecorder.start()
                    }
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text.opacity(0.85))
                        .frame(width: 34, height: 34)
                        .background(DiscordTheme.selected, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isSending || isUploadingVoice)
                .padding(.bottom, 4)
                .accessibilityLabel("Record voice message")
            }

            if hasContent {
                Button {
                    send()
                } label: {
                    Group {
                        if isSending {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 34, height: 34)
                    .background(DiscordTheme.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .opacity(canSend ? 1 : 0.5)
                .padding(.trailing, 4)
                .padding(.bottom, 4)
                .accessibilityLabel("Send message")
            } else {
                Button {
                    emojiTarget = .composer
                } label: {
                    Image(systemName: "face.smiling.fill")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(DiscordTheme.text.opacity(0.85))
                        .frame(width: 34, height: 34)
                        .background(DiscordTheme.selected, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
                .padding(.bottom, 4)
                .accessibilityLabel("Emoji")
            }
        }
        .padding(.horizontal, 6)
        .background(
            DiscordTheme.input,
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.04), lineWidth: 1)
        )
    }

    private var slowModeCountdown: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)

            Text("Slow mode: \(slowModeCountdownLabel)")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(DiscordTheme.muted)

            Spacer(minLength: 0)
        }
        .accessibilityLabel(
            "Slow mode, \(slowModeRemaining) seconds remaining"
        )
    }

    private var slowModeCountdownLabel: String {
        let remaining = max(0, slowModeRemaining)
        if remaining >= 3600 {
            return String(
                format: "%d:%02d:%02d",
                remaining / 3600,
                (remaining % 3600) / 60,
                remaining % 60
            )
        }
        if remaining >= 60 {
            return String(
                format: "%d:%02d",
                remaining / 60,
                remaining % 60
            )
        }
        return "\(remaining)s"
    }

    private var formattingBar: some View {
        HStack(spacing: 6) {
            ForEach(DiscordTextFormat.allCases) { format in
                Button {
                    applyFormatting(format)
                } label: {
                    Image(systemName: format.systemImage)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text.opacity(0.82))
                        .frame(width: 34, height: 30)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(DiscordTheme.divider, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .disabled(isSending)
                .accessibilityLabel(format.title)
            }

            Spacer(minLength: 0)
        }
    }

    private func applyFormatting(_ format: DiscordTextFormat) {
        let marker = format.marker
        let current = draft

        if let selectedRange = activeDraftSelection(),
           !selectedRange.isEmpty {
            let lowerOffset = current.distance(
                from: current.startIndex,
                to: selectedRange.lowerBound
            )
            let upperOffset = current.distance(
                from: current.startIndex,
                to: selectedRange.upperBound
            )
            let selected = String(current[selectedRange])
            let wrapped = marker + selected + marker

            var updated = current
            let lower = updated.index(updated.startIndex, offsetBy: lowerOffset)
            let upper = updated.index(updated.startIndex, offsetBy: upperOffset)
            updated.replaceSubrange(lower..<upper, with: wrapped)
            draft = updated

            let cursorOffset = min(updated.count, lowerOffset + wrapped.count)
            if let cursor = draft.index(
                draft.startIndex,
                offsetBy: cursorOffset,
                limitedBy: draft.endIndex
            ) {
                draftSelection = TextSelection(insertionPoint: cursor)
            }
            composerFocused = true
            return
        }

        if !current.isEmpty {
            draft = marker + current + marker
            draftSelection = TextSelection(insertionPoint: draft.endIndex)
            composerFocused = true
            return
        }

        draft = marker + marker
        if let cursor = draft.index(
            draft.startIndex,
            offsetBy: marker.count,
            limitedBy: draft.endIndex
        ) {
            draftSelection = TextSelection(insertionPoint: cursor)
        }
        composerFocused = true
    }

    private func activeDraftSelection() -> Range<String.Index>? {
        guard let selection = draftSelection,
              case .selection(let range) = selection.indices else {
            return nil
        }

        let lowerOffset = draft.distance(from: draft.startIndex, to: range.lowerBound)
        let upperOffset = draft.distance(from: draft.startIndex, to: range.upperBound)
        guard lowerOffset >= 0,
              upperOffset >= lowerOffset,
              upperOffset <= draft.count else {
            return nil
        }

        let lower = draft.index(draft.startIndex, offsetBy: lowerOffset)
        let upper = draft.index(draft.startIndex, offsetBy: upperOffset)
        return lower..<upper
    }

    private var placeholder: String {
        if editingTarget != nil {
            return "Edit message"
        }

        switch conversation.kind {
        case .textChannel:
            return "Message #\(conversation.title)"
        case .directMessage, .groupDM:
            return "Message @\(conversation.title)"
        }
    }

    private var photoPreviewRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(pendingPhotos) { photo in
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: photo.image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 84, height: 84)
                            .clipShape(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )

                        Button {
                            removePendingPhoto(photo)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(Color.black.opacity(0.65), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .offset(x: 6, y: -6)
                        .accessibilityLabel("Remove \(photo.filename)")
                    }
                    .padding(.top, 6)
                    .padding(.trailing, 6)
                }
            }
            .padding(.vertical, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func removePendingPhoto(_ photo: PendingPhoto) {
        pendingPhotos.removeAll { $0.id == photo.id }
        photoItems = []
        if pendingPhotos.isEmpty {
            photoError = nil
        }
    }

    private var filePreviewList: some View {
        Group {
            if pendingFiles.count > 2 {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(pendingFiles) { file in
                            filePreviewRow(file)
                        }
                    }
                }
                .frame(maxHeight: 172)
            } else {
                VStack(spacing: 6) {
                    ForEach(pendingFiles) { file in
                        filePreviewRow(file)
                    }
                }
            }
        }
    }

    private func filePreviewRow(_ file: PendingFile) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(DiscordTheme.accent)
                .frame(width: 36, height: 36)
                .background(
                    DiscordTheme.selected,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(file.filename)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)

                Text(file.byteCount.formatted(.byteCount(style: .file)))
                    .font(.system(size: 12))
                    .foregroundStyle(DiscordTheme.muted)
            }

            Spacer(minLength: 0)

            Button {
                removePendingFile(file)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 28, height: 28)
                    .background(DiscordTheme.selected, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(file.filename)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.04), lineWidth: 1)
        }
    }

    private func removePendingFile(_ file: PendingFile) {
        pendingFiles.removeAll { $0.id == file.id }
        if pendingFiles.isEmpty {
            fileError = nil
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure:
            fileError = "Couldn’t load that file."
        case .success(let urls):
            guard !urls.isEmpty else { return }
            loadFiles(at: urls)
        }
    }

    private func loadFiles(at urls: [URL]) {
        isLoadingFile = true
        defer { isLoadingFile = false }

        var loaded: [PendingFile] = []
        var failedCount = 0

        for url in urls {
            if let file = loadFile(at: url) {
                loaded.append(file)
            } else {
                failedCount += 1
            }
        }

        if !loaded.isEmpty {
            pendingFiles.append(contentsOf: loaded)
        }

        if failedCount > 0 {
            fileError = urls.count == 1
                ? "Couldn’t load that file."
                : "Couldn’t load some files."
        } else {
            fileError = nil
        }
    }

    private func loadFile(at url: URL) -> PendingFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let filename = url.lastPathComponent.isEmpty
            ? "file"
            : url.lastPathComponent

        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else { return nil }
            return PendingFile(
                data: data,
                filename: filename,
                mimeType: mimeType(for: url),
                byteCount: data.count
            )
        } catch {
            return nil
        }
    }

    private func mimeType(for url: URL) -> String {
        if let type = UTType(filenameExtension: url.pathExtension),
           let mime = type.preferredMIMEType {
            return mime
        }
        return "application/octet-stream"
    }

    private func replyBanner(_ target: DiscordMessage) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            VStack(alignment: .leading, spacing: 1) {
                (
                    Text("Replying to ")
                        .foregroundStyle(DiscordTheme.muted) +
                    Text(target.author.displayName)
                        .foregroundStyle(
                            roleColorsByUserID[target.author.id] ?? DiscordTheme.text
                        )
                )
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)

                let preview = target.previewText
                if !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: 12))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                replyTarget = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 28, height: 28)
                    .background(DiscordTheme.selected, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel reply")
        }
        .padding(10)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.04), lineWidth: 1)
        )
    }

    private func editingBanner(_ target: DiscordMessage) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            VStack(alignment: .leading, spacing: 1) {
                Text("Editing message")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)

                let preview = target.previewText
                if !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: 12))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                editingTarget = nil
                draft = ""
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 28, height: 28)
                    .background(DiscordTheme.selected, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel edit")
        }
        .padding(10)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.04), lineWidth: 1)
        )
    }

    private func handleDraftChange(_ newValue: String) {
        guard newValue.hasSuffix("\n") else { return }

        let body = String(newValue.dropLast())
        guard !body.contains("\n") else { return }

        draft = body
        send()
    }

    /// Saves the unsent text for this chat. While a message is being edited the
    /// composer holds that message's text instead, so the saved draft is left
    /// alone until editing ends.
    private func persistDraft(_ text: String) {
        guard editingTarget == nil else { return }
        DiscordDraftStore.shared.setDraft(text, for: conversation.id)
    }

    /// Keeps a message on the device so it can be opened again from the Saved
    /// Messages sheet.
    private func saveMessage(_ message: DiscordMessage) {
        let guildName = conversation.guildID.flatMap { guildID in
            session.guilds.first(where: { $0.id == guildID })?.name
        }

        DiscordSavedMessagesStore.shared.save(
            DiscordSavedMessage(
                id: message.id,
                channelID: conversation.id,
                guildID: conversation.guildID,
                guildName: guildName,
                channelName: conversation.title,
                kind: conversation.kind.notificationValue,
                authorName: message.author.displayName,
                authorAvatarURL: message.author.avatarURL?.absoluteString,
                timestamp: message.timestamp,
                preview: message.previewText,
                savedAt: Date()
            )
        )
    }

    /// Puts a Discord link to the message on the clipboard for guild channels
    /// and DMs alike.
    private func copyMessageLink(_ message: DiscordMessage) {
        let guildPart = conversation.guildID ?? "@me"
        let link = "https://discord.com/channels/\(guildPart)/\(conversation.id)/\(message.id)"
        UIPasteboard.general.string = link
        showPinConfirmation("Message link copied")
    }

    /// Opens the system share sheet with the message's text and a link to it.
    private func shareMessage(_ message: DiscordMessage) {
        var items: [Any] = []

        if !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(message.content)
        }

        let guildPart = conversation.guildID ?? "@me"
        let link = "https://discord.com/channels/\(guildPart)/\(conversation.id)/\(message.id)"
        if let url = URL(string: link) {
            items.append(url)
        }

        guard !items.isEmpty else { return }
        shareTarget = DiscordMessageShareTarget(items: items)
    }

    private func forward(
        _ message: DiscordMessage,
        to destination: DiscordConversation
    ) {
        Task { @MainActor in
            let forwarded = await session.forwardMessage(
                message,
                to: destination
            )
            if forwarded {
                showPinConfirmation("Message forwarded")
            } else {
                showJumpError("Couldn’t forward the message.")
            }
        }
    }

    private func send() {
        let text = trimmedDraft

        if let target = editingTarget {
            guard !text.isEmpty, !isSending else { return }

            isSending = true
            draft = ""

            Task { @MainActor in
                let edited = await session.editMessage(
                    target,
                    content: text,
                    in: conversation
                )

                isSending = false

                if edited {
                    if editingTarget?.id == target.id {
                        editingTarget = nil
                    }
                } else if draft.isEmpty {
                    draft = text
                }
            }
            return
        }

        guard slowModeRemaining == 0 else { return }

        let photos = pendingPhotos
        let files = pendingFiles
        var attachments = photos.map {
            DiscordPendingAttachment(
                data: $0.data,
                filename: $0.filename,
                mimeType: $0.mimeType
            )
        }
        for file in files {
            attachments.append(
                DiscordPendingAttachment(
                    data: file.data,
                    filename: file.filename,
                    mimeType: file.mimeType
                )
            )
        }

        guard (!text.isEmpty || !attachments.isEmpty), !isSending else { return }

        isSending = true
        draft = ""
        pendingPhotos = []
        pendingFiles = []
        photoItems = []
        photoError = nil
        fileError = nil

        Task { @MainActor in
            let sent = await session.sendMessage(
                text,
                in: conversation,
                replyingTo: replyTarget,
                attachments: attachments
            )

            isSending = false

            if sent {
                replyTarget = nil
                startSlowModeCooldown()
            } else {
                if draft.isEmpty {
                    draft = text
                }
                if pendingPhotos.isEmpty {
                    pendingPhotos = photos
                }
                if pendingFiles.isEmpty {
                    pendingFiles = files
                }
                if !files.isEmpty {
                    fileError = files.count == 1
                        ? "Couldn’t upload that file."
                        : "Couldn’t upload those files."
                }
            }
        }
    }

    @MainActor
    private func loadPhotos(_ items: [PhotosPickerItem], token: UUID) async {
        guard !items.isEmpty else { return }

        isLoadingPhoto = true
        photoError = nil

        defer {
            if photoLoadID == token {
                isLoadingPhoto = false
            }
        }

        var loaded: [PendingPhoto] = []
        var failed = false

        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let jpegData = image.jpegData(compressionQuality: 0.85) else {
                    failed = true
                    continue
                }

                loaded.append(
                    PendingPhoto(
                        data: jpegData,
                        image: image,
                        filename: "photo.jpg"
                    )
                )
            } catch {
                failed = true
            }
        }

        guard photoLoadID == token else { return }

        if !loaded.isEmpty {
            pendingPhotos.append(contentsOf: loaded)
        }
        photoItems = []

        if failed {
            photoError = loaded.isEmpty
                ? "Couldn’t load that photo."
                : "Couldn’t load some photos."
        }
    }

    private func showPinConfirmation(_ text: String) {
        let token = UUID()
        pinConfirmationToken = token
        pinConfirmation = text

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard pinConfirmationToken == token else { return }
            pinConfirmation = nil
        }
    }

    /// A loaded channel name for a `<#id>` mention in the current server.
    private func channelName(for channelID: String) -> String? {
        if channelID == conversation.id {
            return conversation.title
        }

        guard let guildID = conversation.guildID else { return nil }

        if let channel = session.loadedTextChannels(guildID: guildID)
            .first(where: { $0.id == channelID }) {
            return channel.title
        }

        for threads in session.activeThreadsByParent.values {
            if let thread = threads.first(where: { $0.id == channelID }) {
                let name = thread.name?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return name.isEmpty ? nil : name
            }
        }

        return nil
    }

    /// Opens the channel referenced by a `<#id>` mention in chat.
    private func openChannelMention(_ channelID: String) {
        guard channelID != conversation.id else { return }
        let guildID = conversation.guildID ?? "@me"

        Task { @MainActor in
            guard let target = await session.conversationForDiscordLink(
                guildID: guildID,
                channelID: channelID
            ) else {
                return
            }

            if target.id == conversation.id { return }
            onOpenConversation(target)
        }
    }

    /// Opens a link from a message. Discord invite links open an invite sheet,
    /// Discord message links open the channel in Uno and jump to the message,
    /// and anything else uses the in-app browser.
    private func openLink(_ url: URL) {
        if let invite = DiscordInviteLink(url) {
            inviteTarget = DiscordInviteTarget(url: url, code: invite.code)
            return
        }

        guard let link = DiscordMessageLink(url) else {
            linkBrowserTarget = DiscordLinkTarget(url: url)
            return
        }

        Task { @MainActor in
            guard let target = await session.conversationForDiscordLink(
                guildID: link.guildID,
                channelID: link.channelID
            ) else {
                linkBrowserTarget = DiscordLinkTarget(url: url)
                return
            }

            if target.id == conversation.id {
                jumpToMessage(id: link.messageID)
            } else {
                session.requestMessageJump(
                    channelID: target.id,
                    messageID: link.messageID
                )
                onOpenConversation(target)
            }
        }
    }

    private func jumpToMessage(id messageID: String) {
        if isSearching {
            closeSearch()
        }

        if messages.contains(where: { $0.id == messageID }) {
            jump(to: messageID)
            return
        }

        Task { @MainActor in
            let loaded = await session.loadMessage(
                id: messageID,
                in: conversation
            )
            guard loaded else {
                showJumpError("Couldn’t load that message.")
                return
            }
            jump(to: messageID)
        }
    }

    /// Scrolls the chat to the message a reply points at, loading it first
    /// when it is not part of the loaded history yet.
    private func jumpToReply(of message: DiscordMessage) {
        guard let targetID = message.referencedMessage?.id
            ?? message.messageReference?.messageID,
              !targetID.isEmpty else {
            showJumpError("Couldn’t find the replied-to message.")
            return
        }

        if isSearching {
            closeSearch()
        }

        if messages.contains(where: { $0.id == targetID }) {
            jump(to: targetID)
            return
        }

        Task { @MainActor in
            let loaded = await session.loadMessage(id: targetID, in: conversation)
            guard loaded else {
                showJumpError("Couldn’t load the replied-to message.")
                return
            }
            jump(to: targetID)
        }
    }

    /// Scrolls to a message requested from outside the chat, such as a server
    /// search result, loading it first if needed.
    private func handlePendingJumpIfNeeded() async {
        guard let request = session.takePendingMessageJump(for: conversation.id) else {
            return
        }

        if !messages.contains(where: { $0.id == request.messageID }) {
            let loaded = await session.loadMessage(
                id: request.messageID,
                in: conversation
            )
            guard loaded else {
                showJumpError("Couldn’t load that message.")
                return
            }
        }

        jump(to: request.messageID)
    }

    private func jump(to messageID: String) {
        dismissNewMessagesPill()
        hasScrolledToNewMessages = true
        pendingJumpMessageID = messageID
        highlightMessage(messageID)
    }

    private func dismissNewMessagesPill() {
        showJumpToPresent = false
        newMessagesCount = 0
    }

    private func newMessageCount(after previousID: String?) -> Int {
        guard let previousID else { return 0 }
        let previousKey = DiscordSnowflake.sortKey(previousID)
        return messages.filter {
            DiscordSnowflake.sortKey($0.id) > previousKey
        }.count
    }

    private func loadOlderMessagesIfNeeded(using proxy: ScrollViewProxy) {
        let channelID = conversation.id
        guard session.canLoadOlderMessages(for: channelID),
              let oldestID = messages.first?.id else {
            return
        }

        Task { @MainActor in
            let loaded = await session.loadOlderMessages(for: conversation)
            guard loaded else { return }

            try? await Task.sleep(nanoseconds: 100_000_000)
            proxy.scrollTo(oldestID, anchor: .top)
        }
    }

    /// Brings the New Messages divider into view once, when the chat opens on
    /// a conversation that had unread messages.
    private func scrollToNewMessages(using proxy: ScrollViewProxy) {
        guard !hasScrolledToNewMessages, newMessagesDividerID != nil else { return }
        hasScrolledToNewMessages = true

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard newMessagesDividerID != nil else { return }

            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(Self.newMessagesDividerScrollID, anchor: .top)
            }
        }
    }

    private func highlightMessage(_ messageID: String) {
        let token = UUID()
        highlightToken = token

        withAnimation(.easeOut(duration: 0.15)) {
            highlightedMessageID = messageID
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard highlightToken == token else { return }

            withAnimation(.easeInOut(duration: 0.35)) {
                highlightedMessageID = nil
            }
        }
    }

    private func showJumpError(_ text: String) {
        let token = UUID()
        jumpErrorToken = token
        jumpError = text

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard jumpErrorToken == token else { return }
            jumpError = nil
        }
    }

    private func blockAuthor(of message: DiscordMessage) {
        let userID = message.author.id
        Task { @MainActor in
            let succeeded = await session.blockUser(userID)
            if !succeeded {
                showJumpError("Couldn’t block that user.")
            }
        }
    }

    private func addFriend(from message: DiscordMessage) {
        let userID = message.author.id
        Task { @MainActor in
            let succeeded = await session.sendFriendRequest(to: userID)
            if succeeded {
                showPinConfirmation("Friend request sent.")
            } else {
                showJumpError("Couldn’t send that friend request.")
            }
        }
    }

    private func promptStartThread(for message: DiscordMessage) {
        guard canStartThread else { return }
        threadTarget = message
        threadNameDraft = ""
        showStartThreadPrompt = true
    }

    private func createThread() {
        guard !isCreatingThread, let message = threadTarget else { return }

        let name = trimmedThreadName
        guard !name.isEmpty else {
            showJumpError("Enter a thread name.")
            return
        }

        threadTarget = nil
        threadNameDraft = ""
        isCreatingThread = true

        Task { @MainActor in
            defer { isCreatingThread = false }

            do {
                let thread = try await session.createThread(
                    from: message,
                    in: conversation,
                    name: name
                )
                onOpenConversation(thread)
            } catch {
                showJumpError("Couldn’t start the thread.")
            }
        }
    }

    private func selectEmoji(_ picked: DiscordPickedEmoji, for target: EmojiPickerTarget) {
        emojiTarget = nil

        switch target {
        case .reaction(let message):
            Task { @MainActor in
                _ = await session.toggleReaction(
                    picked.value,
                    on: message,
                    in: conversation
                )
            }
        case .composer:
            let text = picked.messageText
            if draft.isEmpty {
                draft = text
            } else {
                draft += text
            }
        }
    }
}

private enum EmojiPickerTarget: Identifiable {
    case reaction(DiscordMessage)
    case composer

    var id: String {
        switch self {
        case .reaction(let message):
            return "reaction-\(message.id)"
        case .composer:
            return "composer"
        }
    }

    var title: String {
        switch self {
        case .reaction:
            return "Add Reaction"
        case .composer:
            return "Emoji"
        }
    }

    var allowsCustomEmoji: Bool {
        if case .reaction = self {
            return true
        }
        return false
    }
}

private struct DiscordMessageShareTarget: Identifiable {
    let id = UUID()
    let items: [Any]
}

private struct DiscordMessageShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: items,
            applicationActivities: nil
        )
    }

    func updateUIViewController(
        _ controller: UIActivityViewController,
        context: Context
    ) {}
}

private struct DiscordMessageLink {
    let guildID: String
    let channelID: String
    let messageID: String

    private static let discordHosts: Set<String> = [
        "discord.com",
        "www.discord.com",
        "ptb.discord.com",
        "canary.discord.com",
        "discordapp.com",
        "www.discordapp.com"
    ]

    init?(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              Self.discordHosts.contains(host) else {
            return nil
        }

        let components = url.pathComponents.filter { $0 != "/" }
        guard components.count >= 4,
              components[0].lowercased() == "channels" else {
            return nil
        }

        let guild = components[1]
        let channel = components[2]
        let message = components[3]

        guard (guild == "@me" || UInt64(guild) != nil),
              UInt64(channel) != nil,
              UInt64(message) != nil else {
            return nil
        }

        self.guildID = guild
        self.channelID = channel
        self.messageID = message
    }
}

private enum DiscordTextFormat: String, CaseIterable, Identifiable {
    case bold
    case italic
    case strikethrough
    case inlineCode
    case spoiler

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .bold:
            return "Bold"
        case .italic:
            return "Italic"
        case .strikethrough:
            return "Strikethrough"
        case .inlineCode:
            return "Inline Code"
        case .spoiler:
            return "Spoiler"
        }
    }

    var systemImage: String {
        switch self {
        case .bold:
            return "bold"
        case .italic:
            return "italic"
        case .strikethrough:
            return "strikethrough"
        case .inlineCode:
            return "chevron.left.forwardslash.chevron.right"
        case .spoiler:
            return "eye.slash"
        }
    }

    var marker: String {
        switch self {
        case .bold:
            return "**"
        case .italic:
            return "*"
        case .strikethrough:
            return "~~"
        case .inlineCode:
            return "`"
        case .spoiler:
            return "||"
        }
    }
}

private struct DiscordChatScrollKey: Equatable {
    let lastMessageID: String?
    let newMessagesDividerID: String?
}

private struct DiscordMessagePresentation: Identifiable {
    let message: DiscordMessage
    let showsHeader: Bool
    let dayLabel: String?
    let isMentioned: Bool

    var id: String {
        message.id
    }
}

private struct PendingPhoto: Identifiable {
    let id = UUID()
    let data: Data
    let image: UIImage
    let filename: String

    var mimeType: String {
        "image/jpeg"
    }
}

private struct PendingFile: Identifiable {
    let id = UUID()
    let data: Data
    let filename: String
    let mimeType: String
    let byteCount: Int
}

private struct DiscordDateDivider: View {
    let label: String

    var body: some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)

            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)
                .fixedSize()

            Rectangle()
                .fill(DiscordTheme.divider)
                .frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }
}

private struct DiscordNewMessagesDivider: View {
    var body: some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(DiscordTheme.danger)
                .frame(height: 1)

            Text("New Messages")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(DiscordTheme.danger)
                .fixedSize()

            Rectangle()
                .fill(DiscordTheme.danger)
                .frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("New Messages")
    }
}

private struct DiscordBotTag: View {
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "checkmark")
                .font(.system(size: 8, weight: .heavy))
            Text("APP")
                .font(.system(size: 10, weight: .heavy))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
        .frame(height: 15)
        .background(
            DiscordTheme.accent,
            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
        )
    }
}

private struct DiscordMessageRow: View {
    let message: DiscordMessage
    let showsHeader: Bool
    let isHighlighted: Bool
    let isMentioned: Bool
    let isOwnMessage: Bool
    let authorColor: Color?
    let replyAuthorColor: Color?
    let onOpenProfile: () -> Void
    let onOpenPhoto: (DiscordAttachment) -> Void
    let isPinned: Bool
    let onTogglePin: () -> Void
    let onReply: () -> Void
    let showsStartThread: Bool
    let onStartThread: () -> Void
    let onJumpToReply: () -> Void
    let onSave: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onOpenReactions: (DiscordReaction) -> Void
    let quickReactions: [String]
    let onQuickReact: (String) -> Void
    let onAddReaction: () -> Void
    let onCopyLink: () -> Void
    let onForward: () -> Void
    let onShare: () -> Void
    let isAuthorBlocked: Bool
    let onBlockAuthor: () -> Void
    let showsAddFriend: Bool
    let onAddFriend: () -> Void
    let onOpenLink: (URL) -> Void
    let channelName: (String) -> String?
    let onOpenChannel: (String) -> Void
    let revealedSpoilers: Set<String>
    let onRevealSpoiler: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if showsHeader {
                    Button(action: onOpenProfile) {
                        DiscordAvatar(
                            url: message.author.avatarURL,
                            name: message.author.displayName,
                            size: 40
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "View \(message.author.displayName)’s profile"
                    )
                } else {
                    Color.clear
                        .frame(width: 40, height: 1)
                }
            }
            .frame(width: 40)

            VStack(alignment: .leading, spacing: 3) {
                if let reply = message.referencedMessage {
                    Button(action: onJumpToReply) {
                        replyLine(reply)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "Jump to \(reply.author.displayName)’s message"
                    )
                } else if message.messageReference != nil {
                    Button(action: onJumpToReply) {
                        replyFallbackLine
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Jump to the replied-to message")
                }

                if showsHeader {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Button(action: onOpenProfile) {
                            Text(message.author.displayName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(authorColor ?? DiscordTheme.text)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            "View \(message.author.displayName)’s profile"
                        )

                        if message.author.bot == true {
                            DiscordBotTag()
                        }

                        if isMentioned {
                            DiscordMentionBadge()
                        }

                        Text(DiscordTimestamp.timestampLabel(message.timestamp))
                            .font(.system(size: 12))
                            .foregroundStyle(DiscordTheme.subtle)

                        Spacer(minLength: 0)
                    }
                }

                if !message.content.isEmpty {
                    DiscordMessageText(
                        content: message.content,
                        onOpenLink: onOpenLink,
                        channelName: channelName,
                        onOpenChannel: onOpenChannel,
                        spoilerScope: message.id,
                        revealedSpoilers: revealedSpoilers,
                        onRevealSpoiler: onRevealSpoiler
                    )
                }

                if let attachments = message.attachments, !attachments.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(attachments) { attachment in
                            attachmentView(attachment)
                        }
                    }
                    .padding(.top, 3)
                }

                if let embeds = message.embeds {
                    let visibleEmbeds = embeds.filter(\.hasContent)
                    if !visibleEmbeds.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(
                                Array(visibleEmbeds.enumerated()),
                                id: \.offset
                            ) { index, embed in
                                DiscordEmbedCard(
                                    embed: embed,
                                    spoilerScope: "\(message.id)-embed-\(index)",
                                    revealedSpoilers: revealedSpoilers,
                                    onRevealSpoiler: onRevealSpoiler,
                                    onOpenLink: onOpenLink,
                                    channelName: channelName,
                                    onOpenChannel: onOpenChannel
                                )
                            }
                        }
                        .padding(.top, 3)
                    }
                }

                if let reactions = message.reactions, !reactions.isEmpty {
                    reactionBar(reactions)
                        .padding(.top, 3)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, showsHeader ? 13 : 3)
        .padding(.bottom, 1)
        .background(
            isHighlighted
                ? DiscordTheme.accent.opacity(0.14)
                : (isMentioned ? DiscordTheme.accent.opacity(0.08) : Color.clear)
        )
        .overlay(alignment: .leading) {
            if isHighlighted {
                Rectangle()
                    .fill(DiscordTheme.accent)
                    .frame(width: 3)
            } else if isMentioned {
                Rectangle()
                    .fill(DiscordTheme.accent.opacity(0.55))
                    .frame(width: 3)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            if !quickReactions.isEmpty {
                ControlGroup {
                    ForEach(quickReactions, id: \.self) { emoji in
                        Button {
                            onQuickReact(emoji)
                        } label: {
                            Text(quickReactionTitle(emoji))
                        }
                        .accessibilityLabel("React with \(quickReactionTitle(emoji))")
                    }
                }
            }

            Button {
                onReply()
            } label: {
                Label("Reply", systemImage: "arrowshape.turn.up.left")
            }

            Button {
                onForward()
            } label: {
                Label("Forward Message", systemImage: "arrowshape.turn.up.right")
            }

            if showsStartThread {
                Button {
                    onStartThread()
                } label: {
                    Label("Start Thread", systemImage: DiscordConversation.threadSymbol)
                }
            }

            Button {
                onTogglePin()
            } label: {
                Label(
                    isPinned ? "Unpin Message" : "Pin Message",
                    systemImage: isPinned ? "pin.slash.fill" : "pin.fill"
                )
            }

            Button {
                onSave()
            } label: {
                Label("Save Message", systemImage: "bookmark")
            }

            if isOwnMessage {
                Button {
                    onEdit()
                } label: {
                    Label("Edit Message", systemImage: "pencil")
                }

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Delete Message", systemImage: "trash")
                }
            } else {
                if showsAddFriend {
                    Button {
                        onAddFriend()
                    } label: {
                        Label("Add Friend", systemImage: "person.fill.badge.plus")
                    }
                }

                if !isAuthorBlocked {
                    Button(role: .destructive) {
                        onBlockAuthor()
                    } label: {
                        Label("Block User", systemImage: "nosign")
                    }
                }
            }

            Button {
                onAddReaction()
            } label: {
                Label("Add Reaction", systemImage: "face.smiling")
            }

            Button {
                onCopyLink()
            } label: {
                Label("Copy Message Link", systemImage: "link")
            }

            Button {
                onShare()
            } label: {
                Label("Share Message", systemImage: "square.and.arrow.up")
            }

            if !message.content.isEmpty {
                Button {
                    UIPasteboard.general.string = message.content
                } label: {
                    Label("Copy Text", systemImage: "doc.on.doc")
                }
            }
        }
    }

    /// Custom emojis are stored as "name:id"; the menu shows just their name.
    private func quickReactionTitle(_ emoji: String) -> String {
        let parts = emoji.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2, !parts[0].isEmpty, UInt64(parts[1]) != nil {
            return String(parts[0])
        }
        return emoji
    }

    private func replyLine(_ reply: DiscordMessagePreview) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(DiscordTheme.subtle)

            DiscordAvatar(
                url: reply.author.avatarURL,
                name: reply.author.displayName,
                size: 16
            )

            Text(reply.author.displayName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(replyAuthorColor ?? DiscordTheme.muted)
                .lineLimit(1)

            let preview = reply.previewText
            if !preview.isEmpty {
                Text(preview)
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.muted.opacity(0.85))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.bottom, 1)
    }

    private var replyFallbackLine: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(DiscordTheme.subtle)

            Text("Replying to a message")
                .font(.system(size: 13))
                .foregroundStyle(DiscordTheme.muted)

            Spacer(minLength: 0)
        }
        .padding(.bottom, 1)
    }

    @ViewBuilder
    private func attachmentView(_ attachment: DiscordAttachment) -> some View {
        if let url = attachment.imageURL {
            if attachment.isSpoiler,
               !revealedSpoilers.contains(attachmentSpoilerKey(attachment)) {
                Button {
                    onRevealSpoiler(attachmentSpoilerKey(attachment))
                } label: {
                    spoilerImageCover(attachment)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reveal spoiler image")
            } else {
                Button {
                    onOpenPhoto(attachment)
                } label: {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 300, maxHeight: 340, alignment: .leading)
                                .clipShape(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                        case .empty:
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DiscordTheme.surface)

                                ProgressView()
                                    .tint(DiscordTheme.accent)
                            }
                            .frame(width: 210, height: 150)
                        case .failure:
                            attachmentFallback(attachment)
                        @unknown default:
                            attachmentFallback(attachment)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open photo \(attachment.filename)")
            }
        } else if attachment.isAudio, let url = URL(string: attachment.url) {
            DiscordVoiceAttachmentView(attachment: attachment, url: url)
        } else {
            attachmentFallback(attachment)
        }
    }

    private func attachmentSpoilerKey(_ attachment: DiscordAttachment) -> String {
        "\(message.id)-attachment-\(attachment.id)"
    }

    private func spoilerImageCover(_ attachment: DiscordAttachment) -> some View {
        let size = spoilerImageCoverSize(attachment)

        return ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(DiscordTheme.selected)

            VStack(spacing: 5) {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 18, weight: .semibold))

                Text("SPOILER")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(DiscordTheme.muted)
        }
        .frame(width: size.width, height: size.height)
    }

    private func spoilerImageCoverSize(_ attachment: DiscordAttachment) -> CGSize {
        guard let width = attachment.width,
              let height = attachment.height,
              width > 0,
              height > 0 else {
            return CGSize(width: 210, height: 150)
        }

        let maxWidth: CGFloat = 300
        let maxHeight: CGFloat = 340
        let ratio = min(
            maxWidth / CGFloat(width),
            maxHeight / CGFloat(height)
        )
        return CGSize(
            width: max(120, CGFloat(width) * ratio),
            height: max(90, CGFloat(height) * ratio)
        )
    }

    private func attachmentFallback(_ attachment: DiscordAttachment) -> some View {
        HStack(spacing: 8) {
            Image(systemName: attachment.isImage ? "photo" : "paperclip")
                .font(.system(size: 14, weight: .semibold))

            Text(attachment.filename)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(DiscordTheme.text)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }

    private func reactionBar(_ reactions: [DiscordReaction]) -> some View {
        HStack(spacing: 5) {
            ForEach(reactions) { reaction in
                Button {
                    onOpenReactions(reaction)
                } label: {
                    HStack(spacing: 4) {
                        reactionEmoji(reaction.emoji)

                        Text("\(reaction.count)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(
                                reaction.me ? DiscordTheme.text : DiscordTheme.muted
                            )
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(
                        reaction.me
                            ? DiscordTheme.accent.opacity(0.25)
                            : DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(
                                reaction.me ? DiscordTheme.accent : Color.clear,
                                lineWidth: 1
                            )
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    "\(reaction.emoji.display), \(reaction.count) reactions"
                )
                .accessibilityHint("Shows who reacted")
            }

            Button {
                onAddReaction()
            } label: {
                Image(systemName: "face.smiling")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.muted)
                    .frame(width: 30, height: 24)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add reaction")
        }
    }

    @ViewBuilder
    private func reactionEmoji(_ emoji: DiscordEmoji) -> some View {
        if let url = emoji.imageURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image
                        .resizable()
                        .scaledToFit()
                } else {
                    Text(emoji.display)
                        .font(.system(size: 15))
                }
            }
            .frame(width: 17, height: 17)
        } else {
            Text(emoji.display)
                .font(.system(size: 15))
        }
    }
}

struct DiscordMessageText: View {
    let content: String
    let onOpenLink: (URL) -> Void
    var fontSize: CGFloat = 16
    var textColor: Color = DiscordTheme.text
    var channelName: ((String) -> String?)? = nil
    var onOpenChannel: ((String) -> Void)? = nil
    var spoilerScope: String = ""
    var revealedSpoilers: Set<String> = []
    var onRevealSpoiler: ((String) -> Void)? = nil

    private static let spoilerPattern = try! NSRegularExpression(
        pattern: "\\|\\|(.+?)\\|\\|",
        options: [.dotMatchesLineSeparators]
    )
    private static let channelMentionPattern = try! NSRegularExpression(
        pattern: "<#(\\d+)>"
    )

    var body: some View {
        let processed = Self.process(content)

        Group {
            if let attributed = attributedString(for: processed) {
                Text(attributed)
            } else {
                Text(processed)
            }
        }
        .font(.system(size: fontSize))
        .foregroundStyle(textColor)
        .tint(DiscordTheme.accent)
        .lineSpacing(3)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.openURL, OpenURLAction { url in
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "uno-spoiler" {
                if let key = url.pathComponents.last, !key.isEmpty, key != "/" {
                    onRevealSpoiler?(key)
                }
                return .handled
            }
            if scheme == "uno-channel" {
                if let id = url.pathComponents.last, !id.isEmpty, id != "/" {
                    onOpenChannel?(id)
                }
                return .handled
            }
            if scheme == "http" || scheme == "https" {
                onOpenLink(url)
                return .handled
            }
            return .systemAction
        })
    }

    private func attributedString(for processed: String) -> AttributedString? {
        let fullRange = NSRange(processed.startIndex..., in: processed)
        let matches = Self.spoilerPattern.matches(
            in: processed,
            options: [],
            range: fullRange
        )

        if matches.isEmpty {
            return Self.attributedSegment(for: processed, channelName: channelName)
        }

        var result = AttributedString()
        var cursor = processed.startIndex

        for (index, match) in matches.enumerated() {
            guard let matchRange = Range(match.range, in: processed),
                  let innerRange = Range(match.range(at: 1), in: processed) else {
                continue
            }

            if cursor < matchRange.lowerBound {
                let segment = String(processed[cursor..<matchRange.lowerBound])
                if let attributed = Self.attributedSegment(
                    for: segment,
                    channelName: channelName
                ) {
                    result += attributed
                }
            }

            let inner = String(processed[innerRange])
            let key = "\(spoilerScope)-spoiler-\(index)"
            let isRevealed = revealedSpoilers.contains(key) || onRevealSpoiler == nil

            if isRevealed {
                if let attributed = Self.attributedSegment(
                    for: inner,
                    channelName: channelName
                ) {
                    result += attributed
                } else {
                    result += AttributedString(inner)
                }
            } else {
                let masked = String(inner.map { character in
                    character == "\n" ? "\n" : "\u{00A0}"
                })
                var hidden = AttributedString(masked)
                if !hidden.characters.isEmpty {
                    let range = hidden.startIndex..<hidden.endIndex
                    hidden[range].backgroundColor = DiscordTheme.selected
                    hidden[range].foregroundColor = DiscordTheme.selected
                    if let url = URL(string: "uno-spoiler://reveal/\(key)") {
                        hidden[range].link = url
                    }
                }
                result += hidden
            }

            cursor = matchRange.upperBound
        }

        if cursor < processed.endIndex {
            let segment = String(processed[cursor...])
            if let attributed = Self.attributedSegment(
                for: segment,
                channelName: channelName
            ) {
                result += attributed
            }
        }

        return result
    }

    private static func attributedSegment(
        for segment: String,
        channelName: ((String) -> String?)?
    ) -> AttributedString? {
        guard !segment.isEmpty else { return AttributedString() }

        let fullRange = NSRange(segment.startIndex..., in: segment)
        let mentionMatches = channelMentionPattern.matches(
            in: segment,
            options: [],
            range: fullRange
        )

        if mentionMatches.isEmpty {
            return parseSegment(segment)
        }

        var prepared = ""
        var mentions: [(token: String, id: String, name: String)] = []
        var cursor = segment.startIndex
        var index = 0

        for match in mentionMatches {
            guard let matchRange = Range(match.range, in: segment),
                  let idRange = Range(match.range(at: 1), in: segment) else {
                continue
            }

            prepared += segment[cursor..<matchRange.lowerBound]

            let channelID = String(segment[idRange])
            let token = "\u{E000}\(index)\u{E001}"
            let resolved = (channelName?(channelID) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = "#\(resolved.isEmpty ? "channel" : resolved)"
            mentions.append((token, channelID, displayName))
            prepared += token

            cursor = matchRange.upperBound
            index += 1
        }

        prepared += segment[cursor...]

        var attributed = parseSegment(prepared)
        for mention in mentions {
            replaceChannelMention(mention, in: &attributed)
        }
        return attributed
    }

    private static func parseSegment(_ segment: String) -> AttributedString {
        var attributed: AttributedString
        if let markdown = try? AttributedString(
            markdown: segment,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            attributed = markdown
        } else {
            attributed = AttributedString(segment)
        }

        linkifyBareURLs(in: &attributed)
        return attributed
    }

    private static func replaceChannelMention(
        _ mention: (token: String, id: String, name: String),
        in attributed: inout AttributedString
    ) {
        let plain = String(attributed.characters)
        guard let tokenRange = plain.range(of: mention.token) else { return }

        let startOffset = plain.distance(
            from: plain.startIndex,
            to: tokenRange.lowerBound
        )
        let endOffset = plain.distance(
            from: plain.startIndex,
            to: tokenRange.upperBound
        )
        let characters = attributed.characters
        guard let start = characters.index(
            characters.startIndex,
            offsetBy: startOffset,
            limitedBy: characters.endIndex
        ),
              let end = characters.index(
                  characters.startIndex,
                  offsetBy: endOffset,
                  limitedBy: characters.endIndex
              ) else {
            return
        }

        var replacement = AttributedString(mention.name)
        if let url = URL(string: "uno-channel://open/\(mention.id)") {
            replacement.link = url
        }
        attributed.replaceSubrange(start..<end, with: replacement)
    }

    private static func process(_ content: String) -> String {
        content.discordSanitizedText(preservingChannelMentions: true)
    }

    private static func linkifyBareURLs(in attributed: inout AttributedString) {
        let plain = String(attributed.characters)
        guard !plain.isEmpty,
              let detector = try? NSDataDetector(
                  types: NSTextCheckingResult.CheckingType.link.rawValue
              ) else {
            return
        }

        let fullRange = NSRange(plain.startIndex..., in: plain)
        let matches = detector.matches(in: plain, options: [], range: fullRange)
        guard !matches.isEmpty else { return }

        let characters = attributed.characters
        for match in matches {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let stringRange = Range(match.range, in: plain) else {
                continue
            }

            let startOffset = plain.distance(
                from: plain.startIndex,
                to: stringRange.lowerBound
            )
            let endOffset = plain.distance(
                from: plain.startIndex,
                to: stringRange.upperBound
            )
            guard endOffset > startOffset,
                  let start = characters.index(
                      characters.startIndex,
                      offsetBy: startOffset,
                      limitedBy: characters.endIndex
                  ),
                  let end = characters.index(
                      characters.startIndex,
                      offsetBy: endOffset,
                      limitedBy: characters.endIndex
                  ) else {
                continue
            }

            let range = start..<end
            if attributed[range].link == nil {
                attributed[range].link = url
            }
        }
    }
}
