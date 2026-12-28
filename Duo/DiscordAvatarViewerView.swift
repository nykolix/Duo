import Photos
import SwiftUI
import UIKit

/// Full-screen viewer for a profile avatar, with zoom and pan gestures.
struct DiscordAvatarViewerView: View {
    let user: DiscordUser
    let name: String

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var isSaving = false
    @State private var isPreparingShare = false
    @State private var isCopying = false
    @State private var shareItem: DiscordAvatarShareItem?
    @State private var saveNotice: String?
    @State private var saveNoticeToken = UUID()
    @State private var saveError: String?
    @State private var saveErrorToken = UUID()

    private var url: URL? {
        DiscordCDN.avatarURL(for: user, size: 1024)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height)

                ZStack {
                    avatarContent(side: side)
                        .scaleEffect(scale)
                        .offset(clampedOffset(offset, in: geometry.size, scale: scale))
                        .contentShape(Rectangle())
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let next = lastScale * value.magnification
                            scale = min(max(next, 1), 5)
                        }
                        .onEnded { _ in
                            lastScale = scale
                            if scale <= 1.01 {
                                resetZoom()
                            } else {
                                offset = clampedOffset(
                                    offset,
                                    in: geometry.size,
                                    scale: scale
                                )
                                lastOffset = offset
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in
                            guard scale > 1.01 else { return }
                            let next = CGSize(
                                width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height
                            )
                            offset = clampedOffset(next, in: geometry.size, scale: scale)
                        }
                        .onEnded { _ in
                            guard scale > 1.01 else {
                                resetZoom()
                                return
                            }
                            offset = clampedOffset(
                                offset,
                                in: geometry.size,
                                scale: scale
                            )
                            lastOffset = offset
                        }
                )
                .onTapGesture(count: 2) {
                    toggleZoom()
                }
            }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(
                                Color.black.opacity(0.45),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close avatar")

                    Text(name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    Button {
                        shareAvatar()
                    } label: {
                        Group {
                            if isPreparingShare {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(
                            Color.black.opacity(0.45),
                            in: Circle()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isPreparingShare)
                    .accessibilityLabel("Share avatar")

                    Button {
                        copyAvatar()
                    } label: {
                        Group {
                            if isCopying {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(
                            Color.black.opacity(0.45),
                            in: Circle()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isCopying)
                    .accessibilityLabel("Copy image")

                    Button {
                        saveAvatar()
                    } label: {
                        Group {
                            if isSaving {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "square.and.arrow.down")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(
                            Color.black.opacity(0.45),
                            in: Circle()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                    .accessibilityLabel("Save avatar")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.45))

                if let saveNotice {
                    noticePill(
                        saveNotice,
                        systemImage: "checkmark.circle.fill",
                        tint: .green
                    )
                    .padding(.top, 10)
                    .accessibilityLabel(saveNotice)
                } else if let saveError {
                    noticePill(
                        saveError,
                        systemImage: "exclamationmark.triangle.fill",
                        tint: .red
                    )
                    .padding(.top, 10)
                    .accessibilityLabel(saveError)
                }

                Spacer(minLength: 0)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .sheet(item: $shareItem) { item in
            DiscordAvatarShareSheet(image: item.image)
        }
    }

    @ViewBuilder
    private func avatarContent(side: CGFloat) -> some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(width: side, height: side)
                        .clipShape(Circle())
                case .empty:
                    ProgressView()
                        .tint(.white)
                        .frame(width: side, height: side)
                case .failure:
                    VStack(spacing: 10) {
                        Image(systemName: "person.crop.circle")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.7))

                        Text("Couldn’t load this avatar.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(width: side, height: side)
                @unknown default:
                    EmptyView()
                }
            }
        } else {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 64))
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: side, height: side)
        }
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

    private func shareAvatar() {
        guard !isPreparingShare else { return }
        guard let url else { return }

        isPreparingShare = true
        saveNotice = nil
        saveError = nil

        Task { @MainActor in
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                if let http = response as? HTTPURLResponse,
                   !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                guard let image = UIImage(data: data) else {
                    throw URLError(.cannotDecodeContentData)
                }

                isPreparingShare = false
                shareItem = DiscordAvatarShareItem(image: image)
            } catch {
                isPreparingShare = false
                showSaveError("Couldn’t share this avatar.")
            }
        }
    }

    private func copyAvatar() {
        guard !isCopying else { return }
        guard let url else { return }

        isCopying = true
        saveNotice = nil
        saveError = nil

        Task { @MainActor in
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                if let http = response as? HTTPURLResponse,
                   !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                guard let image = UIImage(data: data) else {
                    throw URLError(.cannotDecodeContentData)
                }

                UIPasteboard.general.image = image
                isCopying = false
                showSaveNotice("Avatar copied")
            } catch {
                isCopying = false
                showSaveError("Couldn’t copy this avatar.")
            }
        }
    }

    private func saveAvatar() {
        guard !isSaving else { return }

        isSaving = true
        saveNotice = nil
        saveError = nil

        Task { @MainActor in
            guard let url else {
                isSaving = false
                showSaveError("Couldn’t save this avatar.")
                return
            }

            let allowed = await photoLibraryAddAccess()
            guard allowed else {
                isSaving = false
                showSaveError("Allow Photos access in Settings to save avatars.")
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
                isSaving = false
                showSaveNotice("Avatar saved")
            } catch {
                isSaving = false
                showSaveError("Couldn’t save this avatar.")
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

    private func toggleZoom() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
            if scale > 1.01 {
                scale = 1
                lastScale = 1
                offset = .zero
                lastOffset = .zero
            } else {
                scale = 2.5
                lastScale = 2.5
                offset = .zero
                lastOffset = .zero
            }
        }
    }

    private func resetZoom() {
        offset = .zero
        lastOffset = .zero
    }

    private func clampedOffset(
        _ candidate: CGSize,
        in size: CGSize,
        scale: CGFloat
    ) -> CGSize {
        guard scale > 1 else { return .zero }

        let maxX = max(0, (size.width * (scale - 1)) / 2)
        let maxY = max(0, (size.height * (scale - 1)) / 2)

        return CGSize(
            width: min(max(candidate.width, -maxX), maxX),
            height: min(max(candidate.height, -maxY), maxY)
        )
    }
}

private struct DiscordAvatarShareItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct DiscordAvatarShareSheet: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: [image],
            applicationActivities: nil
        )
    }

    func updateUIViewController(
        _ controller: UIActivityViewController,
        context: Context
    ) {}
}
