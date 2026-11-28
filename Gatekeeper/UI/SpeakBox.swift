import SwiftUI

/// What you've said so far on a slip, and the big mic button under it.
struct SpeakBox: View {
    let recorder: VoiceRecorder
    var prompt = "Tap the mic and say it. One sentence is enough."

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Group {
                if recorder.transcript.isEmpty {
                    Text(recorder.isRecording ? "Listening\u{2026}" : prompt)
                        .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
                } else {
                    TheirWords(recorder.transcript)
                }
            }
            .frame(minHeight: 96, alignment: .topLeading)
            .slip()

            HStack {
                Spacer()
                Button {
                    recorder.isRecording ? recorder.stop() : recorder.start()
                } label: {
                    Image(systemName: recorder.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Color.gkOnInk)
                        .frame(width: 84, height: 84)
                        .background(recorder.isRecording ? Color.gkDenied : Color.gkInk, in: .circle)
                        .symbolEffect(.pulse, isActive: recorder.isRecording)
                }
                .accessibilityLabel(recorder.isRecording ? "Stop" : "Start speaking")
                Spacer()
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
