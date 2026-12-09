import SwiftUI
import AppKit

enum AppThemeStyle: String, CaseIterable, Identifiable {
    case quietStudio = "quiet-studio"
    case structuredWorkbench = "structured-workbench"
    case softWells = "soft-wells"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quietStudio: return "Quiet Studio"
        case .structuredWorkbench: return "Structured Workbench"
        case .softWells: return "Soft Wells"
        }
    }
}

enum AppThemeMode: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Semantic color & geometry tokens synced with editor/src/theme.css.
/// Dark modes always use lifted slate/charcoal/navy surfaces (never pure black).
struct Palette {
    let canvas: Color
    let sidebar: Color
    let surface: Color
    let surfaceRaised: Color
    let hairline: Color
    let inkPrimary: Color
    let inkSecondary: Color
    let inkMuted: Color
    let accent: Color
    let accentSoft: Color
    let success: Color
    let successSoft: Color
    let warning: Color
    let warningSoft: Color
    let danger: Color
    let dangerSoft: Color
    let selectionBg: Color
    let codeBg: Color
    let diffAddBg: Color
    let diffAddInk: Color
    let diffDelBg: Color
    let diffDelInk: Color

    let nsCanvas: NSColor
    let nsInkPrimary: NSColor
    let nsAccent: NSColor

    static func resolve(style: AppThemeStyle, scheme: ColorScheme) -> Palette {
        switch (style, scheme) {
        case (.quietStudio, .light):
            return quietStudioLight
        case (.quietStudio, .dark):
            return quietStudioDark
        case (.structuredWorkbench, .light):
            return workbenchLight
        case (.structuredWorkbench, .dark):
            return workbenchDark
        case (.softWells, .light):
            return softWellsLight
        case (.softWells, .dark):
            return softWellsDark
        @unknown default:
            return quietStudioLight
        }
    }

    static let quietStudioLight = Palette(
        canvas: Color(hex: 0xFFFFFF),
        sidebar: Color(hex: 0xFAFAFA),
        surface: Color(hex: 0xFFFFFF),
        surfaceRaised: Color(hex: 0xF4F5F7),
        hairline: Color.black.opacity(0.085),
        inkPrimary: Color(hex: 0x18181B),
        inkSecondary: Color(hex: 0x52525B),
        inkMuted: Color(hex: 0x71717A),
        accent: Color(hex: 0x2563EB),
        accentSoft: Color(hex: 0x2563EB).opacity(0.10),
        success: Color(hex: 0x15803D),
        successSoft: Color(hex: 0x15803D).opacity(0.11),
        warning: Color(hex: 0xB45309),
        warningSoft: Color(hex: 0xD97706).opacity(0.12),
        danger: Color(hex: 0xB91C1C),
        dangerSoft: Color(hex: 0xDC2626).opacity(0.10),
        selectionBg: Color.black.opacity(0.06),
        codeBg: Color(hex: 0xF4F5F7),
        diffAddBg: Color(hex: 0x16A34A).opacity(0.12),
        diffAddInk: Color(hex: 0x166534),
        diffDelBg: Color(hex: 0xDC2626).opacity(0.11),
        diffDelInk: Color(hex: 0x991B1B),
        nsCanvas: NSColor(hex: 0xFFFFFF),
        nsInkPrimary: NSColor(hex: 0x18181B),
        nsAccent: NSColor(hex: 0x2563EB)
    )

    static let quietStudioDark = Palette(
        canvas: Color(hex: 0x131C26),
        sidebar: Color(hex: 0x17222E),
        surface: Color(hex: 0x1C2937),
        surfaceRaised: Color(hex: 0x223142),
        hairline: Color.white.opacity(0.08),
        inkPrimary: Color(hex: 0xE6EDF3),
        inkSecondary: Color(hex: 0x9FB0C3),
        inkMuted: Color(hex: 0x75879B),
        accent: Color(hex: 0x60A5FA),
        accentSoft: Color(hex: 0x60A5FA).opacity(0.15),
        success: Color(hex: 0x34D399),
        successSoft: Color(hex: 0x10B981).opacity(0.14),
        warning: Color(hex: 0xFBBF24),
        warningSoft: Color(hex: 0xF59E0B).opacity(0.15),
        danger: Color(hex: 0xF87171),
        dangerSoft: Color(hex: 0xEF4444).opacity(0.14),
        selectionBg: Color.white.opacity(0.08),
        codeBg: Color(hex: 0x1C2937),
        diffAddBg: Color(hex: 0x10B981).opacity(0.15),
        diffAddInk: Color(hex: 0x6EE7B7),
        diffDelBg: Color(hex: 0xEF4444).opacity(0.16),
        diffDelInk: Color(hex: 0xFCA5A5),
        nsCanvas: NSColor(hex: 0x131C26),
        nsInkPrimary: NSColor(hex: 0xE6EDF3),
        nsAccent: NSColor(hex: 0x60A5FA)
    )

    static let workbenchLight = Palette(
        canvas: Color(hex: 0xFFFFFF),
        sidebar: Color(hex: 0xF6F8FA),
        surface: Color(hex: 0xFFFFFF),
        surfaceRaised: Color(hex: 0xEEF2F6),
        hairline: Color(hex: 0xD0D7DE),
        inkPrimary: Color(hex: 0x1F2328),
        inkSecondary: Color(hex: 0x59636E),
        inkMuted: Color(hex: 0x6E7781),
        accent: Color(hex: 0x4F5BD5),
        accentSoft: Color(hex: 0x4F5BD5).opacity(0.10),
        success: Color(hex: 0x1A7F37),
        successSoft: Color(hex: 0x1A7F37).opacity(0.10),
        warning: Color(hex: 0x9A6700),
        warningSoft: Color(hex: 0x9A6700).opacity(0.12),
        danger: Color(hex: 0xCF222E),
        dangerSoft: Color(hex: 0xCF222E).opacity(0.10),
        selectionBg: Color(hex: 0x4F5BD5).opacity(0.08),
        codeBg: Color(hex: 0xF6F8FA),
        diffAddBg: Color(hex: 0x1A7F37).opacity(0.12),
        diffAddInk: Color(hex: 0x116329),
        diffDelBg: Color(hex: 0xCF222E).opacity(0.11),
        diffDelInk: Color(hex: 0xA40E26),
        nsCanvas: NSColor(hex: 0xFFFFFF),
        nsInkPrimary: NSColor(hex: 0x1F2328),
        nsAccent: NSColor(hex: 0x4F5BD5)
    )

    static let workbenchDark = Palette(
        canvas: Color(hex: 0x161A22),
        sidebar: Color(hex: 0x1C212B),
        surface: Color(hex: 0x1C212B),
        surfaceRaised: Color(hex: 0x232A36),
        hairline: Color(hex: 0x2A3140),
        inkPrimary: Color(hex: 0xE6EDF3),
        inkSecondary: Color(hex: 0x9AA5B4),
        inkMuted: Color(hex: 0x768390),
        accent: Color(hex: 0x7C8AFF),
        accentSoft: Color(hex: 0x7C8AFF).opacity(0.15),
        success: Color(hex: 0x3FB950),
        successSoft: Color(hex: 0x3FB950).opacity(0.14),
        warning: Color(hex: 0xD29922),
        warningSoft: Color(hex: 0xD29922).opacity(0.15),
        danger: Color(hex: 0xF85149),
        dangerSoft: Color(hex: 0xF85149).opacity(0.14),
        selectionBg: Color.white.opacity(0.08),
        codeBg: Color(hex: 0x1C212B),
        diffAddBg: Color(hex: 0x3FB950).opacity(0.15),
        diffAddInk: Color(hex: 0x7EE787),
        diffDelBg: Color(hex: 0xF85149).opacity(0.16),
        diffDelInk: Color(hex: 0xFFA198),
        nsCanvas: NSColor(hex: 0x161A22),
        nsInkPrimary: NSColor(hex: 0xE6EDF3),
        nsAccent: NSColor(hex: 0x7C8AFF)
    )

    static let softWellsLight = Palette(
        canvas: Color(hex: 0xFFFFFF),
        sidebar: Color(hex: 0xF7F7F9),
        surface: Color(hex: 0xFFFFFF),
        surfaceRaised: Color(hex: 0xEFEFF4),
        hairline: Color(hex: 0x1A1B26).opacity(0.08),
        inkPrimary: Color(hex: 0x1A1B26),
        inkSecondary: Color(hex: 0x56586E),
        inkMuted: Color(hex: 0x7B7E96),
        accent: Color(hex: 0x3B2FE0),
        accentSoft: Color(hex: 0x3B2FE0).opacity(0.10),
        success: Color(hex: 0x10A37F),
        successSoft: Color(hex: 0x19D3A2).opacity(0.14),
        warning: Color(hex: 0xB45309),
        warningSoft: Color(hex: 0xD97706).opacity(0.12),
        danger: Color(hex: 0xB91C1C),
        dangerSoft: Color(hex: 0xDC2626).opacity(0.10),
        selectionBg: Color(hex: 0x3B2FE0).opacity(0.09),
        codeBg: Color(hex: 0xF4F4F8),
        diffAddBg: Color(hex: 0x19D3A2).opacity(0.16),
        diffAddInk: Color(hex: 0x0F766E),
        diffDelBg: Color(hex: 0xDC2626).opacity(0.11),
        diffDelInk: Color(hex: 0x991B1B),
        nsCanvas: NSColor(hex: 0xFFFFFF),
        nsInkPrimary: NSColor(hex: 0x1A1B26),
        nsAccent: NSColor(hex: 0x3B2FE0)
    )

    static let softWellsDark = Palette(
        canvas: Color(hex: 0x162338),
        sidebar: Color(hex: 0x121E30),
        surface: Color(hex: 0x1F3150),
        surfaceRaised: Color(hex: 0x263B5E),
        hairline: Color.white.opacity(0.08),
        inkPrimary: Color(hex: 0xEDF1F8),
        inkSecondary: Color(hex: 0xA8B7CE),
        inkMuted: Color(hex: 0x7D91B0),
        accent: Color(hex: 0xB6ACFF),
        accentSoft: Color(hex: 0xB6ACFF).opacity(0.16),
        success: Color(hex: 0x19D3A2),
        successSoft: Color(hex: 0x19D3A2).opacity(0.15),
        warning: Color(hex: 0xFBBF24),
        warningSoft: Color(hex: 0xF59E0B).opacity(0.15),
        danger: Color(hex: 0xF87171),
        dangerSoft: Color(hex: 0xEF4444).opacity(0.15),
        selectionBg: Color(hex: 0xB6ACFF).opacity(0.14),
        codeBg: Color(hex: 0x1F3150),
        diffAddBg: Color(hex: 0x19D3A2).opacity(0.16),
        diffAddInk: Color(hex: 0x6EE7B7),
        diffDelBg: Color(hex: 0xEF4444).opacity(0.16),
        diffDelInk: Color(hex: 0xFCA5A5),
        nsCanvas: NSColor(hex: 0x162338),
        nsInkPrimary: NSColor(hex: 0xEDF1F8),
        nsAccent: NSColor(hex: 0xB6ACFF)
    )
}

enum Radius {
    static let chip: CGFloat = 6
    static let control: CGFloat = 7
    static let card: CGFloat = 10
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}
