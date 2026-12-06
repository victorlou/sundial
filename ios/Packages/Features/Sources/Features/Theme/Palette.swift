import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The colour tokens of design §2, with the brand values of 09 §2. Each adapts to dark mode and to Increase Contrast.
/// Only `warnSevere` is a state colour (ADR-015 V-1). The values live here, not in an asset catalog, so they're
/// in one reviewable place and the package's command-line tests can build them. A namespace, not `Color`
/// statics, so `background` and `separator` don't clash with SwiftUI's own shape styles.
public enum Palette {
    public static let background = Color.token(light: 0xF2F4F7, dark: 0x0F1420)
    public static let surface = Color.token(light: 0xFFFFFF, dark: 0x18202F)
    public static let label = Color.token(light: 0x1B2333, dark: 0xE9EDF4)
    public static let secondaryLabel = Color.token(light: 0x556070, dark: 0xA2ACBD, lightHigh: 0x3D4654, darkHigh: 0xC4CCD9)
    public static let separator = Color.token(light: 0xDCE1E8, dark: 0x27304A, lightHigh: 0xB8C0CC, darkHigh: 0x3A4566)
    /// The empty tick circle. The same as `secondaryLabel`, so at least 3:1.
    public static let ring = secondaryLabel
    public static let accent = Color.token(light: 0x3D5A8C, dark: 0x93AEDB, lightHigh: 0x2E4670, darkHigh: 0xB4C8EA)
    public static let onAccent = Color.token(light: 0xFFFFFF, dark: 0x0F1420)
    /// Decorative: apricot in light mode, the Haze moon in dark mode.
    public static let sun = Color.token(light: 0xE39B5B, dark: 0xA2ACBD)
    public static let warnSevere = Color.token(light: 0xB42318, dark: 0xFF6B61)
    public static let missed = secondaryLabel
}

extension Color {
    /// A colour that follows the appearance and, where `lightHigh` or `darkHigh` is given, Increase Contrast.
    static func token(light: UInt32, dark: UInt32, lightHigh: UInt32? = nil, darkHigh: UInt32? = nil) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHigh = traits.accessibilityContrast == .high
            return UIColor(rgb: pick(isDark: isDark, isHigh: isHigh, light, dark, lightHigh, darkHigh))
        })
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let isHigh = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
            return NSColor(rgb: pick(isDark: isDark, isHigh: isHigh, light, dark, lightHigh, darkHigh))
        })
        #endif
    }

    static func pick(isDark: Bool, isHigh: Bool, _ light: UInt32, _ dark: UInt32, _ lightHigh: UInt32?, _ darkHigh: UInt32?) -> UInt32 {
        switch (isDark, isHigh) {
        case (false, false): light
        case (true, false): dark
        case (false, true): lightHigh ?? light
        case (true, true): darkHigh ?? dark
        }
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
#else
private extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}
#endif
