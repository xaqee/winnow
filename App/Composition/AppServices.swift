import CleanupExecution
import CleanupRules
import Domain
import FileAccess
import Foundation
import NativeIntegration
import Persistence

/// Composition root: the only place concrete adapters are chosen and injected.
@MainActor
final class AppServices {
    let home: String
    let storage: StorageLocations?
    let journal: ActionJournal
    /// Set when the durable journal could not be opened. Cleanup stays disabled until it can.
    let journalProblem: String?
    let overrides: CategoryOverrideStore?
    /// Saved scan results. Optional: without it every launch starts with a new scan.
    let scanIndex: ScanIndexStore?
    /// Bundle-identifier evidence for per-app caches.
    let installedApps: InstalledAppLookup
    /// Where app removal may act: the application folders and exact bundle-ID paths in ~/Library.
    let appScope: AppRemovalScope
    private(set) var executor: CleanupExecutor
    private(set) var exclusions: [String]

    init(exclusions: [String]) {
        var home = FileStat.canonicalPath(NSHomeDirectory()) ?? NSHomeDirectory()
        #if DEBUG
        // Debug-only: treat a generated demo folder as home (see Scripts/make-demo-home.swift).
        if let demo = UserDefaults.standard.string(forKey: "ClearSpaceDemoHome"), let path = FileStat.canonicalPath(demo) {
            home = path
        }
        #endif
        self.home = home
        self.exclusions = exclusions
        var storage = try? StorageLocations.applicationSupport()
        #if DEBUG
        if UserDefaults.standard.string(forKey: "ClearSpaceDemoHome") != nil {
            let demoData = URL(fileURLWithPath: home + "/.ClearSpaceData", isDirectory: true)
            try? FileManager.default.createDirectory(at: demoData, withIntermediateDirectories: true)
            storage = StorageLocations(directory: demoData)
        }
        #endif
        self.storage = storage

        var problem: String?
        let journal: ActionJournal
        if let storage, let store = try? JournalStore(url: storage.journalURL) {
            journal = store
        } else {
            problem = String(localized: "Cleanup history could not be opened, so moving files is turned off. Restart the app to try again.")
            journal = MemoryJournal()
        }
        self.journal = journal
        journalProblem = problem
        overrides = storage.flatMap { try? CategoryOverrideStore(url: $0.indexURL) }
        scanIndex = storage.flatMap { try? ScanIndexStore(url: $0.scanIndexURL) }
        var installedApps: InstalledAppLookup = WorkspaceInstalledApps()
        #if DEBUG
        if UserDefaults.standard.string(forKey: "ClearSpaceDemoHome") != nil {
            installedApps = DemoInstalledApps(folder: home + "/Applications")
        }
        #endif
        self.installedApps = installedApps
        var appScope = AppRemovalScope(home: home, selfBundleID: Bundle.main.bundleIdentifier)
        #if DEBUG
        if UserDefaults.standard.string(forKey: "ClearSpaceDemoHome") != nil {
            // The demo never reaches the real /Applications.
            appScope = AppRemovalScope(home: home, applicationFolders: [home + "/Applications"], selfBundleID: Bundle.main.bundleIdentifier)
        }
        #endif
        self.appScope = appScope
        executor = Self.makeExecutor(home: home, journal: journal, exclusions: exclusions, storage: storage, appScope: appScope)
    }

    var appDataPaths: [String] { Self.appDataPaths(home: home, storage: storage) }

    /// This app's own data, including its cache folder, which is never scanned or cleaned.
    /// Paths are never localized: a translation must not change what is protected.
    private static func appDataPaths(home: String, storage: StorageLocations?) -> [String] {
        [storage?.directory.path, home + "/Library/Application Support/ClearSpace", Bundle.main.bundleIdentifier.map { home + "/Library/Caches/" + $0 }]
            .compactMap { $0 }
    }

    func policy() -> PathPolicy {
        PathPolicy.standard(home: home, appDataPaths: appDataPaths, exclusions: exclusions)
    }

    /// Removes restore assistance only. Files already in Trash stay there.
    func clearHistory() {
        try? (journal as? JournalStore)?.clearAll()
    }

    func updateExclusions(_ exclusions: [String]) {
        self.exclusions = exclusions
        executor = Self.makeExecutor(home: home, journal: journal, exclusions: exclusions, storage: storage, appScope: appScope)
    }

    private static func makeExecutor(home: String, journal: ActionJournal, exclusions: [String], storage: StorageLocations?,
                                     appScope: AppRemovalScope) -> CleanupExecutor {
        let appData = appDataPaths(home: home, storage: storage)
        var fileSystem: MutationFileSystem = TrashFileSystem()
        #if DEBUG
        if UserDefaults.standard.string(forKey: "ClearSpaceDemoHome") != nil {
            fileSystem = DemoTrashFileSystem(folder: home + "/.Trash")
        }
        #endif
        return CleanupExecutor(
            fileSystem: fileSystem,
            journal: journal,
            policy: PathPolicy.standard(home: home, appDataPaths: appData, exclusions: exclusions),
            owners: WorkspaceOwnerCheck(),
            ruleRoots: RuleCatalog.ruleRoots(home: home),
            appScope: appScope
        )
    }
}

/// Small user preferences. File findings are never stored here.
struct Preferences {
    let defaults = UserDefaults.standard

    var onboarded: Bool {
        get { defaults.bool(forKey: "onboarded") }
        nonmutating set { defaults.set(newValue, forKey: "onboarded") }
    }

    var appearance: Appearance {
        get { Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "appearance") }
    }

    var deselectedFolders: [String] {
        get { defaults.stringArray(forKey: "deselectedFolders") ?? [] }
        nonmutating set { defaults.set(newValue, forKey: "deselectedFolders") }
    }

    var customFolders: [String] {
        get { defaults.stringArray(forKey: "customFolders") ?? [] }
        nonmutating set { defaults.set(newValue, forKey: "customFolders") }
    }

    var includeAppCaches: Bool {
        get { defaults.object(forKey: "includeAppCaches") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "includeAppCaches") }
    }

    var contentAnalysis: Bool {
        get { defaults.object(forKey: "contentAnalysis") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "contentAnalysis") }
    }

    var exclusions: [String] {
        get { defaults.stringArray(forKey: "exclusions") ?? [] }
        nonmutating set { defaults.set(newValue, forKey: "exclusions") }
    }

    var showInMenuBar: Bool {
        get { defaults.object(forKey: "showInMenuBar") as? Bool ?? false }
        nonmutating set { defaults.set(newValue, forKey: "showInMenuBar") }
    }

    var playIntro: Bool {
        get { defaults.object(forKey: "playIntro") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "playIntro") }
    }

    var lastScan: Date? {
        get { defaults.object(forKey: "lastScan") as? Date }
        nonmutating set { defaults.set(newValue, forKey: "lastScan") }
    }
}
