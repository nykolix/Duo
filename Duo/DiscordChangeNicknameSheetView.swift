import SwiftUI

/// Lets you set or clear your nickname in a server.
struct DiscordChangeNicknameSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guild: DiscordGuild

    @Environment(\.dismiss) private var dismiss
    @State private var nickname = ""
    @State private var currentNickname: String?
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var isResetting = false
    @State private var errorMessage: String?
    @FocusState private var fieldFocused: Bool

    private var trimmedNickname: String {
        nickname.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isBusy: Bool {
        isLoading || isSaving || isResetting
    }

    private var canSave: Bool {
        !trimmedNickname.isEmpty && !isBusy
    }

    private var canReset: Bool {
        !isBusy && (currentNickname != nil || !trimmedNickname.isEmpty)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        currentNicknameBlock

                        TextField(
                            "",
                            text: $nickname,
                            prompt: Text("Enter a nickname")
                                .foregroundStyle(DiscordTheme.subtle)
                        )
                        .focused($fieldFocused)
                        .disabled(isBusy)
                        .foregroundStyle(DiscordTheme.text)
                        .tint(DiscordTheme.accent)
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .submitLabel(.done)
                        .onSubmit(save)

                        Text("This nickname only shows in \(guild.name).")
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

                        resetButton
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Change Nickname")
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
            await load()
        }
    }

    private var currentNicknameBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Current nickname")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.subtle)

            if isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(DiscordTheme.accent)

                    Text("Loading nickname…")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)

                    Spacer(minLength: 0)
                }
            } else {
                Text(currentNickname ?? "None")
                    .font(.system(size: 14))
                    .foregroundStyle(DiscordTheme.muted)
            }
        }
    }

    private var resetButton: some View {
        Button {
            resetNickname()
        } label: {
            HStack(spacing: 8) {
                if isResetting {
                    ProgressView()
                        .tint(DiscordTheme.text)
                }

                Text(isResetting ? "Resetting…" : "Reset to Default")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(DiscordTheme.text)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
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
        .disabled(!canReset)
        .opacity(canReset ? 1 : 0.5)
    }

    @MainActor
    private func load() async {
        guard isLoading else { return }

        errorMessage = nil
        do {
            let loaded = try await session.ownNickname(inGuildID: guild.id)
            currentNickname = loaded
            nickname = loaded ?? ""
        } catch {
            currentNickname = nil
            errorMessage = "Couldn’t load your nickname."
        }
        isLoading = false

        try? await Task.sleep(nanoseconds: 80_000_000)
        fieldFocused = true
    }

    private func save() {
        guard canSave else { return }

        let nick = trimmedNickname
        isSaving = true
        errorMessage = nil

        Task { @MainActor in
            do {
                try await session.setOwnNickname(nick, guildID: guild.id)
                isSaving = false
                dismiss()
            } catch {
                errorMessage = "Couldn’t update your nickname."
                isSaving = false
            }
        }
    }

    private func resetNickname() {
        guard canReset else { return }

        isResetting = true
        errorMessage = nil

        Task { @MainActor in
            do {
                try await session.setOwnNickname(nil, guildID: guild.id)
                isResetting = false
                dismiss()
            } catch {
                errorMessage = "Couldn’t reset your nickname."
                isResetting = false
            }
        }
    }
}
