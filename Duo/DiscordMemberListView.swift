import SwiftUI

struct DiscordMemberListView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guildID: String
    let onOpenConversation: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var members: [DiscordGuildMember] = []
    @State private var roles: [String: DiscordRole] = [:]
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var selectedMember: DiscordGuildMember?
    @State private var pendingConversation: DiscordConversation?
    @State private var selectedRoleID: String?

    private var searchQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var selectableRoles: [DiscordRole] {
        roles.values
            .filter { $0.id != guildID }
            .sorted { lhs, rhs in
                let lhsPosition = lhs.position ?? 0
                let rhsPosition = rhs.position ?? 0
                if lhsPosition != rhsPosition {
                    return lhsPosition > rhsPosition
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    private var selectedRoleName: String? {
        guard let selectedRoleID else { return nil }
        return roles[selectedRoleID]?.name
    }

    private var filteredMembers: [DiscordGuildMember] {
        var result = members

        if let selectedRoleID {
            result = result.filter { member in
                (member.roles ?? []).contains(selectedRoleID)
            }
        }

        guard !searchQuery.isEmpty else { return result }

        let text = searchQuery
        return result.filter { member in
            member.displayName.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || member.user.username.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    private var emptyResultsMessage: String {
        if let selectedRoleID {
            let name = roles[selectedRoleID]?.name ?? "that role"
            if !searchQuery.isEmpty {
                return "No members with “\(name)” match “\(searchQuery)”."
            }
            return "No members have the role “\(name)”."
        }
        return "No members match “\(searchQuery)”."
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                VStack(spacing: 0) {
                    if !selectableRoles.isEmpty {
                        roleFilterBar
                    }

                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Members")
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
        .sheet(
            item: $selectedMember,
            onDismiss: {
                guard let conversation = pendingConversation else { return }
                pendingConversation = nil
                onOpenConversation(conversation)
                dismiss()
            }
        ) { member in
            DiscordMemberProfileSheet(
                session: session,
                guildID: guildID,
                user: member.user,
                initialMember: member,
                initialRoles: roles(for: member),
                onOpenConversation: { conversation in
                    pendingConversation = conversation
                    selectedMember = nil
                }
            )
        }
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
        } else if members.isEmpty {
            Text("No members to show.")
                .font(.subheadline)
                .foregroundStyle(DiscordTheme.muted)
        } else if filteredMembers.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: selectedRoleID != nil ? "person.2" : "magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(DiscordTheme.subtle)

                Text(emptyResultsMessage)
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
        } else {
            List {
                ForEach(filteredMembers) { member in
                    Button {
                        selectedMember = member
                    } label: {
                        DiscordMemberListRow(
                            member: member,
                            roles: roles(for: member),
                            presence: session.presence(for: member.user.id)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(DiscordTheme.sidebar)
                    .listRowSeparatorTint(DiscordTheme.divider)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(DiscordTheme.sidebar)
        }
    }

    private var roleFilterBar: some View {
        HStack(spacing: 8) {
            Menu {
                Button {
                    selectedRoleID = nil
                } label: {
                    Label(
                        "All Members",
                        systemImage: selectedRoleID == nil ? "checkmark" : "person.2"
                    )
                }

                Divider()

                ForEach(selectableRoles) { role in
                    Button {
                        selectedRoleID = role.id
                    } label: {
                        Label(
                            role.name,
                            systemImage: selectedRoleID == role.id ? "checkmark" : "circle"
                        )
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 14, weight: .semibold))

                    Text(selectedRoleName ?? "All Roles")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(DiscordTheme.text)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(DiscordTheme.divider, lineWidth: 1)
                }
            }
            .accessibilityLabel("Filter by role")
            .accessibilityValue(selectedRoleName ?? "All roles")

            if selectedRoleID != nil {
                Button {
                    selectedRoleID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(DiscordTheme.subtle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear role filter")
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func roles(for member: DiscordGuildMember) -> [DiscordRole] {
        (member.roles ?? [])
            .compactMap { roles[$0] }
            .sorted { lhs, rhs in
                let lhsPosition = lhs.position ?? 0
                let rhsPosition = rhs.position ?? 0
                if lhsPosition != rhsPosition {
                    return lhsPosition > rhsPosition
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil

        do {
            async let rolesRequest = session.guildRoles(guildID: guildID)
            async let membersRequest = session.guildMembers(guildID: guildID)

            let loadedRoles = try await rolesRequest
            let firstPage = try await membersRequest

            roles = Dictionary(
                uniqueKeysWithValues: loadedRoles.map { ($0.id, $0) }
            )

            var loaded: [String: DiscordGuildMember] = [:]
            var page = firstPage
            var pages = 1

            for member in firstPage {
                loaded[member.id] = member
            }

            while page.count >= 100, pages < 10, let lastID = page.last?.id {
                let nextPage = try await session.guildMembers(
                    guildID: guildID,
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
            session.subscribeToPresence(
                guildID: guildID,
                userIDs: members.map(\.user.id)
            )
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}

private struct DiscordMemberListRow: View {
    let member: DiscordGuildMember
    let roles: [DiscordRole]
    let presence: DiscordUserPresence?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            DiscordAvatar(
                url: member.user.avatarURL,
                name: member.displayName,
                size: 38,
                status: presence?.status ?? .offline
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(member.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(
                        DiscordRoleColor.color(for: roles) ?? DiscordTheme.text
                    )
                    .lineLimit(1)

                Text("@\(member.user.username)")
                    .font(.system(size: 12))
                    .foregroundStyle(DiscordTheme.subtle)
                    .lineLimit(1)

                if let statusText = presence?.statusText, !statusText.isEmpty {
                    Text(statusText)
                        .font(.system(size: 12))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }

                if !roles.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(Array(roles.prefix(2))) { role in
                            DiscordMemberRolePill(role: role)
                        }

                        if roles.count > 2 {
                            Text("+\(roles.count - 2)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DiscordTheme.muted)
                                .padding(.horizontal, 6)
                                .frame(height: 18)
                                .background(
                                    DiscordTheme.selected,
                                    in: Capsule()
                                )
                        }
                    }
                    .padding(.top, 1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}

struct DiscordMemberRolePill: View {
    let role: DiscordRole

    private var colorValue: UInt32 {
        UInt32(max(0, role.color ?? 0))
    }

    private var hasColor: Bool {
        colorValue != 0
    }

    private var tint: Color {
        hasColor ? Color(hex: colorValue) : DiscordTheme.muted
    }

    var body: some View {
        Text(role.name)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(
                (hasColor ? tint : DiscordTheme.selected).opacity(hasColor ? 0.22 : 1),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .stroke(
                        (hasColor ? tint : DiscordTheme.selected).opacity(0.5),
                        lineWidth: 1
                    )
            }
    }
}

private struct DiscordMemberDetailView: View {
    let member: DiscordGuildMember
    let roles: [DiscordRole]

    private var joinedLabel: String {
        guard let date = member.joinedDate else { return "Unknown" }
        return date.formatted(.dateTime.year().month(.wide).day())
    }

    var body: some View {
        ZStack {
            DiscordTheme.sidebar.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    DiscordAvatar(
                        url: member.user.avatarURL,
                        name: member.displayName,
                        size: 84
                    )

                    VStack(spacing: 4) {
                        Text(member.displayName)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(
                                DiscordRoleColor.color(for: roles) ?? DiscordTheme.text
                            )
                            .lineLimit(1)

                        Text("@\(member.user.username)")
                            .font(.system(size: 14))
                            .foregroundStyle(DiscordTheme.muted)
                            .lineLimit(1)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Roles")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            if roles.isEmpty {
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
                                    ForEach(roles) { role in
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
                    }
                    .padding(16)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.04), lineWidth: 1)
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Member")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
    }
}
