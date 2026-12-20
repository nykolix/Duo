import Combine
import CoreImage
import CryptoKit
import Foundation
import Security
import SwiftUI
import UIKit

struct DiscordQRUser: Equatable {
    let id: String
    let username: String
    let discriminator: String
    let avatar: String

    var avatarURL: URL? {
        if avatar != "0", !avatar.isEmpty {
            let ext = avatar.hasPrefix("a_") ? "gif" : "png"
            if let url = URL(string: "https://cdn.discordapp.com/avatars/\(id)/\(avatar).\(ext)?size=128") {
                return url
            }
        }

        let index = ((UInt64(id) ?? 0) >> 22) % 6
        return URL(string: "https://cdn.discordapp.com/embed/avatars/\(index).png")
    }
}

@MainActor
final class DiscordQRLoginSession: ObservableObject {
    enum State: Equatable {
        case connecting
        case waitingForScan
        case waitingForApproval(DiscordQRUser)
        case signingIn
        case failed(String)
        case canceled
    }

    @Published private(set) var state: State = .connecting
    @Published private(set) var qrImage: UIImage?
    @Published private(set) var token: String?

    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var privateKey: SecKey?
    private var publicKeyData: Data?
    private var fingerprint: String?
    private var heartbeatInterval = 41_250
    private var awaitingHeartbeatAck = false
    private var isRunning = false

    deinit {
        socket?.cancel(with: .goingAway, reason: nil)
        receiveTask?.cancel()
        heartbeatTask?.cancel()
        timeoutTask?.cancel()
    }

    func start() {
        stop(updateState: false)

        isRunning = true
        token = nil
        qrImage = nil
        privateKey = nil
        publicKeyData = nil
        fingerprint = nil
        awaitingHeartbeatAck = false
        state = .connecting

        guard let url = URL(string: "wss://remote-auth-gateway.discord.gg/?v=2") else {
            fail("Couldn’t start QR login.")
            return
        }

        var request = URLRequest(url: url)
        request.setValue("https://discord.com", forHTTPHeaderField: "Origin")
        request.setValue(DiscordClientProperties.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(DiscordClientProperties.header, forHTTPHeaderField: "X-Super-Properties")
        request.setValue("en-US", forHTTPHeaderField: "X-Discord-Locale")

        let socket = URLSession.shared.webSocketTask(with: request)
        self.socket = socket
        socket.resume()

        receiveTask = Task { [weak self, socket] in
            await self?.receiveLoop(socket)
        }
    }

    func cancel() {
        stop(updateState: true)
    }

    private func stop(updateState: Bool) {
        isRunning = false
        awaitingHeartbeatAck = false

        heartbeatTask?.cancel()
        heartbeatTask = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        receiveTask?.cancel()
        receiveTask = nil

        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil

        if updateState {
            state = .canceled
        }
    }

    private func receiveLoop(_ socket: URLSessionWebSocketTask) async {
        while !Task.isCancelled, isRunning, self.socket === socket {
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

                guard let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let op = payload["op"] as? String else {
                    continue
                }

                handle(op: op, payload: payload)
            } catch {
                guard self.socket === socket else { return }
                if !isRunning { return }
                if let urlError = error as? URLError, urlError.code == .cancelled {
                    return
                }
                fail("QR login connection was lost. Try again.")
                return
            }
        }
    }

    private func handle(op: String, payload: [String: Any]) {
        switch op {
        case "hello":
            let interval = payload["heartbeat_interval"] as? Double ?? 41_250
            let timeout = payload["timeout_ms"] as? Double ?? 180_000

            heartbeatInterval = Int(max(interval, 1_000))

            guard createKeyPair(), let publicKeyData else { return }

            send([
                "op": "init",
                "encoded_public_key": publicKeyData.base64EncodedString()
            ])
            startHeartbeat()
            startTimeout(timeout)

        case "nonce_proof":
            guard let encrypted = payload["encrypted_nonce"] as? String,
                  let nonce = decryptNonce(encrypted) else {
                fail("QR login handshake failed. Try again.")
                return
            }

            send([
                "op": "nonce_proof",
                "nonce": nonce
            ])

        case "pending_remote_init":
            guard let incoming = payload["fingerprint"] as? String,
                  let expected = fingerprint,
                  incoming == expected else {
                fail("QR login didn’t verify. Try again.")
                return
            }

            makeQRCode("https://discord.com/ra/\(incoming)")
            state = .waitingForScan

        case "pending_ticket":
            guard let encrypted = payload["encrypted_user_payload"] as? String,
                  let user = decryptUser(encrypted) else {
                return
            }

            state = .waitingForApproval(user)

        case "pending_login":
            guard let ticket = payload["ticket"] as? String else {
                fail("QR login didn’t return a ticket. Try again.")
                return
            }

            state = .signingIn
            Task { [weak self] in
                await self?.exchange(ticket: ticket)
            }

        case "heartbeat_ack":
            awaitingHeartbeatAck = false

        case "cancel":
            fail("The login was canceled on your phone.")

        default:
            break
        }
    }

    private func createKeyPair() -> Bool {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]

        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let publicKey = SecKeyCopyPublicKey(privateKey),
              let pkcs1 = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            fail("Couldn’t create a secure login key.")
            return false
        }

        let spki = Self.spki(fromPKCS1: pkcs1)

        self.privateKey = privateKey
        self.publicKeyData = spki
        self.fingerprint = Data(SHA256.hash(data: spki)).base64URLEncodedString()
        return true
    }

    private func decryptNonce(_ encoded: String) -> String? {
        guard let data = decrypt(encoded) else { return nil }
        return data.base64URLEncodedString()
    }

    private func decryptUser(_ encoded: String) -> DiscordQRUser? {
        guard let data = decrypt(encoded),
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }

        let parts = string
            .split(separator: ":", omittingEmptySubsequences: false)
            .map(String.init)

        guard parts.count >= 4, !parts[0].isEmpty, !parts[3].isEmpty else {
            return nil
        }

        return DiscordQRUser(
            id: parts[0],
            username: parts[3],
            discriminator: parts[1],
            avatar: parts[2]
        )
    }

    private func decrypt(_ encoded: String) -> Data? {
        guard let privateKey,
              let ciphertext = Self.base64Data(encoded) else {
            return nil
        }

        var error: Unmanaged<CFError>?
        guard let decrypted = SecKeyCreateDecryptedData(
            privateKey,
            .rsaEncryptionOAEPSHA256,
            ciphertext as CFData,
            &error
        ) as Data? else {
            return nil
        }

        return decrypted
    }

    private func exchange(ticket: String) async {
        guard let url = URL(string: "https://discord.com/api/v9/users/@me/remote-auth/login") else {
            fail("Discord didn’t return a login token.")
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://discord.com", forHTTPHeaderField: "Origin")
        request.setValue(DiscordClientProperties.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(DiscordClientProperties.header, forHTTPHeaderField: "X-Super-Properties")
        request.setValue("en-US", forHTTPHeaderField: "X-Discord-Locale")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["ticket": ticket])

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                fail("Discord rejected the QR login. Try again.")
                return
            }

            guard let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let encrypted = payload["encrypted_token"] as? String,
                  let tokenData = decrypt(encrypted),
                  let token = String(data: tokenData, encoding: .utf8),
                  !token.isEmpty else {
                fail("Discord didn’t return a login token.")
                return
            }

            guard isRunning else { return }

            self.token = token
            stop(updateState: false)
        } catch {
            fail("Couldn’t finish QR login. Check your connection.")
        }
    }

    private func fail(_ message: String) {
        guard isRunning else { return }

        stop(updateState: false)
        state = .failed(message)
    }

    private func send(_ payload: [String: Any]) {
        guard let socket,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else {
            return
        }

        Task {
            try? await socket.send(.string(text))
        }
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()

        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }

                let interval = self.heartbeatInterval
                try? await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000)

                guard !Task.isCancelled, self.isRunning else { return }

                if self.awaitingHeartbeatAck {
                    self.fail("QR login timed out. Try again.")
                    return
                }

                self.awaitingHeartbeatAck = true
                self.send(["op": "heartbeat"])
            }
        }
    }

    private func startTimeout(_ timeoutMs: Double) {
        timeoutTask?.cancel()

        timeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(timeoutMs, 1_000)) * 1_000_000)

            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.fail("That QR code expired. Tap Retry for a new one.")
        }
    }

    private func makeQRCode(_ string: String) {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return }

        filter.setValue(Data(string.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")

        guard let output = filter.outputImage else { return }

        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()

        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            return
        }

        qrImage = UIImage(cgImage: cgImage)
    }

    private static func spki(fromPKCS1 pkcs1: Data) -> Data {
        let algorithmIdentifier = Data([
            0x30, 0x0D,
            0x06, 0x09,
            0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01,
            0x05, 0x00
        ])

        var bitString = Data([0x03])
        appendLength(pkcs1.count + 1, to: &bitString)
        bitString.append(0x00)
        bitString.append(pkcs1)

        var spki = Data([0x30])
        appendLength(algorithmIdentifier.count + bitString.count, to: &spki)
        spki.append(algorithmIdentifier)
        spki.append(bitString)

        return spki
    }

    private static func appendLength(_ length: Int, to data: inout Data) {
        if length < 0x80 {
            data.append(UInt8(length))
        } else if length <= 0xFF {
            data.append(0x81)
            data.append(UInt8(length))
        } else if length <= 0xFFFF {
            data.append(0x82)
            data.append(UInt8((length >> 8) & 0xFF))
            data.append(UInt8(length & 0xFF))
        } else {
            data.append(0x83)
            data.append(UInt8((length >> 16) & 0xFF))
            data.append(UInt8((length >> 8) & 0xFF))
            data.append(UInt8(length & 0xFF))
        }
    }

    private static func base64Data(_ string: String) -> Data? {
        if let data = Data(base64Encoded: string) {
            return data
        }

        var base = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let remainder = base.count % 4
        if remainder != 0 {
            base += String(repeating: "=", count: 4 - remainder)
        }

        return Data(base64Encoded: base)
    }
}

extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

struct DiscordQRLoginSheet: View {
    @ObservedObject var session: DiscordSession

    @Environment(\.dismiss) private var dismiss
    @StateObject private var login = DiscordQRLoginSession()
    @State private var handledToken: String?
    @State private var isConnecting = false
    @State private var connectError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    content
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(DiscordTheme.sidebar.ignoresSafeArea())
            .navigationTitle("Log in with Discord")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        login.cancel()
                        dismiss()
                    }
                }
            }
            .task {
                login.start()
            }
            .onChange(of: login.token) { _, token in
                guard let token else { return }
                connect(token)
            }
            .onDisappear {
                login.cancel()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }

    @ViewBuilder
    private var content: some View {
        switch login.state {
        case .connecting:
            ProgressView()
                .tint(DiscordTheme.accent)
                .padding(.top, 30)

            Text("Starting secure login…")
                .font(.subheadline)
                .foregroundStyle(DiscordTheme.muted)

        case .waitingForScan:
            if let qrImage = login.qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 250, height: 250)
                    .padding(12)
                    .background(
                        Color.white,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .accessibilityLabel("Discord login QR code")
            }

            Text("Scan this with the Discord app")
                .font(.headline)
                .foregroundStyle(DiscordTheme.text)
                .multilineTextAlignment(.center)

            VStack(alignment: .leading, spacing: 10) {
                instructionRow("1", "On your phone, open Discord → You → Settings.")
                instructionRow("2", "Tap Scan QR Code and scan the code above.")
                instructionRow("3", "Tap Log In on your phone.")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                DiscordTheme.surface,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )

            Text("No token to paste — Discord sends the login securely to Uno.")
                .font(.footnote)
                .foregroundStyle(DiscordTheme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

        case .waitingForApproval(let user):
            DiscordAvatar(
                url: user.avatarURL,
                name: user.username,
                size: 76
            )

            Text("@\(user.username)")
                .font(.title3.bold())
                .foregroundStyle(DiscordTheme.text)
                .lineLimit(1)

            Text("Tap Log In on your phone to approve Uno.")
                .font(.subheadline)
                .foregroundStyle(DiscordTheme.muted)
                .multilineTextAlignment(.center)

            ProgressView()
                .tint(DiscordTheme.accent)

        case .signingIn:
            ProgressView()
                .tint(DiscordTheme.accent)
                .padding(.top, 30)

            Text("Signing you in…")
                .font(.headline)
                .foregroundStyle(DiscordTheme.text)

        case .failed(let message):
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(DiscordTheme.danger)
                .padding(.top, 20)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(DiscordTheme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            retryButton

        case .canceled:
            Text("QR login was canceled.")
                .font(.subheadline)
                .foregroundStyle(DiscordTheme.muted)
                .padding(.top, 20)

            Button("Start Again") {
                login.start()
            }
            .buttonStyle(.borderedProminent)
            .tint(DiscordTheme.accent)
        }

        if isConnecting {
            ProgressView("Loading your servers…")
                .tint(DiscordTheme.accent)
                .foregroundStyle(DiscordTheme.muted)
        }

        if let connectError {
            Text(connectError)
                .font(.footnote)
                .foregroundStyle(DiscordTheme.danger)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button("Try Again") {
                guard let token = handledToken else { return }
                connect(token, force: true)
            }
            .buttonStyle(.borderedProminent)
            .tint(DiscordTheme.accent)
        }
    }

    private var retryButton: some View {
        Button("Retry") {
            handledToken = nil
            connectError = nil
            login.start()
        }
        .buttonStyle(.borderedProminent)
        .tint(DiscordTheme.accent)
    }

    private func instructionRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(DiscordTheme.accent, in: Circle())

            Text(text)
                .font(.footnote)
                .foregroundStyle(DiscordTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
    }

    @MainActor
    private func connect(_ token: String, force: Bool = false) {
        guard !isConnecting, force || handledToken != token else { return }

        handledToken = token
        isConnecting = true
        connectError = nil

        Task { @MainActor in
            let connected = await session.connect(token: token)

            if connected {
                _ = ApiKeyManager.shared.set(
                    key: DiscordConfig.userTokenKey,
                    value: token
                )
                isConnecting = false
                dismiss()
            } else {
                connectError = session.errorMessage ??
                    "Couldn’t load your Discord account. Check your connection."
                isConnecting = false
            }
        }
    }
}
