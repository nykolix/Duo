import PhotosUI
import SwiftUI
import UIKit

struct DiscordProfileTarget: Identifiable {
    let user: DiscordUser
    let guildID: String?

    var id: String {
        "\(guildID ?? "direct")-\(user.id)"
    }
}

struct DiscordMemberProfileSheet: View {
    @ObservedObject private var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guildID: String?
    let user: DiscordUser
    let initialMember: DiscordGuildMember?
    let initialRoles: [DiscordRole]
    let onOpenConversation: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var member: DiscordGuildMember?
    @State private var roles: [DiscordRole]
    @State private var profile: DiscordUserProfile?
    @State private var isLoading = false
    @State private var detailsUnavailable = false
    @State private var rolesUnavailable = false
    @State private var showsAvatarViewer = false
    @State private var showsShareSheet = false
    @State private var selectedAvatarItem: PhotosPickerItem?
    @State private var isUpdatingAvatar = false
    @State private var avatarError: String?
    @State private var copyNotice: String?
    @State private var copyNoticeToken = UUID()
    @State private var confirmBlock = false
    @State private var confirmRemoveFriend = false
    @State private var updatingRelationshipAction: String?
    @State private var actionError: String?
    @State private var actionConfirmation: String?
    @State private var isOpeningMessage = false
    @State private var messageError: String?
    @State private var note = ""
    @State private var savedNote = ""
    @State private var isLoadingNote = true
    @State private var isSavingNote = false
    @State private var noteError: String?

    init(
        session: DiscordSession,
        guildID: String?,
        user: DiscordUser,
        initialMember: DiscordGuildMember? = nil,
        initialRoles: [DiscordRole] = [],
        onOpenConversation: @escaping (DiscordConversation) -> Void
    ) {
        _session = ObservedObject(wrappedValue: session)
        self.guildID = guildID
        self.user = user
        self.initialMember = initialMember
        self.initialRoles = initialRoles
        self.onOpenConversation = onOpenConversation
        _member = State(initialValue: initialMember)
        _roles = State(initialValue: initialRoles)
    }

    private var displayUser: DiscordUser {
        if let member {
            return member.user
        }
        if let initialMember {
            return initialMember.user
        }
        if user.id == session.user?.id, let current = session.user {
            return current
        }
        return user
    }

    private var displayName: String {
        if let member {
            return member.displayName
        }
        if let initialMember {
            return initialMember.displayName
        }
        return user.displayName
    }

    private var memberRoles: [DiscordRole] {
        (member?.roles ?? initialMember?.roles ?? [])
            .compactMap { roleID in roles.first(where: { $0.id == roleID }) }
            .sorted { lhs, rhs in
                let lhsPosition = lhs.position ?? 0
                let rhsPosition = rhs.position ?? 0
                if lhsPosition != rhsPosition {
                    return lhsPosition > rhsPosition
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                    == .orderedAscending
            }
    }

    private var joinedDate: Date? {
        member?.joinedDate ?? initialMember?.joinedDate
    }

    private var joinedLabel: String {
        guard let joinedDate else { return "Unknown" }
        return joinedDate.formatted(.dateTime.year().month(.wide).day())
    }

    private var presence: DiscordUserPresence? {
        session.presence(for: displayUser.id)
    }

    private var isBlocked: Bool {
        session.isUserBlocked(displayUser.id)
    }

    private var isFriend: Bool {
        session.isUserFriend(displayUser.id)
    }

    private var isOwnProfile: Bool {
        displayUser.id == session.user?.id
    }

    private var hasSentFriendRequest: Bool {
        session.isUserFriendRequestPending(displayUser.id)
    }

    private var trimmedNote: String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasNoteChanges: Bool {
        trimmedNote != savedNote
    }

    private var badges: [DiscordProfileBadge] {
        var result: [DiscordProfileBadge] = []
        let flags = displayUser.publicFlags ?? 0

        if (displayUser.premiumType ?? 0) > 0 {
            result.append(
                DiscordProfileBadge(
                    id: "nitro",
                    title: "Nitro",
                    systemImage: "sparkles",
                    color: Color(hex: 0xFF73FA)
                )
            )
        }
        if flags & (1 << 0) != 0 {
            result.append(
                DiscordProfileBadge(
                    id: "staff",
                    title: "Staff",
                    systemImage: "star.fill",
                    color: DiscordTheme.accent
                )
            )
        }
        if flags & (1 << 1) != 0 {
            result.append(
                DiscordProfileBadge(
                    id: "partner",
                    title: "Partner",
                    systemImage: "handshake.fill",
                    color: DiscordTheme.accent
                )
            )
        }
        if flags & (1 << 2) != 0 ||
            flags & (1 << 6) != 0 ||
            flags & (1 << 7) != 0 ||
            flags & (1 << 8) != 0 {
            result.append(
                DiscordProfileBadge(
                    id: "hypesquad",
                    title: "HypeSquad",
                    systemImage: "bolt.fill",
                    color: Color(hex: 0xEB459E)
                )
            )
        }
        if flags & (1 << 3) != 0 || flags & (1 << 14) != 0 {
            result.append(
                DiscordProfileBadge(
                    id: "bug-hunter",
                    title: "Bug Hunter",
                    systemImage: "ladybug.fill",
                    color: DiscordTheme.green
                )
            )
        }
        if flags & (1 << 9) != 0 {
            result.append(
                DiscordProfileBadge(
                    id: "early-supporter",
                    title: "Early Supporter",
                    systemImage: "heart.fill",
                    color: Color(hex: 0xEB459E)
                )
            )
        }
        if flags & (1 << 17) != 0 {
            result.append(
                DiscordProfileBadge(
                    id: "verified-developer",
                    title: "Verified Developer",
                    systemImage: "checkmark.seal.fill",
                    color: DiscordTheme.accent
                )
            )
        }
        if flags & (1 << 18) != 0 {
            result.append(
                DiscordProfileBadge(
                    id: "moderator",
                    title: "Moderator",
                    systemImage: "shield.checkered",
                    color: DiscordTheme.yellow
                )
            )
        }
        if flags & (1 << 22) != 0 {
            result.append(
                DiscordProfileBadge(
                    id: "active-developer",
                    title: "Active Developer",
                    systemImage: "hammer.fill",
                    color: DiscordTheme.green
                )
            )
        }
        if displayUser.bot == true {
            result.append(
                DiscordProfileBadge(
                    id: "bot",
                    title: "Bot",
                    systemImage: "cpu",
                    color: DiscordTheme.accent
                )
            )
        }

        return result
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        profileHeader

                        if displayUser.id != session.user?.id {
                            messageAction
                        }

                        noteCard

                        if let bio = profile?.bio {
                            bioCard(bio)
                        }

                        detailsCard

                        if let profile {
                            mutualServersCard(profile)

                            if profile.mutualFriends != nil {
                                mutualFriendsCard(profile)
                            }
                        }

                        blockAction
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Profile")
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
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .fullScreenCover(isPresented: $showsAvatarViewer) {
            DiscordAvatarViewerView(
                user: displayUser,
                name: displayName
            )
        }
        .sheet(isPresented: $showsShareSheet) {
            if let url = profileShareURL {
                DiscordProfileShareSheet(url: url)
            }
        }
        .confirmationDialog(
            "Block \(displayName)?",
            isPresented: $confirmBlock,
            titleVisibility: .visible
        ) {
            Button("Block", role: .destructive) {
                block()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won’t see each other’s messages or be able to message each other.")
        }
        .confirmationDialog(
            "Remove \(displayName)?",
            isPresented: $confirmRemoveFriend,
            titleVisibility: .visible
        ) {
            Button("Remove Friend", role: .destructive) {
                removeFriend()
            }

            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They’ll be removed from your friends list.")
        }
        .task {
            await session.loadRelationships()
        }
        .task {
            await loadNote()
        }
        .task {
            if let guildID {
                session.subscribeToPresence(
                    guildID: guildID,
                    userIDs: [user.id]
                )
            }
            await loadProfile()
        }
        .task {
            await load()
        }
        .onChange(of: selectedAvatarItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                await updateAvatar(from: item)
            }
        }
    }

    private var profileAccentColor: Color? {
        guard let accent = profile?.accentColor,
              accent > 0,
              accent <= 0xFFFFFF else {
            return nil
        }
        return Color(hex: UInt32(accent))
    }

    private var profileBannerURL: URL? {
        guard let banner = profile?.banner, !banner.isEmpty else { return nil }
        return DiscordCDN.userBannerURL(userID: displayUser.id, banner: banner)
    }

    private var hasProfileBannerAppearance: Bool {
        profileBannerURL != nil || profileAccentColor != nil
    }

    private var avatarButton: some View {
        Button {
            showsAvatarViewer = true
        } label: {
            DiscordAvatar(
                url: displayUser.avatarURL,
                name: displayName,
                size: 84,
                status: presence?.status ?? .offline
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("View \(displayName)’s avatar full screen")
    }

    private var profileHeader: some View {
        VStack(spacing: 10) {
            if hasProfileBannerAppearance {
                ZStack(alignment: .bottom) {
                    profileBannerBackdrop
                        .frame(maxWidth: .infinity)
                        .frame(height: 112)
                        .clipShape(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )

                    avatarButton
                        .background {
                            Circle()
                                .stroke(DiscordTheme.sidebar, lineWidth: 4)
                        }
                        .offset(y: 34)
                }
                .padding(.bottom, 34)
            } else {
                avatarButton
            }

            Text(displayName)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(
                    DiscordRoleColor.color(for: memberRoles) ?? DiscordTheme.text
                )
                .lineLimit(1)
                .multilineTextAlignment(.center)

            Text("@\(displayUser.username)")
                .font(.system(size: 14))
                .foregroundStyle(DiscordTheme.muted)
                .lineLimit(1)

            if let statusText = presence?.statusText, !statusText.isEmpty {
                HStack(spacing: 6) {
                    Circle()
                        .fill((presence?.status ?? .offline).color)
                        .frame(width: 8, height: 8)

                    Text(statusText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .accessibilityElement(children: .combine)
                .accessibilityLabel(statusText)
            }

            if let tag = displayUser.primaryGuild?.displayTag {
                DiscordTagBadge(tag: tag)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var messageAction: some View {
        VStack(spacing: 8) {
            Button {
                openMessage()
            } label: {
                HStack(spacing: 8) {
                    if isOpeningMessage {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "bubble.left.fill")
                            .font(.system(size: 14, weight: .semibold))
                    }

                    Text("Message")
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
            .disabled(isOpeningMessage)
            .accessibilityLabel("Message")

            if let messageError {
                Text(messageError)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DiscordTheme.danger)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func openMessage() {
        guard !isOpeningMessage else { return }

        let target = displayUser
        messageError = nil

        if let existing = session.dmConversations.first(where: {
            $0.kind == .directMessage && $0.recipientID == target.id
        }) {
            onOpenConversation(existing)
            dismiss()
            return
        }

        isOpeningMessage = true
        Task { @MainActor in
            do {
                let conversation = try await session.startDirectMessage(with: target)
                isOpeningMessage = false
                onOpenConversation(conversation)
                dismiss()
            } catch {
                isOpeningMessage = false
                messageError = "Couldn’t open a message with \(displayName)."
            }
        }
    }

    @ViewBuilder
    private var profileBannerBackdrop: some View {
        let fallback = profileAccentColor ?? DiscordTheme.selected

        if let url = profileBannerURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                case .empty, .failure:
                    fallback
                @unknown default:
                    fallback
                }
            }
        } else {
            fallback
        }
    }

    private func bioCard(_ bio: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("About Me")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            Text(bio)
                .font(.system(size: 14))
                .foregroundStyle(DiscordTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
    }

    private func mutualServersCard(_ profile: DiscordUserProfile) -> some View {
        let guilds = profile.mutualGuilds ?? []

        return VStack(alignment: .leading, spacing: 10) {
            Text("Mutual Servers")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            if guilds.isEmpty {
                Text("No mutual servers")
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.muted)
            } else {
                VStack(spacing: 8) {
                    ForEach(guilds) { guild in
                        mutualServerRow(guild)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
    }

    private func mutualFriendsCard(_ profile: DiscordUserProfile) -> some View {
        let friends = profile.mutualFriends ?? []

        return VStack(alignment: .leading, spacing: 10) {
            Text("Mutual Friends")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            if friends.isEmpty {
                Text("No mutual friends")
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.muted)
            } else {
                VStack(spacing: 8) {
                    ForEach(friends) { friend in
                        mutualFriendRow(friend)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
    }

    private func mutualFriendRow(_ friend: DiscordUser) -> some View {
        HStack(spacing: 10) {
            DiscordAvatar(
                url: friend.avatarURL,
                name: friend.displayName,
                size: 36
            )

            Text(friend.displayName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(friend.displayName)
    }

    private func mutualServerRow(_ guild: DiscordMutualGuild) -> some View {
        let resolved = session.guilds.first(where: { $0.id == guild.id })
        let name = resolved?.name ?? "Server"

        return HStack(spacing: 10) {
            DiscordGuildIconView(
                url: resolved?.iconURL,
                name: name,
                size: 36,
                cornerRadius: 12
            )

            Text(name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
    }

    @MainActor
    private func loadProfile() async {
        guard profile == nil else { return }

        do {
            profile = try await session.userProfile(userID: user.id)
        } catch {
            profile = nil
        }
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Note")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            if isLoadingNote {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(DiscordTheme.accent)

                    Text("Loading note…")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)

                    Spacer(minLength: 0)
                }
            } else {
                TextField(
                    "",
                    text: $note,
                    prompt: Text("Add a private note only you can see")
                        .foregroundStyle(DiscordTheme.subtle),
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(DiscordTheme.text)
                .tint(DiscordTheme.accent)
                .lineLimit(1...6)
                .disabled(isSavingNote)

                if hasNoteChanges || !savedNote.isEmpty {
                    HStack(spacing: 8) {
                        if hasNoteChanges {
                            Button {
                                saveNote()
                            } label: {
                                HStack(spacing: 6) {
                                    if isSavingNote {
                                        ProgressView()
                                            .tint(.white)
                                    }

                                    Text(isSavingNote ? "Saving…" : "Save")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 34)
                                .background(
                                    DiscordTheme.accent,
                                    in: RoundedRectangle(
                                        cornerRadius: 10,
                                        style: .continuous
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(isSavingNote)
                            .accessibilityLabel("Save note")
                        }

                        if !savedNote.isEmpty {
                            Button {
                                clearNote()
                            } label: {
                                Text("Clear")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.muted)
                                    .padding(.horizontal, 14)
                                    .frame(height: 34)
                                    .background(
                                        DiscordTheme.selected,
                                        in: RoundedRectangle(
                                            cornerRadius: 10,
                                            style: .continuous
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(isSavingNote)
                            .accessibilityLabel("Clear note")
                        }

                        Spacer(minLength: 0)
                    }
                }

                if let noteError {
                    Text(noteError)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiscordTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
    }

    @MainActor
    private func loadNote() async {
        guard isLoadingNote else { return }

        let loaded = await session.userNote(for: displayUser.id)
        note = loaded
        savedNote = loaded
        isLoadingNote = false
    }

    private func saveNote() {
        guard !isSavingNote else { return }

        let text = trimmedNote
        isSavingNote = true
        noteError = nil

        let userID = displayUser.id
        Task { @MainActor in
            let succeeded = await session.setUserNote(text, for: userID)
            isSavingNote = false
            if succeeded {
                note = text
                savedNote = text
            } else {
                noteError = "Couldn’t save your note."
            }
        }
    }

    private func clearNote() {
        guard !isSavingNote else { return }

        isSavingNote = true
        noteError = nil

        let userID = displayUser.id
        Task { @MainActor in
            let succeeded = await session.setUserNote("", for: userID)
            isSavingNote = false
            if succeeded {
                note = ""
                savedNote = ""
            } else {
                noteError = "Couldn’t clear your note."
            }
        }
    }

    private var profileShareURL: URL? {
        URL(string: "https://discord.com/users/\(displayUser.id)")
    }

    private func copyUserID() {
        let userID = displayUser.id
        guard !userID.isEmpty else { return }

        UIPasteboard.general.string = userID
        let token = UUID()
        copyNoticeToken = token
        copyNotice = "User ID copied"

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard copyNoticeToken == token else { return }
            copyNotice = nil
        }
    }

    private var changeAvatarAction: some View {
        VStack(spacing: 8) {
            if isUpdatingAvatar {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(DiscordTheme.text)

                    Text("Uploading…")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(DiscordTheme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(DiscordTheme.divider, lineWidth: 1)
                }
                .accessibilityLabel("Uploading avatar")
            } else {
                PhotosPicker(
                    selection: $selectedAvatarItem,
                    matching: .images
                ) {
                    HStack(spacing: 8) {
                        Image(systemName: "camera")
                            .font(.system(size: 14, weight: .semibold))

                        Text("Change Avatar")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(DiscordTheme.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(DiscordTheme.divider, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Change Avatar")
            }

            if let avatarError {
                Text(avatarError)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DiscordTheme.danger)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @MainActor
    private func updateAvatar(from item: PhotosPickerItem) async {
        guard !isUpdatingAvatar else { return }

        isUpdatingAvatar = true
        avatarError = nil

        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                avatarError = "Couldn’t load that photo."
                isUpdatingAvatar = false
                selectedAvatarItem = nil
                return
            }

            let succeeded = await session.changeAvatar(with: image)
            isUpdatingAvatar = false
            selectedAvatarItem = nil
            if !succeeded {
                avatarError = "Couldn’t change your avatar."
            }
        } catch {
            avatarError = "Couldn’t load that photo."
            isUpdatingAvatar = false
            selectedAvatarItem = nil
        }
    }

    private var blockAction: some View {
        VStack(spacing: 10) {
            Button {
                showsShareSheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))

                    Text("Share Profile")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(DiscordTheme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(DiscordTheme.divider, lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .disabled(profileShareURL == nil)
            .accessibilityLabel("Share Profile")

            Button {
                copyUserID()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 14, weight: .semibold))

                    Text("Copy User ID")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(DiscordTheme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(DiscordTheme.divider, lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copy User ID")

            if let copyNotice {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DiscordTheme.green)

                    Text(copyNotice)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiscordTheme.green)
                }
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(copyNotice)
            }

            if isOwnProfile {
                changeAvatarAction
            }

            if isFriend {
                relationshipButton(
                    title: "Remove Friend",
                    systemImage: "person.fill.xmark",
                    tint: DiscordTheme.danger,
                    isDestructive: true
                ) {
                    confirmRemoveFriend = true
                }
            } else if !isBlocked, !isOwnProfile {
                if hasSentFriendRequest {
                    relationshipStatusRow(
                        title: "Friend Request Sent",
                        systemImage: "checkmark.circle.fill",
                        tint: DiscordTheme.green
                    )
                } else {
                    relationshipButton(
                        title: "Add Friend",
                        systemImage: "person.fill.badge.plus",
                        tint: DiscordTheme.accent,
                        isDestructive: false
                    ) {
                        addFriend()
                    }
                }
            }

            relationshipButton(
                title: isBlocked ? "Unblock User" : "Block User",
                systemImage: isBlocked
                    ? "person.crop.circle.badge.checkmark"
                    : "nosign",
                tint: isBlocked ? DiscordTheme.text : DiscordTheme.danger,
                isDestructive: !isBlocked
            ) {
                if isBlocked {
                    unblock()
                } else {
                    confirmBlock = true
                }
            }

            if let actionConfirmation {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DiscordTheme.green)

                    Text(actionConfirmation)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiscordTheme.green)
                }
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(actionConfirmation)
            }

            if let actionError {
                Text(actionError)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(DiscordTheme.danger)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func relationshipStatusRow(
        title: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))

            Text(title)
                .font(.system(size: 15, weight: .semibold))
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    private func relationshipButton(
        title: String,
        systemImage: String,
        tint: Color,
        isDestructive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isBusy = updatingRelationshipAction == title

        return Button(action: action) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView()
                        .tint(tint)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 14, weight: .semibold))
                }

                Text(title)
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                DiscordTheme.surface,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        isDestructive
                            ? DiscordTheme.danger.opacity(0.4)
                            : DiscordTheme.divider,
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .disabled(updatingRelationshipAction != nil)
        .accessibilityLabel(title)
    }

    private func addFriend() {
        guard updatingRelationshipAction == nil else { return }

        updatingRelationshipAction = "Add Friend"
        actionError = nil
        actionConfirmation = nil

        let userID = displayUser.id
        Task { @MainActor in
            let succeeded = await session.sendFriendRequest(to: userID)
            updatingRelationshipAction = nil
            if succeeded {
                actionConfirmation = "Friend request sent."
            } else {
                actionError = "Couldn’t send that friend request."
            }
        }
    }

    private func block() {
        guard updatingRelationshipAction == nil else { return }

        updatingRelationshipAction = "Block User"
        actionError = nil
        actionConfirmation = nil

        let userID = displayUser.id
        Task { @MainActor in
            let succeeded = await session.blockUser(userID)
            updatingRelationshipAction = nil
            if !succeeded {
                actionError = "Couldn’t block that user."
            }
        }
    }

    private func unblock() {
        guard updatingRelationshipAction == nil else { return }

        updatingRelationshipAction = "Unblock User"
        actionError = nil
        actionConfirmation = nil

        let userID = displayUser.id
        Task { @MainActor in
            let succeeded = await session.unblockUser(userID)
            updatingRelationshipAction = nil
            if !succeeded {
                actionError = "Couldn’t unblock that user."
            }
        }
    }

    private func removeFriend() {
        guard updatingRelationshipAction == nil else { return }

        updatingRelationshipAction = "Remove Friend"
        actionError = nil
        actionConfirmation = nil

        let userID = displayUser.id
        Task { @MainActor in
            let succeeded = await session.removeFriend(userID)
            updatingRelationshipAction = nil
            if !succeeded {
                actionError = "Couldn’t remove that friend."
            }
        }
    }

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !badges.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Badges")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)

                    LazyVGrid(
                        columns: [
                            GridItem(.adaptive(minimum: 100), spacing: 6, alignment: .leading)
                        ],
                        alignment: .leading,
                        spacing: 6
                    ) {
                        ForEach(badges) { badge in
                            DiscordProfileBadgePill(badge: badge)
                        }
                    }
                }

                Rectangle()
                    .fill(DiscordTheme.divider)
                    .frame(height: 1)
            }

            if isLoading, member == nil {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(DiscordTheme.accent)

                    Text("Loading member details…")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)

                    Spacer(minLength: 0)
                }
            } else if member != nil || initialMember != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Roles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)

                    if rolesUnavailable {
                        Text("Roles unavailable")
                            .font(.system(size: 13))
                            .foregroundStyle(DiscordTheme.muted)
                    } else if memberRoles.isEmpty {
                        Text("No roles")
                            .font(.system(size: 13))
                            .foregroundStyle(DiscordTheme.muted)
                    } else {
                        LazyVGrid(
                            columns: [
                                GridItem(.adaptive(minimum: 86), spacing: 6, alignment: .leading)
                            ],
                            alignment: .leading,
                            spacing: 6
                        ) {
                            ForEach(memberRoles) { role in
                                DiscordMemberRolePill(role: role)
                            }
                        }
                    }
                }

                Rectangle()
                    .fill(DiscordTheme.divider)
                    .frame(height: 1)

                HStack {
                    Text("Joined")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)

                    Spacer()

                    Text(joinedLabel)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiscordTheme.text)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.questionmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)

                    Text("Member details unavailable.")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(16)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
    }

    @MainActor
    private func load() async {
        guard let guildID else {
            if member == nil, initialMember == nil {
                detailsUnavailable = true
            }
            isLoading = false
            return
        }

        guard member == nil else {
            isLoading = false
            return
        }

        isLoading = true
        detailsUnavailable = false
        rolesUnavailable = false

        do {
            let loaded = try await session.guildMember(
                guildID: guildID,
                userID: user.id
            )
            member = loaded

            do {
                let loadedRoles = try await session.guildRoles(guildID: guildID)
                roles = loadedRoles
            } catch {
                rolesUnavailable = true
            }
        } catch {
            detailsUnavailable = true
        }

        isLoading = false
    }
}

private struct DiscordProfileBadge: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let color: Color
}

private struct DiscordProfileBadgePill: View {
    let badge: DiscordProfileBadge

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: badge.systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(badge.color)

            Text(badge.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(
            badge.color.opacity(0.16),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(badge.color.opacity(0.35), lineWidth: 1)
        }
        .accessibilityLabel(badge.title)
    }
}

private struct DiscordProfileShareSheet: UIViewControllerRepresentable {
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
