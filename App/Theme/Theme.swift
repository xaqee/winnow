import AppKit
import SwiftUI

/// Design tokens from the Guided prototype, resolved per appearance.
enum Palette {
    static let background = dynamic(light: 0xFFFFFF, dark: 0x1D2125)
    static let canvas = dynamic(light: 0xF6F7F8, dark: 0x15181B)
    static let raised = dynamic(light: 0xFBFBFC, dark: 0x191C20)
    static let text = dynamic(light: 0x16191D, dark: 0xF2F4F6)
    static let text2 = dynamic(light: 0x454B53, dark: 0xC6CCD3)
    static let text3 = dynamic(light: 0x5E656E, dark: 0xA0A8B1)
    static let line = dynamic(light: 0x101820, dark: 0xFFFFFF, lightAlpha: 0.10, darkAlpha: 0.10)
    static let hover = dynamic(light: 0x101820, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.07)
    static let accent = dynamic(light: 0x0B6E62, dark: 0x3FCDB8)
    static let onAccent = dynamic(light: 0xFFFFFF, dark: 0x03231E)
    static let selection = dynamic(light: 0x0B6E62, dark: 0x3FCDB8, lightAlpha: 0.11, darkAlpha: 0.15)
    // Tinted fills are translucent so they read as colored glass over frosted surfaces.
    static let okBackground = dynamic(light: 0x12A27A, dark: 0x3FCDB8, lightAlpha: 0.14, darkAlpha: 0.14)
    static let ok = dynamic(light: 0x0D6249, dark: 0x7FE3D0)
    static let tintBackground = dynamic(light: 0x0B8A7A, dark: 0x3FCDB8, lightAlpha: 0.13, darkAlpha: 0.14)
    static let tintText = dynamic(light: 0x075449, dark: 0x9EEADF)
    static let warnBackground = dynamic(light: 0xF5B43C, dark: 0xF5B43C, lightAlpha: 0.2, darkAlpha: 0.14)
    static let warn = dynamic(light: 0x7A4E00, dark: 0xF3C66B)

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

/// The window's backdrop: a cool base and soft color fields that the glass cards and controls
/// refract.
enum Backdrop {
    static let baseTop = Palette.dynamic(light: 0xEAF1F3, dark: 0x0D1114)
    static let baseBottom = Palette.dynamic(light: 0xF3F1F7, dark: 0x111319)
    static let glowTeal = Palette.dynamic(light: 0x2BC4AE, dark: 0x139A87, lightAlpha: 0.42, darkAlpha: 0.42)
    static let glowBlue = Palette.dynamic(light: 0x5E8BF0, dark: 0x2B57C8, lightAlpha: 0.32, darkAlpha: 0.36)
    static let glowViolet = Palette.dynamic(light: 0xB08CF5, dark: 0x6D45C9, lightAlpha: 0.3, darkAlpha: 0.3)
    static let glowWarm = Palette.dynamic(light: 0xF7B98B, dark: 0xA8532C, lightAlpha: 0.3, darkAlpha: 0.2)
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
