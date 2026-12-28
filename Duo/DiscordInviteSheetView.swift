import SwiftUI

/// A Discord invite link from a message, such as discord.gg/… or
/// discord.com/invite/….
struct DiscordInviteLink {
    let url: URL
    let code: String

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
              let host = url.host?.lowercased() else {
            return nil
        }

        let components = url.pathComponents.filter { $0 != "/" }
        let rawCode: String?

        if host == "discord.gg" || host == "www.discord.gg" {
            if components.count >= 2, components[0].lowercased() == "invite" {
                rawCode = components[1]
            } else {
                rawCode = components.first
            }
        } else if Self.discordHosts.contains(host),
                  components.count >= 2,
                  components[0].lowercased() == "invite" {
            rawCode = components[1]
        } else {
            rawCode = nil
        }

        guard let rawCode else { return nil }
        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return nil }

        self.url = url
        self.code = code
    }
}

struct DiscordInviteTarget: Identifiable {
    let url: URL
    let code: String

    var id: String {
        url.absoluteString
    }
}

/// Shows a server invite from a message and joins the server from chat.
struct DiscordInviteSheetView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let target: DiscordInviteTarget
    let onJoined: (DiscordConversation?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var invite: DiscordInviteCode?
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var isJoining = false
    @State private var joinFailed = false
    @State private var browserTarget: DiscordLinkTarget?

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                content
            }
            .navigationTitle("Server Invite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                    .foregroundStyle(DiscordTheme.muted)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .task {
            await load()
        }
        .fullScreenCover(item: $browserTarget) { browser in
            DiscordInAppBrowserView(url: browser.url)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            VStack(spacing: 12) {
                ProgressView()
                    .tint(DiscordTheme.accent)

                Text("Loading invite…")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
            }
        } else if loadFailed || invite == nil {
            errorState("Couldn’t load this invite.")
        } else if let invite {
            inviteState(invite)
        }
    }

    private func inviteState(_ invite: DiscordInviteCode) -> some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)

            DiscordGuildIconView(
                url: guildIconURL(for: invite.guild),
                name: guildName(for: invite),
                size: 88,
                cornerRadius: 28
            )
            .shadow(color: .black.opacity(0.28), radius: 14, y: 8)

            VStack(spacing: 5) {
                Text(guildName(for: invite))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(DiscordTheme.text)
                    .multilineTextAlignment(.center)

                if let count = invite.approximateMemberCount {
                    Text(count == 1 ? "1 member" : "\(count.formatted()) members")
                        .font(.system(size: 14))
                        .foregroundStyle(DiscordTheme.muted)
                }
            }

            Spacer(minLength: 0)

            VStack(spacing: 10) {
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
                .disabled(isJoining)

                if joinFailed {
                    Text("Couldn’t join this server.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiscordTheme.danger)
                        .multilineTextAlignment(.center)

                    openInBrowserButton
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(DiscordTheme.danger)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(DiscordTheme.muted)
                .multilineTextAlignment(.center)

            openInBrowserButton
        }
        .padding(.horizontal, 28)
    }

    private var openInBrowserButton: some View {
        Button {
            browserTarget = DiscordLinkTarget(url: target.url)
        } label: {
            Text("Open in Browser")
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
    }

    private func guildName(for invite: DiscordInviteCode) -> String {
        let name = invite.guild?.name?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Discord Server" : name
    }

    private func guildIconURL(for guild: DiscordInviteGuild?) -> URL? {
        guard let guild, let icon = guild.icon, !icon.isEmpty else { return nil }
        let ext = icon.hasPrefix("a_") ? "gif" : "png"
        return URL(string: "https://cdn.discordapp.com/icons/\(guild.id)/\(icon).\(ext)?size=256")
    }

    @MainActor
    private func load() async {
        isLoading = true
        loadFailed = false

        do {
            invite = try await session.resolveInvite(target.code)
        } catch {
            invite = nil
            loadFailed = true
        }

        isLoading = false
    }

    private func join() {
        guard !isJoining, invite != nil else { return }

        isJoining = true
        joinFailed = false

        Task { @MainActor in
            do {
                let conversation = try await session.joinInviteAndOpen(target.code)
                isJoining = false
                onJoined(conversation)
                dismiss()
            } catch {
                joinFailed = true
                isJoining = false
            }
        }
    }
}
