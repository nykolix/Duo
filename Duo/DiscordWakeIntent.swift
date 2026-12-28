import AppIntents

/// Lets a Shortcuts automation wake Uno in the background when Roblox opens,
/// even after Uno was closed from the app switcher.
struct WakeUnoIntent: AppIntent {
    static let title: LocalizedStringResource = "Wake Uno"
    static let description = IntentDescription(
        "Reconnects Uno in the background so Roblox presence shows on Discord."
    )
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await DiscordWakeBridge.wakeFromShortcut()
        return .result()
    }
}

struct UnoAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WakeUnoIntent(),
            phrases: [
                "Wake \(.applicationName)",
                "Start Roblox presence in \(.applicationName)"
            ],
            shortTitle: "Wake Uno",
            systemImageName: "gamecontroller.fill"
        )
    }
}
