# TestFlight for Laoshi

This is the step-by-step for putting Laoshi on TestFlight. Do not commit a team ID or a personal bundle ID. Keep those in Xcode Signing & Capabilities, or in the gitignored `Config/Local.xcconfig`.

## What you need

- A Mac with Xcode that supports iOS 18+
- A **paid Apple Developer Program** membership. TestFlight, App Store Connect, and external testers are not available on a free Personal Team.
- The local team on this Mac may be a free Personal Team. If Xcode shows Personal Team, enroll at [developer.apple.com/programs](https://developer.apple.com/programs/) and wait until the paid team appears in Xcode → Settings → Accounts.
- An App Store Connect app record whose bundle ID matches the ID you sign with
- The increased-memory-limit entitlement if you want 1.5B to have more jetsam headroom (see below)

A free Apple ID is still enough to run Debug builds on your own iPhone or iPad. It cannot upload to TestFlight.

## Increased Memory Limit

`Laoshi/Laoshi.entitlements` turns on `com.apple.developer.kernel.increased-memory-limit`. That entitlement matters for distribution: a paid team can enable **Increased Memory Limit** on the App ID, then the Release / TestFlight build can use it. Without it, iOS jetsams sooner, especially with Qwen2.5 1.5B plus always-on listening.

If signing fails on that entitlement:

1. In the Apple Developer portal, open the App ID and enable Increased Memory Limit.
2. Refresh the provisioning profile in Xcode.
3. If you must ship without it, set `CODE_SIGN_ENTITLEMENTS = Laoshi/Laoshi-NoExtraMemory.entitlements` in `Config/Local.xcconfig`. Expect tighter memory on the 2021 iPad mini.

## One-time App Store Connect setup

1. Sign in at [appstoreconnect.apple.com](https://appstoreconnect.apple.com) with the paid team.
2. Create an app: platform iOS, name Laoshi, primary language English, bundle ID matching your local ID (not `com.example.laoshi` unless you own that ID), SKU `laoshi-ios`.
3. In Xcode, set the paid team and the matching bundle ID in Signing & Capabilities, or write them into `Config/Local.xcconfig`:

```
DEVELOPMENT_TEAM = YOURTEAMID
PRODUCT_BUNDLE_IDENTIFIER = com.yourname.laoshi
```

4. Confirm version **1.0.0** and build **1** (`MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `project.yml`). Bump the build number before every new upload.

## Archive and upload

1. Open `Laoshi.xcodeproj`.
2. Select the **Laoshi** scheme and **Any iOS Device (arm64)** as the destination. Do not archive from a simulator.
3. Product → Archive. Wait for the Release archive. Release hides the debug metrics overlay and the mock-runtime switch.
4. In the Organizer, select the archive → **Distribute App** → **App Store Connect** → **Upload**.
5. Leave bitcode defaults as Xcode presents them. Export compliance: Laoshi sets `ITSAppUsesNonExemptEncryption` to false because it only uses standard HTTPS for the one-time model download.
6. Wait for App Store Connect to finish processing. That can take several minutes.

The generic device Release build used in CI is:

```
xcodebuild -project Laoshi.xcodeproj -scheme Laoshi -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

That compile check does not produce a signed IPA.

## TestFlight testers

1. In App Store Connect, open Laoshi → TestFlight.
2. Answer export compliance if asked. Choose that the app uses exempt encryption only.
3. Add internal testers from the paid team. Internal testing does not need Beta App Review.
4. For people outside the team, create an external group, add the build, and submit for Beta App Review. Include a note that the first launch downloads an on-device model (about 290 MB for 0.5B, about 880 MB for 1.5B) and that the app listens while open.
5. Testers install Apple's TestFlight app, accept the invite, and install Laoshi.

## Privacy and review notes

- Privacy manifest: `Laoshi/PrivacyInfo.xcprivacy` declares UserDefaults (`CA92.1`), file metadata in the app container (`C617.1`), and disk-space checks before model download (`E174.1`). The app does not track and does not collect data off device.
- Purpose strings cover microphone, speech recognition, and camera. Camera is reserved for later engagement; first-run asks only for microphone and speech.
- First launch shows skippable onboarding once, then Teacher Colton greets by voice.

## Device checks before you invite testers

Use an iPhone 17 and a 2021 iPad mini (4 GB, iPadOS 18).

1. Fresh install. Onboarding appears once. Skip works. A second launch goes straight to the home screen.
2. Allow microphone and speech. Confirm the purpose alerts match the strings above.
3. On the iPad mini, onboarding and download steer to 0.5B. On iPhone 17, 1.5B is the default, with fallback to 0.5B.
4. After the model is ready, Teacher Colton greets by voice. There is no mic button and no listening indicator.
5. Say `你好`. Confirm a spoken reply. Barge in while it talks.
6. Background the app and return. The model unloads in the background and reloads when active. A memory warning still unloads and the next turn reloads.
7. In Instruments, filter subsystem `com.example.laoshi`. Categories `llm` and `runtime` show load, generate, prefix-cache reuse, thermal policy, and idle unload. Signposts use the `runtime` category.

## After the first upload

- Bump `CURRENT_PROJECT_VERSION` for each new TestFlight build.
- Bump `MARKETING_VERSION` when the public version changes.
- Never commit `Config/Local.xcconfig`, a team ID, or a personal bundle ID.
