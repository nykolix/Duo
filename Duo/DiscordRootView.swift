import SwiftUI

struct DiscordRootView: View {
    @StateObject private var session = DiscordSession()
    @StateObject private var appLock = DiscordAppLockController()
    @ObservedObject private var theme = DiscordThemeManager.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if session.isRestoring {
                ZStack {
                    DiscordTheme.rail.ignoresSafeArea()

                    VStack(spacing: 20) {
                        UnoLogoMark(size: 88)

                        ProgressView("Connecting to Discord")
                            .tint(DiscordTheme.accent)
                            .foregroundStyle(DiscordTheme.text)
                    }
                }
            } else if session.user != nil {
                DiscordHomeView(session: session)
            } else {
                DiscordTokenView(session: session)
            }

            if appLock.isLocked {
                DiscordLockScreenView(controller: appLock)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .onAppear {
            appLock.accountName = session.user?.displayName
            appLock.syncOverlay()
            appLock.authenticateIfNeeded()
        }
        .task {
            await session.restoreIfNeeded()

            if session.user != nil {
                session.startLiveGatewayIfNeeded()
            }

            if scenePhase == .active {
                session.setApplicationActive(true)
                session.cancelOfflineGracePeriod()
                session.refreshUnreadSnapshot()
                session.startLiveGatewayIfNeeded()
            } else if scenePhase == .background {
                session.setApplicationActive(false)
                session.beginOfflineGracePeriod()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                session.setApplicationActive(true)
                session.cancelOfflineGracePeriod()
                session.refreshUnreadSnapshot()
                session.startLiveGatewayIfNeeded()
                appLock.syncOverlay()
                appLock.authenticateIfNeeded()
            case .background:
                session.setApplicationActive(false)
                session.beginOfflineGracePeriod()
                appLock.applicationDidEnterBackground()
            case .inactive:
                session.prepareBackgroundAudio()
                session.beginOfflineGracePeriod()
            @unknown default:
                break
            }
        }
        .onChange(of: session.user?.id) { _, userID in
            appLock.accountName = session.user?.displayName
            guard userID != nil, scenePhase == .active else { return }
            session.setApplicationActive(true)
            session.refreshUnreadSnapshot()
            session.startLiveGatewayIfNeeded()
        }
    }
}
