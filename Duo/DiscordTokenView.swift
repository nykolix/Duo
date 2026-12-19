import SwiftUI

struct DiscordTokenView: View {
    @ObservedObject var session: DiscordSession
    @State private var token = ""
    @State private var isConnecting = false
    @FocusState private var tokenFocused: Bool

    var body: some View {
        ZStack {
            DiscordTheme.rail.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(DiscordTheme.accent)
                            Image(systemName: "bubble.left.and.bubble.right.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 48, height: 48)

                        Text("Duo")
                            .font(.largeTitle.bold())
                            .foregroundStyle(DiscordTheme.text)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Connect Discord")
                            .font(.title2.bold())
                            .foregroundStyle(DiscordTheme.text)
                        Text("Paste a Discord user token. It is stored securely in Keychain on this device.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("USER TOKEN")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DiscordTheme.muted)

                        SecureField("Discord user token", text: $token)
                            .textContentType(.password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($tokenFocused)
                            .foregroundStyle(DiscordTheme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DiscordTheme.input)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(tokenFocused ? DiscordTheme.accent : Color.clear, lineWidth: 1)
                            )
                    }

                    if let error = session.errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(error)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.footnote)
                        .foregroundStyle(DiscordTheme.danger)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(DiscordTheme.danger.opacity(0.12))
                        )
                    }

                    Button {
                        connect()
                    } label: {
                        HStack(spacing: 8) {
                            if isConnecting {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(isConnecting ? "Connecting…" : "Connect")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DiscordTheme.accent)
                    .controlSize(.large)
                    .disabled(isConnecting || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Where to find it")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(DiscordTheme.text)
                        Text("Open Discord in a desktop browser, open Developer Tools → Network, choose a request to discord.com/api, and copy the Authorization header value. Use a user token, not a bot token.")
                            .font(.footnote)
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(DiscordTheme.sidebar)
                    )
                }
                .padding(24)
            }
        }
        .onAppear {
            tokenFocused = true
        }
    }

    private func connect() {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isConnecting else { return }

        isConnecting = true
        session.errorMessage = nil

        Task { @MainActor in
            let connected = await session.connect(token: trimmed)
            if connected {
                _ = ApiKeyManager.shared.set(key: DiscordConfig.userTokenKey, value: trimmed)
            }
            isConnecting = false
        }
    }
}
