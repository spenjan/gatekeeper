import SwiftUI
import UIKit

// Old Rubber Stamp names, mapped onto Crayon Box while screens move over.
// Delete once nothing references them.
extension Palette {
    static let slip = card
    static let rule = line
    static let onInk = dynamic(0xFFF8EC, 0x161C2B)
    static let granted = grass
    static let denied = brick
    static let waiting = dynamic(0x9A6B12, 0xD9A441)
}

extension Color {
    static let gkPaper = okPaper
    static let gkSlip = okCard
    static let gkRule = okLine
    static let gkInk = okInk
    static let gkInkSoft = okInkSoft
    static let gkOnInk = Color(uiColor: Palette.onInk)
    static let gkGranted = okGrass
    static let gkDenied = okBrick
    static let gkWaiting = Color(uiColor: Palette.waiting)
}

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

extension Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let slipRadius: CGFloat = 4
    static let buttonRadius: CGFloat = 6
}
