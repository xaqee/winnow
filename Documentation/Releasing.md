# Releasing

`.github/workflows/release.yml` builds Winnow on GitHub's `xcode-27` runner (Xcode 27.1, the toolchain in
[Toolchain.md](Toolchain.md)), packages it as a disk image, and attaches `Winnow-<version>.dmg` and its
`.sha256` checksum to the GitHub release.

## Publish a version

1. Set the version in Xcode (target Winnow › General › Version) and the same value for `MARKETING_VERSION` in
   `project.yml`. Commit.
2. Tag that commit and push the tag. The tag must be `v` plus the version, or the workflow stops:

   ```sh
   git tag v1.0.0
   git push origin v1.0.0
   ```

3. The workflow runs the engine tests and the build as two parallel jobs, then creates the release `v1.0.0` with
   notes generated from the merged pull requests, but only if both jobs pass. If a release for the tag already
   exists, it adds the disk image to it instead. A run takes roughly 10 to 15 minutes; every step has its own time
   limit, so a stuck step fails quickly and shows which one it was.

To try the build without publishing anything, open Actions › Release › Run workflow. The disk image is kept as a
workflow artifact. (GitHub only offers this once the workflow file is on the default branch.)

## Signed and notarized builds

Without signing secrets, the app is ad-hoc signed and the release is marked as a pre-release with a note saying it
isn't notarized. macOS blocks it at first open, so people need System Settings › Privacy & Security › Open Anyway.
Use it for testing only.

To ship to everyone, add these five repository secrets (Settings › Secrets and variables › Actions). The workflow
then signs the app and the disk image with your Developer ID, notarizes and staples both through
`Scripts/release.sh`, and publishes a normal release. Setting only some of them fails the run, so a release is never
quietly left unsigned.

| Secret | Value |
| --- | --- |
| `DEVELOPER_ID_CERTIFICATE_P12` | Your **Developer ID Application** certificate and its private key, exported from Keychain Access as a .p12, then base64 encoded: `base64 -i DeveloperID.p12 \| pbcopy` |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | The password you chose when exporting the .p12 |
| `NOTARY_API_KEY_P8` | The full text of an App Store Connect API key file (`AuthKey_XXXXXXXXXX.p8`) |
| `NOTARY_API_KEY_ID` | That key's ID |
| `NOTARY_API_ISSUER_ID` | The issuer ID shown above the key list |

- **Developer ID certificate:** only the Account Holder of the Apple Developer team can create one, in Xcode ›
  Settings › Accounts › Manage Certificates, or on developer.apple.com under Certificates. The workflow reads the
  team ID from the certificate.
- **API key:** App Store Connect › Users and Access › Integrations › App Store Connect API › Team Keys. A key with
  Developer access can notarize. Apple lets you download the .p8 file only once.

The secrets are written to a temporary keychain that the workflow deletes when it finishes.

## Building locally

- `Scripts/make-dmg.sh build/Winnow.app build/release/Winnow-1.0.0.dmg` packages any build. With `SIGN_IDENTITY`
  and `NOTARY_PROFILE` set, it signs, notarizes and staples the disk image too.
- `Scripts/release.sh` does the whole signed release on a Mac that has the Developer ID identity and a notarytool
  keychain profile (see the comment at its top). It writes the app, a zip and the disk image to `build/release/`.

## Tests that use Vision

Don't call Vision straight from a test. Vision's synchronous requests block their thread while they finish on
Swift's shared thread pool, and on GitHub's small runners that hung the whole run. Wrap the call in `offPool`
(`Packages/WinnowKit/Tests/WinnowKitTests/Support.swift`) instead. To check, run the tests with
`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, which limits the pool to one thread: the suite must still finish. (One
timing test, `deadlineDoesNotWaitForWorkThatIgnoresCancellation`, can miss its 2-second bound in that mode because
every test shares the single thread; it passes when run on its own.)

## Not yet verified

- **The signed path** (`Scripts/release.sh`, and the workflow with secrets) has not run end to end: no Developer ID
  certificate was available. Expect to check the first signed run closely.
- **The unsigned path** was checked locally on macOS 27.2.1: an ad-hoc Release build, the disk image, and its
  contents. Its first run on GitHub's runner is still to come.

  Xaqee
