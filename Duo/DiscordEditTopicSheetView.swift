import SwiftUI

extension Notification.Name {
    static let discordChannelTopicDidChange = Notification.Name(
        "uno.discord.channelTopicDidChange"
    )
}

/// Edits a server text channel's topic through Discord.
struct DiscordEditTopicSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let conversation: DiscordConversation

    @Environment(\.dismiss) private var dismiss
    @State private var topic = ""
    @State private var isLoadingTopic = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var fieldFocused: Bool

    private var trimmedTopic: String {
        topic.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !isSaving && !isLoadingTopic
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 14) {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $topic)
                            .focused($fieldFocused)
                            .disabled(isSaving || isLoadingTopic)
                            .foregroundStyle(DiscordTheme.text)
                            .tint(DiscordTheme.accent)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(minHeight: 128, maxHeight: 160)
                            .background(
                                DiscordTheme.surface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )

                        if topic.isEmpty, !isLoadingTopic {
                            Text("Channel Topic")
                                .font(.system(size: 16))
                                .foregroundStyle(DiscordTheme.subtle)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 16)
                                .allowsHitTesting(false)
                        }

                        if isLoadingTopic {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .scaleEffect(0.8)
                                    .tint(DiscordTheme.accent)

                                Text("Loading current topic…")
                                    .font(.system(size: 13))
                                    .foregroundStyle(DiscordTheme.muted)
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 16)
                        }
                    }

                    Text("Tell people what this channel is for. The topic shows under the channel header.")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    if let errorMessage {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.danger)

                            Text(errorMessage)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(DiscordTheme.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityLabel(errorMessage)
                    }

                    Spacer(minLength: 0)
                }
                .padding(18)
            }
            .navigationTitle("Edit Topic")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundStyle(DiscordTheme.muted)
                    .disabled(isSaving)
                }

                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                            .tint(DiscordTheme.accent)
                    } else {
                        Button("Save") {
                            save()
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(
                            canSave ? DiscordTheme.accent : DiscordTheme.subtle
                        )
                        .disabled(!canSave)
                    }
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .task {
            await loadTopic()
            try? await Task.sleep(nanoseconds: 120_000_000)
            fieldFocused = true
        }
    }

    @MainActor
    private func loadTopic() async {
        isLoadingTopic = true
        errorMessage = nil

        do {
            topic = try await session.channelTopic(channelID: conversation.id) ?? ""
        } catch {
            errorMessage = "Couldn’t load the current topic."
        }
        isLoadingTopic = false
    }

    private func save() {
        guard canSave else { return }

        let newTopic = trimmedTopic
        isSaving = true
        errorMessage = nil

        Task { @MainActor in
            do {
                try await session.updateChannelTopic(
                    channelID: conversation.id,
                    topic: newTopic
                )
                isSaving = false
                dismiss()
            } catch {
                if case DiscordAPIError.http(403, _) = error {
                    errorMessage = "You don’t have permission to change this topic."
                } else {
                    errorMessage = "Couldn’t update that topic."
                }
                isSaving = false
            }
        }
    }
}
