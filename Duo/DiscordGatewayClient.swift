import Foundation

enum DiscordPresencePriority {
    case low
    case high
}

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
    private var connectStartedAt: Date?
    private var lastReceiveAt = Date()
    private var connectionPhase = "none"
    private var presenceSubscriptions: [String: Set<String>] = [:]

    private struct PresenceUpdate {
        let activities: [[String: Any]]
        let status: String
        let signature: String
        let priority: DiscordPresencePriority
        let force: Bool
    }

    // Discord lets a client update its game status 5 times per 20 seconds.
    // Low-priority updates only use slots beyond the last three, so round/map
    // and phase changes go out immediately even during a busy match.
    private static let presenceWindowSeconds: TimeInterval = 20
    private static let presenceMaxUpdates = 5
    private static let presenceLowMaxExisting = 1
    private static let presenceLowMinInterval: TimeInterval = 4
    private static let presenceHighMinInterval: TimeInterval = 1

    private var desiredPresence: PresenceUpdate?
    private var pendingPresence: PresenceUpdate?
    private var lastSentPresenceSignature: String?
    private var presenceSendTask: Task<Void, Never>?
    private var presenceConnectionGeneration = 0
    private var presenceSendTimestamps: [Date] = []
    private var lastPresenceSentAt: Date?

    private(set) var isReady = false
    var onMessageCreate: ((DiscordMessage) -> Void)?
    var onMessageUpdate: ((DiscordMessage) -> Void)?
    var onMessageUpdatePartial: (([String: Any]) -> Void)?
    var onMessageDelete: ((String, String) -> Void)?
    var onTypingStart: ((DiscordTypingEvent) -> Void)?
    var onPresenceUpdate: (([String: Any]) -> Void)?
    var onVoiceStateUpdate: (([String: Any]) -> Void)?
    var onGuildCreate: (([String: Any]) -> Void)?
    var onReady: (() -> Void)?
    var onReadyData: (([String: Any]) -> Void)?
    var onReadySupplemental: (([String: Any]) -> Void)?
    var onAuthToken: ((String) -> Void)?
    var onTokenRejected: (() -> Void)?
    var onConnectionStateChange: ((Bool) -> Void)?
    var onStatusChange: ((String) -> Void)?
    var onCloseDetail: ((String) -> Void)?
    var initialPresenceStatus = "unknown"

    init(token: String) {
        self.token = token

        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil

        self.session = URLSession(configuration: configuration)
    }

    func updateToken(_ newToken: String) {
        token = newToken
    }

    func start() {
        shouldRun = true

        if socket != nil, isReady, !isConnecting {
            let staleAfter = max(90, heartbeatInterval * 2.5)
            if Date().timeIntervalSince(lastReceiveAt) > staleAfter {
                reconnect(reason: "stale connection")
                return
            }
        }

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
        desiredPresence = nil
        closeSocket()
    }

    func reconnectForPlatformChange() {
        guard shouldRun else { return }

        clearSession()
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAttempt = 0
        reconnect(reason: "client identity changed")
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
        connectStartedAt = Date()
        lastReceiveAt = Date()
        connectionPhase = "opening"
        onStatusChange?("Connecting…")

        var request = URLRequest(url: url)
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
        socket.maximumMessageSize = 64 * 1024 * 1024
        self.socket = socket
        resetPresenceTransport()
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
            self.reconnect(reason: "Hello timeout")
        }
    }

    private func gatewayURL() -> URL? {
        if let resumeGatewayURL, !resumeGatewayURL.isEmpty {
            let base = resumeGatewayURL.trimmingCharacters(
                in: CharacterSet(charactersIn: "/")
            )
            if let url = URL(string: "\(base)/?encoding=json&v=9") {
                return url
            }
        }

        return URL(string: "wss://gateway.discord.gg/?encoding=json&v=9")
    }

    private func receiveLoop(for socket: URLSessionWebSocketTask) async {
        while self.socket === socket {
            do {
                let message = try await socket.receive()
                guard self.socket === socket else { return }
                self.lastReceiveAt = Date()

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

                await handlePayload(payload, socket: socket)
            } catch {
                guard self.socket === socket else { return }
                self.handleSocketClosed(detail: self.closeDescription(error: error))
                return
            }
        }
    }

    private func handlePayload(
        _ payload: [String: Any],
        socket: URLSessionWebSocketTask
    ) async {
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
            connectionPhase = "hello"

            startHeartbeat()
            await sendHeartbeat()

            if sessionID != nil, sequence != nil {
                connectionPhase = "resume"
                onStatusChange?("Resuming…")
                await sendResume()
            } else {
                connectionPhase = "identify"
                onStatusChange?("Identifying…")
                await sendIdentify()
            }
            startReadyTimeout(for: socket)

        case 11:
            awaitingHeartbeatAck = false

        case 1:
            await sendHeartbeat()

        case 0:
            if let eventName = payload["t"] as? String {
                handleDispatch(type: eventName, data: data)
            }

        case 7:
            reconnect(reason: "op 7")

        case 9:
            if let resumable = data as? Bool, !resumable {
                clearSession()
            }
            reconnect(reason: "invalid session")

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

            DiscordQoSToken.record(ready["qos_token"])

            if let freshToken = ready["auth_token"] as? String {
                let normalized = DiscordConfig.normalizedToken(freshToken)
                if !normalized.isEmpty {
                    token = normalized
                    onAuthToken?(normalized)
                }
            }

            reconnectAttempt = 0
            isConnecting = false
            connectionTimeoutTask?.cancel()
            connectionTimeoutTask = nil
            connectionPhase = "ready"
            setReady(true)
            schedulePresenceDrain()
            resendPresenceSubscriptions()
            onStatusChange?("Ready")
            onReadyData?(ready)
            onReady?()

        case "READY_SUPPLEMENTAL":
            if let data = data as? [String: Any] {
                onReadySupplemental?(data)
            }

        case "RESUMED":
            reconnectAttempt = 0
            isConnecting = false
            connectionTimeoutTask?.cancel()
            connectionTimeoutTask = nil
            connectionPhase = "ready"
            lastSentPresenceSignature = nil
            if let desired = desiredPresence {
                pendingPresence = PresenceUpdate(
                    activities: desired.activities,
                    status: desired.status,
                    signature: desired.signature,
                    priority: .high,
                    force: false
                )
            }
            setReady(true)
            onStatusChange?("Ready (resumed)")
            onReady?()
            schedulePresenceDrain()

        case "MESSAGE_CREATE":
            guard let data, let message = decodeMessage(data) else { return }
            onMessageCreate?(message)

        case "MESSAGE_UPDATE":
            guard let data else { return }
            if let message = decodeMessage(data) {
                onMessageUpdate?(message)
            } else if let raw = data as? [String: Any] {
                onMessageUpdatePartial?(raw)
            }

        case "MESSAGE_DELETE":
            guard let data = data as? [String: Any],
                  let channelID = data["channel_id"] as? String,
                  let messageID = data["id"] as? String else { return }
            onMessageDelete?(channelID, messageID)

        case "TYPING_START":
            guard let data, let event = decodeTyping(data) else { return }
            onTypingStart?(event)

        case "PRESENCE_UPDATE":
            if let data = data as? [String: Any] {
                onPresenceUpdate?(data)
            }

        case "VOICE_STATE_UPDATE":
            if let data = data as? [String: Any] {
                onVoiceStateUpdate?(data)
            }

        case "GUILD_CREATE":
            if let data = data as? [String: Any] {
                onGuildCreate?(data)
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

    private func decodeTyping(_ value: Any) -> DiscordTypingEvent? {
        guard let data = value as? [String: Any],
              let channelID = data["channel_id"] as? String,
              let userID = data["user_id"] as? String else {
            return nil
        }

        var displayName: String?

        if let member = data["member"] as? [String: Any] {
            if let nick = member["nick"] as? String, !nick.isEmpty {
                displayName = nick
            } else if let user = member["user"] as? [String: Any] {
                displayName = Self.displayName(in: user)
            }
        }

        if displayName == nil, let user = data["user"] as? [String: Any] {
            displayName = Self.displayName(in: user)
        }

        if displayName == nil {
            if let global = data["global_name"] as? String, !global.isEmpty {
                displayName = global
            } else if let username = data["username"] as? String, !username.isEmpty {
                displayName = username
            }
        }

        return DiscordTypingEvent(
            channelID: channelID,
            userID: userID,
            displayName: displayName
        )
    }

    private static func displayName(in user: [String: Any]) -> String? {
        if let global = user["global_name"] as? String, !global.isEmpty {
            return global
        }
        if let username = user["username"] as? String, !username.isEmpty {
            return username
        }
        return nil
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
        let status = desiredPresence?.status ?? (
            initialPresenceStatus == "unknown"
                ? "online"
                : initialPresenceStatus
        )
        let activities: [[String: Any]] = desiredPresence?.activities ?? []

        var data: [String: Any] = [
            "token": token,
            "capabilities": DiscordClientProperties.capabilities,
            "properties": DiscordClientProperties.gatewayProperties(),
            "compress": false,
            "client_state": [
                "guild_versions": [String: Any](),
                "highest_last_message_id": "0",
                "read_state_version": 0,
                "user_guild_settings_version": -1,
                "user_settings_version": -1,
                "private_channels_version": 0,
                "api_code_version": 0
            ],
            "presence": [
                "status": status,
                "since": 0,
                "activities": activities,
                "afk": false
            ]
        ]

        data["qos_token"] = DiscordQoSToken.identifyToken()
        lastSentPresenceSignature = Self.presenceSignature(
            activities: activities,
            status: status
        )

        await sendPayload([
            "op": 2,
            "d": data
        ])
    }

    /// Restarts the connection when the session is neither READY nor RESUMED
    /// within a reasonable time, instead of sitting on a half-open Gateway.
    private func startReadyTimeout(for socket: URLSessionWebSocketTask) {
        connectionTimeoutTask?.cancel()
        connectionTimeoutTask = Task { [weak self, socket] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)

            guard !Task.isCancelled, let self else { return }
            guard self.socket === socket, !self.isReady else { return }

            self.onStatusChange?("Connection timed out; retrying…")
            self.reconnect(reason: "ready timeout")
        }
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

    /// Best-effort heartbeat sent just before the app is killed, so the
    /// Discord session stays alive for as long as its heartbeat timeout allows.
    func sendTerminationHeartbeat() {
        guard let socket else { return }

        let payload: [String: Any] = [
            "op": 1,
            "d": sequence ?? NSNull()
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else {
            return
        }

        let semaphore = DispatchSemaphore(value: 0)
        socket.send(.string(text)) { _ in
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 0.6)
    }

    @discardableResult
    func updatePresence(
        activity: [String: Any]?,
        status: String,
        priority: DiscordPresencePriority = .high,
        force: Bool = false
    ) -> Bool {
        updatePresence(
            activities: activity.map { [$0] } ?? [],
            status: status,
            priority: priority,
            force: force
        )
    }

    /// Asks Discord to send presence and activity updates for specific
    /// members of a guild, merging them with the ones already subscribed to.
    func subscribeToPresence(guildID: String, userIDs: [String]) {
        guard !guildID.isEmpty else { return }

        var members = presenceSubscriptions[guildID] ?? []
        for id in userIDs where !id.isEmpty {
            if members.count >= 4_096, !members.contains(id) { continue }
            members.insert(id)
        }

        guard !members.isEmpty ||
            presenceSubscriptions[guildID] != nil else {
            return
        }
        presenceSubscriptions[guildID] = members

        guard socket != nil, isReady else { return }
        sendPresenceSubscription(guildID: guildID, members: Array(members))
    }

    private func resendPresenceSubscriptions() {
        for (guildID, members) in presenceSubscriptions where !members.isEmpty {
            sendPresenceSubscription(guildID: guildID, members: Array(members))
        }
    }

    private func sendPresenceSubscription(
        guildID: String,
        members: [String]
    ) {
        let payload: [String: Any] = [
            "op": 14,
            "d": [
                "guild_id": guildID,
                "typing": true,
                "activities": true,
                "threads": true,
                "members": members,
                "channels": [String: Any]()
            ]
        ]

        Task { [weak self] in
            await self?.sendPayload(payload)
        }
    }

    @discardableResult
    func updatePresence(
        activities: [[String: Any]],
        status: String,
        priority: DiscordPresencePriority = .high,
        force: Bool = false
    ) -> Bool {
        guard let signature = Self.presenceSignature(
            activities: activities,
            status: status
        ) else {
            return false
        }

        let update = PresenceUpdate(
            activities: activities,
            status: status,
            signature: signature,
            priority: priority,
            force: force
        )
        desiredPresence = update

        if let pending = pendingPresence {
            pendingPresence = PresenceUpdate(
                activities: activities,
                status: status,
                signature: signature,
                priority: pending.priority == .high || priority == .high
                    ? .high
                    : .low,
                force: pending.force || force
            )
        } else {
            pendingPresence = update
        }

        let isReadyNow = socket != nil && isReady
        if isReadyNow {
            schedulePresenceDrain()
        }
        return isReadyNow
    }

    private static func presenceSignature(
        activities: [[String: Any]],
        status: String
    ) -> String? {
        let object: [String: Any] = [
            "status": status,
            "activities": activities
        ]
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.sortedKeys]
              ) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private func resetPresenceTransport() {
        presenceConnectionGeneration += 1
        presenceSendTask?.cancel()
        presenceSendTask = nil
        pendingPresence = nil
        lastSentPresenceSignature = nil
        presenceSendTimestamps = []
        lastPresenceSentAt = nil
    }

    private func prunePresenceSendTimestamps(now: Date) {
        presenceSendTimestamps.removeAll {
            now.timeIntervalSince($0) >= Self.presenceWindowSeconds
        }
    }

    private func presenceWaitTime(
        for priority: DiscordPresencePriority,
        now: Date
    ) -> TimeInterval {
        prunePresenceSendTimestamps(now: now)
        let maxExisting = priority == .low
            ? Self.presenceLowMaxExisting
            : Self.presenceMaxUpdates - 1
        var wait: TimeInterval = 0
        if presenceSendTimestamps.count > maxExisting {
            let expireCount = presenceSendTimestamps.count - maxExisting
            let index = expireCount - 1
            if index >= 0, index < presenceSendTimestamps.count {
                let readyAt = presenceSendTimestamps[index]
                    .addingTimeInterval(Self.presenceWindowSeconds)
                wait = max(wait, readyAt.timeIntervalSince(now))
            }
        }
        let minGap = priority == .low
            ? Self.presenceLowMinInterval
            : Self.presenceHighMinInterval
        if let last = lastPresenceSentAt {
            let elapsed = now.timeIntervalSince(last)
            if elapsed < minGap {
                wait = max(wait, minGap - elapsed)
            }
        }
        return max(wait, 0)
    }

    private func schedulePresenceDrain() {
        presenceSendTask?.cancel()
        presenceSendTask = nil

        guard socket != nil, isReady, let pending = pendingPresence else {
            return
        }
        if !pending.force, pending.signature == lastSentPresenceSignature {
            pendingPresence = nil
            return
        }

        let now = Date()
        let wait = presenceWaitTime(for: pending.priority, now: now)
        if wait <= 0.01 {
            sendPendingPresence()
            return
        }

        let generation = presenceConnectionGeneration
        presenceSendTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            guard self.presenceConnectionGeneration == generation,
                  self.socket != nil, self.isReady else { return }
            self.presenceSendTask = nil
            self.schedulePresenceDrain()
        }
    }

    private func sendPendingPresence() {
        guard let update = pendingPresence, socket != nil, isReady else {
            return
        }
        if !update.force, update.signature == lastSentPresenceSignature {
            pendingPresence = nil
            return
        }

        let now = Date()
        guard presenceWaitTime(for: update.priority, now: now) <= 0.01 else {
            schedulePresenceDrain()
            return
        }

        presenceSendTimestamps.append(now)
        lastPresenceSentAt = now
        lastSentPresenceSignature = update.signature
        pendingPresence = nil

        let payload: [String: Any] = [
            "op": 3,
            "d": [
                "since": 0,
                "activities": update.activities,
                "status": update.status,
                "afk": false
            ]
        ]

        Task { [weak self] in
            await self?.sendPayload(payload)
        }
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
                    self.reconnect(reason: "heartbeat not acknowledged")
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
        var shouldRetry = true
        if code == 4004 {
            let previousToken = token
            if let rawToken = ApiKeyManager.shared.get(
                key: DiscordConfig.userTokenKey
            ) {
                let latestToken = DiscordConfig.normalizedToken(rawToken)
                if !latestToken.isEmpty {
                    token = latestToken
                }
            }
            if token == previousToken {
                // The token itself was rejected; wait for the user to sign in
                // again instead of retrying the same token.
                shouldRetry = false
            }
        }

        closeSocket()
        let status = description.isEmpty ? "Socket closed" : description
        onStatusChange?(status)
        onCloseDetail?(status)

        if shouldRun, shouldRetry {
            scheduleReconnect()
        } else if shouldRun, code == 4004 {
            onTokenRejected?()
        }
    }

    private func closeDescription(error: Error? = nil) -> String {
        guard let socket else { return "" }

        let code = socket.closeCode.rawValue
        let reasonData = socket.closeReason
        let reason = reasonData.flatMap { String(data: $0, encoding: .utf8) } ?? ""

        var parts: [String] = ["Socket closed (\(code)"
            + (reason.isEmpty ? "" : " \(reason)")
            + ")"]

        if code == 0 {
            if let response = socket.response as? HTTPURLResponse {
                parts.append("HTTP \(response.statusCode)")
            } else {
                parts.append("no close frame")
            }
        }

        if let error {
            let nsError = error as NSError
            parts.append("\(nsError.domain) \(nsError.code)")
        }

        if let started = connectStartedAt {
            let elapsed = Date().timeIntervalSince(started)
            parts.append(String(format: "%.1fs", elapsed) + " in \(connectionPhase)")
        }

        return parts.joined(separator: " · ")
    }

    private func reconnect(reason: String = "reconnect") {
        var detail = "Reconnecting (\(reason))"
        if let started = connectStartedAt {
            let elapsed = Date().timeIntervalSince(started)
            detail += String(format: " · %.1fs", elapsed) + " in \(connectionPhase)"
        }

        closeSocket()
        onStatusChange?(detail)
        onCloseDetail?(detail)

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

        resetPresenceTransport()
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
