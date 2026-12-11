import Domain
import FileAccess
import Foundation
import UniformTypeIdentifiers

/// One read-only pass over a root: builds the folder tree and collects analyzable files.
/// Packages are opaque, project internals and hidden trees are sized but never analyzed,
/// symlinks are not followed and mount points are not crossed.
struct MetadataScanner {
    static let fileNodeThreshold: Int64 = 512 * 1024
    static let recordThreshold: Int64 = 64 * 1024
    static let maxChildren = 250

    /// Managed libraries are never opened: their contents belong to the owning app.
    static let managedLibraryExtensions: Set<String> = [
        "photoslibrary", "musiclibrary", "tvlibrary", "aplibrary", "imovielibrary", "migratedphotolibrary", "photolibrary",
    ]
    static let packageExtensions: Set<String> = [
        "app", "appex", "bundle", "framework", "plugin", "kext", "xcodeproj", "xcworkspace", "playground", "xcarchive",
        "fcpbundle", "logicx", "band", "rtfd", "pages", "key", "numbers", "sparsebundle", "vmwarevm", "pvm", "utm",
        "pkg", "mpkg", "docset", "prefpane", "saver", "qlgenerator", "mdimporter", "dsym", "xpc", "theme",
    ]
    static let projectInternalNames: Set<String> = [
        "node_modules", ".git", ".build", "Pods", "DerivedData", ".gradle", "__pycache__", ".venv", "venv", ".tox",
        "Carthage", ".next", ".nuxt", ".svn", ".hg", ".swiftpm",
    ]
    /// Pictures down to this size are kept for similarity checks (resized copies are small).
    static let imageRecordThreshold: Int64 = 16 * 1024
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp"]
    /// Small files still worth categorizing and comparing.
    static let smallDocumentExtensions: Set<String> = [
        "pdf", "txt", "md", "markdown", "rtf", "csv", "doc", "docx", "pages", "key", "numbers", "xlsx", "xls", "pptx", "ppt",
    ]

    enum Context { case normal, hidden, project, package }

    final class Builder {
        let name: String
        let path: String
        let kind: TreeNode.Kind
        let context: Context
        var logical: Int64 = 0
        var allocated: Int64 = 0
        var files = 0
        var unreadable = 0
        var newest: Date?
        var children: [TreeNode] = []
        var smallLogical: Int64 = 0
        var smallAllocated: Int64 = 0
        var smallCount = 0

        init(name: String, path: String, kind: TreeNode.Kind, context: Context) {
            self.name = name
            self.path = path
            self.kind = kind
            self.context = context
        }

        func absorb(_ node: TreeNode) {
            logical += node.logicalSize
            allocated += node.allocatedSize
            files += node.fileCount
            unreadable += node.unreadableCount
            if let modified = node.modified, newest.map({ modified > $0 }) ?? true { newest = modified }
            children.append(node)
        }

        func finish(kind finalKind: TreeNode.Kind? = nil) -> TreeNode {
            var kids = children.sorted { $0.allocatedSize > $1.allocatedSize }
            var sl = smallLogical, sa = smallAllocated, sn = smallCount
            if kids.count > MetadataScanner.maxChildren {
                for node in kids[MetadataScanner.maxChildren...] {
                    sl += node.logicalSize
                    sa += node.allocatedSize
                    sn += max(1, node.fileCount)
                }
                kids = Array(kids[..<MetadataScanner.maxChildren])
            }
            if sn > 0, !(kind == .package) {
                kids.append(TreeNode(id: path + "#smaller", name: "\(sn.formatted()) smaller item\(sn == 1 ? "" : "s")", path: nil,
                                     kind: .smallerItems, logicalSize: sl, allocatedSize: sa, fileCount: sn, modified: nil,
                                     unreadableCount: 0, children: []))
                kids.sort { $0.allocatedSize > $1.allocatedSize }
            }
            return TreeNode(id: path, name: name, path: path, kind: finalKind ?? kind, logicalSize: logical, allocatedSize: allocated,
                            fileCount: files, modified: newest, unreadableCount: unreadable, children: kind == .package ? [] : kids)
        }
    }

    let location: ScanLocation
    let policy: PathPolicy
    let cancel: CancellationFlag
    let onProgress: (_ files: Int, _ bytes: Int64, _ unreadable: Int) -> Void

    func run() -> RootScanResult {
        let rootPath = FileStat.canonicalPath(location.path) ?? location.path
        let volume = VolumeReader.info(forPath: rootPath)
        let volumeName = volume?.name ?? "Disk"
        let rootIsVolume = volume.map { $0.mountPath == rootPath } ?? false
        let cloudSynced = VolumeReader.isCloudSynced(rootPath)
        var coverage = RootCoverage(location: location, state: .scanning, isCloudSynced: cloudSynced, volumeName: volumeName)

        guard FileStat.exists(rootPath) else {
            coverage.state = .missing
            return RootScanResult(coverage: coverage, tree: emptyNode(rootPath, kind: .unreadable), files: [])
        }
        // A managed library chosen or dropped directly is still never opened: its contents belong to its app.
        if VolumeReader.isNetworkVolume(rootPath) || policy.shouldSkipScanning(rootPath)
            || Self.managedLibraryExtensions.contains((rootPath as NSString).pathExtension.lowercased()) {
            coverage.state = .notScanned
            return RootScanResult(coverage: coverage, tree: emptyNode(rootPath, kind: .unreadable), files: [])
        }

        var stack: [Builder] = []
        var aggregateDepth = 0
        var pendingSkip = false
        var rootDevice: Int64?
        var seenLinks = Set<FileIdentity>()
        var records: [FileRecord] = []
        var root: TreeNode?
        var rootDenied = false
        var fileCount = 0
        var byteCount: Int64 = 0
        var unreadableCount = 0

        let outcome = TreeWalker.walk(root: rootPath, cancel: cancel) { entry in
            switch entry.event {
            case .enterDirectory:
                guard let snap = entry.snapshot else { return .skipChildren }
                if entry.level == 0 {
                    rootDevice = snap.identity.device
                    stack.append(Builder(name: location.displayName, path: rootPath, kind: rootIsVolume ? .volume : .folder, context: .normal))
                    return .proceed
                }
                if aggregateDepth > 0 || stack.last?.kind == .package {
                    aggregateDepth += 1
                    return .proceed
                }
                let name = entry.name
                let parent = stack.last!
                if policy.shouldSkipScanning(entry.path) {
                    pendingSkip = true
                    return .skipChildren
                }
                if snap.identity.device != rootDevice {
                    pendingSkip = true
                    parent.children.append(TreeNode(id: entry.path, name: name, path: entry.path, kind: .otherVolume, logicalSize: 0,
                                                    allocatedSize: 0, fileCount: 0, modified: nil, unreadableCount: 0, children: []))
                    return .skipChildren
                }
                let ext = (name as NSString).pathExtension.lowercased()
                if Self.managedLibraryExtensions.contains(ext) {
                    pendingSkip = true
                    parent.children.append(TreeNode(id: entry.path, name: name, path: entry.path, kind: .protectedPackage,
                                                    logicalSize: 0, allocatedSize: 0, fileCount: 0, modified: snap.modified,
                                                    unreadableCount: 0, children: []))
                    return .skipChildren
                }
                let context: Context
                let kind: TreeNode.Kind
                if Self.isPackage(ext) {
                    context = .package
                    kind = .package
                } else if parent.context == .project || Self.projectInternalNames.contains(name) || FileStat.exists(entry.path + "/.git") {
                    context = .project
                    kind = .folder
                } else if parent.context == .hidden || name.hasPrefix(".") {
                    context = .hidden
                    kind = .folder
                } else {
                    context = .normal
                    kind = .folder
                }
                stack.append(Builder(name: name, path: entry.path, kind: kind, context: context))
                return .proceed

            case .leaveDirectory, .unreadableDirectory:
                let unreadable = entry.event == .unreadableDirectory
                if unreadable { unreadableCount += 1 }
                if aggregateDepth > 0 {
                    aggregateDepth -= 1
                    if unreadable { stack.last?.unreadable += 1 }
                    return .proceed
                }
                if pendingSkip {
                    pendingSkip = false
                    return .proceed
                }
                guard let builder = stack.popLast() else { return .proceed }
                if unreadable {
                    builder.unreadable += 1
                    if entry.level == 0 && builder.children.isEmpty && builder.files == 0 { rootDenied = true }
                }
                let node = builder.finish(kind: unreadable && builder.files == 0 ? .unreadable : nil)
                if let parent = stack.last {
                    parent.absorb(node)
                } else {
                    root = node
                }
                return .proceed

            case .file:
                guard let snap = entry.snapshot, let top = stack.last else { return .proceed }
                if snap.linkCount > 1, !seenLinks.insert(snap.identity).inserted { return .proceed }
                fileCount += 1
                byteCount += snap.allocatedSize
                if fileCount % 512 == 0 { onProgress(fileCount, byteCount, unreadableCount) }
                if aggregateDepth > 0 || top.kind == .package {
                    top.logical += snap.logicalSize
                    top.allocated += snap.allocatedSize
                    top.files += 1
                    return .proceed
                }
                let name = entry.name
                if snap.allocatedSize >= Self.fileNodeThreshold {
                    top.absorb(TreeNode(id: entry.path, name: name, path: entry.path, kind: .file, logicalSize: snap.logicalSize,
                                        allocatedSize: snap.allocatedSize, fileCount: 1, modified: snap.modified, unreadableCount: 0,
                                        children: []))
                } else {
                    top.logical += snap.logicalSize
                    top.allocated += snap.allocatedSize
                    top.files += 1
                    top.smallLogical += snap.logicalSize
                    top.smallAllocated += snap.allocatedSize
                    top.smallCount += 1
                    if top.newest.map({ snap.modified > $0 }) ?? true { top.newest = snap.modified }
                }
                let ext = (name as NSString).pathExtension.lowercased()
                if top.context == .normal, !name.hasPrefix("."), snap.logicalSize > 0,
                   snap.logicalSize >= Self.recordThreshold || Self.smallDocumentExtensions.contains(ext)
                   || (snap.logicalSize >= Self.imageRecordThreshold && Self.imageExtensions.contains(ext)) {
                    records.append(FileRecord(path: entry.path, snapshot: snap, rootPath: rootPath, volumeName: volumeName,
                                              isCloudBacked: cloudSynced || snap.isDataless))
                }
                return .proceed

            case .error:
                unreadableCount += 1
                stack.last?.unreadable += 1
                return .proceed

            case .symlink, .other:
                return .proceed
            }
        }

        // Cancellation leaves builders on the stack: fold them up so partial totals stay visible.
        while let builder = stack.popLast() {
            let node = builder.finish()
            if let parent = stack.last { parent.absorb(node) } else { root = node }
        }
        onProgress(fileCount, byteCount, unreadableCount)

        let tree = root ?? emptyNode(rootPath, kind: .unreadable)
        coverage.allocatedBytes = tree.allocatedSize
        coverage.logicalBytes = tree.logicalSize
        coverage.files = tree.fileCount
        coverage.unreadable = unreadableCount
        switch outcome {
        case .cancelled: coverage.state = .stopped
        case .rootUnavailable: coverage.state = .denied
        case .completed: coverage.state = rootDenied ? .denied : (unreadableCount > 0 ? .partial : .done)
        }
        return RootScanResult(coverage: coverage, tree: tree, files: coverage.state == .denied ? [] : records)
    }

    func emptyNode(_ path: String, kind: TreeNode.Kind) -> TreeNode {
        TreeNode(id: path, name: location.displayName, path: path, kind: kind, logicalSize: 0, allocatedSize: 0, fileCount: 0,
                 modified: nil, unreadableCount: 1, children: [])
    }

    static func isPackage(_ ext: String) -> Bool {
        guard !ext.isEmpty else { return false }
        if packageExtensions.contains(ext) { return true }
        guard let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .package) || type.conforms(to: .bundle)
    }
}
