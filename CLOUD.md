# Working on Uno in a cloud workspace

This repo can be worked on from a browser or a cloud coding agent: no Mac and no on-device app needed to edit code, open pull requests or get a build.

## What lives where

| Where | What it is |
| --- | --- |
| https://github.com/nykolix/Uno | This repo: the iOS app and its build workflows |
| https://github.com/nykolix/Uno-API | The Uno API server the app calls for Roblox and PC bridge features |
| `.devcontainer/` | The cloud workspace setup (GitHub Codespaces and any dev-container host) |
| `AGENTS.md` | Instructions cloud coding agents read before changing the app |
| `.github/workflows/ios-build.yml` | Build check for pull requests (macOS runner) |
| `.github/workflows/uno-ipa.yml` | Builds the unsigned `Uno.ipa` release on every push to `main` that touches the app |

## Option 1: GitHub Codespaces

1. Open https://github.com/nykolix/Uno (a browser on a computer works best; Safari on iPhone works too).
2. Tap **Code** → **Codespaces** → **Create codespace on main**.
3. The cloud machine sets itself up from `.devcontainer/`. Edit files in the browser, commit and push from the Source Control tab, or use the terminal.
4. Commits to `main` run **Unsigned IPA** on a macOS runner. The new `Uno.ipa` appears on the [unsigned-ipa release](https://github.com/nykolix/Uno/releases/tag/unsigned-ipa).

## Option 2: a cloud coding agent

Cloud agents that work on GitHub repos (Claude Code on the web, Codex, Copilot coding agent and the like) clone this repo on their own machine and open a pull request. `AGENTS.md` tells them how the project is built and what to avoid, and **iOS Build** runs on their pull request. Review the pull request on GitHub and merge it when the check is green.

## Building and installing without a Mac

- The iOS app builds on GitHub's macOS runners; Xcode cannot run inside a Linux workspace.
- **iOS Build** compiles the app and its widget for the simulator on every pull request.
- **Unsigned IPA** builds `Uno.ipa` on pushes to `main` and uploads it to the `unsigned-ipa` release, ready for iloader or SideStore. See `TESTFLIGHT.md` for the signed TestFlight upload.
- Either workflow can be started by hand from the repo's **Actions** tab (choose the workflow → **Run workflow**).

## Uno API

https://github.com/nykolix/Uno-API has the same kind of setup: its own `.devcontainer`, `AGENTS.md` and CI check. A Codespace there can run the server with `node server.js` and forwards port 8080.

## Keeping the phone copy in sync

The copy of this repo kept on the phone has two remotes: `origin` (the storage remote) and `github` (https://github.com/nykolix/Uno). Work done in the cloud lands on `github` (`main`). When you come back to the on-device project, pull from `github` so it catches up.
