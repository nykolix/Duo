import SwiftUI

/// Full-screen viewer for a profile avatar, with zoom and pan gestures.
struct DiscordAvatarViewerView: View {
    let user: DiscordUser
    let name: String

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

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
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.45))

                Spacer(minLength: 0)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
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
