import Photos
import SwiftUI
import UIKit

struct DiscordPhotoViewerPhoto: Identifiable {
    let attachment: DiscordAttachment
    let url: URL

    var id: String {
        attachment.id
    }
}

struct DiscordPhotoViewerTarget: Identifiable {
    let attachment: DiscordAttachment

    var id: String {
        attachment.id
    }
}

struct DiscordPhotoViewerView: View {
    let photos: [DiscordPhotoViewerPhoto]

    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var horizontalDragOffset: CGFloat = 0
    @State private var isSaving = false
    @State private var isPreparingShare = false
    @State private var isCopying = false
    @State private var shareItem: DiscordSharePhotoItem?
    @State private var saveNotice: String?
    @State private var saveNoticeToken = UUID()
    @State private var saveError: String?
    @State private var saveErrorToken = UUID()

    init(photos: [DiscordPhotoViewerPhoto], initialIndex: Int = 0) {
        self.photos = photos
        let clamped = min(max(initialIndex, 0), max(photos.count - 1, 0))
        _index = State(initialValue: clamped)
    }

    init(attachment: DiscordAttachment, url: URL) {
        self.init(
            photos: [DiscordPhotoViewerPhoto(attachment: attachment, url: url)]
        )
    }

    private var currentPhoto: DiscordPhotoViewerPhoto? {
        guard photos.indices.contains(index) else { return nil }
        return photos[index]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            GeometryReader { geometry in
                photoPage(in: geometry.size)
                    .scaleEffect(scale)
                    .offset(clampedOffset(offset, in: geometry.size, scale: scale))
                    .offset(x: horizontalDragOffset)
                    .contentShape(Rectangle())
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
                                if scale > 1.01 {
                                    let next = CGSize(
                                        width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height
                                    )
                                    offset = clampedOffset(next, in: geometry.size, scale: scale)
                                } else if photos.count > 1 {
                                    horizontalDragOffset = resistedSwipeOffset(
                                        value.translation.width
                                    )
                                }
                            }
                            .onEnded { value in
                                if scale > 1.01 {
                                    offset = clampedOffset(
                                        offset,
                                        in: geometry.size,
                                        scale: scale
                                    )
                                    lastOffset = offset
                                } else if photos.count > 1 {
                                    finishSwipe(
                                        translation: value.translation.width,
                                        predicted: value.predictedEndTranslation.width,
                                        width: geometry.size.width
                                    )
                                }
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
                    .accessibilityLabel("Close photo")

                    Text(currentPhoto?.attachment.filename ?? "")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    Button {
                        sharePhoto()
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
                    .accessibilityLabel("Share photo")

                    Button {
                        copyPhoto()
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
                        savePhoto()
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
                    .accessibilityLabel("Save photo")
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
            DiscordPhotoShareSheet(image: item.image)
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

    @ViewBuilder
    private func photoPage(in size: CGSize) -> some View {
        if let photo = currentPhoto {
            AsyncImage(url: photo.url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(width: size.width, height: size.height)
                case .empty:
                    ProgressView()
                        .tint(.white)
                        .frame(width: size.width, height: size.height)
                case .failure:
                    VStack(spacing: 10) {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.7))

                        Text("Couldn’t load this photo.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(width: size.width, height: size.height)
                @unknown default:
                    EmptyView()
                }
            }
            .id(photo.id)
        }
    }

    private func resistedSwipeOffset(_ translation: CGFloat) -> CGFloat {
        let isAtStart = index == 0 && translation > 0
        let isAtEnd = index == photos.count - 1 && translation < 0
        return (isAtStart || isAtEnd) ? translation * 0.3 : translation
    }

    private func finishSwipe(translation: CGFloat, predicted: CGFloat, width: CGFloat) {
        guard photos.count > 1, width > 0 else {
            horizontalDragOffset = 0
            return
        }

        let threshold = max(56, width * 0.2)
        var nextIndex = index

        if translation < -threshold || predicted < -threshold * 1.6 {
            nextIndex = min(index + 1, photos.count - 1)
        } else if translation > threshold || predicted > threshold * 1.6 {
            nextIndex = max(index - 1, 0)
        }

        guard nextIndex != index else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                horizontalDragOffset = 0
            }
            return
        }

        let direction: CGFloat = nextIndex > index ? 1 : -1
        horizontalDragOffset = direction * width
        index = nextIndex
        resetPageZoom()
        saveNotice = nil
        saveError = nil

        withAnimation(.easeOut(duration: 0.22)) {
            horizontalDragOffset = 0
        }
    }

    private func resetPageZoom() {
        scale = 1
        lastScale = 1
        offset = .zero
        lastOffset = .zero
    }

    private func sharePhoto() {
        guard !isPreparingShare else { return }
        guard let photo = currentPhoto else { return }
        let url = photo.url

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
                shareItem = DiscordSharePhotoItem(image: image)
            } catch {
                isPreparingShare = false
                showSaveError("Couldn’t share this photo.")
            }
        }
    }

    private func copyPhoto() {
        guard !isCopying else { return }
        guard let photo = currentPhoto else { return }
        let url = photo.url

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
                showSaveNotice("Image copied")
            } catch {
                isCopying = false
                showSaveError("Couldn’t copy this photo.")
            }
        }
    }

    private func savePhoto() {
        guard !isSaving else { return }
        guard let photo = currentPhoto else { return }
        let url = photo.url

        isSaving = true
        saveNotice = nil
        saveError = nil

        Task { @MainActor in
            let allowed = await photoLibraryAddAccess()
            guard allowed else {
                isSaving = false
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
                isSaving = false
                showSaveNotice("Photo saved")
            } catch {
                isSaving = false
                showSaveError("Couldn’t save this photo.")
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

private struct DiscordSharePhotoItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct DiscordPhotoShareSheet: UIViewControllerRepresentable {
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
