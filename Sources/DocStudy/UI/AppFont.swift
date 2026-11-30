import SwiftUI

/// All app text uses CaskaydiaCove Nerd Font Mono (falls back to the system font if it's missing).
enum AppFont {
    static let family = "CaskaydiaCove Nerd Font Mono"

    /// Point sizes matching the macOS text styles.
    static func size(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 26
        case .title: 22
        case .title2: 17
        case .title3: 15
        case .headline: 13
        case .subheadline: 11
        case .body: 13
        case .callout: 12
        case .footnote: 10
        case .caption: 10
        case .caption2: 10
        @unknown default: 13
        }
    }
}

extension Font {
    /// App font for a text style; scales with the style like the system font does.
    static func app(_ style: Font.TextStyle) -> Font {
        let font = Font.custom(AppFont.family, size: AppFont.size(for: style), relativeTo: style)
        return style == .headline ? font.weight(.bold) : font
    }

    /// App font at a fixed size. `design` is accepted for call-site parity and ignored.
    static func app(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        Font.custom(AppFont.family, size: size).weight(weight)
    }
}
