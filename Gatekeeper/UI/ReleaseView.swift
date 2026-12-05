import SwiftUI

/// Asking Okie to loosen up: turn off, take apps out, change or delete one of your rules.
/// Okie asks why and always says okay (`Court.hearRelease`): saying it out loud is the
/// nudge. The change then waits 60 seconds, with a way to keep things as they are.
struct ReleaseView: View {
    let release: AppModel.Release
    /// Where to go when done. Defaults to the next sheet over Home.
    var onClose: (() -> Void)? = nil

    enum Step: Equatable {
        case asking
        /// You said why: the change is waiting.
        case waiting
    }

    @Environment(AppModel.self) private var model
    @State private var recorder = VoiceRecorder()
    @State private var step: Step = .asking
    @FocusState private var typing: Bool
    /// Design check only.
    private var sceneLeft: Int?

    init(release: AppModel.Release, onClose: (() -> Void)? = nil) {
        self.release = release
        self.onClose = onClose
    }

    #if DEBUG
    init(scene release: AppModel.Release, step: Step = .asking, words: String = "", left: Int? = nil) {
        self.init(release: release)
        _step = State(initialValue: step)
        recorder.transcript = words
        sceneLeft = left
    }
    #endif

    var body: some View {
        content
            .task { if OkieScenes.current == nil { recorder.checkDenied() } }
            .okieMoment(step) { step in
                switch step {
                case .waiting: .yes
                case .asking: nil
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .asking: asking
        case .waiting:
            LooseningWait(change: release.change, deleting: release.rule.map { $0.new == nil } ?? false,
                          frozenLeft: sceneLeft) { close() }
        }
    }

    // MARK: Asking

    private var asking: some View {
        OkieScreen(spacing: 16) {
            BackLink(title: "Back") { close() }
            OkieSays(mood: .hmm, text: question)
            HStack(alignment: .bottom, spacing: 10) {
                AskField(text: $recorder.transcript, focused: $typing)
                    .disabled(recorder.isRecording)
                TalkButton(listening: recorder.isRecording) { Task { await talk() } }
            }
            Spacer(minLength: 0)
            if recorder.denied {
                MicOffCard()
            } else if let message = recorder.error {
                OkieText(text: message, size: 16, lineHeight: 1.4, color: Palette.brick)
            }
            OkieText(text: footnote, size: 16, lineHeight: 1.4, color: Palette.inkSoft)
            OkieButton("Tell Okie") { tell() }
                .disabled(Rules.wordCount(recorder.transcript) < Rules.minimumWords)
        }
    }

    private var question: String {
        if let rule = release.rule { return rule.new == nil ? "Deleting a rule? Why?" : "Changing a rule? Why?" }
        if release.isTurnOff { return "You want me off duty? What's up?" }
        if release.apps.count == 1, let name = release.apps[0].knownName {
            return "Taking \(name) off my list? What's up?"
        }
        return "Taking these off my list? What's up?"
    }

    private var footnote: String {
        if release.rule != nil { return "Tell Okie why. The change takes 60 seconds after that." }
        if release.isTurnOff { return "Tell Okie why. Turning off takes 60 seconds after that." }
        return "Tell Okie why. They come out 60 seconds after that."
    }

    // MARK: Actions

    /// The mic: the first tap is when iOS asks for the microphone and speech.
    private func talk() async {
        OkieSounds.play(.mic)
        if recorder.isRecording { recorder.stop(); return }
        if recorder.needsAsking {
            guard await recorder.requestPermissions() else { return }
        }
        if recorder.denied {
            if let url = URL(string: UIApplication.openSettingsURLString) { await UIApplication.shared.open(url) }
            return
        }
        typing = false
        recorder.start()
    }

    private func tell() {
        if recorder.isRecording { recorder.stop() }
        typing = false
        _ = Court.hearRelease(words: recorder.transcript)
        model.startRelease(release)
        model.refresh()
        step = .waiting
    }

    private func close() {
        if recorder.isRecording { recorder.stop() }
        if let onClose { onClose() } else { model.closeSheet() }
    }
}

// MARK: - The wait

/// The wait before a loosening lands: Okie big in the middle, the time left, a way out.
struct LooseningWait: View {
    var change: AppModel.Loosening
    var deleting = false
    /// Design check only: seconds left, held still.
    var frozenLeft: Int?
    var done: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        OkieScreen(spacing: 18) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = frozenLeft ?? max(0, Int((model.looseningAt ?? .now).timeIntervalSince(context.date).rounded()))
                VStack(spacing: 16) {
                    OkieView(mood: .thinking, width: 230)
                    OkieTitle(text: title(Self.clock(left)), size: 42)
                    OkieLede(text: lede)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: context.date) { _, now in
                    guard frozenLeft == nil else { return }
                    if model.loosening == nil || model.settleLoosening(now: now) {
                        model.refresh()
                        done()
                    }
                }
            }
            OkieButton(keep, kind: .secondary) {
                model.cancelLoosening()
                done()
            }
        }
    }

    /// "0:48", "9:05".
    static func clock(_ seconds: Int) -> String {
        "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    private func title(_ left: String) -> String {
        switch change {
        case .turnOff: "Off duty in \(left)"
        case .apps: "Apps out in \(left)"
        case .reason: "New reason in \(left)"
        case .rules: deleting ? "Rule gone in \(left)" : "Rule changes in \(left)"
        }
    }

    private var lede: String {
        if case .reason = change {
            return "Okie's letting the new reason settle. Your old one still counts until then."
        }
        let start = "Okie said okay."
        switch change {
        case .turnOff: return start + " You can still change your mind."
        case .apps: return start + " It keeps holding them until then."
        case .rules: return start + " Your old rule still counts until then."
        case .reason: return ""
        }
    }

    private var keep: String {
        switch change {
        case .turnOff: "Keep Okie on"
        case .apps: "Keep them"
        case .reason: "Keep the old one"
        case .rules: "Keep my rule"
        }
    }
}
