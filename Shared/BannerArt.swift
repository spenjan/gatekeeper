import UIKit
import UserNotifications

/// The picture on the right of each banner. The question shows a mic over a
/// downward chevron, so the banner itself says "pull me down and speak".
/// Rulings show their stamp. Drawn on paper in light colors so they read as a slip
/// on either banner background.
enum BannerArt {
    enum Kind: String {
        case ask, granted, denied, wait, timesUp

        var stamp: Stamp? {
            switch self {
            case .ask: return nil
            case .granted: return .granted
            case .denied: return .denied
            case .wait: return .wait
            case .timesUp: return .timesUp
            }
        }
    }

    static func attachment(_ kind: Kind) -> UNNotificationAttachment? {
        guard let data = image(kind).pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gk-\(kind.rawValue)-\(UUID().uuidString).png")
        do {
            try data.write(to: url)
            return try UNNotificationAttachment(identifier: kind.rawValue, url: url, options: nil)
        } catch {
            return nil
        }
    }

    static func image(_ kind: Kind, side: CGFloat = 240) -> UIImage {
        let light = UITraitCollection(userInterfaceStyle: .light)
        let paper = Palette.paper.resolvedColor(with: light)
        let ink = Palette.ink.resolvedColor(with: light)
        let onInk = Palette.onInk.resolvedColor(with: light)
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 2

        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            paper.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))

            if let stamp = kind.stamp {
                let art = StampArt.image(stamp, width: side * 1.05, style: .light)
                let w = side * 1.05
                let h = w * art.size.height / art.size.width
                art.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
                return
            }

            // Mic in an ink circle, like the in-app mic button, with a chevron under it.
            let d = side * 0.5
            let circle = CGRect(x: (side - d) / 2, y: side * 0.12, width: d, height: d)
            ink.setFill()
            UIBezierPath(ovalIn: circle).fill()
            draw(symbol: "mic.fill", pointSize: d * 0.42, color: onInk, centeredIn: circle)

            let chevron = CGRect(x: 0, y: circle.maxY + side * 0.04, width: side, height: side * 0.26)
            draw(symbol: "chevron.compact.down", pointSize: side * 0.22, color: ink, centeredIn: chevron)
        }
    }

    private static func draw(symbol: String, pointSize: CGFloat, color: UIColor, centeredIn rect: CGRect) {
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .heavy)
        guard let image = UIImage(systemName: symbol, withConfiguration: config)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        let s = image.size
        image.draw(in: CGRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2, width: s.width, height: s.height))
    }
}
