import SwiftUI

/// Creates and manages custom app or game RPCs.
struct DiscordCustomPresenceSheet: View {
    @ObservedObject private var appPresence = DiscordAppPresence.shared
    @ObservedObject private var theme = DiscordThemeManager.shared
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var activity = ""
    @State private var isGame = false
    @State private var openURL = ""
    @State private var errorMessage: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var activityPrompt: String {
        isGame ? "In a Match" : "Home Screen"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Add an RPC for any app or game that isn’t in the list. It shows on Discord with your own activity text.")
                            .font(.system(size: 13))
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)

                        Picker("Type", selection: $isGame) {
                            Text("App").tag(false)
                            Text("Game").tag(true)
                        }
                        .pickerStyle(.segmented)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Name")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            TextField("App or game name", text: $name)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .foregroundStyle(DiscordTheme.text)
                                .tint(DiscordTheme.accent)
                                .padding(.horizontal, 12)
                                .frame(height: 46)
                                .background(
                                    DiscordTheme.surface,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Activity")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            TextField(
                                "",
                                text: $activity,
                                prompt: Text(activityPrompt)
                                    .foregroundStyle(DiscordTheme.subtle)
                            )
                            .textInputAutocapitalization(.sentences)
                            .foregroundStyle(DiscordTheme.text)
                            .tint(DiscordTheme.accent)
                            .padding(.horizontal, 12)
                            .frame(height: 46)
                            .background(
                                DiscordTheme.surface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Open link (optional)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)

                            TextField(
                                "",
                                text: $openURL,
                                prompt: Text("app:// or https://…")
                                    .foregroundStyle(DiscordTheme.subtle)
                            )
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .foregroundStyle(DiscordTheme.text)
                            .tint(DiscordTheme.accent)
                            .padding(.horizontal, 12)
                            .frame(height: 46)
                            .background(
                                DiscordTheme.surface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )

                            Text("Use an app link to open the app, or a website link to open it in the browser when you tap Open.")
                                .font(.system(size: 11))
                                .foregroundStyle(DiscordTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }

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
                        }

                        if !appPresence.customPresets.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Saved Custom RPCs")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.subtle)
                                    .padding(.top, 4)

                                VStack(spacing: 0) {
                                    ForEach(appPresence.customPresets) { preset in
                                        HStack(spacing: 10) {
                                            Image(
                                                systemName: preset.isGame
                                                    ? "gamecontroller.fill"
                                                    : "square.grid.2x2.fill"
                                            )
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(DiscordTheme.accent)
                                            .frame(width: 28, height: 28)
                                            .background(
                                                DiscordTheme.selected,
                                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            )

                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(preset.name)
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .foregroundStyle(DiscordTheme.text)
                                                    .lineLimit(1)

                                                Text("\(preset.activity) · \(preset.isGame ? "Game" : "App")")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(DiscordTheme.muted)
                                                    .lineLimit(1)
                                            }

                                            Spacer(minLength: 0)

                                            Button {
                                                appPresence.removeCustomPreset(id: preset.id)
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(DiscordTheme.danger)
                                                    .frame(width: 32, height: 32)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel("Delete \(preset.name)")
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)

                                        if preset.id != appPresence.customPresets.last?.id {
                                            Divider()
                                                .overlay(DiscordTheme.divider)
                                                .padding(.leading, 50)
                                        }
                                    }
                                }
                                .background(
                                    DiscordTheme.surface,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Custom RPC")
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
                    .foregroundStyle(DiscordTheme.accent)
                }
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DiscordTheme.sidebar)
    }

    private func save() {
        guard !trimmedName.isEmpty else {
            errorMessage = "Enter a name for the app or game."
            return
        }

        appPresence.addCustomPreset(
            name: trimmedName,
            activity: activity,
            isGame: isGame,
            openURL: openURL
        )
        dismiss()
    }
}
