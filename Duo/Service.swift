import SwiftUI

enum Service: String, CaseIterable, Identifiable {
    case discord
    case instagram

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discord:
            return "Discord"
        case .instagram:
            return "Instagram"
        }
    }

    var startURL: URL {
        switch self {
        case .discord:
            return URL(string: "https://discord.com/app")!
        case .instagram:
            return URL(string: "https://www.instagram.com/")!
        }
    }

    var symbol: String {
        switch self {
        case .discord:
            return "bubble.left.and.bubble.right.fill"
        case .instagram:
            return "camera.fill"
        }
    }

    var tint: Color {
        switch self {
        case .discord:
            return Color(red: 0.345, green: 0.396, blue: 0.949)
        case .instagram:
            return Color(red: 0.894, green: 0.251, blue: 0.373)
        }
    }
}
