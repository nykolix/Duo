import AVFoundation
import SwiftUI

struct DiscordVoiceAttachmentView: View {
    let attachment: DiscordAttachment
    let url: URL

    @ObservedObject private var theme = DiscordThemeManager.shared
    @StateObject private var playback: DiscordVoicePlayback

    init(attachment: DiscordAttachment, url: URL) {
        self.attachment = attachment
        self.url = url
        _playback = StateObject(wrappedValue: DiscordVoicePlayback(url: url))
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                playback.toggle()
            } label: {
                Group {
                    if playback.isLoading {
                        ProgressView()
                            .tint(DiscordTheme.text)
                    } else {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 34, height: 34)
                .background(DiscordTheme.accent, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(playback.isFailed)
            .accessibilityLabel(
                playback.isPlaying ? "Pause voice message" : "Play voice message"
            )

            VStack(alignment: .leading, spacing: 4) {
                if playback.isFailed {
                    Text("Couldn’t play this voice message.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DiscordTheme.muted)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DiscordTheme.subtle)

                        Text(timeLabel)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(DiscordTheme.muted)
                    }

                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(DiscordTheme.selected)
                                .frame(height: 4)

                            Capsule()
                                .fill(DiscordTheme.accent)
                                .frame(
                                    width: max(4, geometry.size.width * progress),
                                    height: 4
                                )
                        }
                    }
                    .frame(height: 4)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: 260)
        .background(
            DiscordTheme.surface,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.04), lineWidth: 1)
        }
        .onDisappear {
            playback.stop()
        }
    }

    private var progress: CGFloat {
        guard playback.duration > 0 else { return 0 }
        return CGFloat(
            min(max(playback.currentTime / playback.duration, 0), 1)
        )
    }

    private var timeLabel: String {
        let duration = Int(
            playback.duration.isFinite ? max(playback.duration, 0) : 0
        )
        let current = Int(max(playback.currentTime, 0))

        if duration > 0 {
            return "\(format(current)) / \(format(duration))"
        }
        return format(current)
    }

    private func format(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

@MainActor
final class DiscordVoicePlayback: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = true
    @Published private(set) var isFailed = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0

    private let player: AVPlayer
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    init(url: URL) {
        let player = AVPlayer(url: url)
        self.player = player

        statusObservation = player.currentItem?.observe(
            \.status,
            options: [.new]
        ) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }

                switch item.status {
                case .readyToPlay:
                    self.isLoading = false
                    let seconds = item.duration.seconds
                    if seconds.isFinite, seconds > 0 {
                        self.duration = seconds
                    }
                case .failed:
                    self.isLoading = false
                    self.isFailed = true
                    self.isPlaying = false
                default:
                    break
                }
            }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }

                let seconds = time.seconds
                if seconds.isFinite {
                    self.currentTime = max(0, seconds)
                }

                if let duration = self.player.currentItem?.duration.seconds,
                   duration.isFinite,
                   duration > 0 {
                    self.duration = duration
                }
            }
        }

        if let item = player.currentItem {
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.isPlaying = false
                    self.player.seek(to: .zero)
                    self.currentTime = 0
                }
            }
        }
    }

    func toggle() {
        guard !isFailed else { return }

        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            if duration > 0, currentTime >= duration - 0.05 {
                player.seek(to: .zero)
                currentTime = 0
            }
            player.play()
            isPlaying = true
        }
    }

    func stop() {
        player.pause()
        isPlaying = false

        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }

        statusObservation?.invalidate()
        statusObservation = nil

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }
}
