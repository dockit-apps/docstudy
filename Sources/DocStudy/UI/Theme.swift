import AppKit
import Observation
import SwiftUI

/// A complete color theme: every surface, text, accent and palette color the app draws with.
/// Shared with DocShelf so the doc apps look alike.
struct Theme: Identifiable, Equatable {
    struct Palette: Equatable {
        let red, orange, yellow, green, aqua, blue, purple, gray: UInt32
    }

    let id: String
    let name: String
    let subtitle: String
    let scheme: ColorScheme
    /// Window and sidebar background (the outermost layer).
    let deep: UInt32
    /// Content background behind cards.
    let base: UInt32
    /// Cards, chips and icon tiles; also the hover state of cards.
    let raised: UInt32
    let border: UInt32
    /// Button fill (kept neutral so the accent stays reserved for small highlights).
    let control: UInt32
    let text: UInt32
    let muted: UInt32
    let accent: UInt32
    /// Background of an empty reader tab.
    let paper: UInt32
    let palette: Palette

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    var isDark: Bool { scheme == .dark }

    // MARK: Resolved colors

    var accentColor: Color { Color(hex: accent) }
    var textColor: Color { Color(hex: text) }

    func color(_ swatch: Swatch) -> Color {
        let hex: UInt32 = switch swatch {
        case .red: palette.red
        case .orange, .brown: palette.orange
        case .yellow: palette.yellow
        case .green: palette.green
        case .aqua, .teal, .mint, .cyan: palette.aqua
        case .blue, .indigo: palette.blue
        case .purple, .pink: palette.purple
        case .gray: palette.gray
        }
        return Color(hex: hex)
    }

    /// Nine colors for the soft mesh gradient behind home, catalog and reader.
    var meshColors: [Color] {
        let amount = isDark ? 0.08 : 0.06
        return [
            Color(hex: deep), Color(hex: mix(base, accent, amount)), Color(hex: mix(deep, palette.purple, amount * 0.8)),
            Color(hex: mix(base, palette.blue, amount * 0.7)), Color(hex: base), Color(hex: mix(base, palette.yellow, amount * 0.6)),
            Color(hex: mix(deep, palette.aqua, amount * 0.7)), Color(hex: mix(base, accent, amount * 0.5)), Color(hex: deep),
        ]
    }
}

/// Semantic colors used for entry-type badges; themes map them onto their palette.
enum Swatch {
    case red, orange, yellow, green, aqua, blue, purple, gray, pink, brown, teal, indigo, mint, cyan
}

extension Theme {
    /// Charcoal and cream from the app icon, with a calm sage accent.
    static let shelf = Theme(
        id: "shelf", name: "Shelf", subtitle: "Charcoal and cream, sage accent", scheme: .dark,
        deep: 0x1F1F1E, base: 0x262625, raised: 0x323230, border: 0x3E3E3B, control: 0x3A3A37,
        text: 0xE4E5D8, muted: 0x7E7F75, accent: 0x9FB59A, paper: 0x2B2B2B,
        palette: .init(red: 0xD08A7E, orange: 0xD2A379, yellow: 0xD8C38F, green: 0x9FB59A,
                       aqua: 0x8FB8B0, blue: 0x8EA8C3, purple: 0xB59CB6, gray: 0x8C8C83)
    )

    static let gruvboxDarkHard = Theme(
        id: "gruvbox-dark-hard", name: "Gruvbox Dark Hard", subtitle: "Retro groove, high contrast", scheme: .dark,
        deep: 0x1D2021, base: 0x282828, raised: 0x32302F, border: 0x3C3836, control: 0x504945,
        text: 0xEBDBB2, muted: 0x928374, accent: 0xD65D0E, paper: 0x1D2021,
        palette: .init(red: 0xFB4934, orange: 0xFE8019, yellow: 0xFABD2F, green: 0xB8BB26,
                       aqua: 0x8EC07C, blue: 0x83A598, purple: 0xD3869B, gray: 0x928374)
    )

    static let gruvboxLight = Theme(
        id: "gruvbox-light", name: "Gruvbox Light", subtitle: "Warm paper, soft ink", scheme: .light,
        deep: 0xF2E5BC, base: 0xFBF1C7, raised: 0xEBDBB2, border: 0xD5C4A1, control: 0xD5C4A1,
        text: 0x3C3836, muted: 0x7C6F64, accent: 0xAF3A03, paper: 0xFBF1C7,
        palette: .init(red: 0x9D0006, orange: 0xAF3A03, yellow: 0xB57614, green: 0x79740E,
                       aqua: 0x427B58, blue: 0x076678, purple: 0x8F3F71, gray: 0x928374)
    )

    static let catppuccinMocha = Theme(
        id: "catppuccin-mocha", name: "Catppuccin Mocha", subtitle: "Soothing pastels", scheme: .dark,
        deep: 0x181825, base: 0x1E1E2E, raised: 0x313244, border: 0x45475A, control: 0x45475A,
        text: 0xCDD6F4, muted: 0x9399B2, accent: 0xCBA6F7, paper: 0x1E1E2E,
        palette: .init(red: 0xF38BA8, orange: 0xFAB387, yellow: 0xF9E2AF, green: 0xA6E3A1,
                       aqua: 0x94E2D5, blue: 0x89B4FA, purple: 0xCBA6F7, gray: 0x7F849C)
    )

    static let catppuccinLatte = Theme(
        id: "catppuccin-latte", name: "Catppuccin Latte", subtitle: "Pastels in daylight", scheme: .light,
        deep: 0xE6E9EF, base: 0xEFF1F5, raised: 0xDCE0E8, border: 0xCCD0DA, control: 0xCCD0DA,
        text: 0x4C4F69, muted: 0x7C7F93, accent: 0x8839EF, paper: 0xEFF1F5,
        palette: .init(red: 0xD20F39, orange: 0xFE640B, yellow: 0xDF8E1D, green: 0x40A02B,
                       aqua: 0x179299, blue: 0x1E66F5, purple: 0x8839EF, gray: 0x8C8FA1)
    )

    static let tokyoNight = Theme(
        id: "tokyo-night", name: "Tokyo Night", subtitle: "Neon city after dark", scheme: .dark,
        deep: 0x16161E, base: 0x1A1B26, raised: 0x24283B, border: 0x292E42, control: 0x3B4261,
        text: 0xC0CAF5, muted: 0x737AA2, accent: 0x7AA2F7, paper: 0x1A1B26,
        palette: .init(red: 0xF7768E, orange: 0xFF9E64, yellow: 0xE0AF68, green: 0x9ECE6A,
                       aqua: 0x7DCFFF, blue: 0x7AA2F7, purple: 0xBB9AF7, gray: 0x565F89)
    )

    static let nord = Theme(
        id: "nord", name: "Nord", subtitle: "Arctic, north-bluish", scheme: .dark,
        deep: 0x242933, base: 0x2E3440, raised: 0x3B4252, border: 0x434C5E, control: 0x4C566A,
        text: 0xD8DEE9, muted: 0x7B88A1, accent: 0x88C0D0, paper: 0x2E3440,
        palette: .init(red: 0xBF616A, orange: 0xD08770, yellow: 0xEBCB8B, green: 0xA3BE8C,
                       aqua: 0x8FBCBB, blue: 0x81A1C1, purple: 0xB48EAD, gray: 0x616E88)
    )

    static let rosePine = Theme(
        id: "rose-pine", name: "Rosé Pine", subtitle: "Soho vibes, muted rose", scheme: .dark,
        deep: 0x191724, base: 0x1F1D2E, raised: 0x26233A, border: 0x403D52, control: 0x403D52,
        text: 0xE0DEF4, muted: 0x908CAA, accent: 0xEBBCBA, paper: 0x1F1D2E,
        palette: .init(red: 0xEB6F92, orange: 0xEA9A97, yellow: 0xF6C177, green: 0x95B1AC,
                       aqua: 0x9CCFD8, blue: 0x3E8FB0, purple: 0xC4A7E7, gray: 0x6E6A86)
    )

    static let everforest = Theme(
        id: "everforest", name: "Everforest", subtitle: "Green, soft and earthy", scheme: .dark,
        deep: 0x232A2E, base: 0x2D353B, raised: 0x343F44, border: 0x3D484D, control: 0x475258,
        text: 0xD3C6AA, muted: 0x859289, accent: 0xA7C080, paper: 0x2D353B,
        palette: .init(red: 0xE67E80, orange: 0xE69875, yellow: 0xDBBC7F, green: 0xA7C080,
                       aqua: 0x83C092, blue: 0x7FBBB3, purple: 0xD699B6, gray: 0x859289)
    )

    static let all: [Theme] = [
        .shelf, .gruvboxDarkHard, .gruvboxLight, .catppuccinMocha, .catppuccinLatte,
        .tokyoNight, .nord, .rosePine, .everforest,
    ]
}

/// The selected theme, readable from any view (SwiftUI tracks it through Observation).
@Observable
@MainActor
final class ThemeStore {
    static let shared = ThemeStore()

    var current: Theme {
        didSet {
            guard current != oldValue else { return }
            UserDefaults.standard.set(current.id, forKey: "theme")
            applyAppearance()
            onChange?()
        }
    }

    /// Called after the theme changes.
    @ObservationIgnored var onChange: (() -> Void)?

    private init() {
        let saved = UserDefaults.standard.string(forKey: "theme")
        current = Theme.all.first { $0.id == saved } ?? .shelf
    }

    /// Keeps AppKit chrome (menus, scroll bars, web views) in the theme's light/dark mode.
    func applyAppearance() {
        NSApplication.shared.appearance = NSAppearance(named: current.isDark ? .darkAqua : .aqua)
    }

    func select(id: String) {
        if let theme = Theme.all.first(where: { $0.id == id }) { current = theme }
    }
}

/// Shorthands for the current theme's colors.
@MainActor
enum ThemeColors {
    private static var theme: Theme { ThemeStore.shared.current }
    static var accent: Color { theme.accentColor }
    static func swatch(_ swatch: Swatch) -> Color { theme.color(swatch) }
    /// Neutral button fill, so the accent stays reserved for small highlights.
    static var button: Color { Color(hex: theme.control) }
    static var deep: Color { Color(hex: theme.deep) }
    static var base: Color { Color(hex: theme.base) }
    static var raised: Color { Color(hex: theme.raised) }
    static var border: Color { Color(hex: theme.border) }
    static var paper: Color { Color(hex: theme.paper) }
    static var text: Color { theme.textColor }
}

extension View {
    /// Solid card surface in the theme's colors. Much cheaper than live glass in long scrolling grids.
    func cardSurface(cornerRadius: CGFloat, hovering: Bool = false) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(hovering ? ThemeColors.raised : ThemeColors.base)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(hovering ? Color(hex: ThemeStore.shared.current.control) : ThemeColors.border, lineWidth: 1)
        )
    }

    /// Neutral glass button tinted with the theme's control color.
    func neutralButton(prominent: Bool = false) -> some View {
        Group {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        }
        .tint(ThemeColors.button)
    }
}

// MARK: - Helpers

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Linear blend of two hex colors.
func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
    func channel(_ shift: UInt32) -> UInt32 {
        let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
        return UInt32((x + (y - x) * t).rounded()) << shift
    }
    return channel(16) | channel(8) | channel(0)
}
