import Foundation

/// Hands the Gateway freeze to a GitHub Actions relay so Uno's presence can stay
/// online after the app itself is closed. Needs a GitHub token in GITHUB_ACTIONS_TOKEN.
enum DiscordFreezeRelay {
    private static let owner = "nykolix"
    private static let repo = "Duo"
    private static let workflow = "gateway-freeze.yml"

    private static var token: String? {
        guard let value = ApiKeyManager.shared.get(key: "GITHUB_ACTIONS_TOKEN") else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static var isAvailable: Bool {
        token != nil
    }

    static func start(
        discordToken: String,
        minutes: Int,
        deadline: Date,
        waitForCompletion: Bool = false
    ) {
        guard let pat = token else { return }

        let normalized = DiscordConfig.normalizedToken(discordToken)
        guard !normalized.isEmpty else { return }
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/dispatches") else {
            return
        }

        let payload: [String: Any] = [
            "event_type": "gateway-freeze",
            "client_payload": [
                "token": normalized,
                "minutes": minutes,
                "deadline": deadline.timeIntervalSince1970,
                "super": DiscordClientProperties.header,
                "user_agent": DiscordClientProperties.userAgent
            ]
        ]

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(pat)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.timeoutInterval = 10
        request.httpBody = body

        if waitForCompletion {
            let semaphore = DispatchSemaphore(value: 0)
            URLSession.shared.dataTask(with: request) { _, _, _ in
                semaphore.signal()
            }.resume()
            _ = semaphore.wait(timeout: .now() + 2)
        } else {
            URLSession.shared.dataTask(with: request).resume()
        }
    }

    /// Cancels any relay still holding the Gateway when Uno is back in front.
    static func cancel() {
        guard let pat = token else { return }
        guard let url = URL(
            string: "https://api.github.com/repos/\(owner)/\(repo)/actions/workflows/\(workflow)/runs?per_page=10"
        ) else {
            return
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(pat)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let runs = json["workflow_runs"] as? [[String: Any]] else {
                return
            }

            for run in runs {
                let status = run["status"] as? String ?? ""
                guard status == "in_progress" || status == "queued" else { continue }
                guard let id = run["id"] as? Int else { continue }
                guard let cancelURL = URL(
                    string: "https://api.github.com/repos/\(owner)/\(repo)/actions/runs/\(id)/cancel"
                ) else {
                    continue
                }

                var cancel = URLRequest(url: cancelURL)
                cancel.httpMethod = "POST"
                cancel.setValue("Bearer \(pat)", forHTTPHeaderField: "Authorization")
                cancel.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                cancel.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
                URLSession.shared.dataTask(with: cancel).resume()
            }
        }.resume()
    }
}
