import SwiftUI

/// Shows a server's description, counts, boosts and creation date.
struct DiscordServerDetailsSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guild: DiscordGuild

    @Environment(\.dismiss) private var dismiss
    @State private var details: DiscordGuild?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var displayGuild: DiscordGuild {
        details ?? guild
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        header

                        if isLoading {
                            loadingView
                        } else if let errorMessage {
                            errorView(errorMessage)
                        } else if let details {
                            detailsRows(details)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Server Details")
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
        .task {
            await load()
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            DiscordGuildIconView(
                url: displayGuild.iconURL,
                name: displayGuild.name,
                size: 88,
                cornerRadius: 24
            )

            Text(displayGuild.name)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(DiscordTheme.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private var loadingView: some View {
        VStack(spacing: 10) {
            ProgressView()
                .tint(DiscordTheme.accent)

            Text("Loading server details…")
                .font(.system(size: 13))
                .foregroundStyle(DiscordTheme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(DiscordTheme.danger)

            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(DiscordTheme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                Task { @MainActor in
                    await load()
                }
            } label: {
                Text("Retry")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
                    .padding(.horizontal, 18)
                    .frame(height: 38)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
    }

    private func detailsRows(_ details: DiscordGuild) -> some View {
        VStack(spacing: 10) {
            detailRow(
                icon: "text.alignleft",
                title: "Description",
                value: trimmed(details.description),
                emptyText: "No description"
            )

            detailRow(
                icon: "person.2.fill",
                title: "Members",
                value: formattedCount(details.approximateMemberCount, noun: "member"),
                emptyText: "Not available"
            )

            detailRow(
                icon: "dot.radiowaves.left.and.right",
                title: "Online",
                value: formattedCount(details.approximatePresenceCount, noun: "online"),
                emptyText: "Not available"
            )

            detailRow(
                icon: "diamond.fill",
                title: "Boosts",
                value: boostText(details),
                emptyText: "No boosts"
            )

            detailRow(
                icon: "calendar",
                title: "Created",
                value: details.creationDate?.formatted(date: .long, time: .omitted),
                emptyText: "Not available"
            )
        }
    }

    private func detailRow(
        icon: String,
        title: String,
        value: String?,
        emptyText: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)

                if let value, !value.isEmpty {
                    Text(value)
                        .font(.system(size: 14))
                        .foregroundStyle(DiscordTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(emptyText)
                        .font(.system(size: 14))
                        .foregroundStyle(DiscordTheme.muted)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }

    private func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func formattedCount(_ count: Int?, noun: String) -> String? {
        guard let count else { return nil }
        return "\(count.formatted(.number.grouping(.automatic))) \(noun)"
    }

    private func boostText(_ details: DiscordGuild) -> String? {
        var parts: [String] = []
        if let tier = details.premiumTier, tier > 0 {
            parts.append("Level \(tier)")
        }
        if let count = details.premiumSubscriptionCount, count > 0 {
            parts.append(count == 1 ? "1 boost" : "\(count) boosts")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil

        do {
            let loaded = try await session.serverDetails(guildID: guild.id)
            guard !Task.isCancelled else { return }
            details = loaded
            isLoading = false
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = "Couldn’t load server details."
            isLoading = false
        }
    }
}
