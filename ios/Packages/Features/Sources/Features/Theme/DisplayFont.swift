import CoreText
import SwiftUI

/// Newsreader, the display face (09 §3), for large titles only (design §2). The bundled file is a variable font:
/// the optical size axis is set to the point size, clamped to the font's 6–72 range.
enum DisplayFont {
    /// Read from the bundled file, so nothing needs registering. Nil only if the file is missing.
    nonisolated(unsafe) static let descriptor: CTFontDescriptor? = {
        guard let url = Bundle.module.url(forResource: "Newsreader", withExtension: "ttf"),
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        return descriptors.first
    }()

    /// 'opsz' and 'wght', as OpenType axis tags.
    static let opticalSizeAxis = 0x6F70_737A
    static let weightAxis = 0x7767_6874

    /// - Parameter weight: 400 (Regular) to 500 (Medium), per 09 §3.
    static func font(size: CGFloat, weight: CGFloat = 400) -> Font {
        guard let descriptor else { return .system(size: size, design: .serif) }
        let variation: [NSNumber: NSNumber] = [
            NSNumber(value: opticalSizeAxis): NSNumber(value: Double(min(72, max(6, size)))),
            NSNumber(value: weightAxis): NSNumber(value: Double(weight)),
        ]
        let sized = CTFontDescriptorCreateCopyWithAttributes(
            descriptor, [kCTFontVariationAttribute: variation] as CFDictionary
        )
        return Font(CTFontCreateWithFontDescriptor(sized, size, nil))
    }
}

/// Sets Newsreader at a size that follows Dynamic Type, scaled like `textStyle` (`ScaledMetric` uses `UIFontMetrics`).
struct DisplayFontModifier: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: CGFloat

    init(size: CGFloat, relativeTo textStyle: Font.TextStyle, weight: CGFloat) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
        self.weight = weight
    }

    func body(content: Content) -> some View {
        content.font(DisplayFont.font(size: size, weight: weight))
    }
}

extension View {
    /// Newsreader for a large title. 22 pt and up (09 §3).
    func displayFont(size: CGFloat = 34, relativeTo textStyle: Font.TextStyle = .largeTitle, weight: CGFloat = 400) -> some View {
        modifier(DisplayFontModifier(size: size, relativeTo: textStyle, weight: weight))
    }
}
