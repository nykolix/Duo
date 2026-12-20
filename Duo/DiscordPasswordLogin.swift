import Foundation

struct DiscordPasswordMFAPrompt: Equatable {
    let ticket: String
    let loginInstanceID: String?
    let totp: Bool
    let sms: Bool
    let backup: Bool

    var usesSMSOnly: Bool {
        sms && !totp
    }
}

enum DiscordPasswordLoginOutcome: Equatable {
    case token(String)
    case mfa(DiscordPasswordMFAPrompt)
}

enum DiscordPasswordLoginError: LocalizedError {
    case invalidResponse
    case captchaRequired
    case rateLimited
    case message(String)
    case network(Error)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Discord sent an unexpected response."
        case .captchaRequired:
            return "Discord asked for a captcha. Log in once in the Discord app, then paste a user token instead."
        case .rateLimited:
            return "Discord is rate limiting logins. Try again in a moment."
        case .message(let message):
            return message
        case .network(let error):
            if let urlError = error as? URLError {
                switch urlError.code {
                case .notConnectedToInternet:
                    return "You’re offline. Check your connection and try again."
                case .timedOut:
                    return "Discord took too long to respond."
                case .cannotFindHost, .cannotConnectToHost:
                    return "Couldn’t reach Discord."
                default:
                    break
                }
            }
            return "Couldn’t reach Discord. \(error.localizedDescription)"
        }
    }
}

enum DiscordPasswordLogin {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    static func logIn(
        email: String,
        password: String
    ) async throws -> DiscordPasswordLoginOutcome {
        let json = try await send(
            path: "auth/login",
            body: [
                "login": email,
                "password": password,
                "undelete": false
            ]
        )

        if let token = json["token"] as? String, !token.isEmpty {
            return .token(token)
        }

        if let ticket = json["ticket"] as? String, !ticket.isEmpty {
            return .mfa(
                DiscordPasswordMFAPrompt(
                    ticket: ticket,
                    loginInstanceID: json["login_instance_id"] as? String,
                    totp: json["totp"] as? Bool ?? false,
                    sms: json["sms"] as? Bool ?? false,
                    backup: json["backup"] as? Bool ?? false
                )
            )
        }

        throw DiscordPasswordLoginError.invalidResponse
    }

    static func verifyTOTP(
        code: String,
        prompt: DiscordPasswordMFAPrompt
    ) async throws -> String {
        let json = try await send(
            path: "auth/mfa/totp",
            body: verificationBody(code: code, prompt: prompt)
        )
        return try token(in: json)
    }

    static func sendSMSCode(prompt: DiscordPasswordMFAPrompt) async throws -> String {
        let json = try await send(
            path: "auth/mfa/sms/send",
            body: ["ticket": prompt.ticket]
        )
        return json["phone"] as? String ?? "your phone"
    }

    static func verifySMS(
        code: String,
        prompt: DiscordPasswordMFAPrompt
    ) async throws -> String {
        let json = try await send(
            path: "auth/mfa/sms",
            body: verificationBody(code: code, prompt: prompt)
        )
        return try token(in: json)
    }

    private static func verificationBody(
        code: String,
        prompt: DiscordPasswordMFAPrompt
    ) -> [String: Any] {
        var body: [String: Any] = [
            "ticket": prompt.ticket,
            "code": code
        ]
        if let instanceID = prompt.loginInstanceID, !instanceID.isEmpty {
            body["login_instance_id"] = instanceID
        }
        return body
    }

    private static func token(in json: [String: Any]) throws -> String {
        guard let token = json["token"] as? String, !token.isEmpty else {
            throw DiscordPasswordLoginError.invalidResponse
        }
        return token
    }

    private static func send(
        path: String,
        body: [String: Any]
    ) async throws -> [String: Any] {
        guard let url = URL(string: "https://discord.com/api/v9/\(path)") else {
            throw DiscordPasswordLoginError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        if let fingerprint = await fingerprint() {
            request.setValue(fingerprint, forHTTPHeaderField: "X-Fingerprint")
        }

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw DiscordPasswordLoginError.invalidResponse
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw DiscordPasswordLoginError.network(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw DiscordPasswordLoginError.invalidResponse
        }

        if (200..<300).contains(http.statusCode),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return json
        }

        throw error(from: data, status: http.statusCode)
    }

    private static func applyHeaders(to request: inout URLRequest) {
        request.setValue(DiscordClientProperties.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(DiscordClientProperties.header, forHTTPHeaderField: "X-Super-Properties")
        request.setValue("en-US", forHTTPHeaderField: "X-Discord-Locale")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("https://discord.com", forHTTPHeaderField: "Origin")
        request.setValue("https://discord.com/login", forHTTPHeaderField: "Referer")
    }

    private static func fingerprint() async -> String? {
        guard let url = URL(string: "https://discord.com/api/v9/auth/fingerprint") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        request.setValue("0", forHTTPHeaderField: "Content-Length")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let value = json["fingerprint"] as? String,
              !value.isEmpty else {
            return nil
        }

        return value
    }

    private static func error(
        from data: Data,
        status: Int
    ) -> DiscordPasswordLoginError {
        if status == 429 {
            return .rateLimited
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty, text.count < 200, !text.hasPrefix("<") {
                return .message(text)
            }
            return .message("Discord returned an error (\(status)).")
        }

        if let captcha = json["captcha_key"] as? [String],
           captcha.contains("captcha-required") {
            return .captchaRequired
        }

        if let first = formMessages(in: json["errors"]).first {
            if first.localizedCaseInsensitiveContains("captcha") {
                return .captchaRequired
            }
            return .message(first)
        }

        for key in ["email", "login", "password", "code", "captcha_key"] {
            if let list = json[key] as? [String],
               let first = list.first,
               !first.isEmpty {
                if key == "captcha_key" ||
                    first.localizedCaseInsensitiveContains("captcha") {
                    return .captchaRequired
                }
                return .message(first)
            }
        }

        if let message = json["message"] as? String,
           !message.isEmpty,
           message != "Invalid Form Body" {
            return .message(message)
        }

        if let errors = json["errors"] as? [String: Any], !errors.isEmpty {
            let fields = errors.keys.sorted().joined(separator: ", ")
            return .message("Discord rejected the login (\(fields)).")
        }

        return .message("Discord returned an error (\(status)).")
    }

    private static func formMessages(in value: Any?) -> [String] {
        var messages: [String] = []

        if let list = value as? [Any] {
            for item in list {
                messages.append(contentsOf: formMessages(in: item))
            }
            return messages
        }

        if let text = value as? String {
            return text.isEmpty ? [] : [text]
        }

        guard let dict = value as? [String: Any] else {
            return []
        }

        if let nested = dict["_errors"] as? [Any] {
            for item in nested {
                if let entry = item as? [String: Any] {
                    if let message = entry["message"] as? String, !message.isEmpty {
                        messages.append(message)
                    } else if let code = entry["code"] as? String, !code.isEmpty {
                        messages.append(code)
                    }
                } else if let text = item as? String, !text.isEmpty {
                    messages.append(text)
                }
            }
        }

        for key in dict.keys.sorted() where key != "_errors" {
            messages.append(contentsOf: formMessages(in: dict[key]))
        }

        return messages
    }
}
