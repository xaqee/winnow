import Foundation

/// A reviewed rule for one kind of rebuildable folder inside a software project, such as
/// `node_modules` next to `package.json`. A folder matches only when its name is exact and a
/// marker file sits beside it; the executor checks both again before anything moves.
public struct ProjectArtifactRule: Sendable, Hashable, Identifiable {
    public let id: String
    public let version: Int
    /// Exact folder name.
    public let folderName: String
    /// At least one of these must exist in the folder's parent (the project).
    public let markers: [String]
    /// Marker by extension, e.g. "xcodeproj" for an Xcode project beside DerivedData.
    public let markerExtensions: [String]
    public let tool: String
    /// What happens after removal, in plain language.
    public let rebuild: String
    /// Where the rule has been checked. Paths and behavior can change with tool versions.
    public let reviewed: String

    public init(id: String, version: Int, folderName: String, markers: [String], markerExtensions: [String] = [], tool: String,
                rebuild: String, reviewed: String) {
        self.id = id
        self.version = version
        self.folderName = folderName
        self.markers = markers
        self.markerExtensions = markerExtensions
        self.tool = tool
        self.rebuild = rebuild
        self.reviewed = reviewed
    }
}

/// Bundled, versioned rules. Source folders, `.git`, archives and anything without a marker are
/// never matched. Every match is manual review: nothing is ever preselected.
public enum ProjectArtifactCatalog {
    public static let version = 1
    static let reviewed = String(localized: "Fixture-tested on macOS 27; not yet verified against each tool version")

    public static let rules: [ProjectArtifactRule] = [
        ProjectArtifactRule(id: "npm-node-modules", version: 1, folderName: "node_modules", markers: ["package.json"], tool: "npm, Yarn or pnpm",
                            rebuild: String(localized: "Installing packages again (npm install, yarn or pnpm install) recreates it from package.json and the lockfile. Needs internet and time"),
                            reviewed: reviewed),
        ProjectArtifactRule(id: "swiftpm-build", version: 1, folderName: ".build", markers: ["Package.swift"], tool: String(localized: "Swift Package Manager"),
                            rebuild: String(localized: "The next swift build recreates it and downloads dependencies again"), reviewed: reviewed),
        ProjectArtifactRule(id: "cocoapods-pods", version: 1, folderName: "Pods", markers: ["Podfile"], tool: "CocoaPods",
                            rebuild: "pod install recreates it from Podfile.lock. Needs internet", reviewed: reviewed),
        ProjectArtifactRule(id: "cargo-target", version: 1, folderName: "target", markers: ["Cargo.toml"], tool: "Cargo",
                            rebuild: String(localized: "The next cargo build recreates it. Rust builds can take a while"), reviewed: reviewed),
        ProjectArtifactRule(id: "gradle-project-cache", version: 1, folderName: ".gradle",
                            markers: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"], tool: "Gradle",
                            rebuild: String(localized: "Gradle recreates its project cache on the next build"), reviewed: reviewed),
        ProjectArtifactRule(id: "gradle-build", version: 1, folderName: "build", markers: ["build.gradle", "build.gradle.kts"], tool: "Gradle",
                            rebuild: String(localized: "The next Gradle build recreates its output"), reviewed: reviewed),
        ProjectArtifactRule(id: "xcode-local-deriveddata", version: 1, folderName: "DerivedData", markers: [],
                            markerExtensions: ["xcodeproj", "xcworkspace"], tool: "Xcode",
                            rebuild: String(localized: "Xcode rebuilds it on the next build, which takes longer than usual"), reviewed: reviewed),
        ProjectArtifactRule(id: "next-build", version: 1, folderName: ".next", markers: ["package.json"], tool: "Next.js",
                            rebuild: String(localized: "The next build or dev server recreates it"), reviewed: reviewed),
        ProjectArtifactRule(id: "nuxt-build", version: 1, folderName: ".nuxt", markers: ["package.json"], tool: "Nuxt",
                            rebuild: String(localized: "The next build or dev server recreates it"), reviewed: reviewed),
        ProjectArtifactRule(id: "python-venv", version: 1, folderName: ".venv", markers: ["pyproject.toml", "requirements.txt", "setup.py", "Pipfile"],
                            tool: "Python",
                            rebuild: String(localized: "Recreate it with python -m venv and reinstall packages. Anything installed by hand is not listed anywhere"),
                            reviewed: reviewed),
    ]

    public static func rule(id: String) -> ProjectArtifactRule? { rules.first { $0.id == id } }

    public static func rules(named name: String) -> [ProjectArtifactRule] { rules.filter { $0.folderName == name } }

    public static let folderNames: Set<String> = Set(rules.map(\.folderName))
}
