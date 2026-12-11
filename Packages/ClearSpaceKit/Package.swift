// swift-tools-version: 6.2
import PackageDescription

let engineTargets = [
    "Domain", "FileAccess", "ScanEngine", "DuplicateEngine", "ContentExtraction", "Categorization",
    "SemanticSimilarity", "CleanupRules", "CleanupPlanning", "CleanupExecution", "Persistence", "NativeIntegration",
    "LocalModel",
]

let package = Package(
    name: "ClearSpaceKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "ClearSpaceKit", targets: engineTargets),
        .executable(name: "clearspace-similarity-eval", targets: ["clearspace-similarity-eval"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1"),
    ],
    targets: [
        // Pure values, policies and protocols. No filesystem writes, no UI.
        .target(name: "Domain"),
        // Read-only filesystem adapters: stat, traversal, hashing, volumes, xattrs.
        .target(name: "FileAccess", dependencies: ["Domain"]),
        .target(name: "ContentExtraction", dependencies: ["Domain", "FileAccess"]),
        .target(name: "DuplicateEngine", dependencies: ["Domain", "FileAccess"]),
        .target(name: "Categorization", dependencies: ["Domain", "FileAccess", "ContentExtraction"]),
        .target(name: "SemanticSimilarity", dependencies: ["Domain", "FileAccess", "ContentExtraction"]),
        .target(name: "CleanupRules", dependencies: ["Domain", "FileAccess"]),
        .target(
            name: "ScanEngine",
            dependencies: ["Domain", "FileAccess", "DuplicateEngine", "Categorization", "SemanticSimilarity", "CleanupRules"]
        ),
        .target(name: "CleanupPlanning", dependencies: ["Domain"]),
        // The only module allowed to mutate the filesystem (Trash and restore).
        .target(name: "CleanupExecution", dependencies: ["Domain", "FileAccess"]),
        .target(name: "Persistence", dependencies: ["Domain", .product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "NativeIntegration", dependencies: ["Domain", "CleanupExecution"]),
        // Optional on-device language model (macOS 26+, FoundationModels): search-phrase parsing and
        // short label explanations only. No file access, no tools, every output revalidated.
        .target(name: "LocalModel", dependencies: ["Domain"]),
        // Developer tool: measures similar-file thresholds against a labeled manifest. Read-only;
        // not part of the app.
        .executableTarget(name: "clearspace-similarity-eval", dependencies: ["SemanticSimilarity", "Domain", "FileAccess"]),
        .testTarget(
            name: "ClearSpaceKitTests",
            dependencies: engineTargets.map { .target(name: $0) }
        ),
    ],
    swiftLanguageModes: [.v6]
)
