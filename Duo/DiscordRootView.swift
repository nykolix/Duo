import SwiftUI

struct DiscordRootView: View {
    @StateObject private var session = DiscordSession()

    var body: some View {
        ZStack {
            if session.isRestoring {
                ZStack {
                    DiscordTheme.rail.ignoresSafeArea()
                    ProgressView("Connecting to Discord")
                        .tint(DiscordTheme.accent)
                        .foregroundStyle(DiscordTheme.text)
                }
            } else if session.user != nil {
                DiscordHomeView(session: session)
            } else {
                DiscordTokenView(session: session)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await session.restoreIfNeeded()
        }
    }
}
