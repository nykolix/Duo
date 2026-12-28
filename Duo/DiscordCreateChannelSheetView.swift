import SwiftUI

/// Creates a text channel in a server from its sidebar.
struct DiscordCreateChannelSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let guild: DiscordGuild
    let onCreated: (DiscordConversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isCreating = false
    @State private var errorMessage: String?
    @FocusState private var fieldFocused: Bool

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Channel names are lowercase and use dashes instead of spaces.")
                    .font(.subheadline)
                    .foregroundStyle(DiscordTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("new-channel", text: $name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($fieldFocused)
                    .foregroundStyle(DiscordTheme.text)
                    .tint(DiscordTheme.accent)
                    .disabled(isCreating)
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .submitLabel(.done)
                    .onSubmit(create)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(DiscordTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: create) {
                    HStack(spacing: 8) {
                        if isCreating {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(isCreating ? "Creating…" : "Create Channel")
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
                .disabled(isCreating || trimmedName.isEmpty)
                .opacity(trimmedName.isEmpty ? 0.5 : 1)

                Spacer()
            }
            .padding(20)
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Create Channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DiscordTheme.sidebar, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(DiscordTheme.preferredColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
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

    private func create() {
        guard !isCreating else { return }
        let trimmed = trimmedName
        guard !trimmed.isEmpty else { return }

        isCreating = true
        errorMessage = nil

        Task { @MainActor in
            do {
                let conversation = try await session.createTextChannel(
                    named: trimmed,
                    inGuildID: guild.id
                )
                isCreating = false
                onCreated(conversation)
                dismiss()
            } catch {
                errorMessage = "Couldn’t create that channel."
                isCreating = false
            }
        }
    }
}
