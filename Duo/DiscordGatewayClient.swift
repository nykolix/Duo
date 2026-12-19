import Foundation

@MainActor
final class DiscordGatewayClient {
    private var token: String
    private let session: URLSession

    private var socket: URLSessionWebSocketTask?
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var connectionTimeoutTask: Task<Void, Never>?

    private var sequence: Int?
    private(set) var sessionID: String?
    private var resumeGatewayURL: String?
    private var heartbeatInterval: Double = 41.25
    private var awaitingHeartbeatAck = false
    private var isConnecting = false
    private var shouldRun = false
    private var reconnectAttempt = 0

    private(set) var isReady = false
    var onMessageCreate: ((DiscordMessage) -> Void)?
    var onPresenceUpdate: (([String: Any]) -> Void)?
    var onReady: (() -> Void)?
    var onReadyData: (([String: Any]) -> Void)?
    var onConnectionStateChange: ((Bool) -> Void)?
    var onStatusChange: ((String) -> Void)?
    var onCloseDetail: ((String) -> Void)?
    var initialPresenceStatus = "unknown"
    private var hasIdentified = false

    init(token: String) {
        self.token = token

        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15

        self.session = URLSession(configuration: configuration)
    }

    func updateToken(_ newToken: String) {
        token = newToken
    }

    func start() {
        shouldRun = true

        if socket != nil || isConnecting {
            return
        }

        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        connect()
    }

    func disconnect() {
        shouldRun = false
        reconnectTask?.cancel()
        reconnectTask = nil
        closeSocket()
    }

    private func connect() {
        guard shouldRun, !isConnecting, socket == nil else { return }

        guard let url = gatewayURL() else {
            scheduleReconnect()
            return
        }

        isConnecting = true
        setReady(false)
        awaitingHeartbeatAck = false
        onStatusChange?("Connecting…")

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(
            DiscordClientProperties.userAgent,
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue(
            DiscordClientProperties.header,
            forHTTPHeaderField: "X-Super-Properties"
        )
        request.setValue("en-US", forHTTPHeaderField: "X-Discord-Locale")
        request.setValue(
            "en-US,en;q=0.9",
            forHTTPHeaderField: "Accept-Language"
        )
        request.setValue("https://discord.com", forHTTPHeaderField: "Origin")

        let socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = 8 * 1024 * 1024
        self.socket = socket
        socket.resume()

        let socketForLoop = socket

        Task { [weak self] in
            await self?.receiveLoop(for: socketForLoop)
        }

        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = Task { [weak self, socketForLoop] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)

            guard !Task.isCancelled, let self else { return }
            guard self.socket === socketForLoop, self.isConnecting else { return }

            self.onStatusChange?("Connection timed out; retrying…")
            self.reconnect()
        }
    }

    private func gatewayURL() -> URL? {
        if let resumeGatewayURL, !resumeGatewayURL.isEmpty {
            let base = resumeGatewayURL.trimmingCharacters(
                in: CharacterSet(charactersIn: "/")
            )
            if let url = URL(string: "\(base)/?v=10&encoding=json") {
                return url
            }
        }

        return URL(string: "wss://gateway.discord.gg/?v=10&encoding=json")
    }

    private func receiveLoop(for socket: URLSessionWebSocketTask) async {
        while self.socket === socket {
            do {
                let message = try await socket.receive()
                guard self.socket === socket else { return }

                let data: Data

                switch message {
                case .string(let text):
                    data = Data(text.utf8)
                case .data(let payload):
                    data = payload
                @unknown default:
                    continue
                }

                guard let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }

                await handlePayload(payload)
            } catch {
                guard self.socket === socket else { return }
                let detail = self.closeDescription()
                self.handleSocketClosed(
                    detail: detail.isEmpty ? "Error: \(error.localizedDescription)" : detail
                )
                return
            }
        }
    }

    private func handlePayload(_ payload: [String: Any]) async {
        if let incomingSequence = payload["s"] as? Int {
            sequence = incomingSequence
        }

        guard let op = payload["op"] as? Int else { return }
        let data = payload["d"]

        switch op {
        case 10:
            if let hello = data as? [String: Any],
               let interval = hello["heartbeat_interval"] as? Double {
                heartbeatInterval = max(interval / 1000, 1)
            }

            connectionTimeoutTask?.cancel()
            connectionTimeoutTask = nil
            isConnecting = false
            awaitingHeartbeatAck = false

            startHeartbeat()
            await sendHeartbeat()

            if sessionID != nil, sequence != nil {
                onStatusChange?("Resuming…")
                await sendResume()
            } else {
                onStatusChange?("Identifying…")
                await sendIdentify()
            }

        case 11:
            awaitingHeartbeatAck = false

        case 1:
            await sendHeartbeat()

        case 0:
            if let eventName = payload["t"] as? String {
                handleDispatch(type: eventName, data: data)
            }

        case 7:
            reconnect()

        case 9:
            if let resumable = data as? Bool, !resumable {
                clearSession()
            }
            reconnect()

        default:
            break
        }
    }

    private func handleDispatch(type: String, data: Any?) {
        switch type {
        case "READY":
            guard let ready = data as? [String: Any] else { return }

            if let incomingSessionID = ready["session_id"] as? String {
                sessionID = incomingSessionID
            }
            if let incomingResumeURL = ready["resume_gateway_url"] as? String {
                resumeGatewayURL = incomingResumeURL
            }

            reconnectAttempt = 0
            isConnecting = false
            connectionTimeoutTask?.cancel()
            connectionTimeoutTask = nil
            setReady(true)
            onStatusChange?("Ready")
            onReadyData?(ready)
            onReady?()

        case "RESUMED":
            reconnectAttempt = 0
            isConnecting = false
            setReady(true)
            onStatusChange?("Ready (resumed)")
            onReady?()

        case "MESSAGE_CREATE":
            guard let data, let message = decodeMessage(data) else { return }
            onMessageCreate?(message)

        case "PRESENCE_UPDATE":
            if let data = data as? [String: Any] {
                onPresenceUpdate?(data)
            }

        default:
            break
        }
    }

    private func decodeMessage(_ value: Any) -> DiscordMessage? {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else {
            return nil
        }

        return try? JSONDecoder().decode(DiscordMessage.self, from: data)
    }

    private func sendResume() async {
        guard let sessionID, let sequence else {
            await sendIdentify()
            return
        }

        await sendPayload([
            "op": 6,
            "d": [
                "token": token,
                "session_id": sessionID,
                "seq": sequence
            ]
        ])
    }

    private func sendIdentify() async {
        let presenceStatus = hasIdentified ? initialPresenceStatus : "unknown"
        hasIdentified = true

        await sendPayload([
            "op": 2,
            "d": [
                "token": token,
                "properties": DiscordClientProperties.gatewayProperties,
                "compress": false,
                "large_threshold": 250,
                "capabilities": 22013,
                "presence": [
                    "since": 0,
                    "activities": [],
                    "status": presenceStatus,
                    "afk": false
                ]
            ]
        ])
    }

    private func sendHeartbeat() async {
        guard socket != nil else { return }

        awaitingHeartbeatAck = true
        await sendPayload([
            "op": 1,
            "d": sequence ?? NSNull()
        ])
    }

    private func sendPayload(_ payload: [String: Any]) async {
        guard let socket,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else {
            return
        }

        try? await socket.send(.string(text))
    }

    @discardableResult
    func updatePresence(activity: [String: Any]?, status: String) -> Bool {
        guard socket != nil, isReady else { return false }

        let payload: [String: Any] = [
            "op": 3,
            "d": [
                "since": 0,
                "activities": activity.map { [$0] } ?? [],
                "status": status,
                "afk": false
            ]
        ]

        Task { [weak self] in
            await self?.sendPayload(payload)
        }

        return true
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()

        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }

                let interval = self.heartbeatInterval
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))

                guard !Task.isCancelled, self.socket != nil else { return }

                if self.awaitingHeartbeatAck {
                    self.reconnect()
                    return
                }

                await self.sendHeartbeat()
            }
        }
    }

    private func handleSocketClosed(detail: String? = nil) {
        let code = socket?.closeCode.rawValue ?? 0
        let description = detail ?? closeDescription()

        let nonResumable: Set<Int> = [4003, 4004, 4007, 4009, 4010, 4011, 4012, 4013, 4014]
        if nonResumable.contains(code) {
            clearSession()
        }

        closeSocket()
        let status = description.isEmpty ? "Socket closed" : description
        onStatusChange?(status)
        onCloseDetail?(status)

        if shouldRun {
            scheduleReconnect()
        }
    }

    private func closeDescription() -> String {
        guard let socket else { return "" }

        let code = socket.closeCode.rawValue
        let reasonData = socket.closeReason
        let reason = reasonData.flatMap { String(data: $0, encoding: .utf8) } ?? ""

        var text = "Socket closed (\(code)"
        if !reason.isEmpty {
            text += " \(reason)"
        }
        text += ")"

        if code == 0 {
            if let response = socket.response as? HTTPURLResponse {
                text += " HTTP \(response.statusCode)"
            } else {
                text += " no close frame"
            }
        }

        return text
    }

    private func reconnect() {
        closeSocket()

        if shouldRun {
            scheduleReconnect()
        }
    }

    private func scheduleReconnect() {
        guard shouldRun else { return }

        reconnectTask?.cancel()

        let delay = min(pow(2, Double(reconnectAttempt)), 15)
        reconnectAttempt += 1

        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))

            guard !Task.isCancelled, let self else { return }
            self.connect()
        }
    }

    private func closeSocket() {
        heartbeatTask?.cancel()
        heartbeatTask = nil

        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = nil

        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil

        isConnecting = false
        setReady(false)
        awaitingHeartbeatAck = false
        onStatusChange?("Socket closed")
    }

    private func setReady(_ ready: Bool) {
        guard isReady != ready else { return }
        isReady = ready
        onConnectionStateChange?(ready)
    }

    private func clearSession() {
        sequence = nil
        sessionID = nil
        resumeGatewayURL = nil
    }
}
