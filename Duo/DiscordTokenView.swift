import SwiftUI
import UIKit

struct DiscordTokenView: View {
    @ObservedObject var session: DiscordSession
    @ObservedObject private var savedAccounts = DiscordSavedAccountsStore.shared
    @State private var token = ""
    @State private var isConnecting = false
    @State private var signingInAccountID: String?
    @State private var savedAccountError: String?
    @State private var showQRLogin = false
    @State private var showWebLogin = false
    @State private var showTokenSource = false
    @State private var email = ""
    @State private var password = ""
    @State private var isPasswordLoggingIn = false
    @State private var passwordError: String?
    @State private var mfaPrompt: DiscordPasswordMFAPrompt?
    @State private var mfaCode = ""
    @State private var smsPhone: String?
    @State private var isSendingSMSCode = false
    @FocusState private var tokenFocused: Bool
    @FocusState private var mfaFocused: Bool

    private var normalizedInput: String {
        DiscordConfig.normalizedToken(token)
    }

    private var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedMFACode: String {
        mfaCode.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var orderedSavedAccounts: [DiscordSavedAccount] {
        savedAccounts.accounts.sorted { lhs, rhs in
            if lhs.savedAt != rhs.savedAt { return lhs.savedAt > rhs.savedAt }
            return lhs.user.displayName.localizedCaseInsensitiveCompare(
                rhs.user.displayName
            ) == .orderedAscending
        }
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

                    if !orderedSavedAccounts.isEmpty {
                        savedAccountsSection
                    }

                    Button {
                        showWebLogin = true
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DiscordTheme.accent.opacity(0.18))

                                Image(systemName: "person.badge.key.fill")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)
                            }
                            .frame(width: 44, height: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Log in with passkey")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(DiscordTheme.text)

                                Text("Passkey, password, or QR — inside Uno")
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
                    .accessibilityLabel("Log in to Discord with a passkey, password, or QR code inside Uno")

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

                        Text("RECOMMENDED")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DiscordTheme.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                DiscordTheme.green.opacity(0.16),
                                in: Capsule()
                            )
                            .fixedSize()

                        Rectangle()
                            .fill(DiscordTheme.divider)
                            .frame(height: 1)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("TOKEN CAME FROM")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DiscordTheme.muted)

                        Button {
                            showTokenSource = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: session.platformIndicator.iconName)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(
                                        DiscordPlatformStyle.tint(
                                            for: session.platformIndicator
                                        )
                                    )
                                    .frame(width: 36, height: 36)
                                    .background(
                                        DiscordPlatformStyle.tint(
                                            for: session.platformIndicator
                                        ).opacity(0.14),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.platformIndicator.title)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(DiscordTheme.text)

                                    Text(session.platformIndicator.subtitle)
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
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Token source")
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
                    .disabled(
                        isConnecting ||
                            signingInAccountID != nil ||
                            normalizedInput.isEmpty
                    )

                    HStack(spacing: 10) {
                        Rectangle()
                            .fill(DiscordTheme.divider)
                            .frame(height: 1)

                        Text("OR USE EMAIL AND PASSWORD")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize()

                        Rectangle()
                            .fill(DiscordTheme.divider)
                            .frame(height: 1)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("EMAIL OR PHONE")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DiscordTheme.muted)

                        TextField("Discord email or phone", text: $email)
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .foregroundStyle(DiscordTheme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DiscordTheme.input)
                            )

                        Text("PASSWORD")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DiscordTheme.muted)

                        SecureField("Discord password", text: $password)
                            .textContentType(.password)
                            .foregroundStyle(DiscordTheme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(DiscordTheme.input)
                            )
                    }

                    if let mfaPrompt {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(mfaPrompt.usesSMSOnly ? "SMS CODE" : "TWO-FACTOR CODE")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DiscordTheme.muted)

                            Text(
                                mfaPrompt.usesSMSOnly
                                    ? "Discord texts a code to \(smsPhone ?? "your phone")."
                                    : "Enter the 6-digit code from your authenticator app, or a backup code."
                            )
                            .font(.footnote)
                            .foregroundStyle(DiscordTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)

                            if mfaPrompt.usesSMSOnly && smsPhone == nil {
                                Button {
                                    sendSMSCode()
                                } label: {
                                    HStack(spacing: 8) {
                                        if isSendingSMSCode {
                                            ProgressView()
                                                .tint(DiscordTheme.text)
                                        }
                                        Text(isSendingSMSCode ? "Sending…" : "Send SMS code")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(DiscordTheme.text)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(
                                        DiscordTheme.surface,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(isSendingSMSCode)
                            } else {
                                TextField("6-digit code", text: $mfaCode)
                                    .keyboardType(.numberPad)
                                    .textContentType(.oneTimeCode)
                                    .focused($mfaFocused)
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
                                                mfaFocused ? DiscordTheme.accent : Color.clear,
                                                lineWidth: 1
                                            )
                                    )

                                Button {
                                    verifyMFA(mfaPrompt)
                                } label: {
                                    HStack(spacing: 8) {
                                        if isPasswordLoggingIn {
                                            ProgressView()
                                                .tint(.white)
                                        }
                                        Text(isPasswordLoggingIn ? "Verifying…" : "Verify code")
                                            .font(.headline)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(DiscordTheme.accent)
                                .controlSize(.large)
                                .disabled(
                                    isPasswordLoggingIn || normalizedMFACode.isEmpty
                                )
                            }

                            Button("Cancel") {
                                resetMFA()
                            }
                            .font(.footnote)
                            .foregroundStyle(DiscordTheme.muted)
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.plain)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(DiscordTheme.sidebar)
                        )
                    } else {
                        Button {
                            logInWithPassword()
                        } label: {
                            HStack(spacing: 8) {
                                if isPasswordLoggingIn {
                                    ProgressView()
                                        .tint(.white)
                                }
                                Text(isPasswordLoggingIn ? "Logging in…" : "Log in with password")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DiscordTheme.accent)
                        .controlSize(.large)
                        .disabled(
                            isPasswordLoggingIn ||
                                signingInAccountID != nil ||
                                normalizedEmail.isEmpty ||
                                password.isEmpty
                        )
                    }

                    if let passwordError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(passwordError)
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
        .sheet(isPresented: $showWebLogin) {
            DiscordWebLoginSheet(session: session)
        }
        .sheet(isPresented: $showTokenSource) {
            DiscordPlatformPickerView(session: session)
        }
    }

    private var savedAccountsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SAVED ACCOUNTS")
                .font(.caption.weight(.semibold))
                .foregroundStyle(DiscordTheme.muted)

            VStack(spacing: 8) {
                ForEach(orderedSavedAccounts) { account in
                    savedAccountRow(account)
                }
            }

            if let savedAccountError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DiscordTheme.danger)

                    Text(savedAccountError)
                        .font(.footnote)
                        .foregroundStyle(DiscordTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityLabel(savedAccountError)
            }
        }
    }

    private func savedAccountRow(_ account: DiscordSavedAccount) -> some View {
        let isSigningIn = signingInAccountID == account.id
        let isBusy = signingInAccountID != nil ||
            isConnecting ||
            isPasswordLoggingIn ||
            isSendingSMSCode

        return Button {
            signIn(to: account)
        } label: {
            HStack(spacing: 12) {
                DiscordAvatar(
                    url: account.user.avatarURL,
                    name: account.user.displayName,
                    size: 40
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(account.user.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DiscordTheme.text)
                        .lineLimit(1)

                    Text("@\(account.user.username)")
                        .font(.system(size: 13))
                        .foregroundStyle(DiscordTheme.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if isSigningIn {
                    ProgressView()
                        .tint(DiscordTheme.accent)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(DiscordTheme.subtle)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                DiscordTheme.surface,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(DiscordTheme.divider, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(
            "Sign in as \(account.user.displayName), @\(account.user.username)"
        )
    }

    private func signIn(to account: DiscordSavedAccount) {
        guard signingInAccountID == nil,
              !isConnecting,
              !isPasswordLoggingIn else {
            return
        }

        signingInAccountID = account.id
        savedAccountError = nil
        session.errorMessage = nil

        Task { @MainActor in
            let connected = await session.switchAccount(to: account)
            signingInAccountID = nil

            if !connected {
                savedAccountError = session.errorMessage
                    ?? "Couldn’t sign in with that account."
                session.errorMessage = nil
            }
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

    private func logInWithPassword() {
        let account = normalizedEmail
        let secret = password
        guard !account.isEmpty, !secret.isEmpty, !isPasswordLoggingIn else { return }

        isPasswordLoggingIn = true
        passwordError = nil
        session.errorMessage = nil

        Task { @MainActor in
            defer { isPasswordLoggingIn = false }

            do {
                let outcome = try await DiscordPasswordLogin.logIn(
                    email: account,
                    password: secret
                )

                switch outcome {
                case .token(let newToken):
                    await finishPasswordLogin(token: newToken)
                case .mfa(let prompt):
                    smsPhone = nil
                    mfaCode = ""
                    mfaPrompt = prompt
                }
            } catch {
                passwordError = error.localizedDescription
            }
        }
    }

    private func sendSMSCode() {
        guard let prompt = mfaPrompt, !isSendingSMSCode else { return }

        isSendingSMSCode = true
        passwordError = nil

        Task { @MainActor in
            defer { isSendingSMSCode = false }

            do {
                smsPhone = try await DiscordPasswordLogin.sendSMSCode(prompt: prompt)
            } catch {
                passwordError = error.localizedDescription
            }
        }
    }

    private func verifyMFA(_ prompt: DiscordPasswordMFAPrompt) {
        let code = normalizedMFACode
        guard !code.isEmpty, !isPasswordLoggingIn else { return }

        isPasswordLoggingIn = true
        passwordError = nil

        Task { @MainActor in
            defer { isPasswordLoggingIn = false }

            do {
                let newToken: String
                if prompt.usesSMSOnly {
                    newToken = try await DiscordPasswordLogin.verifySMS(
                        code: code,
                        prompt: prompt
                    )
                } else {
                    newToken = try await DiscordPasswordLogin.verifyTOTP(
                        code: code,
                        prompt: prompt
                    )
                }
                resetMFA()
                await finishPasswordLogin(token: newToken)
            } catch {
                passwordError = error.localizedDescription
            }
        }
    }

    private func finishPasswordLogin(token newToken: String) async {
        password = ""
        let connected = await session.connect(token: newToken)
        if !connected {
            passwordError = session.errorMessage ?? "Couldn’t log in with that account."
            session.errorMessage = nil
        }
    }

    private func resetMFA() {
        mfaPrompt = nil
        mfaCode = ""
        smsPhone = nil
        passwordError = nil
    }
}
