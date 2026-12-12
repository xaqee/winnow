import Domain
import NativeIntegration
import SwiftUI

struct ExplorerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 10, alignment: .top)]

    var body: some View {
        let stack = model.explorerStack
        let current = stack.last
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Breadcrumbs(stack: stack)
                if let current {
                    Treemap(node: current, baseColorIndex: baseColor(current))
                        .frame(height: treemapHeight)
                        .cardList()
                    if widthClass == .wide {
                        // The list fills the width; the details keep a readable column beside it.
                        HStack(alignment: .top, spacing: 12) {
                            ChildList(node: current, baseColorIndex: baseColor(current))
                            Inspector(node: model.explorerSelection ?? current).frame(width: 400)
                        }
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                            ChildList(node: current, baseColorIndex: baseColor(current))
                            Inspector(node: model.explorerSelection ?? current)
                        }
                    }
                }
            }
            .frame(maxWidth: widthClass.contentMaxWidth)
            .padding(.horizontal, widthClass.pagePadding)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
    }

    var treemapHeight: CGFloat {
        switch widthClass {
        case .compact: 240
        case .regular: 330
        case .wide: 440
        }
    }

    /// Below the top level, every cell inherits its location's color.
    func baseColor(_ node: TreeNode) -> Int? {
        guard model.explorerStack.count > 1 else { return nil }
        return model.colorIndex(forRoot: model.explorerStack[1].id)
    }
}

private struct Breadcrumbs: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    let stack: [TreeNode]

    var body: some View {
        HStack(spacing: 6) {
            if stack.count > 1 {
                Button {
                    model.popExplorer(to: stack.count - 2)
                } label: {
                    Label("Back", systemImage: Icon.back)
                }
                .keyboardShortcut("[", modifiers: .command)
            }
            ForEach(Array(stack.enumerated()), id: \.element.id) { index, node in
                if index > 0 { Image(systemName: Icon.chevron).font(.system(size: 10)).foregroundStyle(Palette.text3) }
                if index == stack.count - 1 {
                    Text(node.name).font(.system(size: 13, weight: .semibold))
                } else {
                    Button(node.name) { model.popExplorer(to: index) }.buttonStyle(.link).foregroundStyle(Palette.accentText)
                }
            }
            Spacer(minLength: 8)
            if let node = stack.last {
                Muted(verbatim: widthClass == .compact ? Fmt.bytes(node.allocatedSize) : String(localized: "\(Fmt.bytes(node.allocatedSize)) on disk"))
                    .fixedSize()
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(minHeight: 30)
        // Navigation, so it floats as a glass capsule over the page.
        .padding(.leading, stack.count > 1 ? 5 : 14)
        .padding(.trailing, 14)
        .padding(.vertical, 4)
        .glassEffect(.regular, in: Capsule())
    }
}

struct Treemap: View {
    @Environment(AppModel.self) private var model
    let node: TreeNode
    let baseColorIndex: Int?

    struct Cell: Identifiable {
        let node: TreeNode
        let rect: CGRect
        let color: Color
        var id: String { node.id }
    }

    func cells(in size: CGSize) -> [Cell] {
        let children = Array(node.children.filter { $0.allocatedSize > 0 }.prefix(60))
        let rects = SquarifiedLayout.layout(children.map { Double($0.allocatedSize) }, in: CGRect(origin: .zero, size: size))
        return zip(children, rects).enumerated().map { index, pair in
            Cell(node: pair.0, rect: pair.1, color: color(for: pair.0, index: index))
        }
    }

    func color(for child: TreeNode, index: Int) -> Color {
        switch child.kind {
        case .outsideScan, .unreadable, .protectedPackage, .otherVolume: return Palette.text3.opacity(0.45)
        case .smallerItems: return (baseColorIndex.map(Palette.seriesColor) ?? Palette.text3).opacity(0.45)
        default:
            if let baseColorIndex { return Palette.seriesColor(baseColorIndex).opacity(0.95 - Double(index % 5) * 0.12) }
            return Palette.seriesColor(model.colorIndex(forRoot: child.id))
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(cells(in: geo.size)) { cell in
                    TreemapCell(cell: cell, selected: model.explorerSelection?.id == cell.node.id)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Treemap of \(node.name). The list below has the same values.")
    }
}

private struct TreemapCell: View {
    @Environment(AppModel.self) private var model
    let cell: Treemap.Cell
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        let rect = cell.rect.insetBy(dx: 1, dy: 1)
        Button {
            model.drill(cell.node)
        } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(cell.color)
                    .brightness(hovering ? 0.06 : 0)
                if rect.width > 64 && rect.height > 34 {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(cell.node.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        Text(Fmt.bytes(cell.node.allocatedSize)).font(.system(size: 11)).opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .padding(6)
                }
                if selected {
                    RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Palette.text, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: max(0, rect.width), height: max(0, rect.height))
        .offset(x: rect.minX, y: rect.minY)
        .onHover { hovering = $0 }
        .help("\(cell.node.name): \(Fmt.bytes(cell.node.allocatedSize))")
        .accessibilityLabel("\(cell.node.name), \(Fmt.bytes(cell.node.allocatedSize))")
        .accessibilityHint(cell.node.isDrillable ? "Opens this folder" : "Shows details")
    }
}

private struct ChildList: View {
    @Environment(AppModel.self) private var model
    let node: TreeNode
    let baseColorIndex: Int?

    var body: some View {
        let children = Array(model.explorerChildren(of: node).prefix(200))
        VStack(spacing: 0) {
            HStack {
                Muted(verbatim: model.isSearching ? String(localized: "\(Fmt.count("^[\(children.count) match](inflect: true)")) here") : Fmt.count("^[\(node.children.count) item](inflect: true)"), size: 11)
                Spacer()
                SortMenu(sort: Binding(get: { model.explorerSort }, set: { model.explorerSort = $0 }))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            Divider().overlay(Palette.line)
            ForEach(Array(children.enumerated()), id: \.element.id) { index, child in
                Button {
                    model.drill(child)
                } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3).fill(dotColor(child, index)).frame(width: 9, height: 9)
                        Text(child.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Muted(verbatim: child.kind == .protectedPackage ? String(localized: "Not measured") : Fmt.bytes(child.allocatedSize))
                        if child.isDrillable {
                            Image(systemName: Icon.chevron).font(.system(size: 10)).foregroundStyle(Palette.text3)
                        }
                    }
                    .font(.system(size: 12))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(model.explorerSelection?.id == child.id ? Palette.selection : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if let path = child.path {
                        FileContextMenu(path: path, excludeFolder: child.kind == .file ? nil : path)
                    }
                }
                if index < children.count - 1 { Divider().overlay(Palette.line) }
            }
            if children.isEmpty {
                Muted(model.isSearching ? "Nothing here matches “\(model.searchText)”." : "Nothing inside, or it could not be read.").padding(14)
            }
        }
        .cardList()
    }

    func dotColor(_ child: TreeNode, _ index: Int) -> Color {
        switch child.kind {
        case .outsideScan, .unreadable, .protectedPackage, .otherVolume, .smallerItems: Palette.text3.opacity(0.5)
        default: baseColorIndex.map(Palette.seriesColor) ?? Palette.seriesColor(model.colorIndex(forRoot: child.id))
        }
    }
}

private struct Inspector: View {
    let node: TreeNode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(node.name).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                Spacer()
                if let path = node.path {
                    Button("Reveal in Finder") { Finder.reveal([path]) }.controlSize(.small)
                }
            }
            Text(KnownLocations.explanation(for: node))
                .font(.system(size: 12))
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                ForEach(rows, id: \.0) { key, value in
                    GridRow {
                        Muted(verbatim: key)
                        Text(value).font(.system(size: 12)).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    var rows: [(String, String)] {
        var rows: [(String, String)] = []
        rows.append(("Kind", KnownLocations.kindName(node.kind)))
        if node.kind != .protectedPackage {
            rows.append(("On disk", Fmt.bytes(node.allocatedSize)))
            if node.logicalSize != node.allocatedSize { rows.append(("Content size", Fmt.bytes(node.logicalSize))) }
        }
        if node.kind != .file && node.fileCount > 0 { rows.append(("Files", node.fileCount.formatted())) }
        if let modified = node.modified { rows.append(("Last changed", Fmt.relative(modified))) }
        if node.unreadableCount > 0 { rows.append(("Unreadable", Fmt.count("^[\(node.unreadableCount) item](inflect: true)"))) }
        if let path = node.path { rows.append(("Location", Fmt.path(path))) }
        return rows
    }
}

enum KnownLocations {
    static func kindName(_ kind: TreeNode.Kind) -> String {
        switch kind {
        case .volume: String(localized: "Drive")
        case .folder: String(localized: "Folder")
        case .file: String(localized: "File")
        case .package: String(localized: "Package (opened as one item)")
        case .protectedPackage: String(localized: "Managed library")
        case .smallerItems: String(localized: "Smaller files, grouped")
        case .outsideScan: String(localized: "Outside the scan")
        case .otherVolume: String(localized: "Another drive")
        case .unreadable: String(localized: "Could not be read")
        }
    }

    static func explanation(for node: TreeNode) -> String {
        switch node.kind {
        case .outsideScan:
            return String(localized: "System files, apps, other users and folders you did not choose. macOS manages much of this space. It is never treated as junk.")
        case .protectedPackage:
            return String(localized: "A library managed by its app (such as Photos or Music). Winnow does not open it. Manage it from its own app.")
        case .package:
            return String(localized: "Apps and documents stored as packages are measured as one item. Winnow never removes files from inside them.")
        case .smallerItems:
            return String(localized: "Files under 512 KB, grouped to keep the map readable.")
        case .unreadable:
            return String(localized: "macOS did not allow this folder to be read, so its size is unknown.")
        case .otherVolume:
            return String(localized: "A different drive mounted here. Add it as its own location to scan it.")
        case .volume:
            return String(localized: "Your scanned locations. Sizes are the space used on disk.")
        case .file:
            return node.modified.map { String(localized: "Last changed \(Fmt.relative($0)).") } ?? String(localized: "Last changed at an unknown time.")
        case .folder:
            let name = node.name
            if let known = folderNotes[name] { return known }
            return String(localized: "\(Fmt.count("^[\(node.fileCount) file](inflect: true)")) inside. Open it to see what takes the most space.")
        }
    }

    static let folderNotes: [String: String] = [
        "Downloads": "Files you saved from the web, mail and messages. Old installers and archives here are often no longer needed.",
        "Desktop": "Files on your desktop. Screenshots tend to collect here.",
        "Documents": "Your documents. Winnow only suggests removing verified identical copies or files you pick.",
        "Pictures": "Pictures and photo exports. A Photos library inside is measured by Photos, not opened here.",
        "Movies": "Videos and screen recordings, often the largest files on a Mac.",
        "Music": "Music and audio files. The Music library is managed by the Music app.",
        "DerivedData": "Xcode build data. Xcode rebuilds it when you build again.",
        "node_modules": "Packages installed for a JavaScript project. The project can reinstall them, but they are not treated as junk.",
    ]
}

/// Squarified treemap layout (Bruls, Huizing, van Wijk).
enum SquarifiedLayout {
    static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        let total = values.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return values.map { _ in .zero } }
        let scale = Double(rect.width * rect.height) / total
        let areas = values.map { $0 * scale }
        var result = [CGRect](repeating: .zero, count: values.count)
        var remaining = rect
        var start = 0
        while start < areas.count {
            let side = Double(min(remaining.width, remaining.height))
            var end = start + 1
            var sum = areas[start]
            var best = worst(areas[start..<end], sum: sum, side: side)
            while end < areas.count {
                let candidateSum = sum + areas[end]
                let candidate = worst(areas[start...end], sum: candidateSum, side: side)
                if candidate > best { break }
                sum = candidateSum
                best = candidate
                end += 1
            }
            if remaining.width >= remaining.height {
                let width = CGFloat(sum / Double(remaining.height))
                var y = remaining.minY
                for i in start..<end {
                    let height = CGFloat(areas[i]) / width
                    result[i] = CGRect(x: remaining.minX, y: y, width: width, height: height)
                    y += height
                }
                remaining = CGRect(x: remaining.minX + width, y: remaining.minY, width: max(0, remaining.width - width), height: remaining.height)
            } else {
                let height = CGFloat(sum / Double(remaining.width))
                var x = remaining.minX
                for i in start..<end {
                    let width = CGFloat(areas[i]) / height
                    result[i] = CGRect(x: x, y: remaining.minY, width: width, height: height)
                    x += width
                }
                remaining = CGRect(x: remaining.minX, y: remaining.minY + height, width: remaining.width, height: max(0, remaining.height - height))
            }
            start = end
        }
        return result
    }

    static func worst(_ row: ArraySlice<Double>, sum: Double, side: Double) -> Double {
        guard let maxValue = row.max(), let minValue = row.min(), sum > 0, minValue > 0 else { return .infinity }
        let s2 = side * side, sum2 = sum * sum
        return max(s2 * maxValue / sum2, sum2 / (s2 * minValue))
    }
}
