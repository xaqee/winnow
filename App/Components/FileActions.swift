import Domain
import SwiftUI

/// Right-click actions for one file or folder. Adding to the plan is the only action that leads
/// to a change, and only after the plan is confirmed; the rest are read-only.
struct FileContextMenu: View {
    @Environment(AppModel.self) private var model
    let path: String
    var item: PlanItem?
    /// Folder offered for "Never Scan This Folder"; defaults to the item's own folder.
    var excludeFolder: String?
    var opensFile = true

    var body: some View {
        if let item {
            if model.isInPlan(item.id) {
                Button("Remove from Plan") { model.removeFromPlan(item.id) }
            } else {
                Button("Add to Plan") { model.addToPlan(item) }
            }
            Divider()
        }
        if opensFile {
            Button("Quick Look") { model.quickLook(path) }
            Button("Open") { model.open(path) }
        }
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
        Button("Copy Path") { model.copyPath(path) }
        Divider()
        let folder = excludeFolder ?? (path as NSString).deletingLastPathComponent
        Button("Never Scan “\(PathPolicy.lastComponent(folder))”") { model.exclude(folder) }
    }
}

/// Folders dropped anywhere on the window open the scan step with just those folders chosen.
struct FolderDropModifier: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: URL.self) { urls, _ in
                model.prepareScan(of: urls)
            } isTargeted: { targeted = $0 }
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .background(Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            Label("Drop folders to scan them", systemImage: Icon.folder)
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .glassEffect(.regular, in: Capsule())
                        }
                        .padding(10)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func acceptsFolderDrops() -> some View { modifier(FolderDropModifier()) }
}

/// Compact "Sort by" menu for lists that are not tables.
struct SortMenu: View {
    @Binding var sort: FileSort

    var body: some View {
        Menu {
            Picker("Sort by", selection: $sort) {
                ForEach(FileSort.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Sort by \(sort.title)", systemImage: "arrow.up.arrow.down")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Sort by \(sort.title.lowercased())")
        .accessibilityLabel("Sort by \(sort.title)")
    }
}
