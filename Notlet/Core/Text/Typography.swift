import AppKit

extension NSAttributedString.Key {
    /// Heading level 1…3 (semantic; the font is derived from it).
    static let notletHeading = NSAttributedString.Key("notletHeading")
    /// Inline code / monospace span (semantic).
    static let notletCode = NSAttributedString.Key("notletCode")
    /// On a checkbox attachment character: `true` when checked.
    static let notletCheckbox = NSAttributedString.Key("notletCheckbox")
}

/// Everything the text engine needs to know about the user's typography choices. A value type so
/// it can cross to background tasks (fonts are rebuilt where they are used).
struct TextStyle: Sendable, Equatable {
    var fontChoice: AppSettings.FontChoice = .system
    var customFontName: String = ""
    var fontSize: CGFloat = 14
    var lineHeightMultiple: CGFloat = 1.35
    var bulletGlyph: String = "•"

    init(fontChoice: AppSettings.FontChoice = .system, customFontName: String = "", fontSize: CGFloat = 14,
         lineHeightMultiple: CGFloat = 1.35, bulletGlyph: String = "•") {
        self.fontChoice = fontChoice
        self.customFontName = customFontName
        self.fontSize = fontSize
        self.lineHeightMultiple = lineHeightMultiple
        self.bulletGlyph = bulletGlyph
    }

    init(baseFont: NSFont, lineHeightMultiple: CGFloat, bulletGlyph: String) {
        self.init(fontChoice: .custom, customFontName: baseFont.fontName, fontSize: baseFont.pointSize,
                  lineHeightMultiple: lineHeightMultiple, bulletGlyph: bulletGlyph)
    }

    var baseFont: NSFont { Typography.baseFont(choice: fontChoice, customName: customFontName, size: fontSize) }
}

enum Typography {
    /// Horizontal distance per list/indent level.
    static let indentStep: CGFloat = 22

    static func headingScale(_ level: Int) -> CGFloat {
        switch level {
        case 1: 1.5
        case 2: 1.3
        case 3: 1.15
        default: 1
        }
    }

    static func baseFont(choice: AppSettings.FontChoice, customName: String, size: CGFloat) -> NSFont {
        let system = NSFont.systemFont(ofSize: size)
        switch choice {
        case .system:
            return system
        case .rounded:
            return system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        case .serif:
            return system.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        case .mono:
            return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        case .custom:
            return NSFont(name: customName, size: size) ?? system
        }
    }

    /// Derives a display font from semantic traits.
    static func font(base: NSFont, bold: Bool, italic: Bool, heading: Int, code: Bool) -> NSFont {
        let size = base.pointSize * headingScale(heading)
        var font: NSFont
        if code {
            font = NSFont.monospacedSystemFont(ofSize: size * 0.92, weight: (bold || heading > 0) ? .semibold : .regular)
        } else {
            font = NSFont(descriptor: base.fontDescriptor, size: size) ?? base
            if bold || heading > 0 {
                font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
                if !font.fontDescriptor.symbolicTraits.contains(.bold) {
                    // Fonts without a bold face: fall back to a heavier system weight.
                    font = NSFont.systemFont(ofSize: size, weight: .semibold)
                }
            }
        }
        if italic {
            let converted = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            if converted.fontDescriptor.symbolicTraits.contains(.italic) {
                font = converted
            } else {
                let desc = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.italic))
                font = NSFont(descriptor: desc, size: size) ?? font
            }
        }
        return font
    }

    static func traits(of font: NSFont) -> (bold: Bool, italic: Bool) {
        let t = font.fontDescriptor.symbolicTraits
        let weight = (font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any])?[.weight] as? CGFloat ?? 0
        return (t.contains(.bold) || weight >= 0.3, t.contains(.italic))
    }

    static func isMonospaced(_ font: NSFont) -> Bool {
        font.fontDescriptor.symbolicTraits.contains(.monoSpace) || font.isFixedPitch
    }

    /// Background tint for inline code spans (adapts to appearance at draw time).
    static let codeBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.09) : NSColor.black.withAlphaComponent(0.055)
    }
}
