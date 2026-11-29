import FamilyControls
import SwiftUI
import UserNotifications

/// Seven short screens. Each permission gets one screen of explanation right before
/// the system prompt, and setup ends with how a case goes.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    enum Step: Int, CaseIterable { case welcome, intelligence, screenTime, notifications, apps, reasons, practice }

    @State private var step: Step = .welcome
    @State private var error: String?
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()
    @State private var recorder = VoiceRecorder()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            progress
                .padding(.top, Space.s)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    content
                }
                .padding(.top, Space.xxl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: Space.s) {
                if let error {
                    Text(error)
                        .font(TypeScale.footnote)
                        .foregroundStyle(Color.gkDenied)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                actions
            }
            .padding(.bottom, Space.l)
        }
        .padding(.horizontal, Space.xl)
        .paperBackground()
        .sheet(isPresented: $picking, onDismiss: {
            model.saveSelection(draft)
            if !draft.applicationTokens.isEmpty { advance() }
        }) {
            AppPickerSheet(selection: draft) { draft = $0 }
        }
        .animation(.easeInOut(duration: 0.25), value: step)
        .task(id: step) {
            if step == .reasons { _ = await recorder.requestPermissions() }
        }
    }

    private var progress: some View {
        HStack(spacing: Space.xs) {
            ForEach(Step.allCases, id: \.self) { s in
                Capsule()
                    .fill(s.rawValue <= step.rawValue ? Color.gkInk : Color.gkRule)
                    .frame(height: 3)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Content per step

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            Headline("Every app you block becomes a case you have to make.")
            VStack(alignment: .leading, spacing: Space.m) {
                sample(words: "just checking", stamp: .denied, ruling: "Checking what? Say what you need.")
                DashedRule()
                sample(words: "reply to Maya about Saturday", stamp: .granted, ruling: "A real errand. 15 minutes.")
            }
            .slip()
            Text("Pick the apps you want a gate on. To get in, say why. An AI on this iPhone decides, and nothing you say leaves it.")
                .font(TypeScale.body)
                .foregroundStyle(Color.gkInkSoft)

        case .intelligence:
            Headline("First, Apple Intelligence.")
            if let problem = Judge.availabilityProblem {
                Text(problem).font(TypeScale.body).foregroundStyle(Color.gkInk)
                Text("Gatekeeper uses Apple\u{2019}s on-device model to hear each case. It runs entirely on this iPhone.")
                    .font(TypeScale.body).foregroundStyle(Color.gkInkSoft)
            } else {
                StampView(stamp: .granted, width: 150, slam: true)
                Text("Ready. Every case is heard on this iPhone.")
                    .font(TypeScale.body).foregroundStyle(Color.gkInk)
            }

        case .screenTime:
            Headline("Let Gatekeeper put a gate on apps.")
            Text("This uses Screen Time. Apple never tells Gatekeeper which apps you use, only the ones you pick.")
                .font(TypeScale.body).foregroundStyle(Color.gkInkSoft)

        case .notifications:
            Headline("One tap from a blocked app to your case.")
            Text("When you tap Ask to open on a blocked app, a notification appears. Tap it and Gatekeeper opens, ready to listen. Notifications also warn you before your time runs out.")
                .font(TypeScale.body).foregroundStyle(Color.gkInkSoft).wraps()
            Text("If you use Focus modes, allow Gatekeeper through them.")
                .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()

        case .apps:
            Headline("Pick the apps to gate.")
            Text("Pick apps one by one. Apps picked through a whole category get blocked but can\u{2019}t be argued open.")
                .font(TypeScale.body).foregroundStyle(Color.gkInkSoft)
            if !model.selection.applicationTokens.isEmpty {
                appIcons
            }

        case .reasons:
            let many = model.selection.applicationTokens.count > 1
            Headline(many ? "Why are you blocking these?" : "Why are you blocking it?")
            appIcons
            Text("When you ask to get back in, the Gatekeeper holds you to it. \(many ? "One reason covers them all. You can" : "You can") change it later.")
                .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
            SpeakBox(recorder: recorder, prompt: "Say or type why. For example, what it costs you.")
            if let message = recorder.error {
                Text(message).font(TypeScale.footnote).foregroundStyle(Color.gkDenied).wraps()
            }

        case .practice:
            Headline("Here\u{2019}s how it goes.")
            VStack(alignment: .leading, spacing: Space.m) {
                stepRow(1, "Open a blocked app. Gatekeeper covers it.")
                stepRow(2, "Tap Ask to open, then tap the notification.")
                stepRow(3, "Say or type why you need it. The ruling comes right away.")
            }
            .slip()
        }
    }

    private func sample(words: String, stamp: Stamp, ruling: String) -> some View {
        HStack(alignment: .center, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("\u{201C}\(words)\u{201D}").font(TypeScale.wordsSmall).foregroundStyle(Color.gkInk).wraps()
                Text(ruling).font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft).wraps()
            }
            Spacer(minLength: 0)
            StampView(stamp: stamp, width: 96)
        }
    }

    private func stepRow(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text("\(n)").font(TypeScale.title).foregroundStyle(Color.gkInk).frame(width: 18)
            Text(text).font(TypeScale.callout).foregroundStyle(Color.gkInk).wraps()
        }
    }

    private var appIcons: some View {
        HStack(spacing: Space.s) {
            ForEach(Array(model.selection.applicationTokens.prefix(8)), id: \.self) { token in
                Label(token).labelStyle(.iconOnly).scaleEffect(1.4).frame(width: 40, height: 40)
            }
        }
    }

    // MARK: Actions per step

    @ViewBuilder private var actions: some View {
        switch step {
        case .welcome:
            Button("Set up the gate") { advance() }.buttonStyle(.ink)
        case .intelligence:
            Button(Judge.availabilityProblem == nil || Judge.isModelDownloading ? "Continue" : "Continue anyway") {
                advance()
            }
            .buttonStyle(.ink)
        case .screenTime:
            Button("Allow Screen Time") {
                Task {
                    error = await model.requestScreenTime()
                    if error == nil { advance() }
                }
            }
            .buttonStyle(.ink)
        case .notifications:
            Button("Allow notifications") {
                Task {
                    if await model.requestNotifications() {
                        error = nil
                        advance()
                    } else {
                        error = "Without notifications, a blocked app can\u{2019}t bring you here. Turn them on in Settings."
                    }
                }
            }
            .buttonStyle(.ink)
        case .apps:
            Button(model.selection.applicationTokens.isEmpty ? "Choose apps" : "Change apps") {
                draft = model.selection
                picking = true
            }
            .buttonStyle(.ink)
            if !model.selection.applicationTokens.isEmpty {
                Button("Continue") { advance() }.buttonStyle(.quiet)
            }
        case .reasons:
            Button("Save") {
                if recorder.isRecording { recorder.stop() }
                for app in model.gatedApps { model.setReason(recorder.transcript, for: app.key) }
                advance()
            }
            .buttonStyle(.ink)
            .disabled(!recorder.hasWords)
            Button("Skip") {
                if recorder.isRecording { recorder.stop() }
                advance()
            }
            .buttonStyle(.quiet)
        case .practice:
            Button("Start") {
                model.setEnabled(true)
                model.finishOnboarding()
            }
            .buttonStyle(.ink)
        }
    }

    private func advance() {
        error = nil
        if let next = Step(rawValue: step.rawValue + 1) { step = next }
    }}
