import SwiftUI

/// Harbor brand tokens (mirrors the design tokens in landscape/src/tokens.css). Not yet adopted by existing views:
/// replace ad-hoc `Color(red:...)` literals with these when touching a view.
enum BC {
    // Brand
    static let ink = Color(bcHex: 0x1F2937)
    static let cream = Color(bcHex: 0xF4EFE8)
    static let orange = Color(bcHex: 0xF97316)
    static let night = Color(bcHex: 0x0B141D)
    static let orangeText = Color(bcHex: 0xC2410C)      // orange as text on cream

    // Surfaces
    enum Dark {
        static let bg = Color(bcHex: 0x0B141D), panel = Color(bcHex: 0x111E2A), panel2 = Color(bcHex: 0x16273A)
        static let line = Color(bcHex: 0x263A4D), fg = Color(bcHex: 0xE8EEF4), mute = Color(bcHex: 0x8FA3B5)
    }
    enum Light {
        static let bg = Color(bcHex: 0xF4EFE8), raised = Color(bcHex: 0xFBF8F3), sunk = Color(bcHex: 0xEAE3D8)
        static let line = Color(bcHex: 0xD9D1C4), fg = Color(bcHex: 0x1F2937), mute = Color(bcHex: 0x5B6472)
    }

    // Signals (dark-surface values; macOS views sit on system materials, so these are the default)
    static let waiting = Color(bcHex: 0xF5B544)
    static let tasks = Color(bcHex: 0xC58BFF)
    static let pr = Color(bcHex: 0x6EA8FF)
    static let ci = Color(bcHex: 0xFF6B5B)
    static let dirty = Color(bcHex: 0x3FC9B0)
    static let stale = Color(bcHex: 0x8FA3B5)

    // Shape and space
    enum Radius { static let chip: CGFloat = 9, control: CGFloat = 10, card: CGFloat = 12 }
    enum Space { static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16, s5: CGFloat = 24, s6: CGFloat = 32 }

    // Type: falls back to the system font when Bricolage Grotesque / JetBrains Mono are not installed
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .custom("Bricolage Grotesque", size: size).weight(weight)
    }
    static func mono(_ size: CGFloat) -> Font { .custom("JetBrains Mono", size: size) }
}

extension Color {
    init(bcHex hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
