import Domain
import Foundation

/// Turns reviewed selections into an immutable, flattened plan.
///
/// - A target nested inside another selected target is dropped (no double operations).
/// - Hard links to one object are moved once.
/// - An exact-duplicate removal is dropped when its keeper is itself selected elsewhere,
///   so every verified group keeps a survivor.
public struct PlanBuilder: Sendable {
    public let ruleCatalogVersion: Int

    public init(ruleCatalogVersion: Int) {
        self.ruleCatalogVersion = ruleCatalogVersion
    }

    public func build(_ selected: [PlanItem]) -> CleanupPlan {
        var conflicts: [PlanConflict] = []
        let allTargets = Set(selected.flatMap { $0.targets.map(\.path) })

        // Keeper protection first: a keeper that is also selected means the group could lose every copy.
        var items: [PlanItem] = []
        for item in selected {
            if case let .exactDuplicate(_, keeper) = item.reason, allTargets.contains(keeper.path) {
                conflicts.append(PlanConflict(itemID: item.id, title: item.title,
                                              reason: "The copy you chose to keep is also in the plan, so this copy stays."))
                continue
            }
            if case let .duplicateFolder(_, keeper, _) = item.reason,
               allTargets.contains(where: { PathPolicy.isWithin($0, keeper.path) || PathPolicy.isWithin(keeper.path, $0) }) {
                conflicts.append(PlanConflict(itemID: item.id, title: item.title,
                                              reason: "Something in the folder you chose to keep is also in the plan, so this copy stays."))
                continue
            }
            items.append(item)
        }

        // Flatten nested selections and collapse hard links, preferring the outermost target.
        // A folder copy lists its files and then the folder itself; those stay together.
        let ordered = items.flatMap { item in item.targets.map { (item, $0) } }
            .sorted { $0.1.path.count < $1.1.path.count }
        var kept: [(path: String, itemID: String, keepsInner: Bool)] = []
        var keptIdentities = Set<FileIdentity>()
        var allowed = Set<String>()
        for (item, target) in ordered {
            if kept.contains(where: { PathPolicy.isWithin(target.path, $0.path) && !($0.keepsInner && $0.itemID == item.id) }) { continue }
            if target.snapshot.kind == .file, !keptIdentities.insert(target.snapshot.identity).inserted { continue }
            var keepsInner = false
            if case .duplicateFolder = item.reason { keepsInner = true }
            kept.append((target.path, item.id, keepsInner))
            allowed.insert(item.id + "\u{0}" + target.path)
        }

        var result: [PlanItem] = []
        for item in items {
            let targets = item.targets.filter { allowed.contains(item.id + "\u{0}" + $0.path) }
            if targets.isEmpty {
                conflicts.append(PlanConflict(itemID: item.id, title: item.title, reason: "Already covered by another item in the plan."))
                continue
            }
            result.append(PlanItem(id: item.id, section: item.section, title: item.title, subtitle: item.subtitle,
                                   targets: targets, reason: item.reason))
        }
        return CleanupPlan(ruleCatalogVersion: ruleCatalogVersion, policyVersion: PathPolicy.version, items: result, conflicts: conflicts)
    }
}
