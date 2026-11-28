import SwiftUI

/// Say it or type it: one editable slip that the mic fills in, with the mic beside it.
struct SpeakBox: View {
    @Bindable var recorder: VoiceRecorder
    var prompt = "Say it or type it. One sentence is enough."
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            TextField(recorder.isRecording ? "Listening\u{2026}" : prompt, text: $recorder.transcript, axis: .vertical)
                .font(TypeScale.words)
                .foregroundStyle(Color.gkInk)
                .lineLimit(4...)
                .focused($typing)
                .disabled(recorder.isRecording)
                .slip()

            HStack(spacing: Space.m) {
                Button {
                    if recorder.isRecording {
                        recorder.stop()
                    } else {
                        typing = false
                        recorder.start()
                    }
                } label: {
                    Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color.gkOnInk)
                        .frame(width: 64, height: 64)
                        .background(recorder.isRecording ? Color.gkDenied : Color.gkInk, in: .circle)
                        .symbolEffect(.pulse, isActive: recorder.isRecording)
                }
                .accessibilityLabel(recorder.isRecording ? "Stop" : "Start speaking")
                Text(recorder.isRecording ? "Listening. Tap to stop." : "Tap to speak, or tap above to type.")
                    .font(TypeScale.callout)
                    .foregroundStyle(Color.gkInkSoft)
                    .wraps()
            }
        }
    }
}

extension VoiceRecorder {
    var hasWords: Bool { !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// A free pass button with its confirmation. `what` names what opens: "Photo Feed" or "everything".
struct FreePassButton: View {
    let what: String
    let use: () throws -> Void
    @Environment(AppModel.self) private var model
    @State private var confirming = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            OrDivider().padding(.vertical, Space.s)
            Button(model.passesLeft > 0 ? "Use a free pass" : "No free passes left") { confirming = true }
                .buttonStyle(.quiet)
                .disabled(model.passesLeft == 0)
            Text(detail)
                .font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .wraps()
            if let error {
                Text(error).font(TypeScale.footnote).foregroundStyle(Color.gkDenied).wraps()
            }
        }
        .confirmationDialog("Use a free pass on \(what)?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Use a pass") {
                do { try use() } catch { self.error = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(capitalizedWhat) opens for \(Rules.passMinutes) minutes, no case needed. \(afterUse)")
        }
    }

    private var detail: String {
        if model.passesLeft == 0 { return model.passSummary }
        return "Opens \(what) for \(Rules.passMinutes) minutes, no case needed. \(model.passSummary)"
    }

    private var capitalizedWhat: String {
        guard let first = what.first else { return what }
        return String(first).uppercased() + String(what.dropFirst())
    }

    private var afterUse: String {
        let left = model.passesLeft - 1
        switch left {
        case 0: return "It\u{2019}s your last one. Each pass comes back 7 days after you use it."
        case 1: return "You\u{2019}ll have 1 left."
        default: return "You\u{2019}ll have \(left) left."
        }
    }
}
