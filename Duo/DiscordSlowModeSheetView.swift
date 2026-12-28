import SwiftUI

extension Notification.Name {
    static let discordChannelSlowModeDidChange = Notification.Name(
        "uno.discord.channelSlowModeDidChange"
    )
}

/// Sets a server text channel's slow mode delay through Discord.
struct DiscordSlowModeSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let conversation: DiscordConversation

    @Environment(\.dismiss) private var dismiss
    @State private var selectedSeconds = 0
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    private struct SlowModeOption: Identifiable {
        let seconds: Int
        let label: String
        var id: Int { seconds }
    }

    private static let options: [SlowModeOption] = [
        SlowModeOption(seconds: 0, label: "Off"),
        SlowModeOption(seconds: 5, label: "5 seconds"),
        SlowModeOption(seconds: 10, label: "10 seconds"),
        SlowModeOption(seconds: 30, label: "30 seconds"),
        SlowModeOption(seconds: 60, label: "1 minute"),
        SlowModeOption(seconds: 300, label: "5 minutes"),
        SlowModeOption(seconds: 600, label: "10 minutes"),
        SlowModeOption(seconds: 1800, label: "30 minutes"),
        SlowModeOption(seconds: 3600, label: "1 hour")
    ]

    private var canSave: Bool {
        !isSaving && !isLoading
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 14) {
                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView()
                                .scaleEffect(0.8)
                                .tint(DiscordTheme.accent)

                            Text("Loading current slow mode…")
                                .font(.system(size: 13))
                                .foregroundStyle(DiscordTheme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                    } else {
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(Self.options) { option in
                                    Button {
                                        selectedSeconds = option.seconds
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(option.label)
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundStyle(DiscordTheme.text)

                                            Spacer(minLength: 0)

                                            if selectedSeconds == option.seconds {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 13, weight: .bold))
                                                    .foregroundStyle(DiscordTheme.accent)
                                            }
                                        }
                                        .padding(.horizontal, 14)
                                        .frame(height: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isSaving)
                                    .accessibilityLabel(option.label)
                                    .accessibilityAddTraits(
                                        selectedSeconds == option.seconds ? .isSelected : []
                                    )

                                    if option.id != Self.options.last?.id {
                                        Divider()
                                            .overlay(DiscordTheme.divider)
                                            .padding(.leading, 14)
                                    }
                                }
                            }
                            .background(
                                DiscordTheme.surface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                        .frame(maxHeight: 360)
                    }

                    Text("Members can send one message every interval you choose. Slow mode applies to everyone in this channel.")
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
            .navigationTitle("Slow Mode")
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
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .task {
            await loadSlowMode()
        }
    }

    @MainActor
    private func loadSlowMode() async {
        isLoading = true
        errorMessage = nil

        do {
            let current = try await session.channelSlowMode(
                channelID: conversation.id
            )
            selectedSeconds = current
        } catch {
            errorMessage = "Couldn’t load the current slow mode."
        }
        isLoading = false
    }

    private func save() {
        guard canSave else { return }

        let seconds = selectedSeconds
        isSaving = true
        errorMessage = nil

        Task { @MainActor in
            do {
                try await session.updateChannelSlowMode(
                    channelID: conversation.id,
                    seconds: seconds
                )
                isSaving = false
                dismiss()
            } catch {
                if case DiscordAPIError.http(403, _) = error {
                    errorMessage = "You don’t have permission to change slow mode."
                } else {
                    errorMessage = "Couldn’t update slow mode."
                }
                isSaving = false
            }
        }
    }
}
