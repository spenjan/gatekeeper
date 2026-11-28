import SwiftUI

// MARK: - Stamp

/// The stamp mark. `slam` animates it in like a rubber stamp hitting paper.
struct StampView: View {
    let stamp: Stamp
    var width: CGFloat = 180
    var slam = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

    var body: some View {
        Image(uiImage: StampArt.image(stamp, width: width, style: scheme == .dark ? .dark : .light))
            .accessibilityLabel(stamp.rawValue.capitalized)
            .scaleEffect(slam && !landed && !reduceMotion ? 1.7 : 1)
            .opacity(slam && !landed ? 0 : 1)
            .onAppear {
                guard slam else { return }
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.28, dampingFraction: 0.55)) {
                    landed = true
                }
            }
            .sensoryFeedback(.impact(weight: .heavy), trigger: landed) { _, new in slam && new }
    }
}

// MARK: - Buttons

/// Primary action: ink-filled, uppercase, condensed.
struct InkButtonStyle: ButtonStyle {
    var color: Color = .gkInk
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .heavy).width(.condensed))
            .textCase(.uppercase)
            .tracking(1.2)
            .foregroundStyle(Color.gkOnInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(color, in: .rect(cornerRadius: Space.buttonRadius))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// Secondary action: plain soft ink text.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.gkInkSoft)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == InkButtonStyle {
    static var ink: InkButtonStyle { InkButtonStyle() }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
}

// MARK: - Surfaces

/// A paper slip: raised surface with a hairline and nearly square corners.
struct SlipModifier: ViewModifier {
    var padding: CGFloat = Space.l
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.gkSlip, in: .rect(cornerRadius: Space.slipRadius))
            .overlay(RoundedRectangle(cornerRadius: Space.slipRadius).strokeBorder(Color.gkRule, lineWidth: 1))
    }
}

extension View {
    func slip(padding: CGFloat = Space.l) -> some View { modifier(SlipModifier(padding: padding)) }

    /// The paper background every screen sits on.
    func paperBackground() -> some View {
        background(Color.gkPaper.ignoresSafeArea())
    }
}

/// A dashed hairline, like a tear line on a form.
struct DashedRule: View {
    var body: some View {
        Line()
            .stroke(Color.gkRule, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .frame(height: 1)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return p
        }
    }
}

// MARK: - Text

/// Big heavy condensed uppercase headline.
struct Headline: View {
    let text: String
    var size: CGFloat = 34
    init(_ text: String, size: CGFloat = 34) { self.text = text; self.size = size }
    var body: some View {
        Text(text)
            .font(TypeScale.display(size))
            .textCase(.uppercase)
            .foregroundStyle(Color.gkInk)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Small uppercase label above a group.
struct GroupLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(TypeScale.label)
            .textCase(.uppercase)
            .tracking(1.4)
            .foregroundStyle(Color.gkInkSoft)
    }
}

/// The user's own words, always in the typewriter face and in quotes.
struct TheirWords: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text("\u{201C}\(text)\u{201D}")
            .font(TypeScale.words)
            .foregroundStyle(Color.gkInk)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A small filled status tag: OPEN, DENIED, WAIT.
struct StatusTag: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .heavy).width(.condensed))
            .tracking(1)
            .foregroundStyle(Color.gkOnInk)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color, in: .rect(cornerRadius: 3))
    }
}

/// "— or —" between two ways to do the same thing.
struct OrDivider: View {
    var body: some View {
        HStack(spacing: Space.m) {
            Rectangle().fill(Color.gkRule).frame(height: 1)
            Text("or")
                .font(TypeScale.label)
                .textCase(.uppercase)
                .tracking(1.4)
                .foregroundStyle(Color.gkInkSoft)
                .fixedSize()
            Rectangle().fill(Color.gkRule).frame(height: 1)
        }
        .accessibilityHidden(true)
    }
}

/// The one way to dismiss a sheet: the system close button (an X), top left.
struct CloseButton: ToolbarContent {
    var disabled = false
    let action: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(role: .close, action: action)
                .disabled(disabled)
        }
    }
}

extension View {
    /// House rule: text never truncates. It takes the height it needs and wraps.
    func wraps() -> some View { fixedSize(horizontal: false, vertical: true) }
}
