# AGENTS.md

Instructions for AI coding agents working on Uno in a cloud workspace or on GitHub. People: see `README.md` and `CLOUD.md`.

## The project

Uno is a native iOS Discord client written in SwiftUI. It talks to Discord directly (REST plus the Gateway WebSocket) and to Uno API (`nykolix/Uno-API`) for Roblox and PC-bridge features. The Xcode project, targets and scheme are still named `Duo`; the app's display name is Uno.

| Path | What it holds |
| --- | --- |
| `Duo/` | The app: every screen, store, the Discord REST client and the Gateway client |
| `DuoWidgetExtension/` | The widget extension: Home Screen widget and the Live Activity UI |
| `DuoTests/`, `DuoUITests/` | Test targets (template stubs; not run in CI) |
| `Packages/UnoLiveActivityKit/` | Local Swift package with the Live Activity attributes shared by the app and the widget |
| `pc/` | Windows PowerShell bridges that report Fall Guys and Evade presence to Uno API |
| `.github/workflows/` | `uno-ipa.yml` builds the unsigned `Uno.ipa` release; `ios-build.yml` is the pull-request compile check |

## Building and checking changes

Cloud workspaces are Linux machines without Xcode, so builds run on GitHub's macOS runners:

- Pull requests run **iOS Build** (`.github/workflows/ios-build.yml`): a simulator compile of the `Duo` scheme with signing off. Wait for it to pass before calling a change done. A compiler error there is the same error Xcode would show.
- Pushes to `main` that touch the app run **Unsigned IPA** (`.github/workflows/uno-ipa.yml`), which builds `Uno.ipa` and uploads it to the `unsigned-ipa` release.
- Either workflow can be started by hand from the repository's Actions tab (`workflow_dispatch`).

Project facts:

- Scheme `Duo`, iOS 26.0 deployment target, Swift 5 language mode, iPhone and iPad.
- Bundle IDs: app `com.uno.ios`, widget `com.uno.ios.H67BX44M57.duowidgetextension`. Never change them.
- `Duo/Info.plist` is a real, checked-in plist. Edit it for usage descriptions, URL schemes or background modes.
- `Duo/` is a synchronized folder: any `.swift` file added inside it (including a new subfolder) joins the app target automatically. Do not add `PBXBuildFile` entries for it in `project.pbxproj`.
- `DuoWidgetExtension/` is not synchronized: only `DuoWidgetExtension.swift` is compiled into the widget. Keep widget code there, or change `Duo.xcodeproj/project.pbxproj` very carefully if a new file is truly needed.
- The app uses no third-party packages. Do not add Swift packages or other dependencies unless the task asks for it.

## How the app is put together

- `Duo/DuoApp.swift` → `DiscordRootView` is the entry point.
- `DiscordSession.swift` is the large observable session object that owns the signed-in account, servers, channels, messages and most feature state.
- `DiscordAPI.swift` is the Discord REST client; `DiscordGatewayClient.swift` is the Gateway WebSocket (identify, heartbeat, resume, live events).
- `DiscordModels.swift` holds the API models; `DiscordTheme.swift` holds the palettes, colours and role colours.
- On-device stores follow the `Discord…Store` / `DiscordPinned…` pattern: a `@MainActor final class …Store: ObservableObject` with `static let shared` and `UserDefaults` persistence (keys start with `uno.`). Reuse that pattern for anything saved on the device instead of inventing a new store.
- New screens go in `Duo/` as their own file named `Discord<Feature>…` (`DiscordFriendsSheetView.swift`, `DiscordSavedMessagesView.swift`), matching the existing files.
- Keep the dark, native look: use the palette from `DiscordTheme.swift` and the existing sheet and row styles rather than hard-coded colours.

## Rules

- Never commit Discord tokens, Roblox cookies, API keys or `.env` files. `Duo/ENCRYPTED_KEYS.plist` holds the encrypted Roblox cookie read by `Utils/ApiKeyManager.swift`; leave it alone unless the task is about keys.
- Keep changes scoped: do not rename files, restructure folders or reformat code a task does not touch.
- Features touch shared state heavily (unread badges, drafts, notifications, mutes). Look for existing helpers in `DiscordSession.swift` before adding a parallel path.
- A change is done when **iOS Build** is green and the feature does what was asked. Say plainly if something cannot be checked from the cloud workspace.
