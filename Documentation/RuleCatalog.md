# Cleanup rule catalog (version 2)

Rules are data in `Packages/ClearSpaceKit/Sources/CleanupRules/RuleCatalog.swift`. They are reviewed,
shipped with signed releases, and never contain executable instructions. The executor only accepts rule
targets inside a root accepted by `RuleCatalog.ruleRoots(home:)`, and only the members frozen at review time.

| Rule | Root | Strategy | Safety | Owner must be closed |
| --- | --- | --- | --- | --- |
| Google Chrome cache | `~/Library/Caches/Google/Chrome` | contents | regenerable | Chrome |
| Microsoft Edge cache | `~/Library/Caches/Microsoft Edge` | contents | regenerable | Edge |
| Brave cache | `~/Library/Caches/BraveSoftware/Brave-Browser` | contents | regenerable | Brave |
| Firefox cache | `~/Library/Caches/Firefox/Profiles` | contents | regenerable | Firefox |
| Spotify cache | `~/Library/Caches/com.spotify.client` | contents | regenerable | Spotify |
| Slack cache | `~/Library/Application Support/Slack/{Cache,Code Cache,GPUCache,Service Worker/CacheStorage}` | contents | regenerable | Slack |
| VS Code cache | `~/Library/Application Support/Code/{Cache,…,CachedData,CachedExtensionVSIXs}` | contents | regenerable | VS Code |
| Discord cache | `~/Library/Application Support/discord/{Cache,Code Cache,GPUCache}` | contents | regenerable | Discord |
| Logs older than 30 days | `~/Library/Logs` | files older than 30 days | manual review | — |
| Xcode build data | `~/Library/Developer/Xcode/DerivedData` | each project folder | regenerable | Xcode |
| iOS / watchOS device support | `~/Library/Developer/Xcode/* DeviceSupport` | each version | manual review | Xcode |
| Simulator caches | `~/Library/Developer/CoreSimulator/Caches` | contents | regenerable | Xcode, Simulator |
| Xcode archives | `~/Library/Developer/Xcode/Archives` | report only | protected | — |
| Simulator devices | `~/Library/Developer/CoreSimulator/Devices` | report only | protected | — |
| Homebrew, SwiftPM, npm, Yarn, CocoaPods, Gradle, pip | known cache roots | report only | shared | — |
| Music artwork cache | `~/Library/Caches/com.apple.Music/{MusicUIArtworkCache,MusicUIVideoArtworkCache}` | named subfolders | manual review | Music |
| App caches named by bundle identifier | `~/Library/Caches/<bundle ID>` | per-app folders | manual review | that app |
| macOS and Apple app caches | `~/Library/Caches/com.apple.*` | report only (from per-app) | protected | — |
| Caches with no identified app | other `~/Library/Caches` folders | report only (from per-app) | shared | — |
| System-wide caches | `/Library/Caches` | report only | protected | — |

Strategies:

- **contents** — each immediate child of the listed folders is one frozen member. The folder itself stays.
- **each subfolder** — one finding per subfolder, moved whole (e.g. one DerivedData project).
- **files older than N days** — individual regular files; recent files are never included.
- **report only** — measured and explained, never selectable.
- **named subfolders** — only the listed immediate subfolders, each moved whole as one member, so a cache
  database always moves together with its write-ahead log. The executor accepts exactly those children of the
  rule root and nothing else in it, including files inside them.
- **per-app folders** — one finding per immediate subfolder whose name is exactly the bundle identifier of an
  installed app (LaunchServices lookup, confirmed against the app's own Info.plist; the app is never launched).
  Its children are the members and the folder itself stays. The owner is that app and it must be closed.
  `com.apple.*` folders, folders with no installed app of exactly that name, and folders another rule claims
  (such as `org.swift.swiftpm` or `Google`) are never selectable.

Per-app folders are the one place where a rule root is not written out in the catalog. The executor re-derives
it independently through `RuleRoots`: the root must be an immediate child of `~/Library/Caches`, a well-formed
non-Apple bundle identifier, not a folder another rule claims (compared case-insensitively), and the plan item
must name that same bundle identifier as an owner that has to be closed. A matching name is association
evidence (as for app removal), not proof that the contents are disposable, so these stay manual review and are
never preselected. Apps that keep offline content in their cache folder lose it; the explanation says so.

Locked findings (report only) list each item they contain with its size, largest first, so the user can open
it in Finder and decide for themselves. Items macOS would not fully read are marked, and their size is a minimum.
A listing is information only and never becomes a cleanup target.

### Music artwork cache — review notes

Reviewed on macOS 27.0.1 with Music 1.7. Each folder is a URL cache (`Cache.db`, `Cache.db-shm`, `Cache.db-wal`,
`fsCachedData`): `MusicUIArtworkCache` holds album artwork (JPEG and HEIF), `MusicUIVideoArtworkCache` holds
motion-artwork playlists. With Music running, `lsof` showed only Music itself holding files open under
`com.apple.Music`, and only its network cache (`Cache.db`, `fsCachedData` at the top level), never the artwork
folders; `AMPLibraryAgent` and `itunescloudd` held nothing there. The network cache is excluded. Owner: Music,
which must be closed. Not observed over time or on other OS or Music versions; re-verify before widening the range.
Other Apple app caches seen on the same Mac (Xcode, iTunes commerce, Help) were too small or owned by services.

Nothing under `/Library/Caches`, `/System`, or another account is ever modified: that needs administrator
rights, which the app never requests.

Paths are version-tested on macOS 27 only so far. Before each release, verify each rule on every supported
macOS and app version, and disable any rule that cannot be verified.

## Project build folders (catalog version 1)

Rules are data in `Packages/ClearSpaceKit/Sources/Domain/ProjectArtifacts.swift`. A folder matches only when its
name is exact **and** a marker file sits beside it in the project folder. Every match is manual review and never
preselected. The executor checks the rule, the folder name and the marker again immediately before the move
(`PlanReason.projectArtifact`), and the general path policy still applies.

| Rule | Folder | Marker beside it | Rebuild |
| --- | --- | --- | --- |
| `npm-node-modules` | `node_modules` | `package.json` | npm / Yarn / pnpm install |
| `swiftpm-build` | `.build` | `Package.swift` | next `swift build` |
| `cocoapods-pods` | `Pods` | `Podfile` | `pod install` |
| `cargo-target` | `target` | `Cargo.toml` | next `cargo build` |
| `gradle-project-cache` | `.gradle` | `build.gradle(.kts)` or `settings.gradle(.kts)` | next Gradle build |
| `gradle-build` | `build` | `build.gradle(.kts)` | next Gradle build |
| `xcode-local-deriveddata` | `DerivedData` | a sibling `*.xcodeproj` or `*.xcworkspace` | next Xcode build |
| `next-build` / `nuxt-build` | `.next` / `.nuxt` | `package.json` | next build or dev server |
| `python-venv` | `.venv` | `pyproject.toml`, `requirements.txt`, `setup.py` or `Pipfile` | `python -m venv` and reinstall |

Reviewed range: fixture-tested on macOS 27 only. Verify each rule against the current tool versions before release.
Source folders, `.git`, `.svn`, `.hg` and anything without a marker are never matched.

## App removal (scope version 1)

Not a rule list but an exact derivation from the bundle identifier (`Domain/AppRemoval.swift`, `AppRemovalScope`).
The app must be a third-party `.app` directly in `/Applications` or `~/Applications`, or one subfolder below; its
Info.plist must still name the same bundle identifier at execution; it must be closed; and it must have no
privileged helper (`Contents/Library/LaunchServices`), system extension, kernel extension or launch daemon, and be
removable without an administrator password. Apple apps and ClearSpace itself are never offered.

| Group | Paths (`<id>` = exact bundle identifier) | Selection |
| --- | --- | --- |
| App | the `.app` bundle | the item itself, moved first |
| Caches, logs and settings | `~/Library/Caches/<id>`, `HTTPStorages/<id>` and `<id>.binarycookies`, `WebKit/<id>`, `Logs/<id>`, `Saved Application State/<id>.savedState`, `Preferences/<id>.plist`, `Preferences/ByHost/<id>.<hex-uuid>.plist` | ticked by default |
| App data | `~/Library/Application Support/<id>` | explicit tick only |
| Never | `~/Library/Containers`, `Group Containers`, anything matched by name only | — |

These files move only after the app itself moved in the same run. This is the one route that may reach the
application folders and `~/Library/Preferences`, and only through these exact paths
(`PathPolicy.mayModifyForAppRemoval`). Leftovers (bundle-identifier folders with no installed app) are report only.

## Folder copies

Not a rule: two folders are offered as copies only when both hold the same relative paths, nothing but regular
files, and every file compared byte for byte. The plan item lists each file of the folder that goes, then the
folder. Before each file moves, it is compared byte for byte with the file at the same place in the kept folder;
the folder moves last and only if nothing but empty folders and `.DS_Store` remain in it.
