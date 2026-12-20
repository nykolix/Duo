import SwiftUI

struct DiscordPlatformPickerView: View {
    @ObservedObject var session: DiscordSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Uno shows as the Discord desktop client on Discord.")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(DiscordTheme.green.opacity(0.16))
                                .frame(width: 40, height: 40)

                            Image(systemName: "desktopcomputer")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(DiscordTheme.green)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Desktop")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(DiscordTheme.text)

                            Text("Discord desktop app · desktop icon")
                                .font(.system(size: 12))
                                .foregroundStyle(DiscordTheme.muted)
                        }

                        Spacer(minLength: 0)

                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(DiscordTheme.accent)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        DiscordTheme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(DiscordTheme.accent, lineWidth: 1.5)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Desktop platform indicator")
                }
                .padding(18)
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Platform Indicator")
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
        DiscordTheme.green
    }
}
