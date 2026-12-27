import SwiftUI

/// Shows image attachments from a channel's loaded messages, newest first.
struct DiscordMediaGalleryView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let channelID: String

    @Environment(\.dismiss) private var dismiss
    @State private var photoTarget: DiscordPhotoViewerTarget?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 4),
        count: 3
    )

    private var images: [DiscordAttachment] {
        session.messages(for: channelID)
            .reversed()
            .flatMap { message in
                (message.attachments ?? []).filter { $0.imageURL != nil }
            }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                if images.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.title3)
                            .foregroundStyle(DiscordTheme.subtle)

                        Text("No media in this channel yet.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 28)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 4) {
                            ForEach(images) { attachment in
                                if let url = attachment.imageURL {
                                    Button {
                                        photoTarget = DiscordPhotoViewerTarget(
                                            attachment: attachment
                                        )
                                    } label: {
                                        thumbnail(url: url)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Open \(attachment.filename)")
                                }
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .navigationTitle("Media")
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
        .fullScreenCover(item: $photoTarget) { target in
            if let url = target.attachment.imageURL {
                DiscordPhotoViewerView(attachment: target.attachment, url: url)
            }
        }
    }

    private func thumbnail(url: URL) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .empty:
                        ZStack {
                            DiscordTheme.elevated

                            ProgressView()
                                .tint(DiscordTheme.accent)
                        }
                    case .failure:
                        ZStack {
                            DiscordTheme.elevated

                            Image(systemName: "photo")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                    @unknown default:
                        DiscordTheme.elevated
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
