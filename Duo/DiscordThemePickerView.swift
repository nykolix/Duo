import SwiftUI

struct DiscordThemePickerView: View {
    @ObservedObject private var theme = DiscordThemeManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Theme")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DiscordTheme.muted)

                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12)
                            ],
                            spacing: 12
                        ) {
                            ForEach(DiscordPalette.allCases) { palette in
                                Button {
                                    theme.palette = palette
                                } label: {
                                    DiscordThemePaletteCard(
                                        palette: palette,
                                        selected: theme.palette == palette
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(palette.title)
                                .accessibilityAddTraits(
                                    theme.palette == palette ? .isSelected : []
                                )
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Accent colour")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DiscordTheme.muted)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(DiscordAccentColor.allCases) { accent in
                                    Button {
                                        theme.accent = accent
                                    } label: {
                                        VStack(spacing: 6) {
                                            ZStack {
                                                Circle()
                                                    .fill(swatchColor(accent))
                                                    .frame(width: 36, height: 36)

                                                if theme.accent == accent {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 12, weight: .heavy))
                                                        .foregroundStyle(.white)
                                                        .shadow(
                                                            color: Color.black.opacity(0.35),
                                                            radius: 2
                                                        )
                                                }
                                            }
                                            .overlay {
                                                Circle()
                                                    .stroke(
                                                        theme.accent == accent
                                                            ? DiscordTheme.text
                                                            : DiscordTheme.divider,
                                                        lineWidth: 2
                                                    )
                                            }

                                            Text(accent.title)
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(
                                                    theme.accent == accent
                                                        ? DiscordTheme.text
                                                        : DiscordTheme.muted
                                                )
                                                .lineLimit(1)
                                        }
                                        .frame(width: 60)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(accent.title)
                                    .accessibilityAddTraits(
                                        theme.accent == accent ? .isSelected : []
                                    )
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                    }
                }
                .padding(18)
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Theme")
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

    private func swatchColor(_ accent: DiscordAccentColor) -> Color {
        if let value = accent.colorValue {
            return Color(hex: value)
        }
        return theme.palette.colors.accent
    }
}

private struct DiscordThemePaletteCard: View {
    let palette: DiscordPalette
    let selected: Bool

    var body: some View {
        let colors = palette.colors

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(colors.rail)
                    .frame(width: 18)

                Rectangle()
                    .fill(colors.sidebar)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(colors.input)
                        .frame(height: 7)

                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(colors.surface)
                        .frame(height: 7)

                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(colors.text.opacity(0.55))
                        .frame(width: 32, height: 5)
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(colors.chat)
            }
            .frame(height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(colors.divider, lineWidth: 1)
            }

            HStack(spacing: 6) {
                Text(palette.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DiscordTheme.accent)
                }
            }
        }
        .padding(10)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    selected ? DiscordTheme.accent : DiscordTheme.divider,
                    lineWidth: selected ? 2 : 1
                )
        }
    }
}
