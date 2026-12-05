import UIKit

/// The still (non-animated) Okie, for the places iOS draws: the shield icon and the
/// picture on a notification. Drawn from Shared/OkieStill.xcassets, placed in the same
/// frame the animated Okie uses (OkieView: the design's viewBox -6 -6 232 160 fitted into
/// w x floor(w*150/220)), so a still Okie `w` wide sits exactly where an animated one would.
enum OkieStillArt {
    enum Mood: String, CaseIterable {
        case hello, listening, thinking, okay, hmm, napping

        /// Where each still image sits in the drawing's units (x, y, w, h).
        var rect: CGRect {
            switch self {
            case .hello: CGRect(x: 6.6, y: 22.8, width: 212.6, height: 121.4)
            case .listening: CGRect(x: 6.6, y: 22.8, width: 200.2, height: 121.4)
            case .thinking: CGRect(x: 6.6, y: 4.4, width: 216.8, height: 139.8)
            case .okay: CGRect(x: 6.6, y: 9.2, width: 202.4, height: 135.0)
            case .hmm: CGRect(x: 6.6, y: 22.8, width: 193.0, height: 121.4)
            case .napping: CGRect(x: 6.6, y: 13.8, width: 204.6, height: 130.4)
            }
        }
    }

    /// Blue lines on paper (light), cream lines on night paper (dark).
    static func source(_ mood: Mood, dark: Bool) -> UIImage? {
        UIImage(named: "okie-\(mood.rawValue)-\(dark ? "cream" : "blue")-still",
                in: Bundle(for: BundleToken.self), compatibleWith: nil)
    }

    /// Okie alone, `width` points wide, `floor(width * 150 / 220)` tall, transparent around it.
    static func image(_ mood: Mood, width: CGFloat, dark: Bool, scale: CGFloat = 3) -> UIImage {
        let size = CGSize(width: width, height: height(width))
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(mood, width: width, at: .zero, dark: dark)
        }
    }

    /// A square tile in `background` with Okie `okieWidth` wide in the middle: the
    /// notification picture (the boards' 40pt icon tile with a 34pt Okie).
    static func tile(_ mood: Mood, side: CGFloat = 40, okieWidth: CGFloat = 34, background: UIColor,
                     dark: Bool = false, scale: CGFloat = 6) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = scale
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            background.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            let h = height(okieWidth)
            draw(mood, width: okieWidth, at: CGPoint(x: (side - okieWidth) / 2, y: (side - h) / 2), dark: dark)
        }
    }

    static func height(_ width: CGFloat) -> CGFloat { (width * 150 / 220).rounded(.down) }

    private static func draw(_ mood: Mood, width: CGFloat, at origin: CGPoint, dark: Bool) {
        guard let art = source(mood, dark: dark) else { return }
        let h = height(width)
        let k = min(width / 232, h / 160)
        let ox = origin.x + (width - 232 * k) / 2 + 6 * k
        let oy = origin.y + (h - 160 * k) / 2 + 6 * k
        let r = mood.rect
        art.draw(in: CGRect(x: ox + r.minX * k, y: oy + r.minY * k, width: r.width * k, height: r.height * k))
    }

    private final class BundleToken {}
}
