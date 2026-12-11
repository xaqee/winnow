import Foundation

/// How closely a file is tied to an app, by exact bundle-identifier evidence.
public enum AppRelatedGroup: String, Sendable, Hashable, Codable, CaseIterable {
    /// The .app bundle.
    case appBundle
    /// Caches, logs, preferences and saved window state named exactly by the bundle identifier.
    case appOwned
    /// The app's own support folder: may hold documents, libraries or settings. Explicit choice only.
    case appData

    public var title: String {
        switch self {
        case .appBundle: "App"
        case .appOwned: String(localized: "Caches, logs and settings")
        case .appData: String(localized: "App data")
        }
    }
}

/// One place an app keeps files, derived only from its bundle identifier.
public struct AppRelatedLocation: Sendable, Hashable {
    public let path: String
    public let group: AppRelatedGroup
    public let explanation: String

    public init(path: String, group: AppRelatedGroup, explanation: String) {
        self.path = path
        self.group = group
        self.explanation = explanation
    }
}

/// Where app removal may act. Built from the home folder alone; a plan can never widen it. The
/// executor uses it to re-derive, independently of the plan, whether a path belongs to an app.
public struct AppRemovalScope: Sendable, Hashable {
    public static let version = 1

    public let home: String
    /// Folders holding removable apps: the app or one subfolder level below (e.g. /Applications/Utilities).
    public let applicationFolders: [String]
    /// This app's own identifier; it never removes itself.
    public let selfBundleID: String?

    public init(home: String, applicationFolders: [String]? = nil, selfBundleID: String?) {
        self.home = home
        self.applicationFolders = applicationFolders ?? ["/Applications", home + "/Applications"]
        self.selfBundleID = selfBundleID
    }

    var library: String { home + "/Library" }

    /// Exact paths an app may own, by bundle identifier. Containers and group containers are absent
    /// on purpose: macOS manages them, and group containers are shared between apps.
    public func relatedLocations(bundleID: String) -> [AppRelatedLocation] {
        guard BundleIdentifier.isThirdParty(bundleID) else { return [] }
        let lib = library
        return [
            AppRelatedLocation(path: "\(lib)/Caches/\(bundleID)", group: .appOwned, explanation: String(localized: "Cache the app rebuilds")),
            AppRelatedLocation(path: "\(lib)/HTTPStorages/\(bundleID)", group: .appOwned, explanation: String(localized: "Web data the app downloaded")),
            AppRelatedLocation(path: "\(lib)/HTTPStorages/\(bundleID).binarycookies", group: .appOwned, explanation: String(localized: "Web cookies of the app")),
            AppRelatedLocation(path: "\(lib)/WebKit/\(bundleID)", group: .appOwned, explanation: String(localized: "Web content storage of the app")),
            AppRelatedLocation(path: "\(lib)/Logs/\(bundleID)", group: .appOwned, explanation: String(localized: "Logs the app wrote")),
            AppRelatedLocation(path: "\(lib)/Saved Application State/\(bundleID).savedState", group: .appOwned,
                               explanation: String(localized: "Window positions macOS saved for the app")),
            AppRelatedLocation(path: "\(lib)/Preferences/\(bundleID).plist", group: .appOwned, explanation: String(localized: "The app's settings")),
            AppRelatedLocation(path: "\(lib)/Application Support/\(bundleID)", group: .appData,
                               explanation: String(localized: "Support files: may include documents, libraries or accounts")),
        ]
    }

    /// Per-computer settings files: ~/Library/Preferences/ByHost/<bundle ID>.<hardware UUID>.plist.
    public func isByHostPreference(_ path: String, bundleID: String) -> Bool {
        let folder = library + "/Preferences/ByHost"
        let name = PathPolicy.lastComponent(path)
        guard BundleIdentifier.isThirdParty(bundleID), path == folder + "/" + name, name.hasPrefix(bundleID + "."),
              name.hasSuffix(".plist") else { return false }
        let middle = name.dropFirst(bundleID.count + 1).dropLast(6)
        return !middle.isEmpty && middle.allSatisfy { $0.isHexDigit || $0 == "-" }
    }

    /// Whether `path` sits where a removable app may: directly in an application folder or one level down.
    public func isAppBundleLocation(_ path: String) -> Bool {
        guard path.hasSuffix(".app"), !path.contains("/../"), !path.contains("/./") else { return false }
        let parent = (path as NSString).deletingLastPathComponent
        return applicationFolders.contains { folder in
            parent == folder || (parent as NSString).deletingLastPathComponent == folder
        }
    }

    /// The application folder an app bundle lives in, used as its authorized scope.
    public func scopeRoot(forApp path: String) -> String? {
        applicationFolders.first { PathPolicy.isWithin(path, $0) && path != $0 }
    }

    public var relatedScopeRoot: String { library }

    /// Related location group for `path`, when it is exactly one of the app's own locations.
    public func relatedGroup(of path: String, bundleID: String) -> AppRelatedGroup? {
        if isByHostPreference(path, bundleID: bundleID) { return .appOwned }
        return relatedLocations(bundleID: bundleID).first { $0.path == path }?.group
    }

    public func mayRemoveApp(bundleID: String) -> Bool {
        BundleIdentifier.isThirdParty(bundleID) && bundleID.lowercased() != selfBundleID?.lowercased()
    }
}
