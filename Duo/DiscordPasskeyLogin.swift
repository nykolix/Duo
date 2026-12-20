import AuthenticationServices
import Foundation
import UIKit

enum DiscordPasskeyError: LocalizedError {
    case canceled
    case invalidChallenge
    case unsupportedCredential
    case notAssociated
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .canceled:
            return "Passkey sign-in was canceled."
        case .invalidChallenge:
            return "Discord sent a passkey challenge Uno couldn’t read."
        case .unsupportedCredential:
            return "That passkey type isn’t supported here. Use a passkey saved in iCloud Keychain."
        case .notAssociated:
            return "Discord only accepts passkeys from its own App ID. Use your email and password below, or QR login instead."
        case .rejected(let message):
            return message
        }
    }
}

/// Signs in through Discord's WebAuthn passwordless login with the passkeys
/// saved for discord.com in iCloud Keychain, without needing the web view.
enum DiscordPasskeyLogin {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    @MainActor
    static func signIn() async throws -> String {
        let start = try await startLogin()
        let assertion = DiscordPasskeyAssertionController()
        let credential = try await assertion.authenticate(
            challengeJSON: start.challenge
        )
        return try await finishLogin(
            ticket: start.ticket,
            credential: credential
        )
    }

    private struct StartResponse {
        let ticket: String
        let challenge: String
    }

    private static func startLogin() async throws -> StartResponse {
        let json = try await post(path: "auth/passwordless/start", body: [:])

        guard let ticket = json["ticket"] as? String, !ticket.isEmpty,
              let challenge = json["challenge"] as? String, !challenge.isEmpty else {
            throw DiscordPasskeyError.rejected("Discord didn’t return a passkey challenge.")
        }

        return StartResponse(ticket: ticket, challenge: challenge)
    }

    private static func finishLogin(
        ticket: String,
        credential: String
    ) async throws -> String {
        let json = try await post(
            path: "auth/conditional/finish",
            body: [
                "ticket": ticket,
                "credential": credential
            ]
        )

        guard let token = json["token"] as? String, !token.isEmpty else {
            throw DiscordPasskeyError.rejected(
                "Discord didn’t return a login token for that passkey."
            )
        }

        return token
    }

    private static func post(
        path: String,
        body: [String: Any]
    ) async throws -> [String: Any] {
        guard let url = URL(string: "https://discord.com/api/v9/\(path)") else {
            throw DiscordPasskeyError.rejected("Couldn’t build the Discord request.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(
            DiscordClientProperties.userAgent,
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue(
            DiscordClientProperties.header,
            forHTTPHeaderField: "X-Super-Properties"
        )
        request.setValue("en-US", forHTTPHeaderField: "X-Discord-Locale")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("https://discord.com", forHTTPHeaderField: "Origin")
        request.setValue("https://discord.com/login", forHTTPHeaderField: "Referer")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if let fingerprint = await DiscordLoginFingerprint.fingerprint() {
            request.setValue(fingerprint, forHTTPHeaderField: "X-Fingerprint")
        }

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw DiscordPasskeyError.rejected("Couldn’t build the Discord request.")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw DiscordPasskeyError.rejected(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw DiscordPasskeyError.rejected("Discord sent an unexpected response.")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DiscordPasskeyError.rejected(
                "Discord returned an error (\(http.statusCode))."
            )
        }

        if (200..<300).contains(http.statusCode) {
            return json
        }

        if let message = json["message"] as? String, !message.isEmpty,
           message != "Invalid Form Body" {
            throw DiscordPasskeyError.rejected(message)
        }

        for key in ["ticket", "credential", "code", "captcha_key"] {
            if let list = json[key] as? [String],
               let first = list.first,
               !first.isEmpty {
                throw DiscordPasskeyError.rejected(first)
            }
        }

        throw DiscordPasskeyError.rejected(
            "Discord returned an error (\(http.statusCode))."
        )
    }
}

/// Fetches Discord's unauthenticated experiment fingerprint (sent as
/// `X-Fingerprint` while logging in).
enum DiscordLoginFingerprint {
    private static var cached: String?

    static func fingerprint() async -> String? {
        if let cached, !cached.isEmpty {
            return cached
        }

        guard let url = URL(string: "https://discord.com/api/v9/experiments?with_guild_experiments=true") else {
            return nil
        }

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

        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession(configuration: configuration).data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = json["fingerprint"] as? String,
              !value.isEmpty else {
            return nil
        }

        cached = value
        return value
    }
}

@MainActor
final class DiscordPasskeyAssertionController: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<String, Error>?
    private var controller: ASAuthorizationController?

    func authenticate(challengeJSON: String) async throws -> String {
        guard let optionsData = challengeJSON.data(using: .utf8),
              let options = try? JSONSerialization.jsonObject(with: optionsData) as? [String: Any],
              let publicKey = options["publicKey"] as? [String: Any],
              let rpID = publicKey["rpId"] as? String,
              let challengeText = publicKey["challenge"] as? String,
              let challenge = Data(base64URLEncoded: challengeText) else {
            throw DiscordPasskeyError.invalidChallenge
        }

        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
            relyingPartyIdentifier: rpID
        )
        let request = provider.createCredentialAssertionRequest(
            challenge: challenge
        )

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation

            let controller = ASAuthorizationController(
                authorizationRequests: [request]
            )
            controller.delegate = self
            controller.presentationContextProvider = self
            self.controller = controller
            controller.performRequests()
        }
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let assertion = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialAssertion else {
            finish(with: .failure(DiscordPasskeyError.unsupportedCredential))
            return
        }

        let credentialID = assertion.credentialID.base64URLEncodedString()
        var response: [String: Any] = [
            "clientDataJSON": assertion.rawClientDataJSON.base64URLEncodedString(),
            "authenticatorData": assertion.rawAuthenticatorData.base64URLEncodedString(),
            "signature": assertion.signature.base64URLEncodedString()
        ]
        if let userID = assertion.userID, !userID.isEmpty {
            response["userHandle"] = userID.base64URLEncodedString()
        }

        let credential: [String: Any] = [
            "id": credentialID,
            "rawId": credentialID,
            "type": "public-key",
            "response": response
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: credential),
              let json = String(data: data, encoding: .utf8) else {
            finish(with: .failure(DiscordPasskeyError.unsupportedCredential))
            return
        }

        finish(with: .success(json))
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        if let authorizationError = error as? ASAuthorizationError,
           authorizationError.code == .canceled {
            finish(with: .failure(DiscordPasskeyError.canceled))
            return
        }

        let description = (error as NSError).localizedDescription
        if description.localizedCaseInsensitiveContains("not associated with domain") {
            finish(with: .failure(DiscordPasskeyError.notAssociated))
            return
        }

        finish(with: .failure(error))
    }

    func presentationAnchor(
        for controller: ASAuthorizationController
    ) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }

        for scene in scenes {
            if let keyWindow = scene.windows.first(where: { $0.isKeyWindow }) {
                return keyWindow
            }
        }

        if let window = scenes.flatMap(\.windows).first {
            return window
        }

        return ASPresentationAnchor()
    }

    private func finish(with result: Result<String, Error>) {
        let continuation = self.continuation
        self.continuation = nil
        self.controller = nil

        switch result {
        case .success(let credential):
            continuation?.resume(returning: credential)
        case .failure(let error):
            continuation?.resume(throwing: error)
        }
    }
}

extension Data {
    init?(base64URLEncoded string: String) {
        var text = string
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        while text.count % 4 != 0 {
            text += "="
        }

        guard let decoded = Data(base64Encoded: text) else { return nil }
        self = decoded
    }
}
