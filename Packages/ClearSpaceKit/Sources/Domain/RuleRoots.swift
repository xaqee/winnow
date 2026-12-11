import Foundation

/// Folders a reviewed cleanup rule may remove members from. Built from the bundled catalog;
/// a plan can never add to it. The executor checks every rule target's root against it.
public struct RuleRoots: Sendable, Hashable, ExpressibleByArrayLiteral {
    /// Exact catalog folders.
    public let fixed: Set<String>
    /// Folders whose immediate subfolders, named by an app's bundle identifier, are per-app
    /// cache roots (for example ~/Library/Caches/org.videolan.vlc). Never the parent itself.
    public let perAppParents: Set<String>
    /// Lowercased subfolder names under `perAppParents` claimed by another rule, including
    /// shared stores that are report only. Per-app cleanup never treats these as an app's own.
    public let reservedNames: Set<String>
    /// Roots whose only removable members are these immediate children, each moved whole.
    public let namedMembers: [String: Set<String>]

    public init(fixed: Set<String>, perAppParents: Set<String> = [], reservedNames: Set<String> = [],
                namedMembers: [String: Set<String>] = [:]) {
        self.fixed = fixed
        self.perAppParents = perAppParents
        self.reservedNames = Set(reservedNames.map { $0.lowercased() })
        self.namedMembers = namedMembers
    }

    public init(arrayLiteral elements: String...) {
        self.init(fixed: Set(elements))
    }

    public func contains(_ root: String) -> Bool {
        fixed.contains(root) || namedMembers[root] != nil || perAppBundleID(of: root) != nil
    }

    /// False when `root` limits its members to named children and `path` is not exactly one of them.
    public func allowsMember(_ path: String, of root: String) -> Bool {
        guard let names = namedMembers[root] else { return true }
        let name = PathPolicy.lastComponent(path)
        return names.contains(name) && path == root + "/" + name
    }

    /// The bundle identifier when `root` is an app-named folder directly inside a per-app parent.
    /// Matching is exact on the path string: no normalization, so `a//b` or `a/b/` never match.
    public func perAppBundleID(of root: String) -> String? {
        let name = PathPolicy.lastComponent(root)
        guard !name.isEmpty, root.count > name.count, perAppParents.contains(String(root.dropLast(name.count + 1))),
              !reservedNames.contains(name.lowercased()), BundleIdentifier.isThirdParty(name) else { return nil }
        return name
    }
}

public enum BundleIdentifier {
    /// Reverse-DNS names such as "org.videolan.vlc": two or more dot-separated labels made of
    /// ASCII letters, digits and hyphens, as Apple requires for bundle identifiers.
    public static func isWellFormed(_ name: String) -> Bool {
        guard name.utf8.count <= 255 else { return false }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count >= 2 && labels.allSatisfy { label in
            !label.isEmpty && label.utf8.allSatisfy { byte in
                (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || byte == 0x2D
            }
        }
    }

    /// Apple's identifiers belong to macOS services and Apple apps, whose caches the system manages.
    public static func isApple(_ name: String) -> Bool {
        name.lowercased().hasPrefix("com.apple.")
    }

    public static func isThirdParty(_ name: String) -> Bool {
        isWellFormed(name) && !isApple(name)
    }
}
