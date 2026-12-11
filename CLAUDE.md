# ClearSpace — contributor and agent instructions

Native macOS storage analyzer and conservative cleanup manager. It ships as **Mac Cleaner** (store name
"Mac Cleaner: Storage & Cleanup"); ClearSpace is the internal code name, so user-facing text says Mac Cleaner. The architecture is in
`docs/macOS_Storage_Cleaner_Market_Analysis_and_Architecture.md`; the UI reference is `docs/Guided.dc.html`.

## Layout

- `Packages/ClearSpaceKit` — engine modules (Swift 6 language mode, macOS 26+):
  `Domain`, `FileAccess`, `ScanEngine`, `DuplicateEngine`, `ContentExtraction`, `Categorization`,
  `SemanticSimilarity`, `CleanupRules`, `CleanupPlanning`, `CleanupExecution`, `Persistence` (GRDB), `NativeIntegration`,
  `LocalModel` (optional on-device model). Developer tool: `clearspace-similarity-eval`.
- `App/` — SwiftUI app. `AppModel` is the presentation model; `AppServices` is the composition root.
- `project.yml` — XcodeGen spec. Regenerate `ClearSpace.xcodeproj` with `Scripts/generate-project.sh` after adding files.

## Commands

- Tests: `Scripts/test.sh`
- App build: `Scripts/build.sh` (Release) or `Scripts/build.sh Debug`
- Try it safely: `Scripts/demo.sh` (generated demo home, demo Trash). `Scripts/demo.sh snapshots` writes screenshots.

## Rules

Implement the specified native macOS app in small, buildable changes.
Read Documentation/Toolchain.md and module boundaries before changing code.
Keep scanning read-only. All mutations go through CleanupExecution.
Never run destructive tests against real user locations.
Never add root helpers, shell-based deletion, private APIs, or auto-empty Trash.
Never weaken validation to make a fixture or UI action pass.
Every cleanup rule needs an explanation, fixtures, and a reviewed version range.
Keep AI inference local; no remote provider or silent network fallback.
Keep AI modules read-only; no model tool may mutate files or widen access.
Track AI evidence, extraction coverage, file fingerprint, and model revision.
Never treat a similarity score, category, or LLM explanation as deletion proof.
Add meaningful regression tests for scope, identity, journal, and keeper changes.
Pin dependencies and commit Package.resolved.
Report untested OS behavior rather than inventing permission guarantees.
