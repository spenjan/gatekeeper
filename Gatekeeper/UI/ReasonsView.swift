import SwiftUI

/// Why Okie holds an app, one app at a time: right after apps go on the list, or to change
/// a reason. Okie reads it whenever you ask for that app back. A new reason replaces the
/// old one after 60 seconds, so it can't be swapped in the heat of the moment.
struct ReasonsView: View {
    let apps: [GatedApp]
    /// Where to go when done. Defaults to the next sheet over Home.
    var onClose: (() -> Void)? = nil

    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var index = 0
    @State private var waiting = false
    @FocusState private var focused: Bool
    /// Design check only.
    private var sceneOld: String?
    private var sceneLeft: Int?

    init(apps: [GatedApp], onClose: (() -> Void)? = nil) {
        self.apps = apps
        self.onClose = onClose
    }

    #if DEBUG
    init(scene app: GatedApp, old: String, words: String, waiting: Bool = false, left: Int = 48) {
        self.init(apps: [app])
        sceneOld = old
        sceneLeft = left
        _text = State(initialValue: words)
        _waiting = State(initialValue: waiting)
    }
    #endif

    private var app: GatedApp { apps[min(index, apps.count - 1)] }
    private var existing: String? { sceneOld ?? model.blockReason(for: app.key) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var name: String { app.knownName ?? "this one" }

    var body: some View {
        if waiting {
            LooseningWait(change: .reason(key: app.key, text: trimmed), frozenLeft: sceneOld == nil ? nil : sceneLeft) {
                waiting = false
                next()
            }
        } else {
            why
        }
    }

    private var why: some View {
        OkieScreen(spacing: 16) {
            BackLink(title: "Back") { finish() }
            OkieSays(mood: .listening, text: existing == nil ? "Why is \(name) on your list?"
                     : "Got a new reason for holding \(name)?")
            TalkingNote(text: $text, prompt: existing ?? "Tell Okie\u{2026}", minHeight: 124, focused: $focused)
            OkieText(text: existing != nil && guarded
                     ? "Your new reason starts in 60 seconds, so you can't swap it in the heat of the moment."
                     : "Okie keeps this in mind when you ask to open it.",
                     size: 16, lineHeight: 1.4, color: Palette.inkSoft)
            Spacer(minLength: 0)
            OkieButton(existing == nil ? "Save" : "Save new reason") { save() }
                .disabled(trimmed.isEmpty || trimmed == existing)
            if existing == nil {
                OkieButton("Skip", kind: .text) { next() }
            }
        }
    }

    private var guarded: Bool { sceneOld != nil || (model.onboarded && model.enabled) }

    private func save() {
        focused = false
        model.setReason(trimmed, for: app.key)
        if case .reason = model.loosening {
            waiting = true
        } else {
            next()
        }
    }

    private func next() {
        text = ""
        if index + 1 < apps.count { index += 1 } else { finish() }
    }

    private func finish() {
        focused = false
        if let onClose { onClose() } else { model.closeSheet() }
    }
}
