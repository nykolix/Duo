import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

enum DiscordRoleColor {
    /// The colour of a member's highest-positioned role that has a colour,
    /// or nil when none of their roles is coloured.
    static func color(for roles: [DiscordRole]) -> Color? {
        let coloured = roles.filter { ($0.color ?? 0) > 0 }
        guard let role = coloured.max(by: {
            ($0.position ?? 0) < ($1.position ?? 0)
        }), let value = role.color, value > 0 else {
            return nil
        }
        return Color(hex: UInt32(min(value, 0xFFFFFF)))
    }
}

struct DiscordPaletteColors {
    let rail: Color
    let sidebar: Color
    let chat: Color
    let surface: Color
    let input: Color
    let elevated: Color
    let selected: Color
    let text: Color
    let muted: Color
    let subtle: Color
    let accent: Color
    let green: Color
    let yellow: Color
    let danger: Color
    let divider: Color
    let badge: Color
}

enum DiscordPalette: String, CaseIterable, Identifiable {
    case dark
    case ash
    case onyx
    case light

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .dark:
            return "Dark"
        case .ash:
            return "Ash"
        case .onyx:
            return "Onyx"
        case .light:
            return "Light"
        }
    }

    var isLight: Bool {
        self == .light
    }

    var colors: DiscordPaletteColors {
        switch self {
        case .dark:
            return Self.darkColors
        case .ash:
            return Self.ashColors
        case .onyx:
            return Self.onyxColors
        case .light:
            return Self.lightColors
        }
    }

    private static let darkColors = DiscordPaletteColors(
        rail: Color(hex: 0x121214),
        sidebar: Color(hex: 0x1A1A1E),
        chat: Color(hex: 0x1A1A1E),
        surface: Color(hex: 0x242429),
        input: Color(hex: 0x222327),
        elevated: Color(hex: 0x28282D),
        selected: Color(hex: 0x33343A),
        text: Color(hex: 0xEFEFF1),
        muted: Color(hex: 0x96979E),
        subtle: Color(hex: 0x7C7D85),
        accent: Color(hex: 0x5865F2),
        green: Color(hex: 0x23A55A),
        yellow: Color(hex: 0xF0B232),
        danger: Color(hex: 0xF23F43),
        divider: Color.white.opacity(0.07),
        badge: Color(hex: 0xF23F43)
    )

    private static let ashColors = DiscordPaletteColors(
        rail: Color(hex: 0x2C2D32),
        sidebar: Color(hex: 0x323339),
        chat: Color(hex: 0x323339),
        surface: Color(hex: 0x36373E),
        input: Color(hex: 0x393A41),
        elevated: Color(hex: 0x3C3D45),
        selected: Color(hex: 0x44464F),
        text: Color(hex: 0xF3F3F4),
        muted: Color(hex: 0xABACB2),
        subtle: Color(hex: 0x8B8D94),
        accent: Color(hex: 0x5865F2),
        green: Color(hex: 0x23A55A),
        yellow: Color(hex: 0xF0B232),
        danger: Color(hex: 0xF23F43),
        divider: Color.white.opacity(0.08),
        badge: Color(hex: 0xF23F43)
    )

    private static let onyxColors = DiscordPaletteColors(
        rail: Color(hex: 0x000000),
        sidebar: Color(hex: 0x000000),
        chat: Color(hex: 0x000000),
        surface: Color(hex: 0x0A0A0C),
        input: Color(hex: 0x101013),
        elevated: Color(hex: 0x121214),
        selected: Color(hex: 0x1E1F24),
        text: Color(hex: 0xD4D5D8),
        muted: Color(hex: 0x81828A),
        subtle: Color(hex: 0x62636B),
        accent: Color(hex: 0x5865F2),
        green: Color(hex: 0x23A55A),
        yellow: Color(hex: 0xF0B232),
        danger: Color(hex: 0xF23F43),
        divider: Color.white.opacity(0.09),
        badge: Color(hex: 0xF23F43)
    )

    private static let lightColors = DiscordPaletteColors(
        rail: Color(hex: 0xF3F3F4),
        sidebar: Color(hex: 0xFBFBFB),
        chat: Color(hex: 0xFBFBFB),
        surface: Color(hex: 0xFFFFFF),
        input: Color(hex: 0xFFFFFF),
        elevated: Color(hex: 0xFFFFFF),
        selected: Color(hex: 0xE3E5E8),
        text: Color(hex: 0x2E2E34),
        muted: Color(hex: 0x6C6D76),
        subtle: Color(hex: 0x8A8B93),
        accent: Color(hex: 0x5865F2),
        green: Color(hex: 0x248046),
        yellow: Color(hex: 0xB7791F),
        danger: Color(hex: 0xDA373C),
        divider: Color.black.opacity(0.08),
        badge: Color(hex: 0xDA373C)
    )
}

enum DiscordAccentColor: String, CaseIterable, Identifiable {
    case `default`
    case blurple
    case green
    case yellow
    case red
    case fuchsia
    case purple
    case orange
    case teal

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .default:
            return "Default"
        case .blurple:
            return "Blurple"
        case .green:
            return "Green"
        case .yellow:
            return "Yellow"
        case .red:
            return "Red"
        case .fuchsia:
            return "Fuchsia"
        case .purple:
            return "Purple"
        case .orange:
            return "Orange"
        case .teal:
            return "Teal"
        }
    }

    var colorValue: UInt32? {
        switch self {
        case .default:
            return nil
        case .blurple:
            return 0x5865F2
        case .green:
            return 0x23A55A
        case .yellow:
            return 0xF0B232
        case .red:
            return 0xF23F43
        case .fuchsia:
            return 0xEB459E
        case .purple:
            return 0x9B59B6
        case .orange:
            return 0xE67E22
        case .teal:
            return 0x1ABC9C
        }
    }
}

final class DiscordThemeManager: ObservableObject {
    static let shared = DiscordThemeManager()

    @Published var palette: DiscordPalette {
        didSet {
            guard palette != oldValue else { return }
            defaults.set(palette.rawValue, forKey: paletteKey)
        }
    }

    @Published var accent: DiscordAccentColor {
        didSet {
            guard accent != oldValue else { return }
            defaults.set(accent.rawValue, forKey: accentKey)
        }
    }

    var accentColor: Color {
        if let value = accent.colorValue {
            return Color(hex: value)
        }
        return palette.colors.accent
    }

    private let defaults = UserDefaults.standard
    private let paletteKey = "UnoThemePalette"
    private let accentKey = "UnoThemeAccent"

    private init() {
        let defaults = UserDefaults.standard
        palette = DiscordPalette(
            rawValue: defaults.string(forKey: paletteKey) ?? ""
        ) ?? .dark
        accent = DiscordAccentColor(
            rawValue: defaults.string(forKey: accentKey) ?? ""
        ) ?? .default
    }
}

enum DiscordTheme {
    static var rail: Color {
        DiscordThemeManager.shared.palette.colors.rail
    }

    static var sidebar: Color {
        DiscordThemeManager.shared.palette.colors.sidebar
    }

    static var chat: Color {
        DiscordThemeManager.shared.palette.colors.chat
    }

    static var surface: Color {
        DiscordThemeManager.shared.palette.colors.surface
    }

    static var input: Color {
        DiscordThemeManager.shared.palette.colors.input
    }

    static var elevated: Color {
        DiscordThemeManager.shared.palette.colors.elevated
    }

    static var selected: Color {
        DiscordThemeManager.shared.palette.colors.selected
    }

    static var text: Color {
        DiscordThemeManager.shared.palette.colors.text
    }

    static var muted: Color {
        DiscordThemeManager.shared.palette.colors.muted
    }

    static var subtle: Color {
        DiscordThemeManager.shared.palette.colors.subtle
    }

    static var accent: Color {
        DiscordThemeManager.shared.accentColor
    }

    static var green: Color {
        DiscordThemeManager.shared.palette.colors.green
    }

    static var yellow: Color {
        DiscordThemeManager.shared.palette.colors.yellow
    }

    static var danger: Color {
        DiscordThemeManager.shared.palette.colors.danger
    }

    static var divider: Color {
        DiscordThemeManager.shared.palette.colors.divider
    }

    static var badge: Color {
        DiscordThemeManager.shared.palette.colors.badge
    }

    static var preferredColorScheme: ColorScheme {
        DiscordThemeManager.shared.palette.isLight ? .light : .dark
    }

    static let panelCornerRadius: CGFloat = 20
}

struct DiscordPanelShape: Shape {
    var cornerRadius: CGFloat = DiscordTheme.panelCornerRadius

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            topLeadingRadius: cornerRadius,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 0,
            style: .continuous
        )
        .path(in: rect)
    }
}
