# Winnow

**Free up space. Keep what matters.**

Winnow is an open-source project by Xaqee. Website: [xaqee.com/winnow](https://xaqee.com/winnow) ·
Source: [github.com/xaqee/winnow](https://github.com/xaqee/winnow) · App Store title: "Winnow: Disk Space Cleanup"

A native macOS storage analyzer with conservative, reviewable cleanup. It shows what fills your Mac,
explains it in plain language, and moves only what you approve to Trash, with a restore history.
Scanning and all analysis run locally.

Architecture: [docs/macOS_Storage_Cleaner_Market_Analysis_and_Architecture.md](docs/macOS_Storage_Cleaner_Market_Analysis_and_Architecture.md) ·
UI reference: [docs/Guided.dc.html](docs/Guided.dc.html)

## Build and run

Requires Xcode 27.1 on Apple silicon (see [Documentation/Toolchain.md](Documentation/Toolchain.md)).

```sh
Scripts/test.sh            # engine tests (fixture folders only)
Scripts/build.sh           # Release build -> build/Winnow.app (ad-hoc signed)
Scripts/demo.sh            # Debug build against a generated demo home; nothing real is scanned or trashed
Scripts/demo.sh snapshots  # scripted walkthrough of every screen -> build/snapshots/*.png
Scripts/sync-strings.sh    # collects app and engine strings into App/Resources/Localizable.xcstrings
Scripts/release.sh         # Developer ID signing, notarization and stapling (needs your credentials; see the script)
Scripts/make-dmg.sh        # packages an app as a disk image (Winnow-<version>.dmg)
```

Open `Winnow.xcodeproj` in Xcode to develop. After adding or removing files, run
`Scripts/generate-project.sh` (XcodeGen).

To publish a version, push a tag such as `v1.0.0`: the Release workflow builds the disk image and attaches it to
the GitHub release. See [Documentation/Releasing.md](Documentation/Releasing.md).

## What it does

| Area | Behavior |
| --- | --- |
| Guided onboarding | Local-processing promises, then folder choice (Desktop, Documents, Downloads, Pictures, Movies, Music, any folder or drive), app-cache rules, and a content-analysis switch. Scan presets (built in and saved) and folders dropped on the window or Dock icon fill the folder step. No Full Disk Access needed. |
| Scan | Read-only `fts` traversal: no symlink following, no mount crossing, packages opaque, managed libraries (Photos, Music) never opened, project internals and hidden trees sized but not analyzed, private stores (Mail, Messages, Containers, iCloud) never scanned. Per-location coverage, unreadable counts, Stop. Content analysis slows down when the Mac is hot or in Low Power Mode and waits when it is critically hot. |
| Saved results and refresh | The last scan is saved (`ScanIndex.sqlite`, a rebuildable cache) and reopened at launch; every saved file is checked against the disk first. FSEvents marks locations that changed, including while the app was closed; Refresh reads only those again. A "Changed since" list shows the folders that grew or shrank most since the previous scan. |
| Overview | Free now, in plan, estimated free after emptying Trash; disk use by location; recommended next review; area status; storage macOS or other apps manage (purgeable space, VM disks, managed libraries, backups), explained and linked, never cleaned. Space outside the scan is labeled, never called junk. |
| Disk Explorer | Squarified treemap plus the same values as a list (sortable, searchable), drill-down, inspector with plain-language explanations, Reveal in Finder. |
| Identical copies | Size partition, hard-link collapse, sampled hash, full SHA-256, then byte-for-byte comparison. You choose the keeper; one copy always stays, one copy stays per drive by default, and nothing is proposed when Finder tags differ. Whole folders whose every file is a verified copy are offered as folder pairs, never preselected. |
| Similar files | Pictures (difference hash + Vision feature prints), documents including Word, Excel, PowerPoint and OpenDocument (MinHash/LSH over word shingles, with number and date checks), videos (sampled frames). Labeled likely copy, edited version, or related. Never preselected, always with coverage and limitations. Thresholds are recorded on every result ([Documentation/SimilarityCalibration.md](Documentation/SimilarityCalibration.md)). |
| Smart Categories | Screenshots, invoices and receipts, scans, camera photos, work documents, installers, archives, videos. Text is read from PDFs, Office and OpenDocument files, iWork previews, and (by on-device text recognition) screenshots and scanned pages. Evidence and coverage are shown for each file; Correct / Not Correct corrections are stored locally. Phrase search ("receipts from 2024"). Labels never make a file removable. |
| On-device model (opt-in) | When turned on in Settings and available (macOS 26+), Apple's on-device model helps read search phrases and writes short label explanations. No tools, no file access, no network; every output is validated and the keyword parser is the fallback. |
| Caches and developer storage | Versioned rule catalog ([Documentation/RuleCatalog.md](Documentation/RuleCatalog.md)) with rebuild explanations. Owner apps must be closed ("Quit Chrome" asks politely). Archives, simulators and shared package stores are protected. The Developer screen adds project build folders (node_modules beside package.json, .build beside Package.swift, Pods, target, Gradle output, local DerivedData, .next, .nuxt, .venv) matched by reviewed rules and re-checked before moving. |
| Applications | Third-party apps in /Applications and ~/Applications with their caches, logs and settings found at exact bundle-identifier paths; app support data needs its own tick. The app must be closed. Apple apps, Winnow itself, apps needing an administrator, and apps with privileged helpers or system extensions are never moved. Leftovers of removed apps are listed, never selectable. |
| Large and old files | Size, age and kind rules you can change (default: over 100 MB, or over 20 MB and untouched for a year), plus installers and archives in Downloads. Sortable table with multi-select, Quick Look and Reveal. |
| Everyday controls | Search on every list, right-click menus (Quick Look, Open, Reveal, Copy Path, Add to Plan, Never Scan This Folder), sortable lists. |
| Cleanup plan | Tray plus confirmation sheet. The plan is flattened (nested items and hard links collapse) and a duplicate whose keeper is also selected is dropped. |
| Execution | One serialized executor revalidates scope, protected paths, symlinked ancestors, identity, size and modification time, plus a byte comparison with the keeper, immediately before each move. App removal, project folders and folder copies each have their own independent check. Each move is journaled before and after, uses `FileManager.trashItem`, and is never a permanent delete. |
| History and restore | Per-item states (In Trash, Restored, Trash emptied, Check Trash). Restore never overwrites; if the original place is taken you pick a folder. Interrupted moves are reconciled by identity and never retried. History is kept 90 days by default (adjustable); a cleanup with anything still in Trash is always kept. |
| Low space and reminders | Opt-in notification when free space falls below a level you pick (at most once a day unless it keeps dropping), and weekly or monthly scan reminders. Checked every 15 minutes while Winnow runs; notifications only open the app. Optional launch at login (SMAppService); with the menu bar item on, Winnow starts in the menu bar and keeps running when its window closes. |
| Storage trend | Free space over 30 days, 90 days or a year, from readings taken while the app runs, with the low-space level marked. |
| Export | CSV or JSON of findings and history, written only where you choose. Full paths are left out unless you include them; spreadsheet formulas in names are defused. |
| Localization | One String Catalog (`App/Resources/Localizable.xcstrings`) holds the app's and the engine's user-facing strings; counts use automatic grammar agreement. English only so far. |
| Also | Light and dark appearance, Settings (exclusions, data clearing), optional menu bar capacity view with preset scans, keyboard shortcuts (⌘1–⌘9, ⌘N, ⇧⌘R). |

## Gaps against the architecture document

These are not implemented yet, so they're listed here and not implied:

- **Trained Core ML classifier.** Categories use a transparent, versioned rule and keyword model (`categories-rules-2`) over file type, names, document text and recognized text. A Create ML model needs a licensed, evaluated corpus; it would plug in behind `Categorizer`.
- **Normalized scan index.** Saved results are one compressed snapshot of the last scan, not the per-file tables of section 12, and refresh works per scanned location rather than per folder. Similar files between a refreshed location and an unchanged one appear after a full scan.
- **Release decisions:** the first App Store Connect upload fixes the bundle identifier (`com.xaqee.winnow`) for good. The App Sandbox is off, so Winnow ships outside the Mac App Store, Developer ID signed and notarized; a Mac App Store edition would need the sandbox back on. The privacy policy is in the app (Help › Privacy Policy, About, Settings › Data; `App/Features/About/PrivacyPolicyView.swift`) and the support page is linked from the same places; App Store Connect still needs the policy at a web address. `Scripts/release.sh` signs and notarizes once a Developer ID and notary profile exist. Sparkle updates and licensing are not integrated: they need a feed URL and signing keys, and a sales provider and pricing.
- **Translations.** Strings are collected for translators, but no language besides English ships yet.
- Similarity thresholds are conservative defaults (`uncalibrated-defaults-1`, recorded on every similar-file result) that have not been calibrated against a labeled evaluation set. The evaluation tool and procedure are in [Documentation/SimilarityCalibration.md](Documentation/SimilarityCalibration.md).
- Fixture-tested on macOS 27 only: app removal, project-folder rules, text recognition, the on-device model, notifications, launch at login (including starting quietly in the menu bar), and the ad-hoc-signed app's notification permission. Real apps (including App Store apps owned by root), real Office/iWork files, and macOS 26 behavior still need checking before release.

## License

Apache License 2.0. See [LICENSE](LICENSE).
