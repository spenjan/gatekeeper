import SwiftUI
import UIKit

/// Rubber Stamp design tokens. One source of truth for the app and its extensions.
/// Paper and ink in light mode; ink-blue night paper in dark mode.
enum Palette {
    /// Page background: carbon-copy blue paper.
    static let paper = dynamic(0xE6EBF0, 0x10172A)
    /// Raised surfaces: slips, cards, text fields.
    static let slip = dynamic(0xF4F6F9, 0x18213A)
    /// Hairlines and dashed rules.
    static let rule = dynamic(0xC3CCD8, 0x2A3654)
    /// Primary text, filled buttons, the default stamp.
    static let ink = dynamic(0x1B2A44, 0xE6EBF0)
    /// Secondary text.
    static let inkSoft = dynamic(0x4B5A72, 0x9AA8BF)
    /// Text on an ink-filled surface.
    static let onInk = dynamic(0xE6EBF0, 0x10172A)
    /// Granted stamp and states.
    static let granted = dynamic(0x1F7A4D, 0x3FA874)
    /// Denied stamp and states.
    static let denied = dynamic(0xC2362B, 0xE0584B)
    /// Waiting states: cooldown, time's up.
    static let waiting = dynamic(0x9A6B12, 0xD9A441)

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
    static let gkPaper = Color(uiColor: Palette.paper)
    static let gkSlip = Color(uiColor: Palette.slip)
    static let gkRule = Color(uiColor: Palette.rule)
    static let gkInk = Color(uiColor: Palette.ink)
    static let gkInkSoft = Color(uiColor: Palette.inkSoft)
    static let gkOnInk = Color(uiColor: Palette.onInk)
    static let gkGranted = Color(uiColor: Palette.granted)
    static let gkDenied = Color(uiColor: Palette.denied)
    static let gkWaiting = Color(uiColor: Palette.waiting)
}

/// Type scale. Headlines and stamps are heavy, condensed and uppercase; the user's own
/// words and times are monospaced; everything else is the system text face.
enum TypeScale {
    static func display(_ size: CGFloat = 34) -> Font { .system(size: size, weight: .heavy).width(.condensed) }
    static let title = Font.system(size: 22, weight: .heavy).width(.condensed)
    static let label = Font.system(size: 13, weight: .bold).width(.condensed)
    static let body = Font.system(size: 16)
    static let callout = Font.system(size: 14)
    static let footnote = Font.system(size: 12.5)
    static let words = Font.system(size: 15, design: .monospaced)
    static let wordsSmall = Font.system(size: 12, design: .monospaced)
}

/// Spacing on a 4-point grid, and the two corner radii the system uses.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    /// Slips and cards: paper has nearly square corners.
    static let slipRadius: CGFloat = 4
    /// Buttons.
    static let buttonRadius: CGFloat = 6
}
