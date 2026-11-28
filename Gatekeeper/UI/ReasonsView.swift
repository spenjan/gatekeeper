import SwiftUI

/// Right after apps go behind the gate: say why, one app at a time. Optional. The judge
/// reads it whenever you ask for that app back, or ask to turn the gate off.
struct ReasonsView: View {
    let apps: [GatedApp]

    @Environment(AppModel.self) private var model
    @State private var recorder = VoiceRecorder()
    @State private var index = 0

    private var app: GatedApp { apps[min(index, apps.count - 1)] }
    private var existing: String? { model.blockReason(for: app.key) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    HStack(spacing: Space.m) {
                        AppIcon(app: app, side: 44)
                        AppName(app: app)
                            .font(TypeScale.title).textCase(.uppercase).foregroundStyle(Color.gkInk).wraps()
                    }
                    if apps.count > 1 {
                        GroupLabel("\(index + 1) of \(apps.count)")
                    }
                    Headline("Why are you blocking it?", size: 30)
                    Text("Say it in your own words. When you ask to get back in, the judge holds you to it.")
                        .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
                    if let existing, recorder.transcript.isEmpty, !recorder.isRecording {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            GroupLabel("Right now")
                            TheirWords(existing)
                        }
                    }
                    SpeakBox(recorder: recorder, prompt: "Tap the mic and say why. For example, what it costs you.")
                    if let message = recorder.error {
                        Text(message).font(TypeScale.footnote).foregroundStyle(Color.gkDenied).wraps()
                    }
                    if existing != nil, model.onboarded, model.enabled {
                        Text("A new reason takes 60 seconds to replace the old one.")
                            .font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft).wraps()
                    }
                    VStack(spacing: Space.s) {
                        Button("Save") { save() }
                            .buttonStyle(.ink)
                            .disabled(!recorder.hasWords)
                        Button(existing == nil ? "Skip" : "Keep it as it is") { next() }
                            .buttonStyle(.quiet)
                    }
                    .padding(.bottom, Space.l)
                }
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.l)
            }
            .paperBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { finish() }.foregroundStyle(Color.gkInkSoft)
                }
            }
        }
        .task { _ = await recorder.requestPermissions() }
    }

    private func save() {
        if recorder.isRecording { recorder.stop() }
        model.setReason(recorder.transcript, for: app.key)
        next()
    }

    private func next() {
        if recorder.isRecording { recorder.stop() }
        recorder.transcript = ""
        recorder.error = nil
        if index + 1 < apps.count { index += 1 } else { finish() }
    }

    private func finish() {
        if recorder.isRecording { recorder.stop() }
        model.closeSheet()
    }
}
