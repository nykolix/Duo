import Foundation

@MainActor
final class DiscordGatewayTemporaryConnection {
    private let session: URLSession
    private let timeoutNanoseconds: UInt64 = 8_000_000_000

    private var socket: URLSessionWebSocketTask?
    private var heartbeatTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var readyContinuation: CheckedContinuation<Bool, Never>?

    private var token: String?
    private var sequence: Int?
    private var heartbeatInterval: Double = 41.25
    private var isReady = false
    private var didFinish = false

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        session = URLSession(configuration: configuration)
    }

    func connect(token: String) async -> Bool {
        guard !token.isEmpty,
              let url = URL(string: "wss://gateway.discord.gg/?v=10&encoding=json") else {
            return false
        }

        self.token = token

        let socket = session.webSocketTask(with: url)
        socket.maximumMessageSize = 8 * 1024 * 1024
        self.socket = socket
        socket.resume()

        return await withCheckedContinuation { continuation in
            readyContinuation = continuation

            Task { [weak self] in
                await self?.receiveLoop()
            }

            timeoutTask = Task { [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: self.timeoutNanoseconds)

                guard !Task.isCancelled, !self.isReady else { return }

                self.finish(success: false)
            }
        }
    }

    func disconnect() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil

        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
    }

    private func receiveLoop() async {
        while let socket {
            do {
                let message = try await socket.receive()
                let data: Data

                switch message {
                case .string(let text):
                    data = Data(text.utf8)
                case .data(let payload):
                    data = payload
                @unknown default:
                    continue
                }

                guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let op = payload["op"] as? Int else {
                    continue
                }

                if let incomingSequence = payload["s"] as? Int {
                    sequence = incomingSequence
                }

                switch op {
                case 10:
                    if let hello = payload["d"] as? [String: Any],
                       let interval = hello["heartbeat_interval"] as? Double {
                        heartbeatInterval = max(interval / 1000, 1)
                    }
                    await sendIdentify()
                    startHeartbeat()

                case 0:
                    if let eventName = payload["t"] as? String, eventName == "READY" {
                        markReady()
                    }

                case 9:
                    finish(success: false)

                case 7:
                    finish(success: false)

                default:
                    break
                }
            } catch {
                if isReady {
                    disconnect()
                } else {
                    finish(success: false)
                }
                return
            }
        }
    }

    private func sendIdentify() async {
        guard let socket, let token else { return }

        let payload: [String: Any] = [
            "op": 2,
            "d": [
                "token": token,
                "properties": [
                    "os": "iOS",
                    "browser": "Duo",
                    "device": "iPhone"
                ],
                "compress": false,
                "large_threshold": 250
            ]
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else {
            return
        }

        try? await socket.send(.string(text))
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()

        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }

                let interval = self.heartbeatInterval
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))

                guard !Task.isCancelled else { return }
                await self.sendHeartbeat()
            }
        }
    }

    private func sendHeartbeat() async {
        guard let socket else { return }

        let payload: [String: Any] = [
            "op": 1,
            "d": sequence ?? NSNull()
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else {
            return
        }

        try? await socket.send(.string(text))
    }

    private func markReady() {
        guard !isReady, !didFinish else { return }

        isReady = true
        timeoutTask?.cancel()
        timeoutTask = nil

        readyContinuation?.resume(returning: true)
        readyContinuation = nil
    }

    private func finish(success: Bool) {
        guard !didFinish else { return }

        didFinish = true
        isReady = success

        heartbeatTask?.cancel()
        heartbeatTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil

        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil

        readyContinuation?.resume(returning: success)
        readyContinuation = nil
    }
}
