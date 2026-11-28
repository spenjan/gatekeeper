import SwiftUI

/// Writing or rewriting one of your own house rules.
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
    /// Called when done, with a case to hear first if the change loosens the gate.
    let done: (AppModel.Release?) -> Void

    @Environment(AppModel.self) private var model
    @State private var text = ""
    @FocusState private var focused: Bool

    private var existing: HouseRule? {
        if case .existing(let r) = target { return r }
        return nil
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var tooLong: Bool { trimmed.count > Rules.customRuleLength }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Headline(existing == nil ? "A new rule" : "Your rule", size: 30)
                    TextField("For example, no games before 6 PM", text: $text, axis: .vertical)
                        .font(TypeScale.words)
                        .foregroundStyle(Color.gkInk)
                        .lineLimit(3...)
                        .focused($focused)
                        .slip()
                    Text(tooLong
                         ? "Keep it under \(Rules.customRuleLength) characters."
                         : "The judge applies it on top of the built-in rules. It can only make the judge stricter.")
                        .font(TypeScale.footnote)
                        .foregroundStyle(tooLong ? Color.gkDenied : Color.gkInkSoft)
                        .wraps()
                    if existing != nil, model.onboarded, model.enabled {
                        Text("Changing or deleting it takes a case the judge accepts, then 60 seconds.")
                            .font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft).wraps()
                    }
                    Button(existing == nil ? "Add rule" : "Save") { save() }
                        .buttonStyle(.ink)
                        .disabled(trimmed.isEmpty || tooLong || trimmed == existing?.text)
                    if let existing {
                        Button("Delete rule", role: .destructive) { done(model.changeRule(existing, to: nil)) }
                            .buttonStyle(.quiet)
                    }
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.l)
            }
            .paperBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { done(nil) }.foregroundStyle(Color.gkInkSoft)
                }
            }
        }
        .onAppear {
            text = existing?.text ?? ""
            focused = true
        }
    }

    private func save() {
        if let existing {
            done(model.changeRule(existing, to: trimmed))
        } else {
            model.addRule(trimmed)
            done(nil)
        }
    }
}
