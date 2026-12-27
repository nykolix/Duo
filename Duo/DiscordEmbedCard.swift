import Photos
import SwiftUI
import UIKit

/// A compact card for a Discord embed or link preview under a message.
struct DiscordEmbedCard: View {
    let embed: DiscordEmbed
    let spoilerScope: String
    let revealedSpoilers: Set<String>
    let onRevealSpoiler: (String) -> Void
    let onOpenLink: (URL) -> Void
    let channelName: (String) -> String?
    let onOpenChannel: (String) -> Void

    @State private var savingURL: URL?
    @State private var saveNotice: String?
    @State private var saveNoticeToken = UUID()
    @State private var saveError: String?
    @State private var saveErrorToken = UUID()

    private var accentColor: Color {
        if let value = embed.accentColor {
            return Color(hex: value)
        }
        return DiscordTheme.subtle
    }

    private var title: String? {
        let trimmed = embed.title?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private var descriptionText: String? {
        let trimmed = embed.description?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private var thumbnailURL: URL? {
        embed.thumbnail?.imageURL
    }

    private var imageURL: URL? {
        embed.image?.imageURL
    }

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(accentColor)
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 6) {
                if let siteName = embed.siteName {
                    siteNameView(siteName)
                }

                if let title {
                    titleView(title)
                }

                if descriptionText != nil || thumbnailURL != nil {
                    HStack(alignment: .top, spacing: 10) {
                        if let descriptionText {
                            DiscordMessageText(
                                content: descriptionText,
                                onOpenLink: onOpenLink,
                                fontSize: 14,
                                textColor: DiscordTheme.muted,
                                channelName: channelName,
                                onOpenChannel: onOpenChannel,
                                spoilerScope: spoilerScope,
                                revealedSpoilers: revealedSpoilers,
                                onRevealSpoiler: onRevealSpoiler
                            )
                        }

                        if let thumbnailURL {
                            mediaView(
                                url: thumbnailURL,
                                width: 64,
                                height: 64,
                                fullWidth: false
                            )
                        }
                    }
                }

                if let imageURL {
                    mediaView(
                        url: imageURL,
                        width: 260,
                        height: 170,
                        fullWidth: true
                    )
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DiscordTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(DiscordTheme.divider, lineWidth: 1)
        }
        .overlay {
            if let saveNotice {
                noticePill(
                    saveNotice,
                    systemImage: "checkmark.circle.fill",
                    tint: .green
                )
                .allowsHitTesting(false)
                .accessibilityLabel(saveNotice)
            } else if let saveError {
                noticePill(
                    saveError,
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .red
                )
                .allowsHitTesting(false)
                .accessibilityLabel(saveError)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func noticePill(
        _ text: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)

            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.6), in: Capsule())
    }

    @ViewBuilder
    private func siteNameView(_ siteName: String) -> some View {
        if let url = embed.linkURL {
            Button {
                onOpenLink(url)
            } label: {
                Text(siteName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DiscordTheme.muted)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(siteName)")
        } else {
            Text(siteName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DiscordTheme.muted)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func titleView(_ title: String) -> some View {
        if let url = embed.linkURL {
            Button {
                onOpenLink(url)
            } label: {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DiscordTheme.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(title)")
        } else {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DiscordTheme.text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func mediaView(
        url: URL,
        width: CGFloat,
        height: CGFloat,
        fullWidth: Bool
    ) -> some View {
        let content = AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                if fullWidth {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: width, maxHeight: height, alignment: .leading)
                } else {
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                        .clipped()
                }
            case .empty:
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(DiscordTheme.input)

                    ProgressView()
                        .tint(DiscordTheme.accent)
                }
                .frame(width: width, height: height)
            case .failure:
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(DiscordTheme.input)

                    Image(systemName: "photo")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DiscordTheme.subtle)
                }
                .frame(width: width, height: height)
            @unknown default:
                EmptyView()
            }
        }
        .overlay {
            if savingURL == url {
                ZStack {
                    Color.black.opacity(0.35)

                    ProgressView()
                        .tint(.white)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

        Group {
            if let linkURL = embed.linkURL {
                Button {
                    onOpenLink(linkURL)
                } label: {
                    content
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fullWidth ? "Open image link" : "Open thumbnail link")
            } else {
                content
            }
        }
        .contextMenu {
            Button {
                saveImage(url)
            } label: {
                Label("Save Image", systemImage: "square.and.arrow.down")
            }
        }
    }

    private func saveImage(_ url: URL) {
        guard savingURL == nil else { return }

        savingURL = url
        saveNotice = nil
        saveError = nil

        Task { @MainActor in
            let allowed = await photoLibraryAddAccess()
            guard allowed else {
                savingURL = nil
                showSaveError("Allow Photos access in Settings to save photos.")
                return
            }

            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                if let http = response as? HTTPURLResponse,
                   !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                guard let image = UIImage(data: data) else {
                    throw URLError(.cannotDecodeContentData)
                }

                try await writeToPhotoLibrary(image)
                savingURL = nil
                showSaveNotice("Image saved")
            } catch {
                savingURL = nil
                showSaveError("Couldn’t save this image.")
            }
        }
    }

    private func photoLibraryAddAccess() async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .authorized || status == .limited { return true }
        if status == .denied || status == .restricted { return false }

        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
                continuation.resume(
                    returning: newStatus == .authorized || newStatus == .limited
                )
            }
        }
    }

    private func writeToPhotoLibrary(_ image: UIImage) async throws {
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? URLError(.cannotWriteToFile))
                }
            })
        }
    }

    private func showSaveNotice(_ text: String) {
        let token = UUID()
        saveNoticeToken = token
        saveError = nil
        saveNotice = text

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard saveNoticeToken == token else { return }
            saveNotice = nil
        }
    }

    private func showSaveError(_ text: String) {
        let token = UUID()
        saveErrorToken = token
        saveNotice = nil
        saveError = text

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard saveErrorToken == token else { return }
            saveError = nil
        }
    }
}
