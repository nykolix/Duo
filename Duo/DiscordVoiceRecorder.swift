import AVFoundation
import Combine
import Foundation

struct DiscordVoiceRecording {
    let data: Data
    let filename: String
    let mimeType: String
}

@MainActor
final class DiscordVoiceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private var timer: Timer?
    private var isStarting = false
    private var startGeneration = 0
    private var didActivateSession = false

    func start() async {
        guard !isRecording, !isStarting else { return }

        isStarting = true
        startGeneration += 1
        let generation = startGeneration
        errorMessage = nil

        defer {
            if startGeneration == generation {
                isStarting = false
            }
        }

        let granted = await requestPermission()
        guard startGeneration == generation else { return }
        guard granted else {
            errorMessage = "Microphone access is off. Allow Uno to use the microphone in Settings."
            return
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetooth]
            )
            try audioSession.setActive(true)
            didActivateSession = true

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]

            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.prepareToRecord()

            guard recorder.record() else {
                errorMessage = "Couldn’t start recording."
                deactivateSession()
                return
            }

            self.recorder = recorder
            self.fileURL = url
            elapsed = 0
            isRecording = true
            startTimer()
        } catch {
            deactivateSession()
            errorMessage = "Couldn’t start recording."
        }
    }

    func stop() -> DiscordVoiceRecording? {
        guard isRecording, let recorder, let fileURL else { return nil }

        recorder.stop()
        timer?.invalidate()
        timer = nil
        self.recorder = nil
        self.fileURL = nil
        isRecording = false
        elapsed = 0
        deactivateSession()

        let data = (try? Data(contentsOf: fileURL)) ?? Data()
        try? FileManager.default.removeItem(at: fileURL)

        guard !data.isEmpty else {
            errorMessage = "That recording was empty. Try again."
            return nil
        }

        return DiscordVoiceRecording(
            data: data,
            filename: "voice-message.m4a",
            mimeType: "audio/mp4"
        )
    }

    func cancel() {
        startGeneration += 1
        isStarting = false

        if let recorder {
            recorder.stop()
        }
        timer?.invalidate()
        timer = nil
        recorder = nil

        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        fileURL = nil
        isRecording = false
        elapsed = 0
        deactivateSession()
    }

    func setError(_ message: String?) {
        errorMessage = message
    }

    private func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func startTimer() {
        timer?.invalidate()

        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let recorder = self.recorder, self.isRecording else {
                    return
                }
                self.elapsed = recorder.currentTime
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func deactivateSession() {
        guard didActivateSession else { return }
        didActivateSession = false
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
    }
}
