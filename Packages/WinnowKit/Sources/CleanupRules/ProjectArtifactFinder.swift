import Domain
import FileAccess
import Foundation

/// A rebuildable build or dependency folder inside a project, matched by a reviewed rule.
public struct ProjectArtifact: Sendable, Hashable, Identifiable {
    public let path: String
    public let rule: ProjectArtifactRule
    public let snapshot: FileSnapshot
    /// The scanned location it was found in; cleanup stays inside it.
    public let scopeRoot: String
    public let logicalSize: Int64
    public let allocatedSize: Int64
    /// Newest change among the project's other files, so a dormant project stands out.
    public let projectLastChanged: Date?

    public var id: String { path }
    public var projectPath: String { (path as NSString).deletingLastPathComponent }
    public var projectName: String { PathPolicy.lastComponent(projectPath) }
}

/// Finds project folders in a finished scan's trees. Read-only; each match is re-checked on disk.
public enum ProjectArtifactFinder {
    public static func find(in roots: [RootScanResult], policy: PathPolicy, minimumSize: Int64 = 1_000_000,
                            cancel: CancellationFlag = CancellationFlag()) -> [ProjectArtifact] {
        var result: [ProjectArtifact] = []
        for root in roots {
            guard let scope = root.tree.path else { continue }
            visit(root.tree, parent: nil, scope: scope, policy: policy, minimumSize: minimumSize, cancel: cancel, into: &result)
        }
        return result.sorted { $0.allocatedSize > $1.allocatedSize }
    }

    static func visit(_ node: TreeNode, parent: TreeNode?, scope: String, policy: PathPolicy, minimumSize: Int64, cancel: CancellationFlag,
                      into result: inout [ProjectArtifact]) {
        if cancel.isCancelled { return }
        if node.kind == .folder, let path = node.path, let parent, ProjectArtifactCatalog.folderNames.contains(node.name) {
            if node.allocatedSize >= minimumSize, !policy.isExcluded(path), let rule = FolderInspection.projectArtifactRule(forFolder: path),
               case let .success(snapshot) = FileStat.snapshot(atPath: path) {
                let others = parent.children.filter { $0.id != node.id && !ProjectArtifactCatalog.folderNames.contains($0.name) }
                result.append(ProjectArtifact(path: path, rule: rule, snapshot: snapshot, scopeRoot: scope, logicalSize: node.logicalSize,
                                              allocatedSize: node.allocatedSize, projectLastChanged: others.compactMap(\.modified).max()))
                return
            }
        }
        guard node.kind == .folder || node.kind == .volume else { return }
        for child in node.children { visit(child, parent: node, scope: scope, policy: policy, minimumSize: minimumSize, cancel: cancel, into: &result) }
    }
}
