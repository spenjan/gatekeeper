import SwiftUI

/// Asking Okie to loosen up: turn off, take apps or websites out, change or delete one of
/// your rules. Okie weighs it against why you held the apps (Court.hearRelease). After an
/// okay the change still waits 60 seconds; if Apple Intelligence can't judge, 10 minutes.
struct ReleaseView: View {
    let release: AppModel.Release
    /// Where to go when done. Defaults to the next sheet over Home.
    var onClose: (() -> Void)? = nil

    enum Step: Equatable {
        case asking
        case thinking(words: String)
        /// Okie said okay (or couldn't judge): the change is waiting.
        case waiting
        case no(reply: String, tip: String)
        case napping(until: Date)
    }

    @Environment(AppModel.self) private var model
    @State private var recorder = VoiceRecorder()
    @State private var step: Step = .asking
    @State private var error: String?
    @State private var confirmingPass = false
    @FocusState private var typing: Bool
    /// Design check only.
    private var sceneOffersWait = false
    private var sceneLeft: Int?

    init(release: AppModel.Release, onClose: (() -> Void)? = nil) {
        self.release = release
        self.onClose = onClose
    }

    #if DEBUG
    init(scene release: AppModel.Release, step: Step = .asking, words: String = "", offersWait: Bool = false,
         left: Int? = nil) {
        self.init(release: release)
        _step = State(initialValue: step)
        recorder.transcript = words
        sceneOffersWait = offersWait
        sceneLeft = left
    }
    #endif

    private var unjudged: String? { OkieScenes.current == nil ? Judge.availabilityProblem : nil }

    var body: some View {
        content
            .task {
                guard case .asking = step, OkieScenes.current == nil else { return }
                if let until = Rules.cooldownEnds(for: Court.gateKey, rulings: SharedState.rulings) {
                    step = .napping(until: until)
                } else if unjudged == nil {
                    _ = await recorder.requestPermissions()
                }
            }
            .okieMoment(step) { step in
                switch step {
                case .thinking: .deciding
                case .waiting: .yes
                case .no: .no
                case .napping: .napping
                case .asking: nil
                }
            }
            .confirmationDialog("Use a free pass?", isPresented: $confirmingPass, titleVisibility: .visible) {
                Button("Use free pass") { usePass() }
                Button("Never mind", role: .cancel) {}
            } message: {
                Text("Everything opens for \(Rules.passMinutes) minutes, no questions asked. "
                    + "You have \(model.passesLeft) of \(Rules.passesPerWindow) left this week.")
            }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .asking: asking
        case .thinking(let words):
            OkieScreen(spacing: 16) {
                YourBubble(text: words)
                VStack(spacing: 16) {
                    OkieView(mood: .thinking, width: 240)
                    OkieTitle(text: "Okie's thinking\u{2026}", size: 40)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .waiting:
            LooseningWait(change: release.change, deleting: release.rule.map { $0.new == nil } ?? false,
                          unjudged: unjudged != nil, frozenLeft: sceneLeft) { close() }
        case .no(let reply, let tip):
            hero(mood: .hmm, title: "Hmm, not this time", size: 42, color: Palette.brick) {
                OkieBubble(text: reply, size: 21, alignment: .center)
                OkieText(text: tip, size: 16, lineHeight: 1.4, color: Palette.inkSoft, alignment: .center)
            } buttons: {
                OkieButton("Okay, fine") { close() }
                OkieButton("Ask once more", kind: .secondary) {
                    recorder.transcript = ""
                    step = .asking
                }
                if release.isTurnOff, model.passesLeft > 0 {
                    OkieButton("Use a free pass", kind: .text) { confirmingPass = true }
                }
            }
        case .napping(let until):
            hero(mood: .napping, title: "Back at \(until.clockTime)", size: 50) {
                OkieLede(text: "Okie said no twice, so it's taking a quick nap. Ask again then.")
                NapPill(until: until)
            } buttons: {
                if release.isTurnOff, model.passesLeft > 0 {
                    OkieButton("Use a free pass", kind: .secondary) { confirmingPass = true }
                }
                OkieButton("Okay") { close() }
            }
        }
    }

    // MARK: Asking

    private var asking: some View {
        OkieScreen(spacing: 16) {
            BackLink(title: "Back") { close() }
            OkieSays(mood: .hmm, text: question)
            if unjudged == nil {
                HStack(alignment: .bottom, spacing: 10) {
                    AskField(text: $recorder.transcript, focused: $typing)
                        .disabled(recorder.isRecording)
                    TalkButton(listening: recorder.isRecording) {
                        if recorder.isRecording {
                            recorder.stop()
                        } else {
                            typing = false
                            recorder.start()
                        }
                        OkieSounds.play(.mic)
                    }
                }
            }
            Spacer(minLength: 0)
            if let message = error ?? recorder.error {
                OkieText(text: message, size: 16, lineHeight: 1.4, color: Palette.brick)
            }
            OkieText(text: unjudged ?? footnote, size: 16, lineHeight: 1.4, color: Palette.inkSoft)
            if unjudged == nil {
                OkieButton("Ask") { ask() }
                    .disabled(Rules.wordCount(recorder.transcript) < Rules.minimumWords)
            }
            if unjudged != nil || sceneOffersWait {
                OkieButton("Wait \(Int(Rules.unjudgedLooseningDelay / 60)) minutes instead",
                           kind: unjudged != nil ? .primary : .text) {
                    model.startRelease(release, judged: false)
                    step = .waiting
                }
            }
        }
    }

    private var question: String {
        if let rule = release.rule { return rule.new == nil ? "Deleting a rule? Why?" : "Changing a rule? Why?" }
        if release.isTurnOff { return "You want me off duty? What's up?" }
        if release.apps.count == 1, release.others.isEmpty, let name = release.apps[0].knownName {
            return "Taking \(name) off my list? What's up?"
        }
        return "Taking these off my list? What's up?"
    }

    private var footnote: String {
        if release.rule != nil { return "Okie weighs this against your rules. The change takes 60 seconds after it says okay." }
        if release.isTurnOff {
            return "Okie weighs this against why you held these apps. Turning off takes 60 seconds after it says okay."
        }
        return "Okie weighs this against why you held them. They come out 60 seconds after it says okay."
    }

    // MARK: Layout

    private func hero<Middle: View, Buttons: View>(
        mood: OkieMood, title: String, size: CGFloat, color: UIColor = Palette.ink,
        @ViewBuilder middle: () -> Middle, @ViewBuilder buttons: () -> Buttons
    ) -> some View {
        OkieScreen(spacing: 12) {
            VStack(spacing: 16) {
                OkieView(mood: mood, width: 230)
                OkieTitle(text: title, size: size, color: color)
                middle()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            buttons()
        }
    }

    // MARK: Actions

    private func ask() {
        if recorder.isRecording { recorder.stop() }
        typing = false
        let words = recorder.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        error = nil
        step = .thinking(words: words)
        let judgeRelease: Judge.Release
        if let rule = release.rule {
            judgeRelease = .changeRule(old: rule.old, new: rule.new)
        } else if release.isTurnOff {
            judgeRelease = .turnOff
        } else {
            judgeRelease = .remove(appNames: release.apps.map { $0.knownName ?? "an app" } + release.others)
        }
        let keys = release.apps.map(\.key)
        Task {
            do {
                let outcome = try await Court.hearRelease(words: words, release: judgeRelease, appKeys: keys)
                model.refresh()
                switch outcome {
                case .granted:
                    model.startRelease(release, judged: true)
                    step = .waiting
                case .denied(let reason, let coaching, let until):
                    if let until { step = .napping(until: until) } else { step = .no(reply: reason, tip: coaching) }
                case .cooldown(let until):
                    step = .napping(until: until)
                }
            } catch {
                self.error = error.localizedDescription
                step = .asking
            }
        }
    }

    private func usePass() {
        do {
            try model.usePassForEverything()
            close()
        } catch {
            self.error = error.localizedDescription
        }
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
    var unjudged = false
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
        case .sites: "Websites out in \(left)"
        case .reason: "New reason in \(left)"
        case .rules: deleting ? "Rule gone in \(left)" : "Rule changes in \(left)"
        }
    }

    private var lede: String {
        if case .reason = change {
            return "Okie's letting the new reason settle. Your old one still counts until then."
        }
        let start = unjudged ? "Okie can't weigh in right now, so this takes a while."
            : "Okie said okay."
        switch change {
        case .turnOff: return start + " You can still change your mind."
        case .apps, .sites: return start + " It keeps holding them until then."
        case .rules: return start + " Your old rule still counts until then."
        case .reason: return ""
        }
    }

    private var keep: String {
        switch change {
        case .turnOff: "Keep Okie on"
        case .apps, .sites: "Keep them"
        case .reason: "Keep the old one"
        case .rules: "Keep my rule"
        }
    }
}
