import SwiftUI

/// Writing a new rule of your own, or changing one. New rules start right away; changing
/// or deleting one is loosening, so Okie hears why first (see `ReleaseView`).
struct RuleEditor: View {
    enum Target: Identifiable {
        case new
        case existing(HouseRule)
        var id: String {
            switch self {
            case .new: return "new"
            case .existing(let r): return r.id.uuidString
            }
        }
    }

    let target: Target
    /// Called when done, with a case to hear first if the change loosens Okie.
    let done: (AppModel.Release?) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool

    init(target: Target, text: String? = nil, done: @escaping (AppModel.Release?) -> Void) {
        self.target = target
        self.done = done
        var start = text ?? ""
        if text == nil, case .existing(let r) = target { start = r.text }
        _text = State(initialValue: start)
    }

    private var existing: HouseRule? {
        if case .existing(let r) = target { return r }
        return nil
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooLong: Bool { trimmed.count > Rules.customRuleLength }

    var body: some View {
        OkieScreen(spacing: 16) {
            BackLink(title: "Your rules") { dismiss() }
            if let existing {
                OkieTitle(text: "Change this rule", size: 40, alignment: .natural)
                NoteField(text: $text, prompt: "", minHeight: 100, focused: $focused)
                OkieSays(mood: .hmm, text: "Loosening a rule? Tell me why first. It takes effect 60 seconds after I say okay.",
                         okieWidth: 80)
                Spacer(minLength: 0)
                OkieButton("Ask Okie") { change(existing, to: trimmed) }
                    .disabled(trimmed.isEmpty || tooLong)
                OkieButton("Delete rule", kind: .text) { change(existing, to: nil) }
            } else {
                OkieTitle(text: "New rule", size: 42, alignment: .natural)
                NoteField(text: $text, prompt: "No games before 6 PM", minHeight: 100, focused: $focused)
                OkieText(text: "New rules start right away. \(trimmed.count) of \(Rules.customRuleLength) letters.",
                         size: 16, lineHeight: 1.4, color: tooLong ? Palette.brick : Palette.inkSoft)
                Spacer(minLength: 0)
                OkieButton("Add rule") {
                    model.addRule(trimmed)
                    done(nil)
                }
                .disabled(trimmed.isEmpty || tooLong || model.customRules.count >= Rules.customRuleLimit)
            }
        }
        .onAppear { if OkieScenes.current == nil { focused = true } }
    }

    private func change(_ rule: HouseRule, to new: String?) {
        focused = false
        if new == rule.text { done(nil); return }
        done(model.changeRule(rule, to: new))
    }
}

/// A taller answer field: white, 3px blue ring, at least `minHeight`, grows as you type.
struct NoteField: View {
    @Binding var text: String
    var prompt: String
    var minHeight: CGFloat
    var focused: FocusState<Bool>.Binding

    var body: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Color.okInkSoft), axis: .vertical)
            .focused(focused)
            .sans(18, .regular, 1.35)
            .foregroundStyle(Color.okInk)
            .tint(.okBlue)
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            .background(Color.okCard, in: CrayonShape())
            .overlay(CrayonShape().strokeBorder(Color.okBlue, lineWidth: 3))
            .contentShape(CrayonShape())
            .onTapGesture { focused.wrappedValue = true }
    }
}
