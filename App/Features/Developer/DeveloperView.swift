import CleanupRules
import Domain
import SwiftUI

/// Build folders inside scanned projects, plus Xcode and tool data found by cache rules.
struct DeveloperView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let artifacts = model.visibleArtifacts
        let tools = model.developerFindings.filter { model.matchesSearch(text: $0.title) || model.matchesSearch($0.location) }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    AdaptiveStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Project build folders").font(.system(size: 13, weight: .semibold))
                        Spacer(minLength: 0)
                        Muted("\(Fmt.count("^[\(artifacts.count) folder](inflect: true)")) · \(Fmt.bytes(artifacts.reduce(0) { $0 + $1.allocatedSize }))")
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(artifacts.enumerated()), id: \.element.id) { index, artifact in
                            ArtifactRow(artifact: artifact)
                            if index < artifacts.count - 1 { Divider().overlay(Palette.line) }
                        }
                        if artifacts.isEmpty {
                            Muted(model.isSearching ? "Nothing matches “\(model.searchText)”."
                                  : "No build or dependency folders over 1 MB in the scanned folders. Add your projects folder to a scan to look there.")
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .cardList()
                    Muted("A folder is listed only when its project file sits beside it (package.json, Package.swift, Podfile and so on). Source code and .git are never listed. Nothing is selected for you.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    AdaptiveStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Xcode and developer tools").font(.system(size: 13, weight: .semibold))
                        Spacer(minLength: 0)
                        Muted("\(Fmt.count("^[\(tools.filter(\.isSelectable).count) location](inflect: true)")) to review")
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(tools.enumerated()), id: \.element.id) { index, finding in
                            CacheRow(finding: finding)
                            if index < tools.count - 1 { Divider().overlay(Palette.line) }
                        }
                        if tools.isEmpty {
                            Muted(model.scan.includesCaches ? "No developer storage found in known locations."
                                  : "Include app caches and developer files in a scan to measure Xcode data.")
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .cardList()
                    Muted("Archives, simulators and shared package stores stay protected. Rebuilding costs time or downloads.")
                }
            }
            .frame(maxWidth: widthClass.contentMaxWidth)
            .padding(.horizontal, widthClass.pagePadding)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ArtifactRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    let artifact: ProjectArtifact

    var body: some View {
        let item = model.artifactItem(artifact)
        HStack(alignment: .top, spacing: 11) {
            Toggle("Add \(artifact.rule.folderName) of \(artifact.projectName) to plan",
                   isOn: Binding(get: { model.isInPlan(item.id) }, set: { model.setInPlan(item, $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(artifact.projectName).font(.system(size: 13, weight: .semibold))
                    Pill(verbatim: artifact.rule.folderName)
                    if let changed = artifact.projectLastChanged { Muted("Project changed \(Fmt.relative(changed))") }
                }
                Text(artifact.rule.rebuild + ".").font(.system(size: 12)).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Muted(verbatim: Fmt.path(artifact.path), size: 11).lineLimit(1).truncationMode(.middle)
                    .help(artifact.rule.reviewed)
            }
            Spacer(minLength: 8)
            Text(Fmt.bytes(artifact.allocatedSize)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            RevealButton(path: artifact.path)
        }
        .padding(.horizontal, widthClass == .compact ? 14 : 16)
        .padding(.vertical, 10)
        .contextMenu { FileContextMenu(path: artifact.path, item: item, excludeFolder: artifact.projectPath, opensFile: false) }
    }
}
