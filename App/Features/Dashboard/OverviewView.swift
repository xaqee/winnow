import Domain
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if model.core?.wasStopped == true {
                    Note(text: "The scan was stopped early, so these results are incomplete.")
                }
                ResultsFreshnessBanner()
                if widthClass == .wide && hasSideColumn {
                    // A dashboard: the disk and what was found, beside what to do next.
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 18) {
                            StorageCard()
                            if model.isContentAnalyzing { ContentBanner() }
                            FindingsSection()
                            ChangesSection()
                            StorageTrendSection()
                            ManagedStorageSection()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 18) {
                            nextCard(stacked: true)
                            LargestFilesSection()
                        }
                        .frame(width: 460)
                    }
                } else {
                    StorageCard()
                    if model.isContentAnalyzing { ContentBanner() }
                    nextCard(stacked: false)
                    FindingsSection()
                    ChangesSection()
                    StorageTrendSection()
                    LargestFilesSection()
                    ManagedStorageSection()
                }
                Muted(verbatim: footnote)
            }
            .frame(maxWidth: widthClass.contentMaxWidth)
            .padding(.horizontal, widthClass.pagePadding)
            .padding(.top, 22)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
        }
    }

    /// Whether the wide layout's second column would have anything in it.
    var hasSideColumn: Bool { model.recommendedArea != nil || !model.plan.isEmpty || !model.largestFiles.isEmpty }

    @ViewBuilder
    func nextCard(stacked: Bool) -> some View {
        if let next = model.recommendedArea {
            NextCard(icon: next.icon, label: "Recommended next", title: "\(next.title) · \(Fmt.bytes(next.size))",
                     detail: next.why, button: "Start Review", stacked: stacked) { model.go(next.area.screen) }
        } else if !model.plan.isEmpty {
            NextCard(icon: Icon.check, label: nil, title: "Everything is reviewed",
                     detail: "Check your plan, then move the items to Trash.", button: "Review Plan", stacked: stacked) { model.openPlan() }
        }
    }

    var footnote: String {
        guard let core = model.core else { return "" }
        let unreadable = core.roots.reduce(0) { $0 + $1.coverage.unreadable }
        let outside = model.explorerStack.first?.children.first { $0.kind == .outsideScan }?.allocatedSize ?? 0
        var parts: [String] = []
        if outside > 0 { parts.append(String(localized: "\(Fmt.bytes(outside)) is outside the scanned folders")) }
        if unreadable > 0 { parts.append(String(localized: "\(Fmt.count("^[\(unreadable) item](inflect: true)")) could not be read")) }
        let lead = parts.isEmpty ? String(localized: "Space we could not see") : ListFormatter.localizedString(byJoining: parts)
        return String(localized: "\(lead), and is never treated as junk. All sizes are estimates.")
    }
}

// MARK: - Storage

private struct StorageCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let volume = model.volume
        VStack(alignment: .leading, spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 20) {
                    headline
                    Spacer(minLength: 12)
                    planPanel.frame(width: 300)
                }
                VStack(alignment: .leading, spacing: 16) {
                    headline
                    planPanel
                }
            }
            UsageBar()
            if model.trashWaitingSize > 0 {
                Note(text: "\(Fmt.bytes(model.trashWaitingSize)) of your cleanup is in Trash. Empty Trash in Finder to free the space.", style: .calm)
            }
        }
        .padding(20)
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(Fmt.bytes(volume.availableCapacity)) free now")
    }

    var headline: some View {
        let volume = model.volume
        let total = Double(max(1, volume.totalCapacity))
        return HStack(spacing: 18) {
            FreeRing(free: Double(volume.availableCapacity) / total,
                     afterCleanup: Double(model.estimatedFreeAfter) / total,
                     isLow: volume.isLow)
            VStack(alignment: .leading, spacing: 3) {
                SectionLabel(verbatim: volume.name)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.bytes(volume.availableCapacity))
                        .font(.system(size: 30, weight: .bold))
                        .tracking(-0.6)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("free").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.text2)
                }
                AdaptiveStack(spacing: 8) {
                    Muted("of \(Fmt.bytes(volume.totalCapacity)) · \(Fmt.bytes(volume.usedCapacity)) used")
                    if volume.isLow { Pill(text: "Low on space", style: .warn) }
                }
            }
            .fixedSize(horizontal: widthClass != .compact, vertical: false)
        }
    }

    var planPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            PlanFigure(label: "In your plan", detail: Fmt.count("^[\(model.plan.count) item](inflect: true)"), value: Fmt.bytes(model.planSize))
            Divider().overlay(Palette.line)
            PlanFigure(label: "Free after cleanup", detail: "Estimate, once Trash is emptied",
                       value: Fmt.bytes(model.estimatedFreeAfter), emphasized: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .inset()
    }
}

private struct PlanFigure: View {
    let label: String
    let detail: String
    let value: String
    var emphasized = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label).font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(emphasized ? Palette.accentText : Palette.text)
                    .lineLimit(1)
            }
            Muted(verbatim: detail, size: 11)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Free space as a ring. The lighter arc is what the plan and Trash would add once emptied.
struct FreeRing: View {
    let free: Double
    let afterCleanup: Double
    let isLow: Bool
    var diameter: CGFloat = 78
    var lineWidth: CGFloat = 9

    var body: some View {
        let tint = isLow ? AnyShapeStyle(Palette.warn) : AnyShapeStyle(Brand.ring)
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round)
        ZStack {
            Circle().stroke(Palette.line, lineWidth: lineWidth)
            Circle().trim(from: 0, to: min(1, afterCleanup)).stroke(tint, style: style).opacity(0.35).rotationEffect(.degrees(-90))
            Circle().trim(from: 0, to: min(1, free)).stroke(tint, style: style).rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int((free * 100).rounded()))%")
                    .font(.system(size: (diameter * 0.22).rounded(), weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: free))
                Text("free").font(.system(size: max(10, (diameter * 0.13).rounded()), weight: .medium)).foregroundStyle(Palette.text3)
            }
        }
        .frame(width: diameter, height: diameter)
        .animation(.easeOut(duration: 0.25), value: afterCleanup)
        .accessibilityElement()
        .accessibilityLabel("\(Int((free * 100).rounded())) percent free")
    }
}

/// Disk use by scanned location. The same values appear in Disk Explorer as a list.
private struct UsageBar: View {
    @Environment(AppModel.self) private var model

    struct Segment: Identifiable {
        let id: String
        let name: String
        let size: Int64
        let color: Color
        let node: TreeNode?
    }

    var segments: [Segment] {
        guard let core = model.core else { return [] }
        let volume = model.volume
        var result = core.roots.enumerated()
            .filter { $0.element.coverage.volumeName == volume.name && $0.element.tree.allocatedSize > 0 }
            .map { index, root in
                Segment(id: root.tree.id, name: root.coverage.location.displayName, size: root.tree.allocatedSize,
                        color: Palette.seriesColor(index), node: root.tree)
            }
        let scanned = result.reduce(0) { $0 + $1.size }
        let other = volume.usedCapacity - scanned
        if other > 0 { result.append(Segment(id: "#other", name: "System and other", size: other, color: Palette.text3.opacity(0.55), node: nil)) }
        result.append(Segment(id: "#free", name: "Free", size: volume.availableCapacity, color: Palette.line, node: nil))
        return result
    }

    var body: some View {
        let segments = segments
        let total = max(1, segments.reduce(0) { $0 + $1.size })
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                let spacing: CGFloat = 2
                let available = geo.size.width - spacing * CGFloat(max(0, segments.count - 1))
                HStack(spacing: spacing) {
                    ForEach(segments) { segment in
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: max(2, available * CGFloat(segment.size) / CGFloat(total)))
                            .help("\(segment.name): \(Fmt.bytes(segment.size))")
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .frame(height: 12)
            .accessibilityElement()
            .accessibilityLabel("Disk use by folder. The same values are listed in Disk Explorer.")

            FlowLayout(spacing: 14, lineSpacing: 4) {
                ForEach(segments) { segment in
                    Button {
                        if let node = segment.node { model.explore(node) } else { model.go(.explorer) }
                    } label: {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 3).fill(segment.color).frame(width: 9, height: 9)
                            Text(segment.name).foregroundStyle(Palette.text2)
                            Text(Fmt.bytes(segment.size)).foregroundStyle(Palette.text3)
                        }
                        .font(.system(size: 12))
                        .frame(minHeight: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(segment.id == "#free")
                }
            }
        }
    }
}

private struct ContentBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: Icon.spark).foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Understanding contents").font(.system(size: 12, weight: .semibold))
                    Muted(model.scan.contentPaused ? "Paused" : "\(model.scan.contentDone.formatted()) of \(model.scan.contentTotal.formatted()) files")
                }
                ProgressBar(fraction: model.contentFraction, height: 4)
                if let note = model.systemLoad.explanation, !model.scan.contentPaused { Muted(verbatim: note, size: 11) }
            }
            Button(model.scan.contentPaused ? "Resume" : "Pause") { model.toggleContentPause() }.controlSize(.small)
            Button("Stop") { model.stopContentAnalysis() }.controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .card()
    }
}

struct NextCard: View {
    let icon: String
    let label: String?
    let title: String
    let detail: String
    let button: String
    /// Text above the button, as in a narrow column, whatever the width class.
    var stacked = false
    let action: () -> Void
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let compact = stacked || widthClass == .compact
        let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            HStack(spacing: 14) {
                IconBadge(symbol: icon, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    if let label { SectionLabel(verbatim: label) }
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Muted(verbatim: detail).fixedSize(horizontal: false, vertical: true)
                }
                .frame(minWidth: compact ? 0 : 200, alignment: .leading)
            }
            if !compact { Spacer(minLength: 0) }
            Button(button, action: action)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.leading, compact ? 54 : 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .surface(RoundedRectangle(cornerRadius: Radius.card, style: .continuous),
                 tint: LinearGradient(colors: [Palette.selection, Palette.selection.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing),
                 border: LinearGradient(colors: [Palette.accent.opacity(0.75), Palette.accent.opacity(0.3)], startPoint: .top, endPoint: .bottom))
    }
}

// MARK: - Findings

private struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        AdaptiveStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 0)
            trailing
        }
    }
}

private struct FindingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let summaries = ReviewArea.allCases.map(model.summary(for:))
        // Categories are labels, not space to reclaim, so they get no bar and do not set the scale.
        let largest = max(1, summaries.filter { $0.area != .categories }.map(\.size).max() ?? 1)
        let progress = model.reviewProgress
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "What we found") {
                HStack(spacing: 8) {
                    Muted("\(progress.done) of \(progress.total) reviewed")
                    ProgressBar(fraction: progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0, height: 4)
                        .frame(width: 64)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(summaries.enumerated()), id: \.element.id) { index, summary in
                    FindingRow(summary: summary,
                               fraction: summary.area == .categories ? nil : Double(summary.size) / Double(largest))
                    if index < summaries.count - 1 { Divider().overlay(Palette.line).padding(.leading, 64) }
                }
            }
            .cardList()
        }
    }
}

private struct FindingRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    let summary: AreaSummary
    let fraction: Double?
    @State private var hovering = false

    var body: some View {
        let compact = widthClass == .compact
        Button {
            model.go(summary.area.screen)
        } label: {
            HStack(spacing: compact ? 12 : 14) {
                IconBadge(symbol: summary.icon, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.title).font(.system(size: 13, weight: .semibold))
                    Muted(verbatim: summary.note)
                        .lineLimit(compact ? 3 : 2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if compact {
                        Pill(verbatim: summary.status, style: summary.statusStyle).padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 6) {
                    Text(summary.size > 0 ? Fmt.bytes(summary.size) : "—")
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                    if let fraction {
                        SizeBar(fraction: summary.size > 0 ? fraction : 0)
                    }
                }
                .frame(width: 84, alignment: .trailing)
                if !compact {
                    Pill(verbatim: summary.status, style: summary.statusStyle)
                        .frame(width: 108, alignment: .leading)
                }
                Image(systemName: Icon.chevron)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, compact ? 14 : 16)
            .padding(.vertical, 12)
            .frame(minHeight: 64)
            .background(hovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!summary.isAvailable)
        .opacity(summary.isAvailable ? 1 : 0.6)
        .onHover { hovering = $0 && summary.isAvailable }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct SizeBar: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(Palette.line)
            .frame(width: 84, height: 4)
            .overlay(alignment: .leading) {
                Capsule().fill(Brand.sweep(filling: fraction)).frame(width: fraction > 0 ? max(4, 84 * min(1, fraction)) : 0)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Largest files

private struct LargestFilesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let files = model.largestFiles
        if !files.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Largest files") {
                    HStack(spacing: 10) {
                        Muted("Size alone is not a reason to remove a file")
                        Button("Disk Explorer") { model.go(.explorer) }
                            .buttonStyle(.link)
                            .foregroundStyle(Palette.accentText)
                            .font(.system(size: 12))
                    }
                }
                VStack(spacing: 0) {
                    ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                        LargestFileRow(file: file)
                        if index < files.count - 1 { Divider().overlay(Palette.line).padding(.leading, 64) }
                    }
                }
                .cardList()
            }
        }
    }
}

private struct LargestFileRow: View {
    let file: FileRecord

    var body: some View {
        HStack(spacing: 14) {
            FilePreview(file: file, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Muted("\(Fmt.parent(file.path)) · Modified \(Fmt.relative(file.snapshot.modified))")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(Fmt.bytes(file.snapshot.allocatedSize)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            QuickLookButton(path: file.path)
            RevealButton(path: file.path)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 54)
    }
}

/// Wrapping horizontal layout for legends and chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: min(width, maxX), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
