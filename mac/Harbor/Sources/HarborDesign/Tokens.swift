import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Ember palette and shared metrics. One source for the Mac and companion apps.
/// Values mirror landscape/src/tokens.css and the design canvas; label color on orange is near-black on purpose (white fails contrast).
public enum HarborColor {
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
        #else
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light) })
        #endif
    }
    public static let canvas = dyn(0xF7EFE6, 0x140E0B)
    public static let surface = dyn(0xFFFFFF, 0x1F1511)
    public static let surfaceRaised = dyn(0xFBF4EC, 0x2A1D17)
    public static let line = dyn(0xEADBCB, 0x3A2A22)
    public static let text = dyn(0x2B1D16, 0xF6EBE2)
    public static let textSecondary = dyn(0x7A6458, 0xB39A8A)
    public static let accent = Color(boxHex: 0xF97316)
    public static let accentText = dyn(0xC2410C, 0xFB923C)
    public static let onAccent = Color(boxHex: 0x1A0F0A)
    public static let waiting = dyn(0x854D0E, 0xF5B544)
    public static let tasks = dyn(0x7C3AED, 0xC58BFF)
    public static let pr = dyn(0x1D4ED8, 0x6EA8FF)
    public static let ci = dyn(0xB91C1C, 0xFF6B5B)
    public static let dirty = dyn(0x0F766E, 0x3FC9B0)
    public static let quiet = dyn(0x5B6472, 0x8FA3B5)
    public static let heroStart = dyn(0xC2410C, 0xC2410C)
    public static let heroEnd = dyn(0x8F2F0B, 0x7C2A0A)

    /// Eight app colors drawn from Ember. A project keeps the same one forever (see `AppColor.index(for:)`).
    public static let appHex: [UInt32] = [0xF97316, 0xE0475B, 0xF5B544, 0xC2410C, 0xE8794B, 0xB45309, 0xFB923C, 0xD4506A]
}

public enum AppColor {
    /// Stable index from a project id (djb2), so a box never changes color between launches.
    public static func index(for id: String) -> Int {
        var h: UInt32 = 5381
        for u in id.unicodeScalars { h = (h &* 33) &+ u.value }
        return Int(h % UInt32(HarborColor.appHex.count))
    }
    public static func hex(for id: String) -> UInt32 { HarborColor.appHex[index(for: id)] }
    /// Black or white glyph, whichever has the higher contrast on the tile color.
    public static func glyphIsDark(on hex: UInt32) -> Bool { contrast(hex, 0x241812) >= contrast(hex, 0xFFFFFF) }
    static func luminance(_ hex: UInt32) -> Double {
        func f(_ v: UInt32) -> Double { let c = Double(v) / 255; return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * f((hex >> 16) & 0xFF) + 0.7152 * f((hex >> 8) & 0xFF) + 0.0722 * f(hex & 0xFF)
    }
    public static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

public enum HarborSpace { public static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16, s5: CGFloat = 24, s6: CGFloat = 32 }
public enum HarborRadius { public static let chip: CGFloat = 9, control: CGFloat = 12, card: CGFloat = 20, tile: CGFloat = 0.3 /* fraction of side */ }

/// Brand faces when installed or bundled, system faces otherwise.
public enum HarborFont {
    static func has(_ name: String) -> Bool {
        #if canImport(UIKit)
        return UIFont(name: name, size: 12) != nil
        #else
        return NSFont(name: name, size: 12) != nil
        #endif
    }
    public static func display(_ size: CGFloat) -> Font { has("Bricolage Grotesque") ? .custom("Bricolage Grotesque", size: size).weight(.heavy) : .system(size: size, weight: .heavy, design: .rounded) }
    public static func mono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font { has("JetBrains Mono") ? .custom("JetBrains Mono", size: size).weight(weight) : .system(size: size, weight: weight, design: .monospaced) }
}

public extension Color {
    init(boxHex hex: UInt32) { self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1) }
}
#if canImport(UIKit)
extension UIColor { convenience init(hex: UInt32) { self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1) } }
#else
extension NSColor { convenience init(hex: UInt32) { self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1) } }
#endif
