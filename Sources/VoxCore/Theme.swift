/// The colours of the main window. The pill does not use them: it is always black, with a colour for each action.
public enum Theme: String, CaseIterable, Sendable {
    case mono, tokyoNight, catppuccin, nord, github, gruvbox

    /// Names stay the same in every language.
    public var title: String {
        switch self {
        case .mono: "Mono"
        case .tokyoNight: "Tokyo Night"
        case .catppuccin: "Catppuccin"
        case .nord: "Nord"
        case .github: "GitHub"
        case .gruvbox: "Gruvbox"
        }
    }

    /// Colours as RGB hex.
    public struct Shades: Sendable {
        public let canvas, sidebar, ink, quiet, faint, hairline, edge, wash, accent, onAccent, good, danger: Int
    }

    // Based on each theme's published palette. A few colours, mostly in the light versions, are
    // darker or lighter than the originals so that text is readable. A test checks every one.

    public var light: Shades {
        switch self {
        case .mono:
            .init(canvas: 0xFFFFFF, sidebar: 0xFFFFFF, ink: 0x171717, quiet: 0x4D4D4D, faint: 0x737373, hairline: 0xEAEAEA,
                  edge: 0xC9C9C9, wash: 0xF2F2F2, accent: 0x171717, onAccent: 0xFFFFFF, good: 0x107D32, danger: 0xCB2A2F)
        case .tokyoNight: // Day
            .init(canvas: 0xE1E2E7, sidebar: 0xD0D5E3, ink: 0x343B58, quiet: 0x4A5280, faint: 0x5A6289, hairline: 0xC4C8DA,
                  edge: 0xA8AECB, wash: 0xC4C8DA, accent: 0x2561BD, onAccent: 0xFFFFFF, good: 0x46602B, danger: 0xB5224A)
        case .catppuccin: // Latte
            .init(canvas: 0xEFF1F5, sidebar: 0xE6E9EF, ink: 0x4C4F69, quiet: 0x5C5F77, faint: 0x66697F, hairline: 0xDCE0E8,
                  edge: 0xACB0BE, wash: 0xDCE0E8, accent: 0x8839EF, onAccent: 0xFFFFFF, good: 0x2D7320, danger: 0xD20F39)
        case .nord: // Snow Storm
            .init(canvas: 0xECEFF4, sidebar: 0xE5E9F0, ink: 0x2E3440, quiet: 0x4C566A, faint: 0x5B6780, hairline: 0xD8DEE9,
                  edge: 0xB4BDCC, wash: 0xD8DEE9, accent: 0x4C6D96, onAccent: 0xFFFFFF, good: 0x4A6B32, danger: 0xAD3C48)
        case .github:
            .init(canvas: 0xFFFFFF, sidebar: 0xF6F8FA, ink: 0x1F2328, quiet: 0x59636E, faint: 0x69737E, hairline: 0xDFE4E9,
                  edge: 0xC5CED6, wash: 0xE6EAEF, accent: 0x0969DA, onAccent: 0xFFFFFF, good: 0x1A7F37, danger: 0xD1242F)
        case .gruvbox:
            .init(canvas: 0xFBF1C7, sidebar: 0xF2E5BC, ink: 0x3C3836, quiet: 0x665C54, faint: 0x72665C, hairline: 0xEBDBB2,
                  edge: 0xBDAE93, wash: 0xE6D5A9, accent: 0xAF3A03, onAccent: 0xFBF1C7, good: 0x686408, danger: 0x9D0006)
        }
    }

    public var dark: Shades {
        switch self {
        case .mono:
            .init(canvas: 0x000000, sidebar: 0x000000, ink: 0xEDEDED, quiet: 0xA1A1A1, faint: 0x8F8F8F, hairline: 0x2E2E2E,
                  edge: 0x454545, wash: 0x1A1A1A, accent: 0xEDEDED, onAccent: 0x000000, good: 0x62C073, danger: 0xFF6166)
        case .tokyoNight: // Storm
            .init(canvas: 0x24283B, sidebar: 0x1F2335, ink: 0xC0CAF5, quiet: 0xA9B1D6, faint: 0x8B93BA, hairline: 0x343A55,
                  edge: 0x545C7E, wash: 0x2F354D, accent: 0x7AA2F7, onAccent: 0x1F2335, good: 0x9ECE6A, danger: 0xF7768E)
        case .catppuccin: // Mocha
            .init(canvas: 0x1E1E2E, sidebar: 0x181825, ink: 0xCDD6F4, quiet: 0xA6ADC8, faint: 0x9399B2, hairline: 0x313244,
                  edge: 0x585B70, wash: 0x313244, accent: 0xCBA6F7, onAccent: 0x11111B, good: 0xA6E3A1, danger: 0xF38BA8)
        case .nord: // Polar Night
            .init(canvas: 0x2E3440, sidebar: 0x292E39, ink: 0xECEFF4, quiet: 0xB9C2D0, faint: 0x9CA6B8, hairline: 0x3B4252,
                  edge: 0x616E88, wash: 0x3B4252, accent: 0x88C0D0, onAccent: 0x2E3440, good: 0xA3BE8C, danger: 0xE08A92)
        case .github:
            .init(canvas: 0x0D1117, sidebar: 0x151B23, ink: 0xF0F6FC, quiet: 0x9198A1, faint: 0x848D97, hairline: 0x2A3038,
                  edge: 0x3D444D, wash: 0x262C36, accent: 0x1F6FEB, onAccent: 0xFFFFFF, good: 0x3FB950, danger: 0xF85149)
        case .gruvbox:
            .init(canvas: 0x282828, sidebar: 0x1D2021, ink: 0xEBDBB2, quiet: 0xBDAE93, faint: 0xA89984, hairline: 0x3C3836,
                  edge: 0x665C54, wash: 0x3C3836, accent: 0xFE8019, onAccent: 0x1D2021, good: 0xB8BB26, danger: 0xFB6A55)
        }
    }
}
