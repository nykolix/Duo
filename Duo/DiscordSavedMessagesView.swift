import SwiftUI

/// Lists the messages kept on the device, with a way to open or remove each.
struct DiscordSavedMessagesView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var store = DiscordSavedMessagesStore.shared
    @ObservedObject private var theme = DiscordThemeManager.shared
    let onOpenConversation: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var openingID: String?
    @State private var showClearAllConfirmation = false

    private var searchQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredMessages: [DiscordSavedMessage] {
        guard !searchQuery.isEmpty else { return store.messages }

        let text = searchQuery
        return store.messages.filter { saved in
            saved.authorName.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || saved.channelName.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || (saved.guildName ?? "").range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil || saved.preview.range(
                of: text,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                content
            }
            .navigationTitle("Saved Messages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                if !store.messages.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Clear All") {
                            showClearAllConfirmation = true
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.danger)
                    }
                }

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
                prompt: "Search saved messages"
            )
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .alert("Clear Saved Messages?", isPresented: $showClearAllConfirmation) {
            Button("Cancel", role: .cancel) {}

            Button("Clear All", role: .destructive) {
                query = ""
                store.clearAll()
            }
        } message: {
            Text("This removes every saved message from this device.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.messages.isEmpty {
            emptyState(
                icon: "bookmark",
                message: "No saved messages yet."
            )
        } else if filteredMessages.isEmpty {
            emptyState(
                icon: "magnifyingglass",
                message: "No saved messages match “\(searchQuery)”."
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(filteredMessages) { saved in
                        DiscordSavedMessageRow(
                            saved: saved,
                            onOpen: {
                                open(saved)
                            },
                            onRemove: {
                                store.remove(messageID: saved.id)
                            }
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
    }

    private func emptyState(icon: String, message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(DiscordTheme.subtle)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(DiscordTheme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
    }

    private func open(_ saved: DiscordSavedMessage) {
        guard openingID == nil else { return }
        openingID = saved.id

        Task { @MainActor in
            let conversation = await session.conversationForSavedMessage(saved)
            session.requestMessageJump(
                channelID: conversation.id,
                messageID: saved.id
            )
            openingID = nil
            onOpenConversation(conversation)
            dismiss()
        }
    }
}

private struct DiscordSavedMessageRow: View {
    let saved: DiscordSavedMessage
    let onOpen: () -> Void
    let onRemove: () -> Void

    private var avatarURL: URL? {
        saved.authorAvatarURL.flatMap(URL.init(string:))
    }

    private var snippet: String {
        saved.preview.isEmpty ? "No text" : saved.preview
    }

    private var contextLine: String {
        if let guildName = saved.guildName, !guildName.isEmpty {
            return "\(guildName) · #\(saved.channelName)"
        }
        if saved.kind == DiscordConversation.Kind.groupDM.notificationValue {
            return "\(saved.channelName) · Group DM"
        }
        return "Direct Message"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: 10) {
                    DiscordAvatar(
                        url: avatarURL,
                        name: saved.authorName,
                        size: 36
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(saved.authorName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)
                                .lineLimit(1)

                            Text(DiscordTimestamp.timestampLabel(saved.timestamp))
                                .font(.system(size: 11))
                                .foregroundStyle(DiscordTheme.subtle)
                                .lineLimit(1)

                            Spacer(minLength: 0)
                        }

                        Text(contextLine)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                            .lineLimit(1)

                        Text(snippet)
                            .font(.system(size: 14))
                            .foregroundStyle(DiscordTheme.muted)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                "\(saved.authorName), \(contextLine): \(snippet)"
            )

            Button(action: onRemove) {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)
                    .frame(width: 30, height: 30)
                    .background(DiscordTheme.selected, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove saved message")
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
    }
}
