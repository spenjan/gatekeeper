import FamilyControls
import ManagedSettings
import SwiftUI

/// Asking Okie for an app: say why, Okie thinks, then a yes with a time, a rare no,
/// or a nap after two no's. Every board on the design's "Asking Okie" page is a step here.
struct AskView: View {
    let app: GatedApp

    enum Step: Equatable {
        case asking
        case thinking(words: String)
        /// Okie said yes and the app is already open for `minutes`.
        case yes(minutes: Int, reply: String)
        case longer(offered: Int)
        case longerYes(minutes: Int, reply: String)
        case longerNo(minutes: Int, reply: String)
        case no(reply: String, tip: String)
        case napping(until: Date)
        case freePass
        case freePassOn(minutes: Int)
        case error
    }

    @Environment(AppModel.self) private var model
    @State private var recorder = VoiceRecorder()
    @State private var step: Step
    @State private var longerMinutes = 30
    @State private var passError: String?
    @FocusState private var typing: Bool
    /// Design check only: shows the talking state without a microphone.
    private var fakeListening = false

    init(app: GatedApp, transcript: String? = nil, step: Step = .asking) {
        self.app = app
        _step = State(initialValue: step)
        let recorder = VoiceRecorder()
        recorder.transcript = transcript ?? ""
        _recorder = State(initialValue: recorder)
    }

    #if DEBUG
    /// Board fixtures: words in the field, the mic state, the time picked on "I need longer".
    init(scene app: GatedApp, step: Step, words: String = "", listening: Bool = false,
         micOff: Bool = false, longer: Int = 30) {
        self.init(app: app, transcript: words, step: step)
        fakeListening = listening
        recorder.denied = micOff
        _longerMinutes = State(initialValue: longer)
    }
    #endif

    private var name: String { app.knownName ?? "it" }
    private var openTitle: String { app.knownName.map { "Open \($0)" } ?? "Open it" }
    private var listening: Bool { recorder.isRecording || fakeListening }
    private var hasWords: Bool { Rules.wordCount(recorder.transcript) >= Rules.minimumWords }

    var body: some View {
        content
            .task {
                if case .asking = step, !Screenshots.active, OkieScenes.current == nil {
                    if let until = Rules.cooldownEnds(for: app.key, rulings: SharedState.rulings) {
                        step = .napping(until: until)
                    } else {
                        _ = await recorder.requestPermissions()
                    }
                }
            }
            .okieMoment(step) { step in
                switch step {
                case .asking: .popUp
                case .thinking: .deciding
                case .yes, .longerYes, .freePassOn: .yes
                case .no, .longerNo: .no
                default: nil
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .asking: asking
        case .thinking(let words): thinking(words)
        case .yes(let minutes, let reply):
            hero(mood: .okay, width: 260, title: "Okie!", size: 68, color: Palette.grass, spacing: 18) {
                OkieBubble(text: reply, alignment: .center)
                TimePill(text: "\(minutes) minutes")
            } buttons: {
                OkieButton(openTitle, kind: .open) { finish() }
                OkieButton("I need longer", kind: .text) {
                    longerMinutes = Rules.durations.first { $0 > minutes } ?? minutes
                    recorder.transcript = ""
                    step = .longer(offered: minutes)
                }
            }
        case .longer(let offered): longer(offered)
        case .longerYes(let minutes, let reply):
            hero(mood: .okay, width: 260, title: "Okie!", size: 68, color: Palette.grass, spacing: 18) {
                OkieBubble(text: reply, alignment: .center)
                TimePill(text: "\(minutes) minutes")
            } buttons: {
                OkieButton(openTitle, kind: .open) { finish() }
            }
        case .longerNo(let minutes, let reply):
            hero(mood: .hmm, width: 240, title: "Nice try", size: 52, spacing: 18) {
                OkieBubble(text: reply, alignment: .center)
                TimePill(text: "\(minutes) minutes")
            } buttons: {
                OkieButton(openTitle, kind: .open) { finish() }
            }
        case .no(let reply, let tip):
            hero(mood: .hmm, width: 230, title: "Hmm, not this time", size: 42, color: Palette.brick, spacing: 12) {
                OkieBubble(text: reply, size: 21, alignment: .center)
                OkieText(text: tip, size: 16, lineHeight: 1.4, color: Palette.inkSoft, alignment: .center)
            } buttons: {
                OkieButton("Okay, fine") { finish(walkedAway: true) }
                OkieButton("Ask once more", kind: .secondary) {
                    recorder.transcript = ""
                    step = .asking
                }
                if model.passesLeft > 0 {
                    OkieButton("Use a free pass", kind: .text) { step = .freePass }
                }
            }
        case .napping(let until):
            hero(mood: .napping, width: 250, title: "Back at \(until.okieClock)", size: 50, spacing: 12) {
                OkieLede(text: "Okie said no twice, so it's taking a quick nap. Ask again then.")
                NapPill(until: until)
            } buttons: {
                if model.passesLeft > 0 {
                    OkieButton("Use a free pass", kind: .secondary) { step = .freePass }
                }
                OkieButton("Okay") { finish(walkedAway: true) }
            }
        case .freePass:
            hero(mood: .hello, width: 230, title: "Use a free pass?", size: 44, spacing: 18) {
                OkieLede(text: "Everything opens for \(Rules.passMinutes) minutes, no questions asked. "
                    + "You have \(model.passesLeft) of \(Rules.passesPerWindow) left this week.")
                if let passError {
                    Text(passError).sans(16, .bold, 1.4).foregroundStyle(Color.okBrick)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            } buttons: {
                OkieButton("Use free pass") { usePass() }.disabled(model.passesLeft == 0)
                OkieButton("Never mind", kind: .text) { finish(walkedAway: true) }
            }
        case .freePassOn(let minutes):
            hero(mood: .okay, width: 260, title: "Free pass!", size: 60, color: Palette.grass, spacing: 18) {
                OkieLede(text: "No questions. Okie will tap you when it's almost over.")
                TimePill(text: "\(minutes) minutes")
            } buttons: {
                OkieButton(openTitle, kind: .open) { finish() }
            }
        case .error:
            hero(mood: .hmm, width: 230, title: "I lost my train of thought", size: 40, spacing: 18) {
                OkieLede(text: "Something went wrong on my end. Say that again?")
            } buttons: {
                OkieButton("Try again") { step = .asking }
                OkieButton("Never mind", kind: .text) { finish(walkedAway: true) }
            }
        }
    }

    // MARK: Asking

    private var asking: some View {
        OkieScreen(spacing: 16) {
            OkieSays(mood: recorder.denied ? .hmm : .listening,
                     text: recorder.denied ? "I can't hear you. Type it instead?" : "What do you need \(name) for?")
            Spacer(minLength: 0)
            if recorder.denied {
                MicOffCard()
            } else if listening {
                Text("Listening. Tap the mic to stop.").sans(16, .heavy).foregroundStyle(Color.okBrick)
            } else if let error = recorder.error {
                Text(error).sans(16, .regular, 1.4).foregroundStyle(Color.okBrick)
                    .fixedSize(horizontal: false, vertical: true)
            } else if recorder.transcript.isEmpty {
                Text("Two words is plenty.").sans(16, .regular, 1.4).foregroundStyle(Color.okInkSoft)
            }
            field
            OkieButton("Ask") { ask() }.disabled(!hasWords)
        }
        // Changed your mind? Pull the screen down to walk away.
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { drag in
            if drag.translation.height > 140, abs(drag.translation.width) < 80 { finish(walkedAway: true) }
        })
        .accessibilityAction(.escape) { finish(walkedAway: true) }
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 10) {
            AskField(text: $recorder.transcript, focused: $typing)
                .disabled(listening)
            TalkButton(listening: listening) {
                OkieSounds.play(.mic)
                if recorder.isRecording {
                    recorder.stop()
                } else if recorder.denied {
                    openSettings()
                } else {
                    typing = false
                    recorder.start()
                }
            }
        }
    }

    // MARK: Thinking

    private func thinking(_ words: String) -> some View {
        OkieScreen(spacing: 16) {
            YourBubble(text: words)
            VStack(spacing: 16) {
                OkieView(mood: .thinking, width: 240)
                OkieTitle(text: "Okie's thinking\u{2026}", size: 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Longer

    private func longer(_ offered: Int) -> some View {
        OkieScreen(spacing: 16) {
            OkieSays(mood: .listening, text: "Longer, huh? How long, and what for?")
            Spacer(minLength: 0)
            DurationPills(options: Rules.durations, selected: $longerMinutes)
            field
            OkieButton("Ask for \(DurationPills.spoken(longerMinutes))") { askLonger(offered: offered) }
                .disabled(Rules.wordCount(recorder.transcript) < Rules.minimumWords || longerMinutes <= offered)
            OkieButton("\(offered) is fine", kind: .text) { finish() }
        }
    }

    // MARK: Layout

    /// Okie big in the middle with a title and whatever follows, buttons at the bottom.
    private func hero<Middle: View, Buttons: View>(
        mood: OkieMood, width: CGFloat, title: String, size: CGFloat, color: UIColor = Palette.ink,
        spacing: CGFloat, @ViewBuilder middle: () -> Middle, @ViewBuilder buttons: () -> Buttons
    ) -> some View {
        OkieScreen(spacing: spacing) {
            VStack(spacing: 16) {
                OkieView(mood: mood, width: width)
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
        step = .thinking(words: words)
        Task {
            do {
                let outcome = try await Court.hear(.init(words: words, token: app.token, key: app.key,
                                                         appName: app.knownName))
                model.refresh()
                switch outcome {
                case .granted(let minutes, let reason):
                    step = .yes(minutes: minutes, reply: reason)
                case .denied(let reason, let coaching, let until):
                    if let until { step = .napping(until: until) } else { step = .no(reply: reason, tip: coaching) }
                case .cooldown(let until):
                    step = .napping(until: until)
                }
            } catch {
                step = .error
            }
        }
    }

    private func askLonger(offered: Int) {
        if recorder.isRecording { recorder.stop() }
        typing = false
        let words = recorder.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = longerMinutes
        step = .thinking(words: words)
        Task {
            do {
                let result = try await Court.hearLonger(.init(words: words, token: app.token, key: app.key,
                                                              appName: app.knownName),
                                                        minutes: wanted, offered: offered)
                model.refresh()
                if result.allowed {
                    step = .longerYes(minutes: result.minutes, reply: result.reply)
                } else {
                    step = .longerNo(minutes: offered, reply: result.reply)
                }
            } catch {
                step = .longerNo(minutes: offered, reply: "Let's keep it at \(offered) for now.")
            }
        }
    }

    private func usePass() {
        do {
            try model.usePassForEverything()
            step = .freePassOn(minutes: Rules.passMinutes)
        } catch {
            passError = error.localizedDescription
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private func finish(walkedAway: Bool = false) {
        if recorder.isRecording { recorder.stop() }
        if walkedAway, case .asking = step {
            SharedState.record(Ruling(appKey: app.key, appName: app.knownName, words: "", outcome: .walkedAway, reason: ""))
        }
        model.finishPleading()
        model.refresh()
    }
}

/// What you said, as a sunny bubble on the right.
struct YourBubble: View {
    var text: String
    var body: some View {
        OkieText(text: text, size: 17, lineHeight: 1.35, color: Palette.onSunny)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(Color.okSunny, in: CrayonShape())
            .modifier(MaxWidthFraction(fraction: 0.82))
    }
}

/// "Napping for 15 min" on a sky pill, counting down.
struct NapPill: View {
    var until: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let minutes = max(1, Int((until.timeIntervalSince(context.date) / 60).rounded(.up)))
            Text("Napping for \(minutes) min")
                .sans(18, .heavy)
                .foregroundStyle(Color.okBrick)
                .padding(.horizontal, 18)
                .frame(minHeight: 40)
                .background(Color.okSky, in: Capsule())
        }
    }
}

/// Microphone or speech turned off: how to turn them on.
struct MicOffCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            OkieText(text: "To talk to Okie, turn on Microphone and Speech Recognition in Settings.",
                     size: 16, lineHeight: 1.4, color: Palette.inkSoft)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .sans(17, .heavy)
            .foregroundStyle(Color.okBlue)
            .underline()
            .frame(minHeight: 44)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
    }
}

extension DurationPills {
    /// "30 minutes", "1 hour".
    static func spoken(_ minutes: Int) -> String {
        minutes == 60 ? "1 hour" : minutes % 60 == 0 ? "\(minutes / 60) hours" : "\(minutes) minutes"
    }
}

/// CSS `max-width: N%`: offers the view at most that share of the width, right-aligned.
struct MaxWidthFraction: ViewModifier {
    var fraction: CGFloat
    func body(content: Content) -> some View {
        FractionLayout(fraction: fraction) { content }
    }
}

private struct FractionLayout: Layout {
    var fraction: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 390
        let s = subviews[0].sizeThatFits(ProposedViewSize(width: w * fraction, height: nil))
        return CGSize(width: w, height: s.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = ProposedViewSize(width: bounds.width * fraction, height: nil)
        let s = subviews[0].sizeThatFits(p)
        subviews[0].place(at: CGPoint(x: bounds.maxX - s.width, y: bounds.minY), proposal: p)
    }
}
