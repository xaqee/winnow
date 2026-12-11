import Darwin
import Domain
import Foundation

/// Read-only facts about an app bundle, from its Info.plist and layout. Never launches the app.
public struct AppBundleInfo: Sendable, Hashable {
    public let bundleID: String
    public let name: String
    public let version: String?
    public let isAppStore: Bool
    /// Reasons the app must not be removed by moving it to Trash. Empty when it may be.
    public let blockers: [String]
}

public enum AppBundleInspector {
    public static func inspect(_ path: String) -> AppBundleInfo? {
        guard case let .success(snapshot) = FileStat.snapshot(atPath: path), snapshot.kind == .directory,
              let data = FileManager.default.contents(atPath: path + "/Contents/Info.plist"), data.count < 4_000_000,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleID = plist["CFBundleIdentifier"] as? String, BundleIdentifier.isWellFormed(bundleID) else { return nil }
        let name = (plist["CFBundleDisplayName"] as? String) ?? (plist["CFBundleName"] as? String)
            ?? ((PathPolicy.lastComponent(path) as NSString).deletingPathExtension)
        let version = plist["CFBundleShortVersionString"] as? String

        var blockers: [String] = []
        let library = path + "/Contents/Library"
        if hasChildren(library + "/LaunchServices") {
            blockers.append(String(localized: "Installs a privileged helper. Use the developer’s uninstaller so it is removed too."))
        }
        if hasChildren(library + "/SystemExtensions") || hasChildren(library + "/Extensions") {
            blockers.append(String(localized: "Includes a system extension. Use the developer’s uninstaller so macOS removes it properly."))
        }
        if hasChildren(library + "/LaunchDaemons") {
            blockers.append(String(localized: "Runs a background service for every user. Use the developer’s uninstaller."))
        }
        let parent = (path as NSString).deletingLastPathComponent
        if access(parent, W_OK) != 0 || !FileManager.default.isDeletableFile(atPath: path) {
            blockers.append(String(localized: "Installed for all users, so macOS asks for an administrator password. Remove it in Finder."))
        }
        return AppBundleInfo(bundleID: bundleID, name: name, version: version,
                             isAppStore: FileStat.exists(path + "/Contents/_MASReceipt/receipt"), blockers: blockers)
    }

    static func hasChildren(_ path: String) -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return names.contains { $0 != ".DS_Store" }
    }
}

public enum FolderInspection {
    /// Logical and allocated bytes under `path`, without following links or crossing drives.
    public static func size(of path: String, cancel: CancellationFlag = CancellationFlag()) -> (logical: Int64, allocated: Int64, files: Int) {
        var logical: Int64 = 0
        var allocated: Int64 = 0
        var files = 0
        var device: Int64?
        _ = TreeWalker.walk(root: path, cancel: cancel) { entry in
            if entry.level == 0 { device = entry.snapshot?.identity.device }
            if let snapshot = entry.snapshot, let device, snapshot.identity.device != device { return .skipChildren }
            if entry.event == .file, let snapshot = entry.snapshot {
                logical += snapshot.logicalSize
                allocated += snapshot.allocatedSize
                files += 1
            }
            return .proceed
        }
        if files == 0, case let .success(snapshot) = FileStat.snapshot(atPath: path), snapshot.kind == .file {
            return (snapshot.logicalSize, snapshot.allocatedSize, 1)
        }
        return (logical, allocated, files)
    }

    /// True when a folder holds nothing but empty folders and Finder's .DS_Store files. Links and
    /// anything unreadable count as content.
    public static func holdsNoFiles(_ path: String) -> Bool {
        var clean = true
        let outcome = TreeWalker.walk(root: path, cancel: CancellationFlag()) { entry in
            switch entry.event {
            case .enterDirectory, .leaveDirectory:
                return .proceed
            case .file where entry.name == ".DS_Store":
                return .proceed
            default:
                clean = false
                return .skipChildren
            }
        }
        return clean && outcome == .completed
    }

    /// The reviewed project rule a folder matches: exact name plus a marker file beside it.
    public static func projectArtifactRule(forFolder path: String) -> ProjectArtifactRule? {
        let name = PathPolicy.lastComponent(path)
        let parent = (path as NSString).deletingLastPathComponent
        let candidates = ProjectArtifactCatalog.rules(named: name)
        guard !candidates.isEmpty, case let .success(snapshot) = FileStat.snapshot(atPath: path), snapshot.kind == .directory else { return nil }
        let siblings = (try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? []
        return candidates.first { rule in
            rule.markers.contains { marker in
                if case let .success(found) = FileStat.snapshot(atPath: parent + "/" + marker) { return found.kind == .file }
                return false
            } || rule.markerExtensions.contains { ext in siblings.contains { ($0 as NSString).pathExtension == ext } }
        }
    }
}
