import FamilyControls
import ManagedSettings
import SwiftUI

/// Making your case inside the app: speak, see your words, get the ruling stamped.
struct PleadView: View {
    let app: GatedApp
    let transcript: String?

    @Environment(AppModel.self) private var model
    @State private var recorder = VoiceRecorder()
    @State private var phase: Phase
    @State private var error: String?

    init(app: GatedApp, transcript: String?, startAt phase: Phase = .listening) {
        self.app = app
        self.transcript = transcript
        _phase = State(initialValue: phase)
    }

    enum Phase: Equatable {
        case listening
        case weighing
        case ruled(Court.Outcome)
    }

    private var key: String { app.key }
    private var name: String? { app.knownName }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.xl) {
                HStack(spacing: Space.m) {
                    AppIcon(app: app, side: 44)
                    AppName(app: app)
                        .font(TypeScale.title).textCase(.uppercase).foregroundStyle(Color.gkInk).wraps()
                }
                switch phase {
                case .listening: listening
                case .weighing: weighing
                case .ruled(let outcome): ruled(outcome)
                }
                if let message = error ?? recorder.error {
                    Text(message).font(TypeScale.footnote).foregroundStyle(Color.gkDenied)
                }
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .paperBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Never mind") { close(walkedAway: phase == .listening) }
                        .foregroundStyle(Color.gkInkSoft)
                }
            }
        }
        .task {
            if let transcript, recorder.transcript.isEmpty { recorder.transcript = transcript }
            if case .ruled = phase { return }
            if let until = Rules.cooldownEnds(for: key, rulings: SharedState.rulings) {
                phase = .ruled(.cooldown(until: until))
                return
            }
            if !Screenshots.active { _ = await recorder.requestPermissions() }
        }
    }

    // MARK: Listening

    private var listening: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Headline("Why do you need \(name ?? "it") right now?", size: 30)
            Group {
                if recorder.transcript.isEmpty {
                    Text(recorder.isRecording ? "Listening\u{2026}" : "Tap the mic and say it. One sentence is enough.")
                        .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft)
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

            Spacer(minLength: 0)
            Button("Make your case") { submit() }
                .buttonStyle(.ink)
                .disabled(recorder.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .padding(.bottom, Space.l)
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
        case .granted(let minutes, let reason):
            VStack(alignment: .leading, spacing: Space.l) {
                StampView(stamp: .granted, width: 220, slam: true)
                    .frame(maxWidth: .infinity)
                Headline("\(minutes) minutes", size: 30)
                Text(reason).font(TypeScale.body).foregroundStyle(Color.gkInk)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Go back to the Home Screen and open \(name ?? "the app"). The gate closes again on its own.")
                    .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft)
                Spacer(minLength: 0)
                Button("Done") { close(walkedAway: false) }.buttonStyle(InkButtonStyle(color: .gkGranted))
                    .padding(.bottom, Space.l)
            }
        case .denied(let reason, let coaching, let until):
            VStack(alignment: .leading, spacing: Space.l) {
                StampView(stamp: until == nil ? .denied : .wait, width: 220, slam: true)
                    .frame(maxWidth: .infinity)
                Text(reason).font(TypeScale.body.weight(.semibold)).foregroundStyle(Color.gkInk)
                    .fixedSize(horizontal: false, vertical: true)
                Text(coaching).font(TypeScale.body).foregroundStyle(Color.gkInkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                if let until {
                    Text("Three denials in a row. You can make your case again at \(until.clockTime).")
                        .font(TypeScale.callout).foregroundStyle(Color.gkWaiting)
                }
                Spacer(minLength: 0)
                if until == nil {
                    Button("Appeal") {
                        recorder.transcript = ""
                        error = nil
                        phase = .listening
                    }
                    .buttonStyle(.ink)
                }
                Button("Never mind") { close(walkedAway: true) }.buttonStyle(.quiet)
                    .padding(.bottom, Space.l)
            }
        case .cooldown(let until):
            VStack(alignment: .leading, spacing: Space.l) {
                StampView(stamp: .wait, width: 220).frame(maxWidth: .infinity)
                Headline("Take 5", size: 30)
                Text("You can make your case for \(name ?? "this app") again at \(until.clockTime).")
                    .font(TypeScale.body).foregroundStyle(Color.gkInk)
                Spacer(minLength: 0)
                Button("OK") { close(walkedAway: true) }.buttonStyle(.ink)
                    .padding(.bottom, Space.l)
            }
        }
    }

    // MARK: Actions

    private func submit() {
        if recorder.isRecording { recorder.stop() }
        let words = recorder.transcript
        error = nil
        phase = .weighing
        Task {
            do {
                let outcome = try await Court.hear(.init(words: words, token: app.token, key: key, appName: name))
                phase = .ruled(outcome)
                model.refresh()
            } catch {
                self.error = error.localizedDescription
                phase = .listening
            }
        }
    }

    private func close(walkedAway: Bool) {
        if recorder.isRecording { recorder.stop() }
        if walkedAway {
            SharedState.record(Ruling(appKey: key, appName: name, words: "", outcome: .walkedAway, reason: ""))
        }
        model.finishPleading()
        model.refresh()
    }
}
