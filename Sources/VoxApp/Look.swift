import SwiftUI
import VoxCore

/// The theme the user chose, and whether it follows the Mac's light or dark setting.
@Observable
final class Look {
    static let shared = Look()
    private static let themeKey = "theme", appearanceKey = "appearance"

    enum Appearance: String, CaseIterable {
        case auto, light, dark
        var title: String {
            switch self {
            case .auto: L("Auto")
            case .light: L("Light")
            case .dark: L("Dark")
            }
        }
    }

    var theme = UserDefaults.standard.string(forKey: themeKey).flatMap(Theme.init) ?? .tokyoNight {
        didSet {
            colors = Colors(theme)
            UserDefaults.standard.set(theme.rawValue, forKey: Self.themeKey)
            for window in NSApp.windows where window.styleMask.contains(.titled) { window.backgroundColor = .canvas }
        }
    }
    var appearance = UserDefaults.standard.string(forKey: appearanceKey).flatMap(Appearance.init) ?? .auto {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            applyAppearance()
        }
    }
    fileprivate(set) var colors: Colors

    private init() {
        colors = Colors(.mono)
        colors = Colors(theme)
    }

    func applyAppearance() {
        NSApp.appearance = switch appearance {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// One theme's colours, each switching between light and dark by itself.
    struct Colors {
        let canvas, sidebar, ink, quiet, faint, hairline, edge, wash, accent, onAccent, good, danger: Color

        init(_ theme: Theme) {
            let light = theme.light, dark = theme.dark
            func color(_ shade: KeyPath<Theme.Shades, Int>) -> Color {
                let light = light[keyPath: shade], dark = dark[keyPath: shade]
                return Color(nsColor: NSColor(name: nil) { NSColor(hex: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light) })
            }
            canvas = color(\.canvas); sidebar = color(\.sidebar); ink = color(\.ink); quiet = color(\.quiet)
            faint = color(\.faint); hairline = color(\.hairline); edge = color(\.edge); wash = color(\.wash)
            accent = color(\.accent); onAccent = color(\.onAccent); good = color(\.good); danger = color(\.danger)
        }
    }
}

/// The window's colours, from the current theme. Computed, so views redraw when the theme changes.
extension Color {
    static var canvas: Color { Look.shared.colors.canvas }
    static var sidebar: Color { Look.shared.colors.sidebar }
    static var ink: Color { Look.shared.colors.ink }
    static var quiet: Color { Look.shared.colors.quiet }
    static var faint: Color { Look.shared.colors.faint }
    static var hairline: Color { Look.shared.colors.hairline }
    static var edge: Color { Look.shared.colors.edge }
    static var wash: Color { Look.shared.colors.wash }
    /// Main buttons, switches that are on, the field in use, and icons that show what happened.
    static var accent: Color { Look.shared.colors.accent }
    static var onAccent: Color { Look.shared.colors.onAccent }
    static var good: Color { Look.shared.colors.good }
    static var danger: Color { Look.shared.colors.danger }
}

extension NSColor {
    nonisolated convenience init(hex: Int) {
        self.init(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
    }
    static var canvas: NSColor { NSColor(Color.canvas) }
}

/// The pill's own colours. It is black in every theme, and each kind of action always has the same colour.
extension HistoryItem.Kind {
    var icon: String {
        switch self {
        case .web: "globe"
        case .site: "magnifyingglass"
        case .app: "macwindow"
        case .file: "doc"
        case .answer: "text.bubble"
        case .later: "bookmark"
        case .word: "character.book.closed"
        case .media: "playpause.fill"
        case .dictation: "character.cursor.ibeam"
        case .agent: "terminal"
        case .unknown: "questionmark.circle"
        }
    }

    var pillColor: Color {
        switch self {
        case .site: Color(nsColor: .init(hex: 0xFF7A9A))
        case .app, .file, .media: Color(nsColor: .init(hex: 0x6EA8FF))
        case .web: Color(nsColor: .init(hex: 0x3FC9C0))
        case .answer: Color(nsColor: .init(hex: 0xFFC247))
        case .later, .word: Color(nsColor: .init(hex: 0xB79BFF))
        case .dictation: Color(nsColor: .init(hex: 0xF08AE4))
        case .agent: Color(nsColor: .init(hex: 0xFF9457))
        case .unknown: .white
        }
    }
}

extension Color {
    static let pillError = Color(nsColor: .init(hex: 0xFF6166))
    static let pillQuiet = Color(nsColor: .init(hex: 0xA1A1A1))
    static let caution = Color(nsColor: .init(hex: 0xFFB224))
}
