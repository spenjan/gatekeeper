import SwiftUI

/// Making the case to turn the gate off, or to take apps out of it. The judge weighs it
/// against why you blocked them. If it's accepted, the change still waits 60 seconds.
struct ReleaseView: View {
    let release: AppModel.Release
    /// Where to go when done. Defaults to the next sheet over Home.
    var onClose: (() -> Void)? = nil

    @Environment(AppModel.self) private var model
    @State private var recorder = VoiceRecorder()
    @State private var phase: Phase = .listening
    @State private var error: String?

    enum Phase: Equatable {
        case listening
        case weighing
        case ruled(Court.Outcome)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    switch phase {
                    case .listening: listening
                    case .weighing: weighing
                    case .ruled(let outcome): ruled(outcome)
                    }
                    if let message = error ?? recorder.error {
                        Text(message).font(TypeScale.footnote).foregroundStyle(Color.gkDenied).wraps()
                    }
                }
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.l)
                .padding(.bottom, Space.l)
            }
            .paperBackground()
            .toolbar {
                CloseButton(disabled: phase == .weighing) { close() }
            }
        }
        .interactiveDismissDisabled(phase == .weighing)
        .task {
            if let until = Rules.cooldownEnds(for: Court.gateKey, rulings: SharedState.rulings) {
                phase = .ruled(.cooldown(until: until))
                return
            }
            _ = await recorder.requestPermissions()
        }
    }

    private var title: String {
        if let rule = release.rule { return rule.new == nil ? "Why delete this rule?" : "Why change this rule?" }
        if release.isTurnOff { return "Why turn the gate off?" }
        return release.apps.count + release.others.count == 1 ? "Why take it out?" : "Why take these out?"
    }

    private var prompt: String {
        if let rule = release.rule {
            return rule.new == nil ? "Say what changed since you wrote it." : "Say why the new wording fits better."
        }
        return release.isTurnOff
            ? "Every app opens freely until you turn it back on. Say what changed."
            : "Say what changed since you blocked it."
    }

    private struct Because: Identifiable {
        var app: GatedApp
        var reason: String
        var id: String { app.key }
    }

    private var reasons: [Because] {
        release.apps.compactMap { app in model.blockReason(for: app.key).map { Because(app: app, reason: $0) } }
    }

    // MARK: Listening

    private var listening: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Headline(title, size: 30)
            if let rule = release.rule {
                ruleChange(rule)
            } else if !release.isTurnOff { leaving }
            if reasons.isEmpty {
                Text(prompt)
                    .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
            } else {
                VStack(alignment: .leading, spacing: Space.m) {
                    GroupLabel("Why you blocked them")
                    ForEach(reasons) { item in
                        HStack(alignment: .top, spacing: Space.s) {
                            AppIcon(app: item.app, side: 22)
                            TheirWords(item.reason)
                        }
                    }
                }
                .slip(padding: Space.m)
                Text("The Gatekeeper holds you to these. Say what changed.")
                    .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
            }

            if let problem = Judge.availabilityProblem {
                Text(problem).font(TypeScale.callout).foregroundStyle(Color.gkDenied).wraps()
                Button("Wait \(Int(Rules.unjudgedLooseningDelay / 60)) minutes instead") {
                    model.startRelease(release, judged: false)
                    close()
                }
                .buttonStyle(.ink)
            } else {
                SpeakBox(recorder: recorder)
                Button("Ask the Gatekeeper") { submit() }
                    .buttonStyle(.ink)
                    .disabled(!recorder.hasWords)
            }

            if release.isTurnOff {
                FreePassButton(what: "everything") {
                    try model.usePassForEverything()
                    close()
                }
            }
        }
    }

    /// The rule as it is, and what it would become.
    private func ruleChange(_ rule: (old: String, new: String?)) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            GroupLabel("Your rule")
            Text(rule.old).font(TypeScale.callout).foregroundStyle(Color.gkInk)
                .strikethrough(rule.new == nil).wraps()
            if let new = rule.new {
                GroupLabel("Would become")
                Text(new).font(TypeScale.callout).foregroundStyle(Color.gkInk).wraps()
            }
        }
        .slip(padding: Space.m)
    }

    /// The apps that would leave the gate.
    private var leaving: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(release.apps) { app in
                HStack(spacing: Space.s) {
                    AppIcon(app: app, side: 28)
                    AppName(app: app).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gkInk).wraps()
                }
            }
            ForEach(release.others, id: \.self) { other in
                Text(release.apps.isEmpty ? other : "And \(other)").font(TypeScale.callout).foregroundStyle(Color.gkInk).wraps()
            }
        }
    }

    // MARK: Weighing

    private var weighing: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Headline("Weighing your case\u{2026}", size: 30)
            TheirWords(recorder.transcript).slip()
            ProgressView().tint(Color.gkInk)
        }
    }

    // MARK: Ruling

    @ViewBuilder private func ruled(_ outcome: Court.Outcome) -> some View {
        switch outcome {
        case .granted(_, let reason):
            VStack(alignment: .leading, spacing: Space.l) {
                StampView(stamp: .granted, width: 220, slam: true).frame(maxWidth: .infinity)
                Text(reason).font(TypeScale.body).foregroundStyle(Color.gkInk).wraps()
                Text(grantedNote)
                    .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
                Button("Done") { close() }.buttonStyle(InkButtonStyle(color: .gkGranted))
            }
        case .denied(let reason, let coaching, let until):
            VStack(alignment: .leading, spacing: Space.l) {
                StampView(stamp: until == nil ? .denied : .wait, width: 220, slam: true).frame(maxWidth: .infinity)
                Text(reason).font(TypeScale.body.weight(.semibold)).foregroundStyle(Color.gkInk).wraps()
                Text(coaching).font(TypeScale.body).foregroundStyle(Color.gkInkSoft).wraps()
                if let until {
                    Text("Appeal denied. You can make a new case at \(until.clockTime).")
                        .font(TypeScale.callout).foregroundStyle(Color.gkWaiting).wraps()
                } else {
                    Button(Rules.appealOpenUntil(for: Court.gateKey, rulings: SharedState.rulings) != nil
                           ? "Appeal" : "Try again") {
                        recorder.transcript = ""
                        error = nil
                        phase = .listening
                    }
                    .buttonStyle(.ink)
                }
                passInstead
                Button(keepLabel) { close() }.buttonStyle(.quiet)
            }
        case .cooldown(let until):
            VStack(alignment: .leading, spacing: Space.l) {
                StampView(stamp: .wait, width: 220).frame(maxWidth: .infinity)
                Headline("Take 15", size: 30)
                Text("You can ask again at \(until.clockTime).")
                    .font(TypeScale.body).foregroundStyle(Color.gkInk).wraps()
                passInstead
                Button("OK") { close() }.buttonStyle(.ink)
            }
        }
    }

    @ViewBuilder private var passInstead: some View {
        if release.isTurnOff {
            FreePassButton(what: "everything") {
                try model.usePassForEverything()
                close()
            }
        }
    }

    // MARK: Actions

    private func submit() {
        if recorder.isRecording { recorder.stop() }
        let words = recorder.transcript
        error = nil
        phase = .weighing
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
                if case .granted = outcome { model.startRelease(release, judged: true) }
                phase = .ruled(outcome)
                model.refresh()
            } catch {
                self.error = error.localizedDescription
                phase = .listening
            }
        }
    }

    private var grantedNote: String {
        if release.rule != nil { return "Your rule changes in 60 seconds. You can still keep it." }
        return release.isTurnOff
            ? "The gate turns off in 60 seconds. You can still keep it on."
            : "They leave the gate in 60 seconds. You can still keep them."
    }

    private var keepLabel: String {
        if release.rule != nil { return "Keep my rule" }
        return release.isTurnOff ? "Keep it on" : "Keep them"
    }

    private func close() {
        if recorder.isRecording { recorder.stop() }
        if let onClose { onClose() } else { model.closeSheet() }
    }
}
