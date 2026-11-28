import FamilyControls
import SwiftUI
import UserNotifications

/// Six short screens. Each permission gets one screen of explanation right before
/// the system prompt, and setup ends with a real practice banner.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    enum Step: Int, CaseIterable { case welcome, intelligence, screenTime, notifications, apps, practice }

    @State private var step: Step = .welcome
    @State private var error: String?
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()
    @State private var practiceSent = false
    @State private var practiceMissing = false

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
        .familyActivityPicker(isPresented: $picking, selection: $draft)
        .onChange(of: picking) { _, open in
            if !open {
                model.saveSelection(draft)
                if !draft.applicationTokens.isEmpty { advance() }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: step)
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
                Text("Gatekeeper uses Apple\u{2019}s on-device model to judge each case. It runs entirely on this iPhone.")
                    .font(TypeScale.body).foregroundStyle(Color.gkInkSoft)
            } else {
                StampView(stamp: .granted, width: 150, slam: true)
                Text("Ready. Every case is judged on this iPhone.")
                    .font(TypeScale.body).foregroundStyle(Color.gkInk)
            }

        case .screenTime:
            Headline("Let Gatekeeper put a gate on apps.")
            Text("This uses Screen Time. Apple never tells Gatekeeper which apps you use, only the ones you pick.")
                .font(TypeScale.body).foregroundStyle(Color.gkInkSoft)

        case .notifications:
            Headline("The banner is where you make your case.")
            Text("When you open a blocked app, a banner asks why. Pull it down, tap the mic on the keyboard and say it. You never leave the app.")
                .font(TypeScale.body).foregroundStyle(Color.gkInkSoft)
            Text("If you use Focus modes, allow Gatekeeper through them so the banner always shows.")
                .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft)

        case .apps:
            Headline("Pick the apps to gate.")
            Text("Pick apps one by one. Apps picked through a whole category get blocked but can\u{2019}t be argued open.")
                .font(TypeScale.body).foregroundStyle(Color.gkInkSoft)
            if !model.selection.applicationTokens.isEmpty {
                appIcons
            }

        case .practice:
            Headline("Try it once.")
            VStack(alignment: .leading, spacing: Space.m) {
                stepRow(1, "Tap the button below. A banner appears at the top.")
                stepRow(2, "Pull the banner down.")
                stepRow(3, "Tap the mic on the keyboard and say why you need the app.")
                stepRow(4, "Tap Send. The ruling arrives as the next banner.")
            }
            .slip()
            if practiceMissing {
                Text("No banner yet. Check that notifications for Gatekeeper are on in Settings, and that a Focus mode isn\u{2019}t hiding them.")
                    .font(TypeScale.callout).foregroundStyle(Color.gkDenied)
            }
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
                        error = "Without notifications there\u{2019}s no banner to make your case in. Turn them on in Settings."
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
        case .practice:
            Button(practiceSent ? "Send the banner again" : "Send me a practice banner") { sendPractice() }
                .buttonStyle(.ink)
            Button(practiceSent ? "Done" : "Skip") {
                model.setEnabled(true)
                model.finishOnboarding()
            }
            .buttonStyle(.quiet)
        }
    }

    private func advance() {
        error = nil
        if let next = Step(rawValue: step.rawValue + 1) { step = next }
    }

    private func sendPractice() {
        practiceSent = true
        practiceMissing = false
        PleadNotifications.registerCategories()
        PleadNotifications.postQuestion(token: nil, key: PleadNotifications.practiceKey, appName: "Practice")
        Task {
            try? await Task.sleep(for: .seconds(10))
            let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
            let id = PleadNotifications.identifier(for: PleadNotifications.practiceKey)
            practiceMissing = !delivered.contains { $0.request.identifier == id }
        }
    }
}
