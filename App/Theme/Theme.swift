import AppKit
import SwiftUI

/// Brand colors that are used as themselves rather than through a role in `Palette`. Light values
/// are the brand guide's; on dark the sweep switches to its brighter set.
enum Brand {
    static let magenta = Palette.dynamic(light: 0xA63D70, dark: 0xC2447F)
    static let coral = Palette.dynamic(light: 0xDD6A4C, dark: 0xF0825A)
    static let orange = Palette.dynamic(light: 0xF0A03F, dark: 0xFFC861)

    /// The sweep, magenta to orange. A line or a single band (bars, rings, dividers), never a wash
    /// behind text.
    static var sweep: Gradient {
        Gradient(stops: [.init(color: magenta, location: 0), .init(color: coral, location: 0.55), .init(color: orange, location: 1)])
    }

    /// The sweep closed into a loop, so a full ring has no seam.
    static var sweepLoop: Gradient { Gradient(colors: [magenta, coral, orange, coral, magenta]) }

    /// The sweep for the filled part of a track that is `fraction` full. The gradient spans the whole
    /// track, so a fuller bar shows more of it.
    static func sweep(filling fraction: Double) -> LinearGradient {
        LinearGradient(gradient: sweep, startPoint: .leading, endPoint: UnitPoint(x: 1 / max(0.01, min(1, fraction)), y: 0.5))
    }

    /// The sweep around a ring whose arc starts at 12 o'clock (stroke, then rotate by -90°). It begins
    /// a little before the arc so the round start cap is magenta rather than the orange end.
    static var ring: AngularGradient {
        AngularGradient(gradient: sweep, center: .center, startAngle: .degrees(-8), endAngle: .degrees(352))
    }
}

/// Design tokens, resolved per appearance. Light follows the brand guide: ink on white, plum controls
/// with cream text, magenta links and labels. Dark is the brand's deep-plum field: cream text and orange
/// accents with deep-plum text on top (magenta is too dim to read there).
enum Palette {
    static let background = dynamic(light: 0xFFFFFF, dark: 0x2B0F26)
    static let canvas = dynamic(light: 0xFAF6F8, dark: 0x1E0A1A)
    static let raised = dynamic(light: 0xFDFAFC, dark: 0x240C20)
    static let text = dynamic(light: 0x2A1526, dark: 0xFBF1EA)
    static let text2 = dynamic(light: 0x46313F, dark: 0xE2D1DB)
    static let text3 = dynamic(light: 0x5E4A58, dark: 0xBBA6B3)
    static let line = dynamic(light: 0x2A1526, dark: 0xFBF1EA, lightAlpha: 0.10, darkAlpha: 0.10)
    static let hover = dynamic(light: 0x2A1526, dark: 0xFBF1EA, lightAlpha: 0.05, darkAlpha: 0.07)
    /// Controls, primary buttons and icons.
    static let accent = dynamic(light: 0x401738, dark: 0xF0A03F)
    static let onAccent = dynamic(light: 0xFBF1EA, dark: 0x2B0F26)
    /// Links, labels and figures set apart by color. On light, plum is too close to body text for this.
    static let accentText = dynamic(light: 0xA63D70, dark: 0xF0A03F)
    /// Halos and glows behind the brand's moments. Decoration only, never text.
    static let glow = Brand.magenta
    static let selection = dynamic(light: 0xA63D70, dark: 0xC2447F, lightAlpha: 0.10, darkAlpha: 0.22)
    // Tinted fills are translucent so they read as colored glass over frosted surfaces.
    static let okBackground = dynamic(light: 0x12A27A, dark: 0x3FCDB8, lightAlpha: 0.14, darkAlpha: 0.14)
    static let ok = dynamic(light: 0x0D6249, dark: 0x7FE3D0)
    static let tintBackground = dynamic(light: 0xA63D70, dark: 0xF0A03F, lightAlpha: 0.12, darkAlpha: 0.16)
    static let tintText = dynamic(light: 0x8E3260, dark: 0xFFC861)
    // Warnings are coral on dark so they don't read as the orange accent and labels.
    static let warnBackground = dynamic(light: 0xF5B43C, dark: 0xF0825A, lightAlpha: 0.2, darkAlpha: 0.18)
    static let warn = dynamic(light: 0x7A4E00, dark: 0xFF9A78)

    /// Categorical series for folders: never the only signal (labels and lists accompany it).
    static let series: [Color] = [0x2563C9, 0xA16207, 0xBE3A6E, 0x007E9E, 0xC2410C, 0x8B5CC7, 0x4B7A32].map { hex($0) }

    static func seriesColor(_ index: Int) -> Color { series[((index % series.count) + series.count) % series.count] }

    static func hex(_ value: UInt32, alpha: Double = 1) -> Color {
        Color(nsColor: nsColor(value, alpha: alpha))
    }

    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua, .vibrantDark, .vibrantLight]) == .darkAqua
                || appearance.bestMatch(from: [.darkAqua, .aqua, .vibrantDark, .vibrantLight]) == .vibrantDark
            return isDark ? nsColor(dark, alpha: darkAlpha) : nsColor(light, alpha: lightAlpha)
        })
    }

    static func nsColor(_ value: UInt32, alpha: Double) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }
}

/// Surface tokens. Cards themselves are Liquid Glass (`surface()`); these fill what sits inside them.
enum Surface {
    /// Fill for a pane nested in a card or the sidebar.
    static let well = Palette.dynamic(light: 0x101820, dark: 0xFFFFFF, lightAlpha: 0.04, darkAlpha: 0.055)
}

/// Corner radii. macOS 26 rounds generously, and nested shapes follow their container
/// (`ConcentricRectangle`) rather than picking a radius of their own.
enum Radius {
    /// Cards, tiles and lists on a page.
    static let card: CGFloat = 16
    /// The summary card at the top of a screen.
    static let hero: CGFloat = 22
    /// Smallest corner a nested pane keeps when it sits far from its container's corner.
    static let nestedMinimum: CGFloat = 8
}

/// The window's backdrop: a white or deep-plum base and faint brand-colored fields that the glass
/// cards and controls refract. Faint, so white or deep plum still carries the layout.
enum Backdrop {
    static let baseTop = Palette.dynamic(light: 0xFDFAFB, dark: 0x2B0F26)
    static let baseBottom = Palette.dynamic(light: 0xFAF6F8, dark: 0x1C0918)
    static let glowMagenta = Palette.dynamic(light: 0xA63D70, dark: 0xC2447F, lightAlpha: 0.1, darkAlpha: 0.3)
    static let glowOrange = Palette.dynamic(light: 0xF0A03F, dark: 0xFFC861, lightAlpha: 0.14, darkAlpha: 0.1)
    static let glowPlum = Palette.dynamic(light: 0x401738, dark: 0x6E2A63, lightAlpha: 0.06, darkAlpha: 0.5)
    static let glowCoral = Palette.dynamic(light: 0xDD6A4C, dark: 0xF0825A, lightAlpha: 0.1, darkAlpha: 0.14)
}

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var title: String { rawValue.capitalized }
}

/// SF Symbol names standing in for the prototype's icon set.
enum Icon {
    static let disk = "internaldrive"
    static let lock = "lock"
    static let shield = "checkmark.shield"
    static let restore = "arrow.uturn.backward"
    static let folder = "folder"
    static let plus = "plus"
    static let spark = "sparkles"
    static let check = "checkmark"
    static let trash = "trash"
    static let warn = "exclamationmark.triangle"
    static let back = "chevron.left"
    static let chevron = "chevron.right"
    static let close = "xmark"
    static let overview = "gauge.with.dots.needle.50percent"
    static let explorer = "square.grid.2x2"
    static let duplicates = "doc.on.doc"
    static let similar = "square.on.square.dashed"
    static let categories = "tag"
    static let caches = "shippingbox"
    static let developer = "hammer"
    static let apps = "app.badge"
    static let large = "doc.badge.clock"
    static let history = "clock.arrow.circlepath"
    static let tray = "sidebar.right"
    static let sun = "sun.max"
    static let moon = "moon"
    static let eye = "eye"
}

enum Fmt {
    /// The home folder paths are shown relative to (set once at launch).
    nonisolated(unsafe) static var home = NSHomeDirectory()

    nonisolated(unsafe) private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    static func bytes(_ value: Int64) -> String {
        byteFormatter.string(fromByteCount: max(0, value))
    }

    /// "3 files": a count with a noun that agrees with it, in the user's language. The phrase is a
    /// String Catalog key using automatic grammar agreement, e.g. `Fmt.count("^[\(n) file](inflect: true)")`.
    static func count(_ phrase: String.LocalizationValue) -> String {
        String(AttributedString(localized: phrase).characters)
    }

    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return String(localized: "Today") }
        if Calendar.current.isDateInYesterday(date) { return String(localized: "Yesterday") }
        return date.formatted(date: .complete, time: .omitted)
    }

    static func date(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    /// Abbreviates the home folder to "~" for display only.
    static func path(_ path: String) -> String {
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func parent(_ path: String) -> String { Fmt.path((path as NSString).deletingLastPathComponent) }
}
