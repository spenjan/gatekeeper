import UIKit

/// The rubber stamp: a tilted double-bordered rectangle with one word in it.
/// Drawn in code so the app, the shield (which only accepts a UIImage) and future
/// widgets all use the exact same mark.
enum Stamp: String, CaseIterable {
    case gated = "GATED"
    case granted = "GRANTED"
    case denied = "DENIED"
    case wait = "WAIT"
    case timesUp = "TIME\u{2019}S UP"

    var color: UIColor {
        switch self {
        case .gated: return Palette.ink
        case .granted: return Palette.grass
        case .denied: return Palette.brick
        case .wait, .timesUp: return Palette.dynamic(0x9A6B12, 0xD9A441)
        }
    }
}

enum StampArt {
    /// Renders a stamp as an image `width` points wide. The color is resolved for
    /// the given interface style, because extensions draw outside a view hierarchy.
    static func image(_ stamp: Stamp, width: CGFloat = 180,
                      style: UIUserInterfaceStyle = UITraitCollection.current.userInterfaceStyle) -> UIImage {
        let color = stamp.color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        return image(word: stamp.rawValue, color: color, width: width)
    }

    static func image(word: String, color: UIColor, width: CGFloat = 180, angle: CGFloat = -0.18) -> UIImage {
        let boxW = width * 0.84
        let boxH = width * 0.36
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let size = CGSize(width: width, height: width * 0.62)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.rotate(by: angle)

            let outer = CGRect(x: -boxW / 2, y: -boxH / 2, width: boxW, height: boxH)
            color.setStroke()
            let outerPath = UIBezierPath(roundedRect: outer, cornerRadius: width * 0.03)
            outerPath.lineWidth = max(2, width * 0.032)
            outerPath.stroke()

            let inset = width * 0.05
            let innerPath = UIBezierPath(roundedRect: outer.insetBy(dx: inset, dy: inset), cornerRadius: width * 0.015)
            innerPath.lineWidth = max(1, width * 0.012)
            innerPath.stroke()

            // Fit the word inside the inner box.
            let maxTextW = boxW - inset * 2 - width * 0.08
            var fontSize = boxH * 0.42
            var attrs: [NSAttributedString.Key: Any] = [:]
            var textSize = CGSize.zero
            repeat {
                let font = UIFont.systemFont(ofSize: fontSize, weight: .heavy, width: .condensed)
                attrs = [.font: font, .foregroundColor: color, .kern: fontSize * 0.08]
                textSize = (word as NSString).size(withAttributes: attrs)
                fontSize -= 1
            } while textSize.width > maxTextW && fontSize > 6
            (word as NSString).draw(at: CGPoint(x: -textSize.width / 2, y: -textSize.height / 2), withAttributes: attrs)
        }
    }
}
