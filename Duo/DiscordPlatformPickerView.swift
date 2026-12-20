import SwiftUI

struct DiscordPlatformPickerView: View {
    @ObservedObject var session: DiscordSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Choose the platform indicator Discord shows after Uno reconnects. Changing it no longer interrupts your active Gateway session.")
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
                                        RoundedRectangle(
                                            cornerRadius: 11,
                                            style: .continuous
                                        )
                                        .fill(
                                            DiscordPlatformStyle.tint(
                                                for: indicator
                                            ).opacity(0.16)
                                        )
                                        .frame(width: 40, height: 40)

                                        Image(systemName: indicator.iconName)
                                            .font(
                                                .system(
                                                    size: indicator == .desktop
                                                        ? 15
                                                        : 18,
                                                    weight: .semibold
                                                )
                                            )
                                            .foregroundStyle(
                                                DiscordPlatformStyle.tint(
                                                    for: indicator
                                                )
                                            )
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(indicator.title)
                                            .font(
                                                .system(
                                                    size: 15,
                                                    weight: .semibold
                                                )
                                            )
                                            .foregroundStyle(DiscordTheme.text)

                                        Text(indicator.subtitle)
                                            .font(.system(size: 12))
                                            .foregroundStyle(DiscordTheme.muted)
                                            .fixedSize(
                                                horizontal: false,
                                                vertical: true
                                            )
                                    }

                                    Spacer(minLength: 0)

                                    if session.platformIndicator == indicator {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(
                                                .system(
                                                    size: 18,
                                                    weight: .semibold
                                                )
                                            )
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
                                in: RoundedRectangle(
                                    cornerRadius: 14,
                                    style: .continuous
                                )
                            )
                            .overlay {
                                RoundedRectangle(
                                    cornerRadius: 14,
                                    style: .continuous
                                )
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
        switch indicator {
        case .desktop:
            return DiscordTheme.green
        case .web:
            return DiscordTheme.accent
        case .console:
            return DiscordTheme.yellow
        case .mobile:
            return DiscordTheme.green
        case .vr:
            return DiscordTheme.accent
        }
    }
}
