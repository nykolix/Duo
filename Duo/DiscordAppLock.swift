import LocalAuthentication
import SwiftUI
import UIKit

/// Owns the app lock setting, authentication and the lock screen overlay.
@MainActor
final class DiscordAppLockController: ObservableObject {
    @Published private(set) var isLocked: Bool
    @Published var accountName: String?
    @Published private(set) var isAuthenticating = false
    @Published private(set) var errorMessage: String?

    private var overlayWindow: UIWindow?
    private weak var previousKeyWindow: UIWindow?
    private var hasAutoPrompted = false
    private lazy var biometricKind: LABiometryType = {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            error: &error
        )
        return context.biometryType
    }()

    private var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: DiscordConfig.appLockEnabledKey)
    }

    var unlockButtonTitle: String {
        switch biometricKind {
        case .faceID:
            return "Unlock with Face ID"
        case .touchID:
            return "Unlock with Touch ID"
        default:
            return "Unlock"
        }
    }

    var unlockButtonIconName: String {
        switch biometricKind {
        case .faceID:
            return "faceid"
        case .touchID:
            return "touchid"
        default:
            return "lock.open.fill"
        }
    }

    init() {
        _isLocked = Published(
            initialValue: UserDefaults.standard.bool(
                forKey: DiscordConfig.appLockEnabledKey
            )
        )
    }

    /// Locks the app when it leaves the foreground, if the setting is on.
    func applicationDidEnterBackground() {
        guard isEnabled else { return }
        hasAutoPrompted = false
        errorMessage = nil
        if !isLocked {
            isLocked = true
        }
        presentOverlay()
    }

    func syncOverlay() {
        if isLocked {
            presentOverlay()
        } else {
            dismissOverlay()
        }
    }

    /// Prompts for Face ID or the passcode once when the lock screen appears.
    func authenticateIfNeeded() {
        guard isLocked, !hasAutoPrompted else { return }
        hasAutoPrompted = true
        authenticate()
    }

    func authenticate() {
        guard isLocked, !isAuthenticating else { return }

        let context = LAContext()
        context.localizedFallbackTitle = "Use Passcode"
        context.localizedCancelTitle = "Cancel"

        var policyError: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthentication,
            error: &policyError
        ) else {
            errorMessage = "Set a passcode on this device to unlock Uno."
            return
        }

        isAuthenticating = true
        errorMessage = nil

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "Unlock Uno"
        ) { [weak self] success, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isAuthenticating = false

                if success {
                    self.unlock()
                } else {
                    self.errorMessage = Self.message(for: error)
                }
            }
        }
    }

    private func unlock() {
        isLocked = false
        isAuthenticating = false
        errorMessage = nil
        dismissOverlay()
    }

    private static func message(for error: Error?) -> String? {
        guard let laError = error as? LAError else {
            return "Couldn’t unlock. Try again."
        }

        switch laError.code {
        case .userCancel, .appCancel, .systemCancel:
            return nil
        case .passcodeNotSet:
            return "Set a passcode on this device to unlock Uno."
        case .biometryNotAvailable, .biometryNotEnrolled:
            return "Use your device passcode to unlock Uno."
        case .biometryLockout:
            return "Face ID is locked. Use your device passcode."
        default:
            return "Couldn’t unlock. Try again."
        }
    }

    private func presentOverlay() {
        if let overlayWindow {
            overlayWindow.isHidden = false
            overlayWindow.makeKey()
            return
        }

        guard let scene = overlayWindowScene() else { return }

        previousKeyWindow = scene.windows.first(where: { $0.isKeyWindow })
        let window = UIWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level.alert + 1
        window.backgroundColor = .clear

        let host = UIHostingController(
            rootView: DiscordLockScreenView(controller: self)
        )
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.makeKeyAndVisible()
        overlayWindow = window
    }

    private func dismissOverlay() {
        let dismissingWindow = overlayWindow
        dismissingWindow?.isHidden = true
        overlayWindow = nil

        if let previousKeyWindow {
            previousKeyWindow.makeKey()
        } else {
            overlayWindowScene()?.windows
                .first(where: { $0 !== dismissingWindow && !$0.isHidden })?
                .makeKey()
        }
        previousKeyWindow = nil
    }

    private func overlayWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap {
            $0 as? UIWindowScene
        }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }
}

/// Dark full-screen lock screen shown over Uno while the app lock is engaged.
struct DiscordLockScreenView: View {
    @ObservedObject var controller: DiscordAppLockController
    @ObservedObject private var theme = DiscordThemeManager.shared

    var body: some View {
        ZStack {
            DiscordTheme.rail.ignoresSafeArea()

            VStack(spacing: 18) {
                Spacer(minLength: 24)

                UnoLogoMark(size: 96)

                VStack(spacing: 6) {
                    Text("Uno is locked")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(DiscordTheme.text)

                    if let name = controller.accountName, !name.isEmpty {
                        Text(name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(DiscordTheme.muted)
                            .lineLimit(1)
                    }
                }

                Spacer()
                    .frame(height: 8)

                Button {
                    controller.authenticate()
                } label: {
                    HStack(spacing: 10) {
                        if controller.isAuthenticating {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: controller.unlockButtonIconName)
                                .font(.system(size: 19, weight: .semibold))
                        }

                        Text(
                            controller.isAuthenticating
                                ? "Unlocking…"
                                : controller.unlockButtonTitle
                        )
                        .font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(
                        DiscordTheme.accent,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(controller.isAuthenticating)
                .padding(.horizontal, 32)
                .accessibilityLabel(controller.unlockButtonTitle)

                if let errorMessage = controller.errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DiscordTheme.danger)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 32)
                        .accessibilityLabel(errorMessage)
                }

                Text("Your device passcode works too.")
                    .font(.system(size: 13))
                    .foregroundStyle(DiscordTheme.muted)

                Spacer(minLength: 24)
            }
            .padding(.vertical, 20)
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
    }
}
