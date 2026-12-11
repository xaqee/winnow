import Domain
import LocalModel
import SwiftUI

struct CategoriesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    private let columns = [GridItem(.adaptive(minimum: 190), spacing: 8)]

    static func icon(_ category: CategoryID) -> String {
        switch category {
        case .screenshots: "camera.viewfinder"
        case .receipts: "doc.text"
        case .scans: "doc.viewfinder"
        case .photos: "camera"
        case .workDocuments: "briefcase"
        case .installers: "shippingbox"
        case .archives: "archivebox"
        case .videos: "film"
        }
    }

    var body: some View {
        let counts = model.categoryCounts
        let rows = model.categoryQuery != nil ? model.queryMatches : model.files(in: model.selectedCategory)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PhraseSearch()
                if model.isContentAnalyzing {
                    Note(text: "Still reading contents on this Mac (\(Int(model.contentFraction * 100))%). Categories from names and file types are shown until it finishes.",
                         style: .calm, icon: Icon.spark)
                }
                if widthClass == .wide {
                    // Categories as a list beside the files, so neither has to scroll past the other.
                    HStack(alignment: .top, spacing: 20) {
                        GlassEffectContainer(spacing: 4) {
                            VStack(spacing: 8) {
                                ForEach(CategoryID.allCases, id: \.self) { category in
                                    chip(category, count: counts[category])
                                }
                            }
                        }
                        .frame(width: 280)
                        files(rows)
                    }
                } else {
                    if widthClass == .compact {
                        // One scrolling row keeps the file list in view on a narrow screen.
                        ScrollView(.horizontal) {
                            GlassEffectContainer(spacing: 3) {
                                HStack(spacing: 6) {
                                    ForEach(CategoryID.allCases, id: \.self) { category in
                                        compactChip(category, count: counts[category])
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .scrollIndicators(.hidden)
                    } else {
                        GlassEffectContainer(spacing: 4) {
                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(CategoryID.allCases, id: \.self) { category in
                                    chip(category, count: counts[category])
                                }
                            }
                        }
                    }
                    files(rows)
                }
            }
            .frame(maxWidth: widthClass.contentMaxWidth)
            .padding(.horizontal, widthClass.pagePadding)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if (counts[model.selectedCategory]?.count ?? 0) == 0,
               let first = CategoryID.allCases.first(where: { (counts[$0]?.count ?? 0) > 0 }) {
                model.selectedCategory = first
            }
        }
    }

    /// The selected category's files, with what the labels are based on.
    func files(_ rows: [CategoryPrediction]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            AdaptiveStack(spacing: 8) {
                Text(model.categoryQuery?.summary ?? model.selectedCategory.title).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                Muted("\(model.categoriesUseContents ? "Using file contents" : "Using names and file types only"). Groups overlap")
                SortMenu(sort: Binding(get: { model.categorySort }, set: { model.categorySort = $0 }))
            }
            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, prediction in
                    CategoryRow(prediction: prediction)
                    if index < rows.count - 1 { Divider().overlay(Palette.line) }
                }
                if rows.isEmpty {
                    Muted(model.isSearching ? "Nothing in this category matches “\(model.searchText)”." : "Nothing in this category.")
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .cardList()
            Muted("A category is only a label. It is never a reason to delete, and your files stay where they are.")
        }
    }

    func compactChip(_ category: CategoryID, count: CategoryCount?) -> some View {
        let selected = model.selectedCategory == category && model.categoryQuery == nil
        return Button {
            model.categoryQuery = nil
            model.selectedCategory = category
        } label: {
            HStack(spacing: 6) {
                Image(systemName: Self.icon(category)).foregroundStyle(Palette.accent)
                Text(category.title).font(.system(size: 12, weight: .semibold))
                Text((count?.count ?? 0).formatted()).font(.system(size: 11)).foregroundStyle(Palette.text3).monospacedDigit()
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .surface(Capsule(), tint: selected ? Palette.selection : .clear, border: selected ? Palette.accent : nil, interactive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(category.title), \(Fmt.count("^[\(count?.count ?? 0) file](inflect: true)"))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    func chip(_ category: CategoryID, count: CategoryCount?) -> some View {
        let selected = model.selectedCategory == category && model.categoryQuery == nil
        return Button {
            model.categoryQuery = nil
            model.selectedCategory = category
        } label: {
            HStack(spacing: 10) {
                IconBadge(symbol: Self.icon(category), size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(category.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Muted("\(Fmt.count("^[\(count?.count ?? 0) file](inflect: true)")) · \(Fmt.bytes(count?.size ?? 0))")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .surface(RoundedRectangle(cornerRadius: 12, style: .continuous),
                     tint: selected ? Palette.selection : .clear, border: selected ? Palette.accent : nil, interactive: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct CategoryRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    @State private var explaining = false
    let prediction: CategoryPrediction

    var body: some View {
        let decision = model.categoryDecisions[model.decisionKey(prediction)]
        let compact = widthClass == .compact
        HStack(alignment: compact ? .top : .center, spacing: 11) {
            FilePreview(file: prediction.file, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(prediction.file.name).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(decision == .rejected ? Palette.text3 : Palette.text)
                Muted("\(prediction.evidence) · \(Fmt.parent(prediction.file.path))").lineLimit(1).truncationMode(.middle)
                if compact {
                    FlowLayout(spacing: 6, lineSpacing: 6) { details(decision) }.padding(.top, 4)
                }
            }
            Spacer(minLength: 8)
            if !compact { details(decision) }
            if model.useLocalModel {
                Button {
                    explaining = true
                    model.explain(prediction)
                } label: { Image(systemName: "questionmark.bubble") }
                    .buttonStyle(.borderless)
                    .help("Why this label?")
                    .accessibilityLabel("Why this label?")
                    .popover(isPresented: Binding(get: { explaining }, set: { explaining = $0 })) {
                        Text(model.explanations[prediction.id] ?? "Thinking on this Mac…")
                            .font(.system(size: 12))
                            .frame(width: 280, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(14)
                    }
            }
            QuickLookButton(path: prediction.file.path)
            RevealButton(path: prediction.file.path)
        }
        .font(.system(size: 13))
        .padding(.horizontal, compact ? 14 : 16)
        .padding(.vertical, 9)
        .frame(minHeight: 56)
        .opacity(decision == .rejected ? 0.6 : 1)
        .contextMenu { FileContextMenu(path: prediction.file.path) }
    }

    /// Size, confidence and the confirm controls: trailing in a row, wrapped below when compact.
    @ViewBuilder
    func details(_ decision: CategoryDecision?) -> some View {
        Muted(verbatim: Fmt.bytes(prediction.file.size))
        Pill(verbatim: decision == .confirmed ? String(localized: "Confirmed") : prediction.band.title,
             style: decision == .confirmed || prediction.band >= .strong ? .ok : .neutral)
        if prediction.needsConfirmation && decision == nil {
            Button("Correct") { model.setCategoryDecision(.confirmed, for: prediction) }.controlSize(.small)
            Button("Not Correct") { model.setCategoryDecision(.rejected, for: prediction) }.controlSize(.small)
        } else if decision != nil {
            Button("Undo") { model.setCategoryDecision(nil, for: prediction) }.controlSize(.small).buttonStyle(.borderless)
        }
    }
}

/// "receipts from 2024": a phrase turned into a filter by the keyword parser, or by the on-device
/// model when the user turned it on. The filter is validated; it only narrows what is shown.
private struct PhraseSearch: View {
    @Environment(AppModel.self) private var model
    @State private var phrase = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "text.magnifyingglass").foregroundStyle(Palette.accent)
                TextField("Describe what you are looking for, like “receipts from 2024”", text: $phrase)
                    .textFieldStyle(.plain)
                    .onSubmit { model.searchCategories(phrase) }
                if model.interpretingQuery {
                    ProgressView().controlSize(.small)
                } else if model.categoryQuery != nil || !phrase.isEmpty {
                    Button {
                        phrase = ""
                        model.categoryQuery = nil
                    } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Palette.text3)
                        .help("Clear Search")
                        .accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .surface(Capsule())
            if let query = model.categoryQuery {
                Muted("Showing \(query.summary) · understood \(query.source == .onDeviceModel ? "by the on-device model" : "from keywords")", size: 11)
            }
        }
    }
}
