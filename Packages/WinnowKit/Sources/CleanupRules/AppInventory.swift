import Domain
import FileAccess
import Foundation

/// One file or folder an app keeps, found at an exact bundle-identifier path.
public struct AppRelatedItem: Sendable, Hashable, Identifiable {
    public let path: String
    public let group: AppRelatedGroup
    public let explanation: String
    public let snapshot: FileSnapshot
    public let logicalSize: Int64
    public let allocatedSize: Int64

    public var id: String { path }
    public var name: String { PathPolicy.lastComponent(path) }
}

/// An app found in an application folder, with what it keeps elsewhere.
public struct InstalledApp: Sendable, Hashable, Identifiable {
    public let bundleID: String
    public let name: String
    public let version: String?
    public let path: String
    public let snapshot: FileSnapshot
    public let bundleSize: Int64
    public let lastUsed: Date?
    public let isAppStore: Bool
    /// Why it cannot be moved to Trash from here. Empty when it can.
    public let blockers: [String]
    public let related: [AppRelatedItem]

    public var id: String { path }
    public var isRemovable: Bool { blockers.isEmpty }
    public var totalSize: Int64 { bundleSize + related.reduce(0) { $0 + $1.allocatedSize } }
}

/// Data left in ~/Library under a bundle identifier no installed app has. Report only: a missing
/// app is not proof the data is unused (it may belong to a helper, or an app on another drive).
public struct LeftoverItem: Sendable, Hashable, Identifiable {
    public let path: String
    public let bundleID: String
    public let kind: String
    public let allocatedSize: Int64
    public let modified: Date?

    public var id: String { path }
}

/// Read-only discovery of removable apps. Reads Info.plist files and sizes; never launches an app.
public struct AppInventory: Sendable {
    public let scope: AppRemovalScope
    public let installed: InstalledAppLookup
    /// Spotlight's last-used date, when available.
    public let lastUsed: @Sendable (String) -> Date?

    public init(scope: AppRemovalScope, installed: InstalledAppLookup, lastUsed: @escaping @Sendable (String) -> Date? = { _ in nil }) {
        self.scope = scope
        self.installed = installed
        self.lastUsed = lastUsed
    }

    /// Third-party apps directly in an application folder or one subfolder below.
    public func discoverApps(cancel: CancellationFlag = CancellationFlag()) -> [InstalledApp] {
        var bundles: [String] = []
        for folder in scope.applicationFolders {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") {
                let path = folder + "/" + name
                if name.hasSuffix(".app") {
                    bundles.append(path)
                } else if case let .success(snapshot) = FileStat.snapshot(atPath: path), snapshot.kind == .directory {
                    for inner in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] where inner.hasSuffix(".app") {
                        bundles.append(path + "/" + inner)
                    }
                }
            }
        }
        var apps: [InstalledApp] = []
        for path in bundles {
            if cancel.isCancelled { break }
            guard scope.isAppBundleLocation(path), case let .success(snapshot) = FileStat.snapshot(atPath: path), snapshot.kind == .directory,
                  let info = AppBundleInspector.inspect(path), scope.mayRemoveApp(bundleID: info.bundleID) else { continue }
            let size = FolderInspection.size(of: path, cancel: cancel)
            apps.append(InstalledApp(bundleID: info.bundleID, name: info.name, version: info.version, path: path, snapshot: snapshot,
                                     bundleSize: size.allocated, lastUsed: lastUsed(path), isAppStore: info.isAppStore,
                                     blockers: info.blockers, related: relatedItems(bundleID: info.bundleID, cancel: cancel)))
        }
        return apps.sorted { $0.totalSize > $1.totalSize }
    }

    /// The app's own files that exist now, at exact bundle-identifier paths.
    public func relatedItems(bundleID: String, cancel: CancellationFlag = CancellationFlag()) -> [AppRelatedItem] {
        var locations = scope.relatedLocations(bundleID: bundleID)
        let byHost = scope.home + "/Library/Preferences/ByHost"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: byHost)) ?? [] {
            let path = byHost + "/" + name
            if scope.isByHostPreference(path, bundleID: bundleID) {
                locations.append(AppRelatedLocation(path: path, group: .appOwned, explanation: String(localized: "The app’s settings for this Mac")))
            }
        }
        return locations.compactMap { location in
            guard case let .success(snapshot) = FileStat.snapshot(atPath: location.path), snapshot.kind != .symlink else { return nil }
            let size = FolderInspection.size(of: location.path, cancel: cancel)
            return AppRelatedItem(path: location.path, group: location.group, explanation: location.explanation, snapshot: snapshot,
                                  logicalSize: size.logical, allocatedSize: size.allocated)
        }
    }

    /// Folders and settings in ~/Library named by a bundle identifier that no installed app has.
    /// Names claimed by a cleanup rule, Apple identifiers, and helpers of installed apps are skipped.
    public func leftovers(knownApps: [InstalledApp], reservedNames: Set<String>, cancel: CancellationFlag = CancellationFlag()) -> [LeftoverItem] {
        let lib = scope.home + "/Library"
        let installedIDs = Set(knownApps.map { $0.bundleID.lowercased() })
        let folders: [(String, String)] = [
            ("Caches", String(localized: "Cache")), ("Application Support", String(localized: "Support files")), ("Logs", String(localized: "Logs")),
            ("Saved Application State", String(localized: "Saved window state")), ("HTTPStorages", String(localized: "Web data")), ("WebKit", String(localized: "Web content")),
            ("Preferences", String(localized: "Settings")),
        ]
        var result: [LeftoverItem] = []
        for (folder, kind) in folders {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: lib + "/" + folder)) ?? [] {
                if cancel.isCancelled { return result }
                let bundleID = Self.bundleID(fromLibraryName: name)
                guard BundleIdentifier.isThirdParty(bundleID), !reservedNames.contains(bundleID.lowercased()),
                      !installedIDs.contains(where: { bundleID.lowercased() == $0 || bundleID.lowercased().hasPrefix($0 + ".") }),
                      installed.appName(forBundleID: bundleID) == nil else { continue }
                let path = lib + "/" + folder + "/" + name
                guard case let .success(snapshot) = FileStat.snapshot(atPath: path), snapshot.kind != .symlink else { continue }
                let size = FolderInspection.size(of: path, cancel: cancel)
                guard size.allocated > 0 else { continue }
                result.append(LeftoverItem(path: path, bundleID: bundleID, kind: kind, allocatedSize: size.allocated, modified: snapshot.modified))
            }
        }
        return result.sorted { $0.allocatedSize > $1.allocatedSize }
    }

    /// "com.example.App.plist" and "com.example.App.savedState" name the app "com.example.App".
    static func bundleID(fromLibraryName name: String) -> String {
        for suffix in [".plist", ".savedState", ".binarycookies"] where name.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return name
    }
}
