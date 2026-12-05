import CoreText
import SwiftUI
import UIKit

/// Okie Crayon Box design tokens. One source of truth for the app and its extensions.
/// Warm fridge-door paper in light mode, deep night blue in dark.
enum Palette {
    /// Screen background everywhere.
    static let paper = dynamic(0xFFF8EC, 0x161C2B)
    /// Cards, rows, Okie's bubbles, text fields.
    static let card = dynamic(0xFFFFFF, 0x222B40)
    /// 2px ring on cards and rows. Never for text.
    static let line = dynamic(0xEADBC2, 0x34405C)
    /// All main text.
    static let ink = dynamic(0x1F2A44, 0xF5EFE2)
    /// Hints, times, helper lines.
    static let inkSoft = dynamic(0x55607A, 0xB9C1D4)
    /// The one action color.
    static let crayonBlue = dynamic(0x1F4E99, 0x9DBBF0)
    static let onCrayonBlue = dynamic(0xFFFFFF, 0x10203F)
    /// Okie and you. Same in both themes.
    static let sunny = dynamic(0xF7B32B, 0xF7B32B)
    static let onSunny = dynamic(0x1F2A44, 0x1F2A44)
    /// Okie's outline: cream in dark so Okie stays visible.
    static let okieLine = dynamic(0x1F4E99, 0xFFF8EC)
    /// Okie's yes.
    static let grass = dynamic(0x2A7530, 0x7FD08A)
    static let onGrass = dynamic(0xFFFFFF, 0x10261A)
    static let grassSoft = dynamic(0xE3F3E1, 0x24402A)
    /// Okie's rare no. Text only.
    static let brick = dynamic(0xB93A1A, 0xFF9A7A)
    /// Doodles only.
    static let crayonRed = dynamic(0xE4572E, 0xE4572E)
    /// Quiet fills.
    static let sky = dynamic(0xE3EDFB, 0x22304D)

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

extension Color {
    static let okPaper = Color(uiColor: Palette.paper)
    static let okCard = Color(uiColor: Palette.card)
    static let okLine = Color(uiColor: Palette.line)
    static let okInk = Color(uiColor: Palette.ink)
    static let okInkSoft = Color(uiColor: Palette.inkSoft)
    static let okBlue = Color(uiColor: Palette.crayonBlue)
    static let okOnBlue = Color(uiColor: Palette.onCrayonBlue)
    static let okSunny = Color(uiColor: Palette.sunny)
    static let okOnSunny = Color(uiColor: Palette.onSunny)
    static let okGrass = Color(uiColor: Palette.grass)
    static let okOnGrass = Color(uiColor: Palette.onGrass)
    static let okGrassSoft = Color(uiColor: Palette.grassSoft)
    static let okBrick = Color(uiColor: Palette.brick)
    static let okRed = Color(uiColor: Palette.crayonRed)
    static let okSky = Color(uiColor: Palette.sky)

    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

// MARK: - Type

/// Two families: Patrick Hand is Okie's voice and the big titles; Nunito is everything
/// you read or tap. Fonts ship in the bundle and register on first use.
enum OkieFonts {
    static let hand = "PatrickHand-Regular"
    static let files = ["PatrickHand-Regular", "Nunito-Regular", "Nunito-SemiBold", "Nunito-Bold", "Nunito-ExtraBold"]

    private static let registered: Bool = {
        for name in files {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        #if DEBUG
        for name in files where UIFont(name: name, size: 12) == nil {
            assertionFailure("Font \(name) didn't register")
        }
        #endif
        return true
    }()

    static func register() { _ = registered }

    static func sansName(_ weight: Font.Weight) -> String {
        switch weight {
        case .heavy, .black: return "Nunito-ExtraBold"
        // The design loads Nunito 400, 600 and 800 only, so its 700 draws as 800.
        case .bold: return "Nunito-ExtraBold"
        case .semibold, .medium: return "Nunito-SemiBold"
        default: return "Nunito-Regular"
        }
    }

    static func uiHand(_ size: CGFloat) -> UIFont {
        register()
        return UIFont(name: hand, size: size) ?? .systemFont(ofSize: size)
    }

    static func uiSans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> UIFont {
        register()
        return UIFont(name: sansName(weight), size: size) ?? .systemFont(ofSize: size)
    }
}

/// The type scale. Each style carries its CSS line height, so wrapped lines sit where the
/// design puts them.
struct OkieType {
    var font: Font
    var size: CGFloat
    /// CSS line-height multiple. nil keeps the font's own ("normal" in CSS).
    var lineHeight: CGFloat?

    /// The font's own line height as a multiple of its size (hhea ascent + descent).
    var naturalLineHeight: CGFloat = 1.364

    static func hand(_ size: CGFloat, _ lineHeight: CGFloat? = 1.05) -> OkieType {
        OkieFonts.register()
        return OkieType(font: .custom(OkieFonts.hand, fixedSize: size), size: size, lineHeight: lineHeight,
                        naturalLineHeight: 1.354)
    }

    /// Nunito. `.heavy` is 800 (ExtraBold), `.bold` 700, `.semibold` 600.
    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular, _ lineHeight: CGFloat? = nil) -> OkieType {
        OkieFonts.register()
        return OkieType(font: .custom(OkieFonts.sansName(weight), fixedSize: size), size: size, lineHeight: lineHeight)
    }

    // Okie's voice
    static let okieShout = hand(64, 1)
    static let okieTitle = hand(44, 1.05)
    static let okieHeading = hand(32, 1.1)
    static let okieSays = hand(22, 1.25)
    // Interface
    static let number = sans(30, .heavy, 1.05)
    static let body = sans(18, .regular, 1.4)
    static let bodyStrong = sans(18, .heavy, 1.3)
    static let button = sans(19, .heavy, 1.2)
    static let label = sans(16, .bold, 1.3)
    static let small = sans(15, .regular, 1.35)
}

extension View {
    /// Sets the font and the line height the design uses, in points.
    /// Sets the font and the CSS line height, in points. SwiftUI's own line-height
    /// modifier wraps early and clips, so this uses line spacing (looser than the font)
    /// or trims half the difference above and below (tighter, single lines).
    @ViewBuilder
    func okType(_ type: OkieType) -> some View {
        if let lh = type.lineHeight {
            let natural = type.size * type.naturalLineHeight
            let extra = type.size * lh - natural
            if extra >= 0 {
                font(type.font).lineSpacing(extra).padding(.vertical, extra / 2)
            } else {
                font(type.font).padding(.vertical, extra / 2)
            }
        } else {
            font(type.font)
        }
    }

    /// Shorthand for one-off sizes in the design.
    func hand(_ size: CGFloat, _ lineHeight: CGFloat? = 1.05) -> some View { okType(.hand(size, lineHeight)) }
    func sans(_ size: CGFloat, _ weight: Font.Weight = .regular, _ lineHeight: CGFloat? = nil) -> some View {
        okType(.sans(size, weight, lineHeight))
    }
}

/// Spacing tokens.
enum Space {
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s8: CGFloat = 32
    static let s10: CGFloat = 40
}

/// The crayon corner: each corner nudged a little so shapes look hand-cut (20/24/18/26).
struct CrayonShape: Shape {
    var tl: CGFloat = 20, tr: CGFloat = 24, br: CGFloat = 18, bl: CGFloat = 26
    func path(in rect: CGRect) -> Path {
        let m = min(rect.width, rect.height) / 2
        return Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(
            topLeading: min(tl, m), bottomLeading: min(bl, m), bottomTrailing: min(br, m), topTrailing: min(tr, m)),
            style: .circular)
    }
}
