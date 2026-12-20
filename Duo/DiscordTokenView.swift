import SwiftUI
import UIKit

struct DiscordTokenView: View {
    @ObservedObject var session: DiscordSession
    @State private var token = ""
    @State private var isConnecting = false
    @State private var showQRLogin = false
    @FocusState private var tokenFocused: Bool

    private var normalizedInput: String {
        DiscordConfig.normalizedToken(token)
    }

    var body: some View {
        ZStack {
            DiscordTheme.rail.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 12) {
                        UnoLogoMark(size: 60)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Uno")
                                .font(.largeTitle.bold())
                                .foregroundStyle(DiscordTheme.text)

                            Text("Discord, natively on iPhone")
                                .font(.footnote)
                                .foregroundStyle(DiscordTheme.muted)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Log in to Discord")
                            .font(.title2.bold())
                            .foregroundStyle(DiscordTheme.text)

                        Text("Scan a QR code with your Discord app, or paste a user token. Your login stays in Keychain on this device.")
                            .font(.subheadline)
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        showQRLogin = true
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DiscordTheme.accent.opacity(0.18))

                                Image(systemName: "qrcode")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)
                            }
                            .frame(width: 44, height: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Log in with Discord")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text("Scan with the Discord app — no token needed")
                                    .font(.system(size: 12))
                                    .foregroundStyle(DiscordTheme.muted)
                                    .lineLimit(2)
                            }

                            Spacer(minLength: 0)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(DiscordTheme.subtle)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            DiscordTheme.surface,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(DiscordTheme.accent.opacity(0.45), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Log in with Discord using a QR code")

                    HStack(spacing: 10) {
                        Rectangle()
                            .fill(DiscordTheme.divider)
                            .frame(height: 1)

                        Text("OR USE A TOKEN")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize()

                        Rectangle()
                            .fill(DiscordTheme.divider)
                            .frame(height: 1)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("USER TOKEN")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DiscordTheme.muted)

                        HStack(spacing: 8) {
                            SecureField("Discord user token", text: $token)
                                .textContentType(.oneTimeCode)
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
                                        .stroke(
                                            tokenFocused ? DiscordTheme.accent : Color.clear,
                                            lineWidth: 1
                                        )
                                )

                            Button {
                                pasteToken()
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)
                                    .frame(width: 44, height: 46)
                                    .background(
                                        DiscordTheme.surface,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Paste token")
                        }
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
                    .disabled(isConnecting || normalizedInput.isEmpty)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Using a token")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(DiscordTheme.text)

                        Text("If you paste a token, copy just the token value from Discord’s Authorization header — no “Bearer” or quotes — and make sure it’s a user token, not a bot token. Token AutoFill is off on this field so your Discord password won’t be inserted by mistake.")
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

                    Text("Build \(DiscordConfig.buildLabel)")
                        .font(.system(size: 11))
                        .foregroundStyle(DiscordTheme.subtle)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .textSelection(.enabled)
                }
                .padding(24)
            }
        }
        .sheet(isPresented: $showQRLogin) {
            DiscordQRLoginSheet(session: session)
        }
    }

    private func pasteToken() {
        token = DiscordConfig.normalizedToken(UIPasteboard.general.string ?? "")
    }

    private func connect() {
        let trimmed = DiscordConfig.normalizedToken(token)
        guard !trimmed.isEmpty, !isConnecting else { return }

        token = trimmed
        isConnecting = true
        session.errorMessage = nil

        Task { @MainActor in
            _ = await session.connect(token: trimmed)
            isConnecting = false
        }
    }
}
