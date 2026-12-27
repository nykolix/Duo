import SwiftUI

/// Lists the active threads of a server channel so one can be opened in chat.
struct DiscordThreadsView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guildID: String
    let channelID: String
    let onOpenThread: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var threads: [DiscordChannel] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                content
            }
            .navigationTitle("Threads")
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

    @ViewBuilder
    private var content: some View {
        if isLoading, threads.isEmpty {
            ProgressView("Loading threads")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
        } else if let errorMessage, threads.isEmpty {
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
        } else if threads.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: DiscordConversation.threadSymbol)
                    .font(.title3)
                    .foregroundStyle(DiscordTheme.subtle)

                Text("No threads in this channel yet.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(threads) { thread in
                        Button {
                            open(thread)
                        } label: {
                            DiscordThreadRow(thread: thread)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil

        do {
            threads = try await session.activeThreads(
                guildID: guildID,
                parentChannelID: channelID
            )
        } catch {
            threads = []
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    private func open(_ thread: DiscordChannel) {
        let conversation = DiscordConversation(
            thread: thread,
            fallbackGuildID: guildID
        )
        onOpenThread(conversation)
        dismiss()
    }
}

private struct DiscordThreadRow: View {
    let thread: DiscordChannel

    private var name: String {
        let trimmed = thread.name?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Thread" : trimmed
    }

    private var replyCount: Int {
        thread.messageCount ?? 0
    }

    private var statsLabel: String {
        var parts: [String] = []

        if let members = thread.memberCount, members > 0 {
            parts.append(members == 1 ? "1 member" : "\(members) members")
        }

        parts.append(replyCount == 1 ? "1 reply" : "\(replyCount) replies")
        return parts.joined(separator: " · ")
    }

    private var lastActivity: Date? {
        if let lastMessageID = thread.lastMessageId,
           let date = DiscordSnowflake.timestamp(lastMessageID) {
            return date
        }
        if let created = thread.threadMetadata?.createTimestamp {
            return DiscordTimestamp.date(from: created)
        }
        return nil
    }

    private var activityLabel: String? {
        guard let lastActivity else { return nil }
        let relative = DiscordTimestamp.relativeShort(lastActivity)
        return relative == "now"
            ? "Last activity just now"
            : "Last activity \(relative) ago"
    }

    private var accessibilityText: String {
        var parts = [name, statsLabel]
        if let activityLabel {
            parts.append(activityLabel)
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(DiscordTheme.elevated)

                Image(systemName: DiscordConversation.threadSymbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.accent)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)

                Text(statsLabel)
                    .font(.system(size: 12))
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(1)

                if let activityLabel {
                    Text(activityLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(DiscordTheme.subtle)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)
                .padding(.top, 10)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }
}
