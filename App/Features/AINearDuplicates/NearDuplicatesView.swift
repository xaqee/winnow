import Domain
import SwiftUI

struct NearDuplicatesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let pairs = model.nearPairs.filter { model.matchesSearch($0.a.path) || model.matchesSearch($0.b.path) }
        if let pair = pairs.first(where: { $0.id == model.currentPair?.id }) ?? pairs.first {
            let layout = widthClass == .compact ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                ReviewQueue(items: pairs, currentID: pair.id, seen: model.seenPairs,
                            progressLabel: "\(pairs.filter { model.seenPairs.contains($0.id) }.count) of \(pairs.count) compared",
                            title: { $0.a.name },
                            meta: { "\(Self.mediaName($0.media)) · \(Self.relationshipTitle($0.relationship))" },
                            preview: \.a,
                            select: model.openPair)
                ScrollView {
                    PairDetail(pair: pair, isFirst: pairs.first?.id == pair.id, isLast: pairs.last?.id == pair.id)
                        .frame(maxWidth: widthClass == .wide ? 1100 : 720)
                        .padding(.horizontal, widthClass.pagePadding)
                        .padding(.vertical, 22)
                        .frame(maxWidth: .infinity)
                }
            }
            .onAppear { model.openPair(pair.id) }
        } else if !model.scan.contentEnabled {
            EmptyState(symbol: Icon.spark, title: "Content understanding is off",
                       message: "Turn on “Understand what is inside files” and scan again to find edited, resized or re-saved copies. It runs on this Mac.",
                       action: ("New Scan…", { model.beginNewScan() }))
        } else if model.isContentAnalyzing {
            VStack(spacing: 12) {
                EmptyState(symbol: Icon.spark, title: "Still comparing contents",
                           message: "\(model.scan.contentDone.formatted()) of \(model.scan.contentTotal.formatted()) files analyzed on this Mac.")
                ProgressBar(fraction: model.contentFraction).frame(maxWidth: 240)
            }
        } else if model.isSearching && !model.nearPairs.isEmpty {
            EmptyState(symbol: "magnifyingglass", title: "No matches", message: "No similar files match “\(model.searchText)”.")
        } else {
            EmptyState(symbol: Icon.check, title: "No similar files left", message: "Nothing here needs comparing.")
        }
    }

    static func mediaName(_ media: MediaKind) -> String {
        switch media {
        case .image: String(localized: "Picture")
        case .document: String(localized: "Document")
        case .video: String(localized: "Video")
        }
    }

    static func relationshipTitle(_ relationship: SimilarityRelationship) -> String {
        switch relationship {
        case .likelyCopy: String(localized: "Likely the same")
        case .editedVersion: String(localized: "Edited version")
        case .related: String(localized: "Related, not a copy")
        }
    }
}

private struct PairDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    let pair: NearDuplicatePair
    let isFirst: Bool
    let isLast: Bool
    @State private var showEvidence = false

    private let columns = [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)]

    var title: String {
        switch (pair.media, pair.relationship) {
        case (_, .related): (pair.media == .document ? String(localized: "Related documents") : String(localized: "Related files"))
        case (.image, _): String(localized: "Similar pictures")
        case (.document, .likelyCopy): String(localized: "Same document, saved twice")
        case (.document, _): String(localized: "Two versions of a document")
        case (.video, _): String(localized: "Likely the same video")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AdaptiveStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 19, weight: .bold)).tracking(-0.2)
                    Muted(verbatim: pair.coverage)
                }
                Spacer(minLength: 0)
                Pill(verbatim: NearDuplicatesView.relationshipTitle(pair.relationship),
                     style: pair.relationship == .likelyCopy ? .accent : (pair.relationship == .editedVersion ? .warn : .neutral))
            }
            Note(verbatim: pair.limitation)

            LazyVGrid(columns: columns, spacing: 12) {
                side(pair.a, facts: pair.aFacts)
                side(pair.b, facts: pair.bFacts)
            }

            VStack(spacing: 0) {
                DiffRow(label: "What differs", a: pair.a.name, b: pair.b.name, header: true, differs: false)
                ForEach(pair.differences, id: \.label) { difference in
                    Divider().overlay(Palette.line)
                    DiffRow(label: difference.label, a: difference.a, b: difference.b, header: false, differs: difference.differs)
                }
            }
            .cardList()

            DisclosureGroup("How this was found", isExpanded: $showEvidence) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(pair.evidence, id: \.self) { Muted(verbatim: "• " + $0) }
                    Muted("Analysis: \(pair.analysisRevision), on this Mac. A similarity is never proof that files are interchangeable.")
                }
                .padding(.top, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 12))

            if pair.isActionable {
                SectionLabel(text: "Your decision")
                // One column per choice when there is room, so the three never leave a gap.
                let choiceColumns = widthClass == .wide
                    ? Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3)
                    : [GridItem(.adaptive(minimum: 180), spacing: 8, alignment: .top)]
                GlassEffectContainer(spacing: 4) {
                    LazyVGrid(columns: choiceColumns, spacing: 8) {
                        option(.keepBoth, title: "Keep both", detail: "Nothing changes")
                        option(.trashA, title: "Move \(pair.a.name) to Trash", detail: "Keep \(pair.b.name)")
                        option(.trashB, title: "Move \(pair.b.name) to Trash", detail: "Keep \(pair.a.name)")
                    }
                }
            }

            HStack {
                Button("Previous") { model.advancePair(by: -1) }.disabled(isFirst)
                Spacer()
                Button(isLast ? "Finish Review" : "Next Pair") { model.advancePair(by: 1) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    func side(_ file: FileRecord, facts: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { model.quickLook(file.path) } label: {
                // Larger previews on a wide screen need more pixels to stay sharp.
                FileThumbnail(path: file.path, maxPixel: widthClass == .wide ? 840 : 420)
                    .aspectRatio(16 / 8.5, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
            }
            .buttonStyle(.plain)
            .help("Quick Look")
            HStack {
                Text(file.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer()
                RevealButton(path: file.path)
            }
            Muted("\(facts) · \(Fmt.bytes(file.size))").lineLimit(1)
            Muted(verbatim: Fmt.parent(file.path), size: 11).lineLimit(1).truncationMode(.head)
        }
    }

    func option(_ decision: NearDecision, title: String, detail: String) -> some View {
        let selected = model.decision(for: pair) == decision
        return Button {
            model.decide(decision, for: pair)
        } label: {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Palette.accent : Palette.text3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Muted(verbatim: detail, size: 11).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(RoundedRectangle(cornerRadius: 12, style: .continuous),
                     tint: selected ? Palette.selection : .clear, border: selected ? Palette.accent : nil, interactive: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct DiffRow: View {
    let label: String
    let a: String
    let b: String
    let header: Bool
    let differs: Bool

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10) {
            GridRow {
                Text(label).foregroundStyle(Palette.text3).frame(minWidth: 90, maxWidth: .infinity, alignment: .leading)
                Text(a).fontWeight(differs ? .semibold : .regular).frame(maxWidth: .infinity, alignment: .leading)
                Text(b).fontWeight(differs ? .semibold : .regular).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: header ? 11 : 12, weight: header ? .semibold : .regular))
        .foregroundStyle(header ? Palette.text3 : Palette.text)
        .lineLimit(2)
        .truncationMode(.middle)
        .padding(.horizontal, 10)
        .padding(.vertical, header ? 7 : 8)
        .background(differs ? Palette.warnBackground.opacity(0.6) : .clear)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(differs ? "\(label) differs: \(a), versus \(b)" : "\(label): \(a), \(b)")
    }
}
