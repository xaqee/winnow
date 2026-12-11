import Domain
import Foundation

/// Bundled, reviewed cleanup rules. Updated only through signed app releases; rules are
/// data and never contain executable instructions. See Documentation/RuleCatalog.md.
public enum RuleCatalog {
    public static let version = 2

    public static let rules: [CleanupRule] = appCaches + developer + systemCaches

    /// Every exact folder a selectable rule may remove members from. Per-app parents are
    /// never included: only their app-named subfolders qualify, through `ruleRoots(home:)`.
    public static func allowedRoots(home: String) -> Set<String> {
        var roots = Set<String>()
        for rule in rules where rule.isSelectable {
            let root = rule.resolvedRoot(home: home)
            switch rule.strategy {
            case let .contents(subpaths):
                for subpath in subpaths { roots.insert(subpath.isEmpty ? root : root + "/" + subpath) }
            case .perAppFolders, .namedSubfolders:
                continue
            case .eachSubfolder, .filesOlderThan, .reportOnly:
                roots.insert(root)
            }
        }
        return roots
    }

    /// What the executor accepts as a rule root, so a plan can never name its own roots.
    public static func ruleRoots(home: String) -> RuleRoots {
        let parents = rules.filter { rule in
            guard rule.isSelectable, case .perAppFolders = rule.strategy else { return false }
            return true
        }.map { $0.resolvedRoot(home: home) }
        var named: [String: Set<String>] = [:]
        for rule in rules where rule.isSelectable {
            if case let .namedSubfolders(names) = rule.strategy { named[rule.resolvedRoot(home: home), default: []].formUnion(names) }
        }
        return RuleRoots(fixed: allowedRoots(home: home), perAppParents: Set(parents),
                         reservedNames: parents.reduce(into: Set<String>()) { $0.formUnion(reservedNames(under: $1, rules: rules, home: home)) },
                         namedMembers: named)
    }

    /// Lowercased names of subfolders of `parent` that another rule claims, whatever its safety.
    /// Shared stores such as org.swift.swiftpm look like bundle identifiers but are never an app's own cache.
    public static func reservedNames(under parent: String, rules: [CleanupRule], home: String) -> Set<String> {
        Set(rules.compactMap { rule in
            let root = rule.resolvedRoot(home: home)
            guard root != parent, PathPolicy.isWithin(root, parent) else { return nil }
            return root.dropFirst(parent.count + 1).split(separator: "/").first.map { $0.lowercased() }
        })
    }

    static let electronCacheFolders = ["Cache", "Code Cache", "GPUCache", "Service Worker/CacheStorage"]

    static let appCaches: [CleanupRule] = [
        CleanupRule(
            id: "browser.chrome.cache", version: 1, category: .browserCache, name: String(localized: "Google Chrome cache"),
            ownerBundleIDs: ["com.google.Chrome"], ownerName: "Chrome",
            root: "~/Library/Caches/Google/Chrome", strategy: .contents(subpaths: [""]), safety: .regenerableKnown,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Chrome downloads pages and images again as you browse. History, passwords and bookmarks are stored elsewhere and stay")
        ),
        CleanupRule(
            id: "browser.edge.cache", version: 1, category: .browserCache, name: String(localized: "Microsoft Edge cache"),
            ownerBundleIDs: ["com.microsoft.edgemac"], ownerName: "Edge",
            root: "~/Library/Caches/Microsoft Edge", strategy: .contents(subpaths: [""]), safety: .regenerableKnown,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Edge downloads pages again as you browse. Profiles, history and passwords stay")
        ),
        CleanupRule(
            id: "browser.brave.cache", version: 1, category: .browserCache, name: String(localized: "Brave cache"),
            ownerBundleIDs: ["com.brave.Browser"], ownerName: "Brave",
            root: "~/Library/Caches/BraveSoftware/Brave-Browser", strategy: .contents(subpaths: [""]), safety: .regenerableKnown,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Brave downloads pages again as you browse. Profiles, history and passwords stay")
        ),
        CleanupRule(
            id: "browser.firefox.cache", version: 1, category: .browserCache, name: String(localized: "Firefox cache"),
            ownerBundleIDs: ["org.mozilla.firefox"], ownerName: "Firefox",
            root: "~/Library/Caches/Firefox/Profiles", strategy: .contents(subpaths: [""]), safety: .regenerableKnown,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Firefox downloads pages again as you browse. Your profile, bookmarks and passwords live elsewhere and stay")
        ),
        CleanupRule(
            id: "app.spotify.cache", version: 1, category: .appCache, name: String(localized: "Spotify cache"),
            ownerBundleIDs: ["com.spotify.client"], ownerName: "Spotify",
            root: "~/Library/Caches/com.spotify.client", strategy: .contents(subpaths: [""]), safety: .regenerableKnown,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Spotify streams songs again when you play them. Downloaded playlists are kept elsewhere")
        ),
        CleanupRule(
            id: "app.slack.cache", version: 1, category: .appCache, name: String(localized: "Slack cache"),
            ownerBundleIDs: ["com.tinyspeck.slackmacgap"], ownerName: "Slack",
            root: "~/Library/Application Support/Slack", strategy: .contents(subpaths: electronCacheFolders), safety: .regenerableKnown,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Slack downloads images and files again when you open conversations. Messages stay on Slack's servers")
        ),
        CleanupRule(
            id: "app.vscode.cache", version: 1, category: .appCache, name: String(localized: "Visual Studio Code cache"),
            ownerBundleIDs: ["com.microsoft.VSCode"], ownerName: "VS Code",
            root: "~/Library/Application Support/Code", strategy: .contents(subpaths: electronCacheFolders + ["CachedData", "CachedExtensionVSIXs"]),
            safety: .regenerableKnown, requiresOwnerClosed: true,
            rebuild: String(localized: "VS Code rebuilds these on next launch, which may take a little longer. Settings, extensions and workspaces stay")
        ),
        CleanupRule(
            id: "app.discord.cache", version: 1, category: .appCache, name: String(localized: "Discord cache"),
            ownerBundleIDs: ["com.hnc.Discord"], ownerName: "Discord",
            root: "~/Library/Application Support/discord", strategy: .contents(subpaths: ["Cache", "Code Cache", "GPUCache"]),
            safety: .regenerableKnown, requiresOwnerClosed: true,
            rebuild: String(localized: "Discord downloads images and media again when you scroll back. Messages stay on Discord's servers")
        ),
        CleanupRule(
            id: "user.logs.old", version: 1, category: .logs, name: String(localized: "Logs older than 30 days"),
            ownerBundleIDs: [], ownerName: nil,
            root: "~/Library/Logs", strategy: .filesOlderThan(days: 30), safety: .manualReview, requiresOwnerClosed: false,
            rebuild: String(localized: "Apps write new logs as needed. Old logs mainly help with troubleshooting past problems")
        ),
        CleanupRule(
            id: "tool.homebrew.cache", version: 1, category: .appCache, name: String(localized: "Homebrew downloads"),
            ownerBundleIDs: [], ownerName: nil,
            root: "~/Library/Caches/Homebrew", strategy: .reportOnly, safety: .sharedOrAmbiguous, requiresOwnerClosed: false,
            rebuild: String(localized: "Homebrew can download these again. Its own cleanup command knows which are still needed"),
            lockLabel: String(localized: "Use brew cleanup")
        ),
    ]

    static let developer: [CleanupRule] = [
        CleanupRule(
            id: "xcode.deriveddata", version: 1, category: .developer, name: String(localized: "Xcode build data"),
            ownerBundleIDs: ["com.apple.dt.Xcode"], ownerName: "Xcode",
            root: "~/Library/Developer/Xcode/DerivedData", strategy: .eachSubfolder, safety: .regenerableKnown,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Xcode rebuilds this the next time you build the project. The first build will be slower")
        ),
        CleanupRule(
            id: "xcode.devicesupport.ios", version: 1, category: .developer, name: "iOS device support",
            ownerBundleIDs: ["com.apple.dt.Xcode"], ownerName: "Xcode",
            root: "~/Library/Developer/Xcode/iOS DeviceSupport", strategy: .eachSubfolder, safety: .manualReview,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Xcode copies debug symbols again the next time you connect a device running that version")
        ),
        CleanupRule(
            id: "xcode.devicesupport.watchos", version: 1, category: .developer, name: "watchOS device support",
            ownerBundleIDs: ["com.apple.dt.Xcode"], ownerName: "Xcode",
            root: "~/Library/Developer/Xcode/watchOS DeviceSupport", strategy: .eachSubfolder, safety: .manualReview,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Xcode copies debug symbols again the next time you connect a watch running that version")
        ),
        CleanupRule(
            id: "simulator.caches", version: 1, category: .developer, name: String(localized: "Simulator caches"),
            ownerBundleIDs: ["com.apple.dt.Xcode", "com.apple.iphonesimulator"], ownerName: "Xcode and Simulator",
            root: "~/Library/Developer/CoreSimulator/Caches", strategy: .contents(subpaths: [""]), safety: .regenerableKnown,
            requiresOwnerClosed: true,
            rebuild: String(localized: "Simulator rebuilds these caches when it next starts. Simulated devices and their data stay")
        ),
        CleanupRule(
            id: "xcode.archives", version: 1, category: .developer, name: String(localized: "Xcode archives"),
            ownerBundleIDs: ["com.apple.dt.Xcode"], ownerName: "Xcode",
            root: "~/Library/Developer/Xcode/Archives", strategy: .reportOnly, safety: .protected, requiresOwnerClosed: false,
            rebuild: String(localized: "Release builds you may need for crash reports and resubmission. They cannot be rebuilt exactly"),
            lockLabel: String(localized: "Protected, manage in Organizer")
        ),
        CleanupRule(
            id: "simulator.devices", version: 1, category: .developer, name: String(localized: "Simulator devices"),
            ownerBundleIDs: ["com.apple.dt.Xcode"], ownerName: "Xcode",
            root: "~/Library/Developer/CoreSimulator/Devices", strategy: .reportOnly, safety: .protected, requiresOwnerClosed: false,
            rebuild: String(localized: "Simulated devices hold app data you may be testing with"),
            lockLabel: String(localized: "Manage in Xcode")
        ),
        CleanupRule(
            id: "tool.swiftpm.cache", version: 1, category: .developer, name: String(localized: "Swift package cache"),
            ownerBundleIDs: [], ownerName: nil,
            root: "~/Library/Caches/org.swift.swiftpm", strategy: .reportOnly, safety: .sharedOrAmbiguous, requiresOwnerClosed: false,
            rebuild: String(localized: "Shared by every Swift project on this Mac. Packages download again when needed"),
            lockLabel: String(localized: "Shared package store")
        ),
        CleanupRule(
            id: "tool.npm.cache", version: 1, category: .developer, name: "npm cache",
            ownerBundleIDs: [], ownerName: nil,
            root: "~/.npm/_cacache", strategy: .reportOnly, safety: .sharedOrAmbiguous, requiresOwnerClosed: false,
            rebuild: String(localized: "Shared by every Node project. npm verifies and prunes it with its own cache commands"),
            lockLabel: String(localized: "Shared, use npm")
        ),
        CleanupRule(
            id: "tool.yarn.cache", version: 1, category: .developer, name: String(localized: "Yarn cache"),
            ownerBundleIDs: [], ownerName: nil,
            root: "~/Library/Caches/Yarn", strategy: .reportOnly, safety: .sharedOrAmbiguous, requiresOwnerClosed: false,
            rebuild: String(localized: "Shared by every Yarn project. Yarn's own cache command can clean it"),
            lockLabel: String(localized: "Shared, use yarn")
        ),
        CleanupRule(
            id: "tool.cocoapods.cache", version: 1, category: .developer, name: String(localized: "CocoaPods cache"),
            ownerBundleIDs: [], ownerName: nil,
            root: "~/Library/Caches/CocoaPods", strategy: .reportOnly, safety: .sharedOrAmbiguous, requiresOwnerClosed: false,
            rebuild: String(localized: "Shared by every CocoaPods project. Use pod cache clean"),
            lockLabel: String(localized: "Shared, use pod")
        ),
        CleanupRule(
            id: "tool.gradle.cache", version: 1, category: .developer, name: String(localized: "Gradle cache"),
            ownerBundleIDs: [], ownerName: nil,
            root: "~/.gradle/caches", strategy: .reportOnly, safety: .sharedOrAmbiguous, requiresOwnerClosed: false,
            rebuild: String(localized: "Shared by every Gradle project. Dependencies download again when needed"),
            lockLabel: String(localized: "Shared package store")
        ),
        CleanupRule(
            id: "tool.pip.cache", version: 1, category: .developer, name: "pip cache",
            ownerBundleIDs: [], ownerName: nil,
            root: "~/Library/Caches/pip", strategy: .reportOnly, safety: .sharedOrAmbiguous, requiresOwnerClosed: false,
            rebuild: String(localized: "Shared by every Python environment. Use pip cache purge"),
            lockLabel: String(localized: "Shared, use pip")
        ),
    ]

    static let perAppRuleID = "user.caches.perapp"

    static let systemCaches: [CleanupRule] = [
        // Reviewed on macOS 27.0.1 with Music 1.7. Each folder is a URL cache (Cache.db, its WAL,
        // fsCachedData) of artwork images and motion-artwork playlists; only Music had files open
        // under com.apple.Music, and never these two. Music's network cache beside them is in use and stays.
        CleanupRule(
            id: "apple.music.artwork", version: 1, category: .systemCache, name: String(localized: "Music artwork cache"),
            ownerBundleIDs: ["com.apple.Music"], ownerName: "Music",
            root: "~/Library/Caches/com.apple.Music", strategy: .namedSubfolders(["MusicUIArtworkCache", "MusicUIVideoArtworkCache"]),
            safety: .manualReview, requiresOwnerClosed: true,
            rebuild: String(localized: "Music downloads album and video artwork again as you browse, which uses some internet. Your library, playlists and downloaded songs are stored elsewhere and stay")
        ),
        CleanupRule(
            id: perAppRuleID, version: 1, category: .systemCache, name: String(localized: "App caches named by bundle identifier"),
            ownerBundleIDs: [], ownerName: nil,
            root: "~/Library/Caches", strategy: .perAppFolders, safety: .manualReview, requiresOwnerClosed: true,
            rebuild: String(localized: "Apps rebuild what they keep here, and macOS may clear these folders itself when space runs low")
        ),
        CleanupRule(
            id: "system.caches", version: 1, category: .systemCache, name: String(localized: "System-wide caches"),
            ownerBundleIDs: [], ownerName: nil,
            root: "/Library/Caches", strategy: .reportOnly, safety: .protected, requiresOwnerClosed: false,
            rebuild: String(localized: "Shared by every account and owned by macOS services. Changing them needs administrator rights, which Mac Cleaner never asks for"),
            lockLabel: String(localized: "Managed by macOS")
        ),
    ]

    // MARK: Rules derived from a per-app parent, one per finding

    /// A selectable rule for one app's cache folder. The owner is the app with exactly that
    /// bundle identifier, and it must be closed.
    public static func perAppRule(from parent: CleanupRule, bundleID: String, appName: String) -> CleanupRule {
        CleanupRule(
            id: parent.id, version: parent.version, category: parent.category, name: String(localized: "\(appName) cache"),
            ownerBundleIDs: [bundleID], ownerName: appName,
            root: parent.root + "/" + bundleID, strategy: .contents(subpaths: [""]), safety: .manualReview, requiresOwnerClosed: true,
            rebuild: String(localized: "\(appName) rebuilds what it keeps here, and macOS may clear this folder itself when space runs low. Some apps keep offline files here, so check before removing")
        )
    }

    /// Caches named for Apple (com.apple.*): used by macOS services that never quit.
    public static func appleCachesRule(from parent: CleanupRule) -> CleanupRule {
        CleanupRule(
            id: "user.caches.apple", version: parent.version, category: parent.category, name: "macOS and Apple app caches",
            ownerBundleIDs: [], ownerName: nil, root: parent.root, strategy: .reportOnly, safety: .protected, requiresOwnerClosed: false,
            rebuild: "macOS services keep these up to date and trim them on their own. Many are in use whenever you are logged in",
            lockLabel: String(localized: "Managed by macOS")
        )
    }

    /// Caches no installed app claims by exact bundle identifier.
    public static func unidentifiedCachesRule(from parent: CleanupRule) -> CleanupRule {
        CleanupRule(
            id: "user.caches.unidentified", version: parent.version, category: parent.category, name: String(localized: "Caches with no identified app"),
            ownerBundleIDs: [], ownerName: nil, root: parent.root, strategy: .reportOnly, safety: .sharedOrAmbiguous,
            requiresOwnerClosed: false,
            rebuild: String(localized: "No installed app has exactly this folder's name, so Mac Cleaner cannot tell what uses it or whether it is running"),
            lockLabel: String(localized: "Owner unknown")
        )
    }
}
