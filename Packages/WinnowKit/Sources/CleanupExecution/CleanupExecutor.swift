import Domain
import FileAccess
import Foundation

public struct ItemOutcome: Sendable, Identifiable, Hashable {
    public enum State: String, Sendable { case moved, partial, skipped, failed }

    public let id: String
    public let title: String
    public let section: PlanSection
    public let state: State
    public let movedCount: Int
    public let movedBytes: Int64
    public let messages: [String]
}

public struct ExecutionReport: Sendable {
    public let planID: UUID
    public let outcomes: [ItemOutcome]
    public let conflicts: [PlanConflict]

    public var movedItems: Int { outcomes.filter { $0.state == .moved || $0.state == .partial }.count }
    public var movedObjects: Int { outcomes.reduce(0) { $0 + $1.movedCount } }
    public var movedBytes: Int64 { outcomes.reduce(0) { $0 + $1.movedBytes } }
    public var notMoved: [ItemOutcome] { outcomes.filter { $0.state != .moved } }
}

public enum RestoreResult: Sendable, Equatable {
    case restored(String)
    case destinationOccupied
    case parentMissing
    case notInTrash
    /// macOS did not allow access to Trash; Finder's Put Back still works.
    case needsFinder
    case failed(String)
}

/// Serialized cleanup executor. Every target is revalidated against policy, scope,
/// identity and (for duplicates) a byte comparison with its keeper immediately before it
/// moves. Each move is journaled before and after. Nothing is ever permanently deleted.
public actor CleanupExecutor {
    let fileSystem: MutationFileSystem
    let journal: ActionJournal
    let policy: PathPolicy
    let owners: OwnerActivityChecking
    let ruleRoots: RuleRoots
    /// Where app removal may act. Without it, app removal is refused.
    let appScope: AppRemovalScope?
    /// Test-only guard: when set, any target outside these roots is rejected.
    let allowlist: [String]?
    private var busy = false

    public init(fileSystem: MutationFileSystem, journal: ActionJournal, policy: PathPolicy, owners: OwnerActivityChecking,
                ruleRoots: RuleRoots, appScope: AppRemovalScope? = nil, allowlist: [String]? = nil) {
        self.fileSystem = fileSystem
        self.journal = journal
        self.policy = policy
        self.owners = owners
        self.ruleRoots = ruleRoots
        self.appScope = appScope
        self.allowlist = allowlist
    }

    public func execute(_ plan: CleanupPlan, cancel: CancellationFlag = CancellationFlag(),
                        progress: @Sendable (Int, Int) -> Void = { _, _ in }) async -> ExecutionReport {
        func refuseAll(_ message: String) -> ExecutionReport {
            ExecutionReport(planID: plan.id, outcomes: plan.items.map {
                ItemOutcome(id: $0.id, title: $0.title, section: $0.section, state: .skipped, movedCount: 0, movedBytes: 0, messages: [message])
            }, conflicts: plan.conflicts)
        }
        guard !busy else { return refuseAll(String(localized: "Another cleanup is already running.")) }
        busy = true
        defer { busy = false }

        do {
            try journal.recordPlan(PlanRecord(id: plan.id, createdAt: plan.createdAt, ruleCatalogVersion: plan.ruleCatalogVersion,
                                              policyVersion: plan.policyVersion, itemCount: plan.items.count, logicalSize: plan.logicalSize))
        } catch {
            return refuseAll(String(localized: "History could not be saved, so nothing was moved."))
        }

        var outcomes: [ItemOutcome] = []
        let total = plan.targetCount
        var done = 0
        for item in plan.items {
            if cancel.isCancelled {
                outcomes.append(ItemOutcome(id: item.id, title: item.title, section: item.section, state: .skipped, movedCount: 0,
                                            movedBytes: 0, messages: [String(localized: "Stopped before this item.")]))
                continue
            }
            if let owner = item.owner {
                let running = await owners.runningOwners(owner.bundleIDs)
                if !running.isEmpty {
                    outcomes.append(ItemOutcome(id: item.id, title: item.title, section: item.section, state: .skipped, movedCount: 0,
                                                movedBytes: 0, messages: [String(localized: "\(running[0]) is open, so this was skipped.")]))
                    done += item.targets.count
                    progress(done, total)
                    continue
                }
            }

            var moved = 0
            var bytes: Int64 = 0
            var messages: [String] = []
            var journalBroken = false
            var movedInItem = Set<String>()
            for target in item.targets {
                if cancel.isCancelled {
                    messages.append(String(localized: "Stopped before finishing."))
                    break
                }
                defer {
                    done += 1
                    progress(done, total)
                }
                if let problem = validate(target, for: item, movedInItem: movedInItem) {
                    messages.append(problem)
                    continue
                }
                let record = ActionRecord(
                    planID: plan.id, itemID: item.id, itemTitle: item.title, section: item.section, originalPath: target.path,
                    identity: target.snapshot.identity, logicalSize: target.contentSize, modified: target.snapshot.modified,
                    reasonKind: item.reason.journalKind, reasonDetail: item.reason.journalDetail, state: .prepared
                )
                do {
                    try journal.insert(record)
                } catch {
                    messages.append(String(localized: "History could not be saved, so the rest was not moved."))
                    journalBroken = true
                    break
                }
                do {
                    let trashPath = try fileSystem.moveToTrash(target.path)
                    try? journal.update(record.id, state: .moved, trashPath: trashPath, message: nil)
                    movedInItem.insert(target.path)
                    moved += 1
                    bytes += target.contentSize
                } catch {
                    let message = Self.describe(error)
                    try? journal.update(record.id, state: .failed, trashPath: nil, message: message)
                    messages.append(message)
                }
            }
            let state: ItemOutcome.State = moved == item.targets.count ? .moved : (moved > 0 ? .partial : (messages.isEmpty ? .skipped : .failed))
            outcomes.append(ItemOutcome(id: item.id, title: item.title, section: item.section,
                                        state: state == .failed && messages.allSatisfy(Self.isValidationMessage) ? .skipped : state,
                                        movedCount: moved, movedBytes: bytes, messages: Array(Set(messages)).sorted()))
            if journalBroken { break }
        }
        for item in plan.items where !outcomes.contains(where: { $0.id == item.id }) {
            outcomes.append(ItemOutcome(id: item.id, title: item.title, section: item.section, state: .skipped, movedCount: 0,
                                        movedBytes: 0, messages: [String(localized: "Not attempted because history could not be saved.")]))
        }
        return ExecutionReport(planID: plan.id, outcomes: outcomes, conflicts: plan.conflicts)
    }

    // MARK: Validation

    static let changedMessage = String(localized: "Changed since the scan, so it was left in place.")
    static let validationMessages: Set<String> = [
        changedMessage, String(localized: "No longer there."), String(localized: "Outside the folders you chose."), String(localized: "This location is protected."),
        String(localized: "A folder on the way is a link, so it was left in place."), String(localized: "The copy you keep changed, so this copy stays."),
        String(localized: "The copies are no longer identical, so both stay."), String(localized: "Stored in the cloud, so it was left in place."),
        String(localized: "Not allowed by macOS."), appChangedMessage, appStayedMessage, folderNotEmptyMessage,
    ]
    static let appChangedMessage = String(localized: "This app changed or needs its own uninstaller, so it was left in place.")
    static let appStayedMessage = String(localized: "The app stayed, so its files stay too.")
    static let folderNotEmptyMessage = String(localized: "Something else is inside, so the folder stays.")

    static func isValidationMessage(_ message: String) -> Bool { validationMessages.contains(message) }

    /// Returns nil when the target may move, otherwise a user-facing reason it may not.
    /// `movedInItem` holds the item's targets already moved in this run.
    func validate(_ target: PlanTarget, for item: PlanItem, movedInItem: Set<String> = []) -> String? {
        if let allowlist, !allowlist.contains(where: { PathPolicy.isWithin(target.path, $0) && target.path != $0 }) {
            return String(localized: "Outside the folders you chose.")
        }

        switch item.reason {
        case let .cacheRule(_, _, ownerIDs, _, requiresOwnerClosed):
            guard let ruleRoot = target.ruleRoot, ruleRoots.contains(ruleRoot), target.scopeRoot == ruleRoot,
                  ruleRoots.allowsMember(target.path, of: ruleRoot) else {
                return String(localized: "This location is protected.")
            }
            // A per-app cache is only ever removed with its own app checked and closed.
            if let bundleID = ruleRoots.perAppBundleID(of: ruleRoot), !ruleRoots.fixed.contains(ruleRoot),
               !(requiresOwnerClosed && ownerIDs.contains(bundleID)) {
                return String(localized: "This location is protected.")
            }
            guard policy.mayModify(target.path, ruleRoot: target.ruleRoot) else { return String(localized: "This location is protected.") }
        case let .appRemoval(bundleID, _, appPath):
            if let problem = validateAppRemoval(target, item: item, bundleID: bundleID, appPath: appPath, movedInItem: movedInItem) {
                return problem
            }
        case let .projectArtifact(ruleID, version):
            guard target.ruleRoot == nil, target.snapshot.kind == .directory,
                  let rule = ProjectArtifactCatalog.rule(id: ruleID), rule.version == version,
                  FolderInspection.projectArtifactRule(forFolder: target.path)?.id == ruleID,
                  policy.mayModify(target.path) else { return String(localized: "This location is protected.") }
        case let .duplicateFolder(_, keeper, copyFolder):
            if let problem = validateFolderCopy(target, keeper: keeper, copyFolder: copyFolder) { return problem }
        default:
            guard target.ruleRoot == nil, policy.mayModify(target.path) else { return String(localized: "This location is protected.") }
        }

        if let problem = FileStat.validateAncestry(of: target.path, within: target.scopeRoot) {
            switch problem {
            case .notFound: return String(localized: "No longer there.")
            case .symlinkInPath: return String(localized: "A folder on the way is a link, so it was left in place.")
            case .permissionDenied: return String(localized: "Not allowed by macOS.")
            default: return String(localized: "Outside the folders you chose.")
            }
        }

        switch FileStat.snapshot(atPath: target.path) {
        case let .failure(error):
            return error == .notFound ? String(localized: "No longer there.") : String(localized: "Not allowed by macOS.")
        case let .success(current):
            guard target.snapshot.stillDescribes(current) else { return Self.changedMessage }
            if current.isDataless { return String(localized: "Stored in the cloud, so it was left in place.") }
        }

        if case let .exactDuplicate(_, keeper) = item.reason {
            guard keeper.path != target.path, keeper.snapshot.identity != target.snapshot.identity,
                  FileStat.validateAncestry(of: keeper.path, within: keeper.scopeRoot) == nil,
                  case let .success(keeperNow) = FileStat.snapshot(atPath: keeper.path), keeper.snapshot.stillDescribes(keeperNow)
            else { return String(localized: "The copy you keep changed, so this copy stays.") }
            let equal = (try? ContentReader.contentsEqual(target.path, keeper.path, expectedA: target.snapshot,
                                                          expectedB: keeper.snapshot, cancel: CancellationFlag())) ?? false
            guard equal else { return String(localized: "The copies are no longer identical, so both stay.") }
        }
        return nil
    }

    /// App removal: the bundle must still be the same third-party app in an application folder,
    /// with nothing that needs the developer's uninstaller. Its other files are exact paths derived
    /// from the bundle identifier, and move only after the app itself moved in this run.
    func validateAppRemoval(_ target: PlanTarget, item: PlanItem, bundleID: String, appPath: String,
                            movedInItem: Set<String>) -> String? {
        guard let appScope, target.ruleRoot == nil, appScope.mayRemoveApp(bundleID: bundleID), appScope.isAppBundleLocation(appPath),
              let appRoot = appScope.scopeRoot(forApp: appPath), item.targets.first?.path == appPath,
              policy.mayModifyForAppRemoval(target.path) else { return String(localized: "This location is protected.") }
        if target.path == appPath {
            guard target.scopeRoot == appRoot else { return String(localized: "This location is protected.") }
            guard let info = AppBundleInspector.inspect(appPath), info.bundleID.lowercased() == bundleID.lowercased(),
                  info.blockers.isEmpty else { return Self.appChangedMessage }
            return nil
        }
        guard target.scopeRoot == appScope.relatedScopeRoot, appScope.relatedGroup(of: target.path, bundleID: bundleID) != nil else {
            return String(localized: "This location is protected.")
        }
        return movedInItem.contains(appPath) ? nil : Self.appStayedMessage
    }

    /// Folder copies: each file must still be byte-identical to the file at the same place in the
    /// kept folder; the folder itself moves last, once only empty folders are left in it.
    func validateFolderCopy(_ target: PlanTarget, keeper: PlanTarget, copyFolder: String) -> String? {
        guard target.ruleRoot == nil, PathPolicy.isWithin(target.path, copyFolder), !PathPolicy.isWithin(keeper.path, copyFolder),
              !PathPolicy.isWithin(copyFolder, keeper.path), policy.mayModify(target.path) else { return String(localized: "This location is protected.") }
        guard FileStat.validateAncestry(of: keeper.path, within: keeper.scopeRoot) == nil,
              case let .success(keeperNow) = FileStat.snapshot(atPath: keeper.path), keeper.snapshot.stillDescribes(keeperNow)
        else { return String(localized: "The copy you keep changed, so this copy stays.") }
        if target.path == copyFolder {
            return FolderInspection.holdsNoFiles(copyFolder) ? nil : Self.folderNotEmptyMessage
        }
        let counterpart = keeper.path + String(target.path.dropFirst(copyFolder.count))
        guard target.snapshot.kind == .file, FileStat.validateAncestry(of: counterpart, within: keeper.scopeRoot) == nil,
              case let .success(other) = FileStat.snapshot(atPath: counterpart), other.kind == .file,
              other.identity != target.snapshot.identity else { return String(localized: "The copy you keep changed, so this copy stays.") }
        let equal = (try? ContentReader.contentsEqual(target.path, counterpart, expectedA: target.snapshot, expectedB: other,
                                                      cancel: CancellationFlag())) ?? false
        return equal ? nil : String(localized: "The copies are no longer identical, so both stay.")
    }

    static func describe(_ error: Error) -> String {
        if let mutation = error as? MutationError, mutation == .trashUnavailable {
            return String(localized: "Trash is not available on this drive. Nothing was deleted.")
        }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain, ns.code == NSFileWriteNoPermissionError || ns.code == NSFileReadNoPermissionError {
            return String(localized: "Not allowed by macOS.")
        }
        if ns.domain == NSCocoaErrorDomain, ns.code == NSFeatureUnsupportedError {
            return String(localized: "Trash is not available on this drive. Nothing was deleted.")
        }
        return String(localized: "Could not move to Trash: \(ns.localizedDescription)")
    }

    // MARK: Restore and reconciliation

    /// Moves a trashed item back. Never overwrites: pass `folder` to restore elsewhere.
    public func restore(_ record: ActionRecord, into folder: String? = nil) async -> RestoreResult {
        guard !busy else { return .failed(String(localized: "A cleanup is running. Try again when it finishes.")) }
        guard record.state == .moved, let trashPath = record.trashPath else { return .notInTrash }
        switch FileStat.snapshot(atPath: trashPath) {
        case let .failure(error):
            if error == .notFound {
                try? journal.update(record.id, state: .gone, trashPath: nil, message: String(localized: "No longer in Trash."))
                return .notInTrash
            }
            return .needsFinder
        case let .success(current):
            guard current.identity.inode == record.identity.inode, current.logicalSize == record.logicalSize || current.kind == .directory else {
                try? journal.update(record.id, state: .gone, trashPath: nil, message: String(localized: "No longer in Trash."))
                return .notInTrash
            }
        }
        let destination = folder.map { $0 + "/" + record.name } ?? record.originalPath
        if FileStat.exists(destination) { return .destinationOccupied }
        let parent = (destination as NSString).deletingLastPathComponent
        guard case let .success(parentSnapshot) = FileStat.snapshot(atPath: parent), parentSnapshot.kind == .directory else {
            return .parentMissing
        }
        do {
            try fileSystem.moveWithoutReplacing(trashPath, to: destination)
            try? journal.update(record.id, state: .restored, trashPath: nil, message: folder.map { String(localized: "Restored to \($0)") })
            return .restored(destination)
        } catch MutationError.destinationExists {
            return .destinationOccupied
        } catch MutationError.posix(let code) where code == EPERM || code == EACCES {
            return .needsFinder
        } catch {
            return .failed(Self.describe(error))
        }
    }

    /// Updates journal states against what is actually on disk. Prepared entries left by
    /// an interrupted run are reconciled by identity, never retried.
    public func reconcile() async -> [ActionRecord] {
        guard !busy, let records = try? journal.actions() else { return (try? journal.actions()) ?? [] }
        for record in records {
            switch record.state {
            case .moved:
                guard let trashPath = record.trashPath else { continue }
                switch FileStat.snapshot(atPath: trashPath) {
                case let .success(current) where current.identity.inode != record.identity.inode:
                    try? journal.update(record.id, state: .gone, trashPath: nil, message: String(localized: "No longer in Trash."))
                case let .failure(error) where error == .notFound:
                    try? journal.update(record.id, state: .gone, trashPath: nil, message: String(localized: "No longer in Trash."))
                default:
                    break
                }
            case .prepared:
                if case let .success(current) = FileStat.snapshot(atPath: record.originalPath), current.identity == record.identity {
                    try? journal.update(record.id, state: .failed, trashPath: nil, message: String(localized: "Interrupted before moving. It is still in place."))
                } else {
                    try? journal.update(record.id, state: .ambiguous, trashPath: nil,
                                        message: String(localized: "The app stopped during this move. Check Trash in Finder."))
                }
            default:
                break
            }
        }
        return (try? journal.actions()) ?? []
    }
}
