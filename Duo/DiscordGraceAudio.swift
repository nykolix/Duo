import AVFoundation
import Foundation

final class DiscordGraceAudio {
    static let shared = DiscordGraceAudio()

    private var player: AVAudioPlayer?
    private var isActive = false

    private init() {}

    func start() {
        guard !isActive else { return }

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

    func stop() {
        guard isActive else { return }

        player?.stop()
        player = nil

        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )

        isActive = false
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
