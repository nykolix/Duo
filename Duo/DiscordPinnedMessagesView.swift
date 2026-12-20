import SwiftUI

struct DiscordPinnedMessagesView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let channelID: String
    let onJump: (DiscordMessage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var messages: [DiscordMessage] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                content
            }
            .navigationTitle("Pinned Messages")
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
        .task(id: session.pinnedRevision) {
            await load()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading, messages.isEmpty {
            ProgressView("Loading pinned messages")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
        } else if let errorMessage, messages.isEmpty {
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
        } else if messages.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "pin")
                    .font(.title3)
                    .foregroundStyle(DiscordTheme.subtle)

                Text("No pinned messages in this channel.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(messages) { message in
                        Button {
                            onJump(message)
                            dismiss()
                        } label: {
                            DiscordPinnedMessageRow(message: message)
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
            let loaded = try await session.pinnedMessages(for: channelID)
            messages = loaded.sorted { lhs, rhs in
                DiscordSnowflake.sortKey(lhs.id) > DiscordSnowflake.sortKey(rhs.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }
}

private struct DiscordPinnedMessageRow: View {
    let message: DiscordMessage

    private var preview: String {
        let text = message.previewText
        return text.isEmpty ? "No text" : text
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            DiscordAvatar(
                url: message.author.avatarURL,
                name: message.author.displayName,
                size: 36
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(message.author.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    Text(DiscordTimestamp.timestampLabel(message.timestamp))
                        .font(.system(size: 11))
                        .foregroundStyle(DiscordTheme.subtle)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }

                Text(preview)
                    .font(.system(size: 14))
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
        .accessibilityLabel(
            "\(message.author.displayName): \(preview)"
        )
    }
}
