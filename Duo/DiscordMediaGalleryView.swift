import SwiftUI

/// Shows image attachments from a channel's loaded messages, newest first.
struct DiscordMediaGalleryView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var theme = DiscordThemeManager.shared
    let channelID: String

    @Environment(\.dismiss) private var dismiss
    @State private var viewerTarget: DiscordGalleryViewerTarget?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 4),
        count: 3
    )

    private var photos: [DiscordPhotoViewerPhoto] {
        session.messages(for: channelID)
            .reversed()
            .flatMap { message in
                (message.attachments ?? []).compactMap { attachment in
                    guard let url = attachment.imageURL else { return nil }
                    return DiscordPhotoViewerPhoto(
                        attachment: attachment,
                        url: url
                    )
                }
            }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DiscordTheme.sidebar.ignoresSafeArea()

                if photos.isEmpty {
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
                            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                                Button {
                                    viewerTarget = DiscordGalleryViewerTarget(
                                        photos: photos,
                                        initialIndex: index
                                    )
                                } label: {
                                    thumbnail(url: photo.url)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(
                                    "Open \(photo.attachment.filename)"
                                )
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
        .fullScreenCover(item: $viewerTarget) { target in
            DiscordPhotoViewerView(
                photos: target.photos,
                initialIndex: target.initialIndex
            )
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

private struct DiscordGalleryViewerTarget: Identifiable {
    let photos: [DiscordPhotoViewerPhoto]
    let initialIndex: Int

    var id: String {
        guard photos.indices.contains(initialIndex) else { return "gallery" }
        return photos[initialIndex].id
    }
}
