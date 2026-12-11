# Toolchain

Recorded on 5 November 2026 for the initial implementation.

| Component | Version | Notes |
| --- | --- | --- |
| Xcode | 27.1 (27A9275) | `xcodebuild -version`; selected via `DEVELOPER_DIR` in `Scripts/env.sh` |
| Swift | 6.4 (swiftlang-6.4.0.34.1) | Swift 6 language mode, strict concurrency |
| SDK | macOS 27 | Bundled with Xcode 27.1 |
| Deployment target | macOS 26.0 | macOS 26 design (Liquid Glass) used directly; newer APIs only behind availability checks |
| Architecture | arm64 | Apple silicon only for release 1 |
| GRDB | 7.11.1 (exact) | Pinned in `Packages/WinnowKit/Package.swift`; `Package.resolved` committed |
| XcodeGen | Homebrew | Generates `Winnow.xcodeproj` from `project.yml` |

Apple frameworks used ship with the OS: SwiftUI, Observation, AppKit, CryptoKit, ImageIO, Vision,
NaturalLanguage, PDFKit, AVFoundation, QuickLookThumbnailing, UniformTypeIdentifiers, Synchronization, CoreServices
(FSEvents), Compression (ZIP reading for Office files), FoundationModels (optional at runtime,
on-device only), UserNotifications, ServiceManagement (launch at login) and Charts.

## Not yet integrated

- **Sparkle 2.10.0** (updates) and licensing: no network code exists in the app yet.
- **Developer ID signing and notarization**: `Scripts/build.sh` signs as the project is set up (pass
  `CODE_SIGN_IDENTITY=-` for ad hoc, as CI does). `Scripts/release.sh` archives, signs with a Developer ID identity,
  notarizes with a `notarytool` keychain profile, staples and verifies with `spctl`, then packages a zip and a disk
  image (`Scripts/make-dmg.sh`). The Release workflow runs it on GitHub's `xcode-27` runner ([Releasing.md](Releasing.md)).
  It needs `DEVELOPMENT_TEAM`, `SIGN_IDENTITY` and `NOTARY_PROFILE`; `WINNOW_BUNDLE_ID` overrides the
  project's identifier, and a `com.example` placeholder is refused. Not yet run end to end (no Developer ID on the build machine).
- **Privacy manifest**: `App/Resources/PrivacyInfo.xcprivacy` declares no tracking or collection and the
  required-reason APIs used (UserDefaults CA92.1, file timestamps DDA9.1/3B52.1, disk space 85F4.1, system boot
  time 35F9.1). Review it whenever an API or dependency is added.
- **Bundle identifier** is `com.xaqee.winnow`.
- **App Sandbox** is off (`ENABLE_APP_SANDBOX: NO`), so Winnow ships outside the Mac App Store as a Developer ID signed,
  notarized download. The hardened runtime stays on. A Mac App Store edition would need the sandbox back on, with
  entitlements for the folders it reads.
- **App name** is Winnow (`Winnow.app`); the App Store title is "Winnow: Disk Space Cleanup". The project, scheme,
  Swift module, `WinnowKit` package and Application Support folder use the same name.

## Verified behavior

- Engine tests (`Scripts/test.sh`) pass on macOS 27.0.1 with the toolchain above.
- Engine tests also cover FSEvents change notification, Vision text recognition and (where Apple Intelligence is
  on) the on-device model, on macOS 27.0.1 only.
- Not yet tested on macOS 26 hardware: FSEvents history replay after reboot, Vision text recognition,
  FoundationModels availability, the Liquid Glass UI (checked in demo snapshots on macOS 27.0.1 only), and moving
  App Store or admin-installed apps to Trash. TCC prompts, Trash access from a non-sandboxed
  app, and Full Disk Access behavior must be verified on each supported OS before release.
