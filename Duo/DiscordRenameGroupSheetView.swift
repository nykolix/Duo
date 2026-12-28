import SwiftUI

/// Renames a group DM through Discord.
struct DiscordRenameGroupSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let conversation: DiscordConversation

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var fieldFocused: Bool

    init(session: DiscordSession, conversation: DiscordConversation) {
        self.session = session
        self.conversation = conversation
        _name = State(initialValue: conversation.title)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !isSaving
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                VStack(alignment: .leading, spacing: 14) {
                    TextField(
                        "",
                        text: $name,
                        prompt: Text("Group Name")
                            .foregroundStyle(DiscordTheme.subtle)
                    )
                    .focused($fieldFocused)
                    .disabled(isSaving)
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

                    Text("Everyone in the group will see the new name.")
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
            .navigationTitle("Rename Group")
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
            try? await Task.sleep(nanoseconds: 120_000_000)
            fieldFocused = true
        }
    }

    private func save() {
        guard canSave else { return }

        let newName = trimmedName
        isSaving = true
        errorMessage = nil

        Task { @MainActor in
            do {
                _ = try await session.renameGroupDM(conversation, to: newName)
                isSaving = false
                dismiss()
            } catch {
                errorMessage = "Couldn’t rename that group."
                isSaving = false
            }
        }
    }
}
