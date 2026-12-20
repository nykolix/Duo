# TestFlight setup

The app is built and ready. The workflow in `.github/workflows/testflight.yml` archives the `Duo` scheme, exports an IPA, uploads it to App Store Connect, and sends the build to TestFlight.

The app’s display name is **Uno**. The project folder, scheme, target and bundle identifier keep the name `Duo` so signing and the existing workflows stay unchanged.

## What you need

- An Apple Developer Program membership.
- An App Store Connect app record for Uno with a bundle identifier that matches the Xcode project.
- A GitHub repository with Actions enabled. The workflow uses a macOS 26 runner.

The project’s bundle identifier is `com.uno.ios`, with widget extension `com.uno.ios.H67BX44M57.duowidgetextension`. Keep the app as `com.uno.ios` — do not replace it with a ZeeSigner-generated `com.zeesign.*` ID. ZeeSigner appends the free-team ID (`H67BX44M57`) to the installed app’s bundle ID, so the extension keeps that prefix to satisfy iOS’s parent-prefix check and the “Use Main Profile” extension mode. If that identifier is already taken by another team for App Store Connect, change the project’s bundle identifier before creating the app record, and create the app record with the new identifier.

## 1. Create the App Store Connect app record

1. Go to [App Store Connect](https://appstoreconnect.apple.com) → **Apps** → **+** → **New App**.
2. Choose **iOS**.
3. Enter **Uno** as the name and **Uno Web Viewer** as the SKU.
4. Choose the bundle identifier that matches the project.
5. Set **1.0** as the version and choose your primary language.
6. Create the app.

If the bundle identifier does not appear, register it first in [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list) → **Identifiers** → **+** → **App IDs** → **App**.

## 2. Create an App Store Connect API key

1. In App Store Connect, open **Users and Access** → **Integrations** → **App Store Connect API** → **Team Keys**.
2. Create a key named `Uno TestFlight`.
3. Give it **App Manager** access. If automatic signing has trouble, use an **Admin** key instead.
4. Download the `.p8` file once and copy its full contents.
5. Copy the **Key ID** and **Issuer ID**.

## 3. Add the GitHub Actions secrets

In the repository, open **Settings** → **Secrets and variables** → **Actions** → **New repository secret**, and add:

| Secret | Value |
| --- | --- |
| `APPLE_TEAM_ID` | Your 10-character Apple Developer Team ID |
| `APPSTORE_API_KEY_ID` | The API key’s Key ID |
| `APPSTORE_ISSUER_ID` | The API key’s Issuer ID |
| `APPSTORE_PRIVATE_KEY` | The full contents of the downloaded `.p8` file |

## 4. Run the upload

1. Open the repository’s **Actions** tab.
2. Select **TestFlight**.
3. Choose **Run workflow** on `main`.
4. Wait for the archive and upload to finish.

The workflow uses `github.run_number` and `github.run_attempt` as the build number, so each upload gets a new one. The first build can take a while to appear in TestFlight while App Store Connect processes it.

If a run shows a red X before you add the secrets, open the **Check TestFlight secrets** step, add the four secrets above, and rerun the workflow. The workflow uploads an existing App Store Connect app record; create the record in step 1 first.

## 5. Install through TestFlight

1. Open the **TestFlight** app on your iPhone or iPad and sign in with your Apple ID.
2. Select **Uno** once App Store Connect finishes processing the build.
3. Install the build.

You can also add yourself as an internal tester in App Store Connect → your app → **TestFlight** → **Internal Testing**.

## If the workflow fails

- **No app record**: create the App Store Connect app record in step 1.
- **Bundle identifier mismatch**: the app record and the Xcode project must use exactly the same bundle identifier.
- **Signing or permission error**: confirm the API key role and that `APPLE_TEAM_ID` is the team that owns the app record. An Admin API key is the simplest first setup.
- **Duplicate build number**: rerun the workflow; it uses the attempt number to create a new build number.
