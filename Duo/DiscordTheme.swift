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

enum DiscordTheme {
    // Uno's dark violet palette, drawn from the Discord iOS app.
    static let rail = Color(hex: 0x0B0813)
    static let sidebar = Color(hex: 0x1C1730)
    static let chat = Color(hex: 0x1C1730)
    static let surface = Color(hex: 0x2A2243)
    static let input = Color(hex: 0x332A52)
    static let elevated = Color(hex: 0x3A3060)
    static let selected = Color(hex: 0x473A73)
    static let text = Color(hex: 0xF2F0F7)
    static let muted = Color(hex: 0xB8B1CC)
    static let subtle = Color(hex: 0x8F87A8)
    static let accent = Color(hex: 0x5865F2)
    static let green = Color(hex: 0x23A55A)
    static let yellow = Color(hex: 0xF0B232)
    static let danger = Color(hex: 0xF23F43)
    static let divider = Color.white.opacity(0.07)
    static let badge = Color(hex: 0xF23F43)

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
