import SwiftUI

/// The Overview before there are results: the disk at a glance, exactly what the next scan
/// covers, and one click to start it. Scanning only reads; changing folders opens the folder step.
struct ReadyView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass
    @State private var appeared = false

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if model.restoringSavedScan {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Muted("Opening your last scan and checking it against the disk…", size: 13)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .card()
                    }
                    ReadyHero(appeared: appeared)
                        .reveal(appeared, delay: 0)
                    if model.trashWaitingSize > 0 {
                        TrashWaitingCard()
                            .reveal(appeared, delay: 0.06)
                    }
                    ScanCoverage()
                        .reveal(appeared, delay: 0.12)
                    Promises()
                        .reveal(appeared, delay: 0.18)
                }
                .frame(maxWidth: 880)
                .padding(.horizontal, widthClass.pagePadding)
                .padding(.vertical, 28)
                // Centered in a tall window, scrolling in a short one.
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear { appeared = true }
    }
}

// MARK: - Hero

private struct ReadyHero: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let appeared: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 28) {
                    intro.frame(idealWidth: 360, maxWidth: .infinity, alignment: .leading)
                    gauge(stretches: false)
                }
                VStack(alignment: .leading, spacing: 22) {
                    intro
                    gauge(stretches: true)
                }
            }
            .padding(24)
            Divider().overlay(Palette.line)
            ScopeRow()
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
        }
        .surface(RoundedRectangle(cornerRadius: Radius.hero, style: .continuous),
                 tint: LinearGradient(colors: [Palette.selection, .clear], startPoint: .topLeading, endPoint: .center))
    }

    var intro: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(eyebrow, systemImage: model.lastScan == nil ? Icon.spark : Icon.history)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.tintText)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Palette.tintBackground, in: Capsule())
            Text(model.lastScan == nil ? "Ready when you are" : "Ready for a fresh scan")
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.5)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                if model.canStartScan {
                    Button("Scan Now") { model.startScan() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                    Button("Change Folders…") { model.beginNewScan() }
                } else {
                    Button("Choose Folders…") { model.beginNewScan() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
            .padding(.top, 6)
        }
    }

    var eyebrow: String {
        model.lastScan.map { String(localized: "Last scan \(Fmt.relative($0))") } ?? String(localized: "First scan")
    }

    var message: String {
        model.lastScan == nil
            ? String(localized: "See what fills your Mac, understand it in plain language, and choose what goes.")
            : String(localized: "Results are kept only while the app is open. Scan again to see what fills your Mac and choose what goes.")
    }

    /// The same ring and figures as the Overview's storage card, so the two states read alike.
    /// Stacked under the intro, the panel spans the card.
    func gauge(stretches: Bool) -> some View {
        let volume = model.volume
        let total = Double(max(1, volume.totalCapacity))
        let free = Double(volume.availableCapacity) / total
        return HStack(spacing: 16) {
            // The lighter arc (free plus what Trash holds) shows at once; the ring fills up to it.
            FreeRing(free: appeared || reduceMotion ? free : 0,
                     afterCleanup: Double(volume.availableCapacity + model.trashWaitingSize) / total,
                     isLow: volume.isLow, diameter: 104, lineWidth: 11)
                .animation(.easeOut(duration: 0.7).delay(0.05), value: appeared)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    SectionLabel(verbatim: volume.name)
                    if volume.isLow { Pill(text: "Low on space", style: .warn) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Fmt.bytes(volume.availableCapacity))
                        .font(.system(size: 24, weight: .bold))
                        .tracking(-0.4)
                        .monospacedDigit()
                    Text("free").font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.text2)
                }
                Muted("of \(Fmt.bytes(volume.totalCapacity))")
                Muted("\(Fmt.bytes(volume.usedCapacity)) used")
            }
        }
        .fixedSize()
        .padding(16)
        .frame(maxWidth: stretches ? .infinity : nil, alignment: .leading)
        .inset()
        .accessibilityElement(children: .combine)
    }
}

/// The folders and caches the next scan reads, as chosen in the folder step.
private struct ScopeRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let folders = model.folders.filter(\.isOn)
        AdaptiveStack(alignment: .top, spacing: 12) {
            SectionLabel(text: "Next scan covers").padding(.top, 5)
            if folders.isEmpty && !model.includeAppCaches {
                Muted("No folders chosen yet.").padding(.top, 4)
            } else {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(folders) { folder in
                        ScopeChip(icon: folder.isVolume ? Icon.disk : Icon.folder, title: folder.name)
                            .help(Fmt.path(folder.path))
                    }
                    if model.includeAppCaches {
                        ScopeChip(icon: Icon.caches, title: "App caches")
                            .help("Known cache locations in ~/Library, measured by reviewed rules")
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct ScopeChip: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 12)).foregroundStyle(Palette.text2)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .inset(Capsule())
    }
}

// MARK: - Trash

private struct TrashWaitingCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        AdaptiveStack(spacing: 14) {
            HStack(spacing: 14) {
                IconBadge(symbol: Icon.trash)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Fmt.bytes(model.trashWaitingSize)) from earlier cleanups is in Trash")
                        .font(.system(size: 13, weight: .semibold))
                    Muted("You can put it back from History until Trash is emptied.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Button("View History") { model.go(.history) }
                .padding(.leading, widthClass == .compact ? 50 : 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .card()
    }
}

// MARK: - Coverage

/// What a scan produces, one tile per screen it fills in. Information only: the screens
/// open once there are results.
private struct ScanCoverage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.widthClass) private var widthClass

    struct Item: Identifiable {
        let screen: Screen
        let detail: String
        var isOff = false
        var id: Screen { screen }
    }

    var items: [Item] {
        [Item(screen: .explorer, detail: "What fills your Mac, folder by folder."),
         Item(screen: .duplicates, detail: "Exact copies, compared byte for byte. One always stays."),
         Item(screen: .similar, detail: "Edited, resized or re-saved look-alikes, side by side.", isOff: !model.contentAnalysis),
         Item(screen: .categories, detail: "Screenshots, receipts and installers, labeled on this Mac."),
         Item(screen: .caches, detail: "Files apps rebuild when needed, found by reviewed rules.", isOff: !model.includeAppCaches),
         Item(screen: .largeFiles, detail: "Big files you may have forgotten about.")]
    }

    var body: some View {
        let items = items
        let columns = widthClass == .compact ? 2 : 3
        VStack(alignment: .leading, spacing: 10) {
            Text("Each scan looks for").font(.system(size: 13, weight: .semibold))
            VStack(spacing: 12) {
                ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                    // Fixed vertically so every tile in a row takes the tallest one's height.
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(items[start..<min(start + columns, items.count)]) { item in
                            CoverageTile(item: item)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct CoverageTile: View {
    let item: ScanCoverage.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                IconBadge(symbol: item.screen.icon, size: 30)
                Spacer(minLength: 4)
                if item.isOff {
                    Pill(text: "Off").help("Turned off for the next scan. Choose Change Folders… to turn it on.")
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.screen.title).font(.system(size: 13, weight: .semibold))
                Muted(verbatim: item.detail).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surface(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Promises

private struct Promises: View {
    var body: some View {
        AdaptiveStack(alignment: .top, spacing: 20) {
            promise(Icon.lock, "Private by design", "Scans and AI run on this Mac.")
            promise(Icon.shield, "You stay in charge", "Scanning only reads.")
            promise(Icon.restore, "Easy to undo", "Files go to Trash first.")
        }
        .padding(.horizontal, 4)
    }

    func promise(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(Palette.accent)
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Muted(verbatim: detail, size: 11)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Entrance

/// Fades a section in and lifts it into place; Reduce Motion keeps only the fade.
private struct Reveal: ViewModifier {
    let shown: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 12)
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.55).delay(delay), value: shown)
    }
}

private extension View {
    func reveal(_ shown: Bool, delay: Double) -> some View { modifier(Reveal(shown: shown, delay: delay)) }
}
