import AVFoundation
import Foundation

final class DiscordGraceAudio {
    static let shared = DiscordGraceAudio()

    private var player: AVAudioPlayer?
    private var isActive = false
    private var observers: [NSObjectProtocol] = []
    private var reactivationGeneration = 0
    var onExternalAudioStarted: (() -> Void)?

    var isPlaying: Bool {
        player?.isPlaying == true
    }

    private init() {
        let audioSession = AVAudioSession.sharedInstance()
        let center = NotificationCenter.default

        observers.append(
            center.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: audioSession,
                queue: .main
            ) { [weak self] notification in
                self?.handleInterruption(notification)
            }
        )

        observers.append(
            center.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: audioSession,
                queue: .main
            ) { [weak self] _ in
                self?.restartPlaybackIfNeeded()
            }
        )

        observers.append(
            center.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.restartPlayback(forceNewPlayer: true)
            }
        )

        observers.append(
            center.addObserver(
                forName: AVAudioSession.silenceSecondaryAudioHintNotification,
                object: audioSession,
                queue: .main
            ) { [weak self] notification in
                self?.handleSecondaryAudioHint(notification)
            }
        )
    }

    func start() {
        if isActive {
            ensurePlaying()
            return
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playback,
                mode: .default,
                options: [.mixWithOthers]
            )
            try audioSession.setActive(true)

            let player = try AVAudioPlayer(data: Self.silentWAV())
            player.numberOfLoops = -1
            player.volume = 1
            player.prepareToPlay()
            player.play()

            self.player = player
            isActive = true
        } catch {
            player?.stop()
            player = nil
            try? AVAudioSession.sharedInstance().setActive(
                false,
                options: .notifyOthersOnDeactivation
            )
            isActive = false
        }
    }

    /// Kept for the inactive transition so the session is already playing
    /// when the app moves to the background.
    func ensurePlaying() {
        guard isActive else {
            start()
            return
        }

        restartPlaybackIfNeeded()
    }

    func stop() {
        guard isActive else { return }

        reactivationGeneration += 1
        player?.stop()
        player = nil

        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )

        isActive = false
    }

    private func handleInterruption(_ notification: Notification) {
        guard isActive,
              let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        switch type {
        case .began:
            // Another app (often Roblox) took audio. Tell the session right
            // away, then try to rejoin as a mixable session so Uno keeps
            // running in the background.
            onExternalAudioStarted?()
            restartPlayback(forceNewPlayer: false)
            scheduleReactivation()
        case .ended:
            reactivationGeneration += 1
            restartPlayback(forceNewPlayer: false)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.restartPlaybackIfNeeded()
            }
        @unknown default:
            break
        }
    }

    private func handleSecondaryAudioHint(_ notification: Notification) {
        guard isActive,
              let info = notification.userInfo,
              let raw = info[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? NSNumber,
              AVAudioSession.SilenceSecondaryAudioHintType(rawValue: raw.uintValue) == .begin else {
            return
        }

        onExternalAudioStarted?()
        scheduleReactivation()
    }

    private func scheduleReactivation() {
        reactivationGeneration += 1
        let generation = reactivationGeneration

        for attempt in 0..<6 {
            let delay = 0.4 * Double(attempt + 1)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self,
                      self.isActive,
                      self.reactivationGeneration == generation else {
                    return
                }
                if self.player?.isPlaying != true {
                    self.restartPlayback(forceNewPlayer: attempt > 0)
                }
            }
        }
    }

    private func restartPlaybackIfNeeded() {
        guard isActive else { return }
        guard player?.isPlaying != true else { return }
        restartPlayback(forceNewPlayer: false)
    }

    private func restartPlayback(forceNewPlayer: Bool) {
        guard isActive else { return }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playback,
                mode: .default,
                options: [.mixWithOthers]
            )
            try audioSession.setActive(true)

            if forceNewPlayer || player == nil {
                player?.stop()
                let player = try AVAudioPlayer(data: Self.silentWAV())
                player.numberOfLoops = -1
                player.volume = 1
                player.prepareToPlay()
                self.player = player
            }

            player?.play()
        } catch {
            // The next inactive transition or foreground return retries.
        }
    }

    private static func silentWAV() -> Data {
        let sampleRate: UInt32 = 8_000
        let sampleCount: UInt32 = 8_000
        let dataSize = sampleCount * 2

        var data = Data()
        data.append(contentsOf: "RIFF".utf8)
        data.appendLittleEndian(UInt32(36) + dataSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        data.appendLittleEndian(UInt32(16))
        data.appendLittleEndian(UInt16(1))
        data.appendLittleEndian(UInt16(1))
        data.appendLittleEndian(sampleRate)
        data.appendLittleEndian(sampleRate * 2)
        data.appendLittleEndian(UInt16(2))
        data.appendLittleEndian(UInt16(16))
        data.append(contentsOf: "data".utf8)
        data.appendLittleEndian(dataSize)

        // A barely audible 60 Hz tone keeps the audio session considered active.
        var samples = Data(capacity: Int(dataSize))
        for index in 0..<Int(sampleCount) {
            let phase = Double(index) / Double(sampleRate)
            let value = Int16(sin(phase * 2 * Double.pi * 60) * 4)
            samples.appendLittleEndian(value)
        }
        data.append(samples)

        return data
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var remaining = UInt64(truncatingIfNeeded: value)

        for _ in 0..<MemoryLayout<T>.size {
            append(UInt8(remaining & 0xFF))
            remaining >>= 8
        }
    }
}
