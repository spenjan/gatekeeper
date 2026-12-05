import SwiftUI
import UIKit

/// Text laid out with an exact CSS line height, wrapping, never clipped. SwiftUI's own
/// line heights can't go below a font's natural one without clipping, and Okie's titles
/// and bubbles sit tighter than that (Patrick Hand at 1.05 and 1.25).
struct CSSText: View {
    var text: String
    var font: UIFont
    var lineHeight: CGFloat
    var color: UIColor
    var alignment: NSTextAlignment = .natural

    var body: some View {
        // CSS centres the font's ascent+descent in each line (half-leading); UIKit pins a
        // fixed-height line's glyphs higher. Measured against Chrome, the glyphs come down by
        // 0.44 of the trimmed space. Offset moves drawing, not layout.
        let natural = font.ascender - font.descender
        let down = lineHeight < natural ? (natural - lineHeight) * 0.44 : -(lineHeight - natural) / 2
        // The canvas is drawn with a margin all round so glyphs that reach past their line
        // (apostrophes, descenders) aren't clipped, then the margin is taken back out of layout.
        let margin = ceil(lineHeight * 0.5)
        Label(text: text, font: font, lineHeight: lineHeight, color: color, alignment: alignment, margin: margin)
            .padding(-margin)
            .offset(y: down)
            .accessibilityElement()
            .accessibilityLabel(text)
    }
}

private struct Label: UIViewRepresentable {
    var text: String
    var font: UIFont
    var lineHeight: CGFloat
    var color: UIColor
    var alignment: NSTextAlignment
    var margin: CGFloat

    func makeUIView(context: Context) -> TextCanvas {
        let view = TextCanvas()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.contentMode = .redraw
        view.clipsToBounds = false
        return view
    }

    func updateUIView(_ view: TextCanvas, context: Context) {
        view.margin = margin
        view.make = { attributed(color: color.resolvedColor(with: $0)) }
        view.setNeedsDisplay()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TextCanvas, context: Context) -> CGSize? {
        // CSS shrink-to-fit: one line's width if it fits, else all the width offered.
        let string = attributed(color: color)
        let oneLine = ceil(measure(string, .greatestFiniteMagnitude).width)
        let offered = proposal.width.map { $0 - 2 * margin }
        let width = offered.map { min($0, oneLine) } ?? oneLine
        return CGSize(width: width + 2 * margin, height: measure(string, width).height + 2 * margin)
    }

    private func measure(_ string: NSAttributedString, _ width: CGFloat) -> CGRect {
        string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin], context: nil)
    }

    private func attributed(color: UIColor) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.minimumLineHeight = lineHeight
        p.maximumLineHeight = lineHeight
        p.alignment = alignment
        return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }
}

/// Draws with the same text system the size was measured with, so lines break identically.
final class TextCanvas: UIView {
    var make: ((UITraitCollection) -> NSAttributedString)?
    var margin: CGFloat = 0
    override func draw(_ rect: CGRect) {
        make?(traitCollection).draw(with: CGRect(x: margin, y: margin, width: bounds.width - 2 * margin,
                                                 height: .greatestFiniteMagnitude),
                                    options: [.usesLineFragmentOrigin], context: nil)
    }
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsDisplay()
    }
}

/// Wrapping Nunito text that breaks lines the way the browser does. SwiftUI's Text avoids
/// leaving one word on the last line by pulling a word down early; the design doesn't.
struct OkieText: View {
    var text: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    /// CSS line-height multiple; nil = the font's own.
    var lineHeight: CGFloat? = nil
    var color: UIColor = Palette.ink
    var alignment: NSTextAlignment = .natural

    var body: some View {
        let font = OkieFonts.uiSans(size, weight)
        CSSText(text: text, font: font, lineHeight: lineHeight.map { $0 * size } ?? (font.ascender - font.descender),
                color: color, alignment: alignment)
    }
}
