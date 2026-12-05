import SwiftUI

// The Crayon Box components. Every metric here comes from the every-screen design
// (390 x 844 boards); names follow what the pieces are called there.

// MARK: - Screen

/// Where a screen's content starts. The boards draw a 47pt status bar and measure from the
/// top edge; on a phone the content starts below the safe area (the Dynamic Island) with at
/// least the 16pt standard margin, and keeps any extra room the board gives it.
func okieTop(_ boardTop: CGFloat, safe: CGFloat) -> CGFloat {
    safe + max(16, boardTop - 47)
}

/// A full screen on paper. `top`, `side` and `bottom` are the board's padding measured
/// from the screen's edges; the top never tucks under the status bar.
struct OkieScreen<Content: View>: View {
    var top: CGFloat = 64
    var side: CGFloat = 24
    var bottom: CGFloat = 34
    var spacing: CGFloat = 16
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            VStack(alignment: alignment, spacing: spacing) { content }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, okieTop(top, safe: geo.safeAreaInsets.top))
                .padding(.horizontal, side)
                .padding(.bottom, max(bottom, geo.safeAreaInsets.bottom - 8))
                .ignoresSafeArea(.container)
        }
        .background(Color.okPaper.ignoresSafeArea())
        .foregroundStyle(Color.okInk)
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// The same, scrolling, for screens whose content can outgrow the phone.
struct OkieScrollScreen<Content: View>: View {
    var top: CGFloat = 48
    var side: CGFloat = 20
    var bottom: CGFloat = 20
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, okieTop(top, safe: geo.safeAreaInsets.top))
                    .padding(.horizontal, side)
                    .padding(.bottom, max(bottom, geo.safeAreaInsets.bottom))
            }
            .scrollBounceBehavior(.basedOnSize)
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .background(Color.okPaper.ignoresSafeArea())
        .foregroundStyle(Color.okInk)
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// Big hand-lettered title (Patrick Hand, line height 1.05).
struct OkieTitle: View {
    var text: String
    var size: CGFloat = 46
    var color: UIColor = Palette.ink
    var alignment: NSTextAlignment = .center
    var body: some View {
        CSSText(text: text, font: OkieFonts.uiHand(size), lineHeight: size * 1.05,
                color: color, alignment: alignment)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Helper copy under a title: 19/1.4 soft ink, centred.
struct OkieLede: View {
    var text: String
    var size: CGFloat = 19
    var alignment: TextAlignment = .center
    var body: some View {
        OkieText(text: text, size: size, lineHeight: 1.4, color: Palette.inkSoft,
                 alignment: alignment == .center ? .center : .natural)
    }
}

// MARK: - Buttons

enum OkieButtonKind {
    /// Crayon blue fill: the one main action.
    case primary
    /// Grass fill: "Open Instagram" after a yes.
    case open
    /// Card with a 3px blue ring.
    case secondary
    /// Just blue words.
    case text
}

struct OkieButtonStyle: ButtonStyle {
    var kind: OkieButtonKind = .primary
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .sans(19, .heavy)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(foreground)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(background, in: CrayonShape())
            .overlay {
                if kind == .secondary { CrayonShape().strokeBorder(Color.okBlue, lineWidth: 3) }
            }
            .contentShape(CrayonShape())
            .opacity(enabled || kind == .primary ? (configuration.isPressed ? 0.85 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: enabled ? .okOnBlue : .okInkSoft
        case .open: .okOnGrass
        case .secondary, .text: .okBlue
        }
    }

    private var background: Color {
        switch kind {
        case .primary: enabled ? .okBlue : .okLine
        case .open: .okGrass
        case .secondary: .okCard
        case .text: .clear
        }
    }
}

extension CrayonShape: InsettableShape {
    func inset(by amount: CGFloat) -> some InsettableShape { InsetCrayon(base: self, amount: amount) }
}

struct InsetCrayon: InsettableShape {
    var base: CrayonShape
    var amount: CGFloat
    func path(in rect: CGRect) -> Path {
        var b = base
        b.tl = max(0, b.tl - amount); b.tr = max(0, b.tr - amount)
        b.br = max(0, b.br - amount); b.bl = max(0, b.bl - amount)
        return b.path(in: rect.insetBy(dx: amount, dy: amount))
    }
    func inset(by more: CGFloat) -> some InsettableShape { InsetCrayon(base: base, amount: amount + more) }
}

struct OkieButton: View {
    var title: String
    var kind: OkieButtonKind = .primary
    var action: () -> Void
    init(_ title: String, kind: OkieButtonKind = .primary, action: @escaping () -> Void) {
        self.title = title; self.kind = kind; self.action = action
    }
    var body: some View {
        Button(title, action: action).buttonStyle(OkieButtonStyle(kind: kind))
    }
}

// MARK: - Okie talking

/// Okie's speech bubble: white card, 3px crayon-blue ring, Patrick Hand.
struct OkieBubble: View {
    var text: String
    var size: CGFloat = 22
    var alignment: TextAlignment = .leading
    var body: some View {
        CSSText(text: text, font: OkieFonts.uiHand(size), lineHeight: size * 1.25, color: Palette.ink,
                alignment: alignment == .center ? .center : .natural)
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .frame(maxWidth: alignment == .leading ? .infinity : nil, alignment: .leading)
            .background(Color.okCard, in: CrayonShape())
            .overlay(CrayonShape().strokeBorder(Color.okBlue, lineWidth: 3))
    }
}

/// Small Okie at the left, bubble beside it, bottoms lined up.
struct OkieSays: View {
    var mood: OkieMood
    var text: String
    var okieWidth: CGFloat = 92
    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            OkieView(mood: mood, width: okieWidth)
            OkieBubble(text: text)
        }
    }
}

/// Green time pill under a yes: "15 minutes".
struct TimePill: View {
    var text: String
    var body: some View {
        Text(text)
            .sans(18, .heavy)
            .foregroundStyle(Color.okGrass)
            .padding(.horizontal, 18)
            .frame(minHeight: 40)
            .background(Color.okGrassSoft, in: Capsule())
    }
}

// MARK: - Asking

/// The answer field: white, 3px blue ring, grows to fit what you type.
struct AskField: View {
    @Binding var text: String
    var prompt = "Tell Okie\u{2026}"
    var focused: FocusState<Bool>.Binding

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Color.okInkSoft), axis: .vertical)
            .focused(focused)
            .lineLimit(1...6)
            .sans(18, .regular, 1.35)
            .foregroundStyle(Color.okInk)
            .tint(.okBlue)
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(Color.okCard, in: CrayonShape())
            .overlay(CrayonShape().strokeBorder(Color.okBlue, lineWidth: 3))
    }
}

/// The round sunny talk button with a mic.
struct TalkButton: View {
    var listening = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            MicGlyph()
                .stroke(Color.okOnSunny, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 24, height: 24)
                .frame(width: 56, height: 56)
                .background(listening ? Color.okRed : Color.okSunny, in: Circle())
                .overlay(Circle().strokeBorder(Color.okBlue, lineWidth: 3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(listening ? "Stop talking" : "Talk")
    }
}

/// The 24-unit mic from the design.
struct MicGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        p.addRoundedRect(in: CGRect(x: 9 * s, y: 3 * s, width: 6 * s, height: 11 * s), cornerSize: CGSize(width: 3 * s, height: 3 * s))
        p.move(to: CGPoint(x: 5 * s, y: 11 * s))
        p.addArc(center: CGPoint(x: 12 * s, y: 11 * s), radius: 7 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        p.move(to: CGPoint(x: 12 * s, y: 18 * s))
        p.addLine(to: CGPoint(x: 12 * s, y: 21 * s))
        return p
    }
}

/// Four one-line time choices: 15 min, 30 min, 45 min, 1 hr.
struct DurationPills: View {
    var options: [Int]
    @Binding var selected: Int
    var body: some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.self) { minutes in
                let on = minutes == selected
                Button { selected = minutes } label: {
                    Text(Self.label(minutes))
                        .sans(16, .bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(on ? Color.okOnBlue : Color.okBlue)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Color.okBlue : Color.okCard, in: Capsule())
                        .overlay { if !on { Capsule().strokeBorder(Color.okBlue, lineWidth: 2) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    static func label(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes) min"
    }
}

// MARK: - Rows and cards

/// The rounded card every list sits on: white with a 2px warm ring.
struct OkieCard<Content: View>: View {
    var padding = EdgeInsets()
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .background(Color.okCard, in: CrayonShape())
            .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
            .clipShape(CrayonShape())
    }
}

/// 12 x 20 chevron, 2.6 stroke.
struct Chevron: View {
    var back = false
    var color: Color = .okInkSoft
    var body: some View {
        ChevronShape(back: back)
            .stroke(color, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            .frame(width: 12, height: 20)
            .accessibilityHidden(true)
    }
}

struct ChevronShape: Shape {
    var back = false
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 12, sy = rect.height / 20
        var p = Path()
        if back {
            p.move(to: CGPoint(x: 9 * sx, y: 3 * sy))
            p.addLine(to: CGPoint(x: 2 * sx, y: 10 * sy))
            p.addLine(to: CGPoint(x: 9 * sx, y: 17 * sy))
        } else {
            p.move(to: CGPoint(x: 3 * sx, y: 3 * sy))
            p.addLine(to: CGPoint(x: 10 * sx, y: 10 * sy))
            p.addLine(to: CGPoint(x: 3 * sx, y: 17 * sy))
        }
        return p
    }
}

/// "‹ Home" in crayon blue, top left.
struct BackLink: View {
    var title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Chevron(back: true, color: .okBlue)
                Text(title).sans(17, .heavy)
            }
            .foregroundStyle(Color.okBlue)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A 44pt rounded app tile: the real icon when there is one, else a letter on a color.
struct AppTile: View {
    var letter: String
    var color: Color
    var body: some View {
        Text(letter)
            .sans(20, .heavy)
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(color, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
    }
}

/// One app on a card: tile, name, what Okie's doing with it, chevron.
struct AppRow<Tile: View>: View {
    var name: String
    var detail: String
    var detailColor: Color = .okInkSoft
    var chevron = true
    @ViewBuilder var tile: Tile

    var body: some View {
        HStack(spacing: 14) {
            tile.frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).sans(18, .heavy).fixedSize(horizontal: false, vertical: true)
                Text(detail).sans(15, .regular, 1.35).foregroundStyle(detailColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if chevron { Chevron() }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
        .contentShape(CrayonShape())
    }
}

/// A settings row inside an `OkieCard`: 18/700 label, optional detail, trailing accessory.
struct SettingsRow<Trailing: View>: View {
    var title: String
    var detail: String? = nil
    var titleColor: Color = .okInk
    var last = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).sans(18, .bold).foregroundStyle(titleColor)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail).sans(15, .regular, 1.35).foregroundStyle(Color.okInkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.okLine).frame(height: 2)
        }
        .contentShape(Rectangle())
    }
}

extension SettingsRow where Trailing == Chevron {
    init(title: String, detail: String? = nil, titleColor: Color = .okInk) {
        self.init(title: title, detail: detail, titleColor: titleColor) { Chevron() }
    }
}

/// Grass toggle: 56 x 34 with a 26pt knob.
struct OkieToggle: View {
    @Binding var isOn: Bool
    var body: some View {
        Capsule()
            .fill(isOn ? Color.okGrass : Color.okLine)
            .frame(width: 56, height: 34)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(Color.white).frame(width: 26, height: 26).padding(4)
            }
            .animation(.snappy(duration: 0.2), value: isOn)
            .onTapGesture { isOn.toggle() }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(isOn ? "On" : "Off")
            .accessibilityAction { isOn.toggle() }
    }
}

/// Free pass dots: 14pt, sunny with a 2px blue ring when left, warm line when used.
struct PassDots: View {
    var left: Int
    var total: Int = 3
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { i in
                let on = i < left
                Circle()
                    .fill(on ? Color.okSunny : Color.okLine)
                    .overlay(Circle().strokeBorder(on ? Color.okBlue : Color.okLine, lineWidth: 2))
                    .frame(width: 14, height: 14)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Onboarding progress: 8pt dots, the current one a 22pt blue bar.
struct StepDots: View {
    var current: Int
    var count: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? Color.okBlue : Color.okLine)
                    .frame(width: i == current ? 22 : 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

/// The sliders glyph for Settings (28pt, 2.4 stroke).
struct SlidersGlyph: View {
    var body: some View {
        SlidersShape()
            .stroke(Color.okBlue, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            .frame(width: 28, height: 28)
    }
}

struct SlidersShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        var p = Path()
        p.move(to: pt(4, 7)); p.addLine(to: pt(13, 7))
        p.move(to: pt(19, 7)); p.addLine(to: pt(20, 7))
        p.move(to: pt(4, 17)); p.addLine(to: pt(5, 17))
        p.move(to: pt(11, 17)); p.addLine(to: pt(20, 17))
        p.addEllipse(in: CGRect(x: 13.4 * s, y: 4.4 * s, width: 5.2 * s, height: 5.2 * s))
        p.addEllipse(in: CGRect(x: 5.4 * s, y: 14.4 * s, width: 5.2 * s, height: 5.2 * s))
        return p
    }
}

