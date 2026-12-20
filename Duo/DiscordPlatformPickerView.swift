import SwiftUI

struct DiscordPlatformPickerView: View {
    @ObservedObject var session: DiscordSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Pick where you copied your Discord token from. Discord revokes a token when requests come from a different client than the one that made it, and the Gateway then closes with error 4004.")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 8) {
                        ForEach(DiscordPlatformIndicator.allCases) { indicator in
                            Button {
                                session.setPlatformIndicator(indicator)
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .fill(
                                                DiscordPlatformStyle.tint(for: indicator)
                                                    .opacity(0.14)
                                            )
                                            .frame(width: 40, height: 40)

                                        Image(systemName: indicator.iconName)
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundStyle(
                                                DiscordPlatformStyle.tint(for: indicator)
                                            )
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(indicator.title)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(DiscordTheme.text)

                                        Text(indicator.subtitle)
                                            .font(.system(size: 12))
                                            .foregroundStyle(DiscordTheme.muted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }

                                    Spacer(minLength: 0)

                                    if session.platformIndicator == indicator {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .foregroundStyle(DiscordTheme.accent)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(
                                DiscordTheme.surface,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(
                                        session.platformIndicator == indicator
                                            ? DiscordTheme.accent
                                            : Color.white.opacity(0.04),
                                        lineWidth: session.platformIndicator == indicator
                                            ? 1.5
                                            : 1
                                    )
                            }
                            .accessibilityLabel(indicator.title)
                            .accessibilityHint(indicator.subtitle)
                            .accessibilityAddTraits(
                                session.platformIndicator == indicator
                                    ? .isSelected
                                    : []
                            )
                        }
                    }

                    Text("Changing this while logged in uses the new client for every request; the current token was made for the old client, so log out and paste a token from the newly picked app.")
                        .font(.system(size: 12))
                        .foregroundStyle(DiscordTheme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Token Source")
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
    }
}

enum DiscordPlatformStyle {
    static func tint(for indicator: DiscordPlatformIndicator) -> Color {
        switch indicator {
        case .discordMobile, .safariMobile:
            return DiscordTheme.green
        case .discordDesktop:
            return DiscordTheme.accent
        case .chromeWeb:
            return DiscordTheme.yellow
        }
    }
}
