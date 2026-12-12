import AppKit
import Domain
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Surfaces
//
// Cards, tiles, chips and floating controls are Liquid Glass over the window backdrop. Panels
// nested in glass are quiet fills (`inset()`), because glass on glass muddies both. Buttons keep
// the bordered styles: on macOS 27.0.1 the glass button styles look disabled in an inactive window.

/// The colorful field the window sits on. Soft radial glows over a light or deep-plum base, drawn with
/// gradients rather than blur filters so it costs nothing to redraw. Opaque, so it can stand in
/// for a window background. Reduce Transparency gets the plain canvas.
struct WindowBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Palette.canvas
        } else {
            GeometryReader { geo in
                let size = geo.size
                let reach = max(size.width, size.height)
                ZStack {
                    LinearGradient(colors: [Backdrop.baseTop, Backdrop.baseBottom], startPoint: .top, endPoint: .bottom)
                    glow(Backdrop.glowMagenta, at: UnitPoint(x: 0.08, y: 0.02), radius: reach * 0.62)
                    glow(Backdrop.glowOrange, at: UnitPoint(x: 0.95, y: 0.12), radius: reach * 0.55)
                    glow(Backdrop.glowPlum, at: UnitPoint(x: 0.82, y: 0.98), radius: reach * 0.6)
                    glow(Backdrop.glowCoral, at: UnitPoint(x: 0.1, y: 0.95), radius: reach * 0.48)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func glow(_ color: Color, at center: UnitPoint, radius: CGFloat) -> some View {
        RadialGradient(colors: [color, color.opacity(0)], center: center, startRadius: 0, endRadius: radius)
    }
}

/// A card, tile or chip on a page: Liquid Glass in the given shape, with an optional tint and
/// border laid over the glass. Interactive glass responds to the pointer, for surfaces that are
/// buttons. The shape becomes the container shape, so panes nested in it with `inset()` stay
/// concentric. The system adapts the glass for Reduce Transparency and Increase Contrast.
struct SurfaceModifier<S: RoundedRectangularShape>: ViewModifier {
    let shape: S
    var tint: AnyShapeStyle? = nil
    var border: AnyShapeStyle? = nil
    var interactive = false

    func body(content: Content) -> some View {
        content
            .background { if let tint { shape.fill(tint) } }
            .overlay { if let border { shape.strokeBorder(border, lineWidth: 1) } }
            .glassEffect(.regular.interactive(interactive), in: shape)
            .containerShape(shape)
    }
}

/// An edge-to-edge region beside the page, such as the review queue column.
struct PaneModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.background {
            if reduceTransparency { Palette.raised } else { Rectangle().fill(.thinMaterial) }
        }
    }
}

extension View {
    func surface<S: RoundedRectangularShape>(_ shape: S, tint: (some ShapeStyle)? = Color?.none,
                                              border: (some ShapeStyle)? = Color?.none, interactive: Bool = false) -> some View {
        modifier(SurfaceModifier(shape: shape, tint: tint.map(AnyShapeStyle.init), border: border.map(AnyShapeStyle.init),
                                 interactive: interactive))
    }

    /// A pane nested in a card or the sidebar: a quiet fill whose corners are concentric with
    /// its container's, never tighter than `Radius.nestedMinimum`.
    func inset() -> some View {
        background(Surface.well, in: ConcentricRectangle(corners: .concentric(minimum: .fixed(Radius.nestedMinimum)), isUniform: true))
    }

    /// A nested pane with a shape of its own, such as a capsule chip.
    func inset(_ shape: some Shape) -> some View { background(Surface.well, in: shape) }

    func pane() -> some View { modifier(PaneModifier()) }
}

/// Room the main window's detail column has. Screens stack their layouts when compact
/// rather than demanding width: a detail column wider than the space left beside the
/// sidebar and plan tray sends AppKit into a constraint loop that crashes the app.
/// On large displays, wide screens add columns instead of centering a narrow page.
enum WidthClass {
    case compact, regular, wide

    /// Below this, the regular two-column and row layouts no longer fit.
    static let compactBelow: CGFloat = 620
    /// From this width a screen has room for a second column beside its main content.
    static let wideFrom: CGFloat = 1160

    init(width: CGFloat) {
        self = width < Self.compactBelow ? .compact : width < Self.wideFrom ? .regular : .wide
    }

    /// Horizontal margin for a screen's scrolling content.
    var pagePadding: CGFloat {
        switch self {
        case .compact: 16
        case .regular: 26
        case .wide: 32
        }
    }

    /// Widest a screen's content grows; past this, lines get too long to scan.
    var contentMaxWidth: CGFloat { self == .wide ? 1440 : 900 }
}

extension EnvironmentValues {
    @Entry var widthClass: WidthClass = .regular
}

/// A row that becomes a leading-aligned stack when the detail column is compact.
struct AdaptiveStack<Content: View>: View {
    var alignment: VerticalAlignment = .center
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let layout = widthClass == .compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing * 0.7))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
    }
}

extension View {
    func card(padding: CGFloat? = nil) -> some View {
        self.padding(padding ?? 0).surface(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    /// Clips a card that contains edge-to-edge rows.
    func cardList() -> some View {
        clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)).card()
    }
}

struct Pill: View {
    enum Style { case neutral, ok, warn, accent }

    let text: Text
    var style: Style = .neutral

    /// Fixed wording, looked up in the String Catalog.
    init(text: LocalizedStringKey, style: Style = .neutral) {
        self.text = Text(text)
        self.style = style
    }

    /// Text that is already localized or is data (a name, a size).
    init(verbatim: String, style: Style = .neutral) {
        text = Text(verbatim: verbatim)
        self.style = style
    }

    var body: some View {
        text
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
    }

    var foreground: Color {
        switch style {
        case .neutral: Palette.text2
        case .ok: Palette.ok
        case .warn: Palette.warn
        case .accent: Palette.tintText
        }
    }

    var background: Color {
        switch style {
        case .neutral: Palette.hover
        case .ok: Palette.okBackground
        case .warn: Palette.warnBackground
        case .accent: Palette.tintBackground
        }
    }
}

/// The rounded tinted icon square ("rnd" in the prototype).
struct IconBadge: View {
    let symbol: String
    var size: CGFloat = 36

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(Palette.tintText)
            .frame(width: size, height: size)
            .background(Palette.tintBackground, in: shape)
            .accessibilityHidden(true)
    }
}

/// The app logo as a rounded tile. The artwork is rendered from docs/logo.png by Scripts/make-icon.swift.
struct BrandMark: View {
    var size: CGFloat = 28

    /// Deep navy of the logo's backdrop, for shadows cast by the mark.
    static let shadow = Palette.hex(0x061A66)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        Image("BrandMark")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

struct ProgressBar: View {
    let fraction: Double
    var height: CGFloat = 6
    /// A solid color for a state such as low space; otherwise the brand sweep.
    var tint: Color? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.hover)
                Capsule()
                    .fill(tint.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(Brand.sweep(filling: fraction)))
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.25), value: fraction)
        .accessibilityElement()
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
    }
}

struct Note: View {
    enum Style { case warn, calm }

    let text: Text
    var style: Style = .warn
    var icon: String? = nil

    init(text: LocalizedStringKey, style: Style = .warn, icon: String? = nil) {
        self.text = Text(text)
        self.style = style
        self.icon = icon
    }

    init(verbatim: String, style: Style = .warn, icon: String? = nil) {
        text = Text(verbatim: verbatim)
        self.style = style
        self.icon = icon
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon ?? (style == .warn ? Icon.warn : Icon.check))
                .accessibilityHidden(true)
            text.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
        .foregroundStyle(style == .warn ? Palette.warn : Palette.ok)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(style == .warn ? Palette.warnBackground : Palette.okBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct SectionLabel: View {
    let text: Text

    init(text: LocalizedStringKey) { self.text = Text(text) }
    init(verbatim: String) { text = Text(verbatim: verbatim) }

    var body: some View {
        text.font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text3)
    }
}

struct Muted: View {
    let text: Text
    var size: CGFloat = 12

    /// Fixed wording, looked up in the String Catalog. Interpolated values become arguments.
    init(_ key: LocalizedStringKey, size: CGFloat = 12) {
        text = Text(key)
        self.size = size
    }

    /// Text that is already localized or is data (a path, a size).
    init(verbatim: String, size: CGFloat = 12) {
        text = Text(verbatim: verbatim)
        self.size = size
    }

    var body: some View {
        text.font(.system(size: size)).foregroundStyle(Palette.text3)
    }
}

struct StatusDot: View {
    let done: Bool

    var body: some View {
        Group {
            if done {
                Image(systemName: Icon.check).font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.ok)
            } else {
                Circle().strokeBorder(Palette.text3, lineWidth: 1.5)
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityLabel(done ? "Reviewed" : "Not reviewed")
    }
}

struct EmptyState: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var action: (title: LocalizedStringKey, run: () -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            IconBadge(symbol: symbol)
            Text(title).font(.system(size: 13, weight: .semibold))
            Muted(message, size: 13).multilineTextAlignment(.center).frame(maxWidth: 380)
            if let action {
                Button(action.title, action: action.run).buttonStyle(.borderedProminent).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .padding(.horizontal, 20)
    }
}

struct RevealButton: View {
    let path: String

    var body: some View {
        Button {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } label: {
            Image(systemName: Icon.folder)
        }
        .buttonStyle(.borderless)
        .help("Reveal in Finder")
        .accessibilityLabel("Reveal in Finder")
    }
}

struct QuickLookButton: View {
    @Environment(AppModel.self) private var model
    let path: String

    var body: some View {
        Button { model.quickLook(path) } label: { Image(systemName: Icon.eye) }
            .buttonStyle(.borderless)
            .help("Quick Look")
            .accessibilityLabel("Quick Look")
    }
}

/// Small preview beside a file name. Pictures and videos show a Quick Look thumbnail so they can be
/// recognized at a glance; other files show their Finder icon. Cloud placeholders always get the
/// icon, because rendering a thumbnail could download them.
struct FilePreview: View {
    enum Media { case picture, video }

    @Environment(AppModel.self) private var model
    let path: String
    var size: CGFloat = 36
    var isCloudBacked = false
    /// Clicking opens Quick Look. Off where the preview sits inside another button.
    var opensQuickLook = true

    @State private var thumbnail: NSImage?

    init(path: String, size: CGFloat = 36, isCloudBacked: Bool = false, opensQuickLook: Bool = true) {
        self.path = path
        self.size = size
        self.isCloudBacked = isCloudBacked
        self.opensQuickLook = opensQuickLook
    }

    init(file: FileRecord, size: CGFloat = 36, opensQuickLook: Bool = true) {
        self.init(path: file.path, size: size, isCloudBacked: file.isCloudBacked, opensQuickLook: opensQuickLook)
    }

    static func media(for path: String) -> Media? {
        guard let type = UTType(filenameExtension: (path as NSString).pathExtension) else { return nil }
        if type.conforms(to: .image) { return .picture }
        if type.conforms(to: .movie) { return .video }
        return nil
    }

    var body: some View {
        if opensQuickLook {
            Button { model.quickLook(path) } label: { preview }
                .buttonStyle(.plain)
                .help("Quick Look")
                // The row's eye button is the labelled control for the same action.
                .accessibilityHidden(true)
        } else {
            preview
        }
    }

    private var preview: some View {
        let media = isCloudBacked ? nil : Self.media(for: path)
        let shape = RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Palette.line))
                if media == .video {
                    Image(systemName: "play.fill")
                        .font(.system(size: size * 0.18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: size * 0.38, height: size * 0.38)
                        .background(.black.opacity(0.6), in: Circle())
                        .padding(size * 0.07)
                }
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
            }
        }
        .frame(width: size, height: size)
        .contentShape(shape)
        .task(id: path) {
            thumbnail = nil
            guard media != nil else { return }
            thumbnail = await ThumbnailLoader.shared.image(for: path, maxPixel: size * 2)
        }
        .accessibilityHidden(true)
    }
}

/// Quick Look thumbnail with a document-icon fallback.
struct FileThumbnail: View {
    let path: String
    var maxPixel: CGFloat = 320

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Palette.hover)
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit().padding(24).opacity(0.8)
            }
        }
        .task(id: path) { image = await ThumbnailLoader.shared.image(for: path, maxPixel: maxPixel) }
        .accessibilityHidden(true)
    }
}

@MainActor
final class ThumbnailLoader {
    static let shared = ThumbnailLoader()
    /// Bounded by decoded size: a side-by-side preview can be over 10 MB, and NSCache otherwise
    /// evicts only under system memory pressure.
    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 96 * 1024 * 1024
        cache.countLimit = 600
        return cache
    }()

    func image(for path: String, maxPixel: CGFloat) async -> NSImage? {
        let key = "\(path)#\(Int(maxPixel))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: maxPixel, height: maxPixel),
                                                   scale: 2, representationTypes: .thumbnail)
        // Rows scrolled away cancel their view task; stop Quick Look rendering for them too.
        let cgImage: CGImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                    continuation.resume(returning: representation?.cgImage)
                }
            }
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(request)
        }
        guard let cgImage, !Task.isCancelled else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width / 2, height: cgImage.height / 2))
        cache.setObject(image, forKey: key, cost: cgImage.bytesPerRow * cgImage.height)
        return image
    }

    /// Drops every thumbnail, for example when a new scan replaces the results.
    func removeAll() { cache.removeAllObjects() }
}
