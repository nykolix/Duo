import SwiftUI

struct DiscordCustomStatusSheet: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var text: String
    @State private var emoji: String?
    @State private var showEmojiPicker = false
    @State private var errorMessage: String?
    @State private var errorToken = UUID()
    @FocusState private var fieldFocused: Bool

    init(session: DiscordSession) {
        self.session = session
        _text = State(initialValue: session.customStatus?.text ?? "")
        _emoji = State(initialValue: session.customStatus?.emoji)
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedText.isEmpty || (emoji?.isEmpty == false)
    }

    private var hasSomethingToClear: Bool {
        session.customStatus != nil || !text.isEmpty || emoji != nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        currentStatus
                        editor

                        if let errorMessage {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.danger)

                                Text(errorMessage)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(DiscordTheme.danger)
                                    .lineLimit(2)
                            }
                            .accessibilityLabel(errorMessage)
                        }

                        clearButton
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Custom Status")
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
                    Button("Save") {
                        save()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(canSave ? DiscordTheme.accent : DiscordTheme.subtle)
                    .disabled(!canSave)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
        .sheet(isPresented: $showEmojiPicker) {
            DiscordEmojiPickerView(
                session: session,
                guildID: session.selectedGuildID,
                title: "Status Emoji"
            ) { picked in
                emoji = picked.value
                showEmojiPicker = false
            }
        }
    }

    @ViewBuilder
    private var currentStatus: some View {
        if let current = session.customStatus {
            VStack(alignment: .leading, spacing: 6) {
                Text("Current status")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DiscordTheme.muted)

                HStack(spacing: 8) {
                    DiscordStatusEmojiLabel(emoji: current.emoji)

                    Text(current.trimmedText)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(2)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DiscordTheme.subtle)

                Text("No custom status set.")
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.subtle)

                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Status")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)

            HStack(spacing: 10) {
                Button {
                    showEmojiPicker = true
                } label: {
                    Group {
                        if emoji != nil {
                            DiscordStatusEmojiLabel(emoji: emoji)
                        } else {
                            Image(systemName: "face.smiling")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(DiscordTheme.muted)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(
                        DiscordTheme.selected,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(emoji == nil ? "Add an emoji" : "Change emoji")

                TextField(
                    "",
                    text: $text,
                    prompt: Text("What’s happening?")
                        .foregroundStyle(DiscordTheme.subtle)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(DiscordTheme.text)
                .tint(DiscordTheme.accent)
                .lineLimit(1)
                .submitLabel(.done)
                .focused($fieldFocused)
                .onChange(of: text) { _, newValue in
                    if newValue.count > DiscordCustomStatus.maxLength {
                        text = String(newValue.prefix(DiscordCustomStatus.maxLength))
                    }
                }

                Text("\(text.count)/\(DiscordCustomStatus.maxLength)")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(
                        text.count >= DiscordCustomStatus.maxLength
                            ? DiscordTheme.danger
                            : DiscordTheme.subtle
                    )
                    .accessibilityLabel(
                        "\(text.count) of \(DiscordCustomStatus.maxLength) characters"
                    )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                DiscordTheme.input,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(DiscordTheme.divider, lineWidth: 1)
            }
        }
    }

    private var clearButton: some View {
        Button(role: .destructive) {
            clearStatus()
        } label: {
            Label("Clear Status", systemImage: "xmark.circle")
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(
                    DiscordTheme.surface,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(DiscordTheme.danger)
        .disabled(!hasSomethingToClear)
        .opacity(hasSomethingToClear ? 1 : 0.45)
    }

    private func save() {
        guard let status = DiscordCustomStatus(emoji: emoji, text: trimmedText).normalized() else {
            return
        }

        if session.setCustomStatus(status) {
            dismiss()
        } else {
            showError("Couldn’t update your custom status.")
        }
    }

    private func clearStatus() {
        text = ""
        emoji = nil

        if session.setCustomStatus(nil) {
            dismiss()
        } else {
            showError("Couldn’t update your custom status.")
        }
    }

    private func showError(_ message: String) {
        let token = UUID()
        errorToken = token
        errorMessage = message

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard errorToken == token else { return }
            errorMessage = nil
        }
    }
}

private struct DiscordStatusEmojiLabel: View {
    let emoji: String?

    var body: some View {
        if let emoji, !emoji.isEmpty {
            if let custom = Self.customParts(emoji),
               let url = URL(string: "https://cdn.discordapp.com/emojis/\(custom.id).png?size=48") {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFit()
                    } else {
                        Text(custom.name)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                }
                .frame(width: 26, height: 26)
            } else {
                Text(emoji)
                    .font(.system(size: 22))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
    }

    private static func customParts(_ value: String) -> (name: String, id: String)? {
        let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }

        let name = String(parts[0])
        let id = String(parts[1])
        guard !name.isEmpty, UInt64(id) != nil else { return nil }
        return (name, id)
    }
}
