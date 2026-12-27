import SwiftUI
import UIKit

struct DiscordRootView: View {
    @StateObject private var session = DiscordSession()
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
        }
        .preferredColorScheme(DiscordTheme.preferredColorScheme)
        .task {
            // A background app refresh can launch Uno while it is off screen.
            // Only the REST refresh should run then: connecting the Gateway
            // would show the account as online on the phone.
            let launchedInBackground = UIApplication.shared.applicationState == .background

            await session.restoreIfNeeded(connectGateway: !launchedInBackground)

            if launchedInBackground {
                session.setApplicationActive(false)
                return
            }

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
            case .background:
                session.setApplicationActive(false)
                session.beginOfflineGracePeriod()
            case .inactive:
                session.prepareBackgroundAudio()
                session.beginOfflineGracePeriod()
            @unknown default:
                break
            }
        }
        .onChange(of: session.user?.id) { _, userID in
            guard userID != nil, scenePhase == .active else { return }
            session.setApplicationActive(true)
            session.refreshUnreadSnapshot()
            session.startLiveGatewayIfNeeded()
        }
    }
}
