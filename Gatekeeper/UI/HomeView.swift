import FamilyControls
import ManagedSettings
import SwiftUI

/// Today's record, then every gated app with its state.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()
    @State private var showSettings = false
    @State private var showRulings = Screenshots.scene == "rulings"
    @AppStorage("homePeriod") private var period: AppModel.Period = .today

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    GateControl()
                    record
                    if !Screenshots.active, let problem = Judge.availabilityProblem {
                        Text(problem)
                            .font(TypeScale.callout)
                            .foregroundStyle(Color.gkDenied)
                            .slip(padding: Space.m)
                    }
                    apps
                    footer
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.l)
            }
            .paperBackground()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showRulings = true } label: { Image(systemName: "list.bullet.rectangle.portrait") }
                        .accessibilityLabel("Rulings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showRulings) { RulingsView() }
            .sheet(item: Binding(get: { model.sheet }, set: { if $0 == nil { model.closeSheet() } })) { sheet in
                switch sheet {
                case .reasons(let apps): ReasonsView(apps: apps)
                case .release(let release): ReleaseView(release: release)
                }
            }
            .familyActivityPicker(isPresented: $picking, selection: $draft)
            .onChange(of: picking) { _, open in
                if !open { model.saveSelection(draft) }
            }
        }
    }

    // MARK: Today

    private var record: some View {
        let r = model.record(for: period)
        return VStack(alignment: .leading, spacing: Space.s) {
            Menu {
                Picker("Period", selection: $period) {
                    ForEach(AppModel.Period.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                HStack(spacing: Space.xs) {
                    GroupLabel(period.rawValue)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(Color.gkInkSoft)
                }
                .contentShape(.rect)
            }
            .accessibilityLabel("Showing \(period.rawValue)")
            VStack(alignment: .leading, spacing: 0) {
                recordLine(r.granted, "granted", .gkGranted)
                recordLine(r.denied, "denied", .gkDenied)
                recordLine(r.walkedAway, "walked away", .gkInk)
            }
        }
    }

    private func recordLine(_ n: Int, _ word: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text("\(n)")
                .font(TypeScale.display(40))
                .monospacedDigit()
                .foregroundStyle(n > 0 ? color : Color.gkInkSoft)
            Text(word)
                .font(TypeScale.display(40))
                .textCase(.uppercase)
                .foregroundStyle(Color.gkInk)
                .wraps()
        }
    }

    // MARK: Apps

    private var apps: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                GroupLabel("Behind the gate")
                Spacer()
                Button("Edit") {
                    draft = model.selection
                    picking = true
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.gkInk)
            }
            VStack(spacing: 0) {
                let apps = model.gatedApps
                if apps.isEmpty {
                    Text("No apps yet. Tap Edit to pick some.")
                        .font(TypeScale.callout)
                        .foregroundStyle(Color.gkInkSoft)
                        .padding(.vertical, Space.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(apps.enumerated()), id: \.element) { index, app in
                    if index > 0 { Divider().overlay(Color.gkRule) }
                    AppRow(app: app)
                }
            }
            .slip(padding: Space.m)
            if !model.selection.categoryTokens.isEmpty || !model.selection.webDomainTokens.isEmpty {
                Text("Some picks are whole categories or websites. Those stay blocked and can\u{2019}t be argued open. Pick apps one by one to make a case for them.")
                    .font(TypeScale.footnote)
                    .foregroundStyle(Color.gkInkSoft)
            }
        }
    }

    private var footer: some View {
        Text("Your words and every ruling stay on this iPhone.")
            .font(TypeScale.footnote)
            .foregroundStyle(Color.gkInkSoft)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One gated app: icon and name from Screen Time, its state, and what you can do.
struct AppRow: View {
    let app: GatedApp
    @Environment(AppModel.self) private var model

    var body: some View {
        let key = app.key
        let grant = app.token.flatMap { model.grant(for: $0) }
        let pass = model.enabled ? model.livePass : nil
        let cooldown = Rules.cooldownEnds(for: key, rulings: model.rulings)
        let last = model.rulings.last { $0.appKey == key && $0.outcome != .walkedAway }
        let reason = model.blockReason(for: key)

        HStack(spacing: Space.m) {
            AppIcon(app: app, side: 36)
            VStack(alignment: .leading, spacing: 2) {
                AppName(app: app)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.gkInk)
                    .wraps()
                KeptOff(appKey: key)
                Group {
                    if let pass {
                        Text("Free pass \u{00B7} \(Text(pass.expires, style: .timer)) left")
                    } else if let grant, grant.reason == Court.passReason {
                        Text("Free pass \u{00B7} \(Text(grant.expires, style: .timer)) left")
                    } else if let grant {
                        Text("Open \u{00B7} \(Text(grant.expires, style: .timer)) left")
                    } else if let cooldown {
                        Text("Again at \(cooldown.clockTime)")
                    } else if let last {
                        Text("\(last.outcome.label) \(last.at.formatted(.relative(presentation: .named)))")
                    } else {
                        Text("Gated")
                    }
                }
                .font(TypeScale.wordsSmall)
                .foregroundStyle(Color.gkInkSoft)
                .monospacedDigit()
                .wraps()
                Button { model.editReason(for: app) } label: {
                    if let reason {
                        Text("\u{201C}\(reason)\u{201D}")
                            .font(TypeScale.wordsSmall)
                            .foregroundStyle(Color.gkInk)
                            .multilineTextAlignment(.leading)
                            .wraps()
                    } else {
                        Text("Say why you blocked it")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.gkInkSoft)
                            .underline()
                            .wraps()
                    }
                }
                .buttonStyle(.plain)
                .disabled(app.token == nil)
                .accessibilityLabel(reason.map { "Why you blocked it: \($0)" } ?? "Say why you blocked it")
            }
            Spacer(minLength: Space.s)
            if pass != nil {
                StatusTag(text: "OPEN", color: .gkGranted)
            } else if let grant {
                Menu {
                    Button("Lock now", role: .destructive) { model.relock(grant) }
                } label: {
                    StatusTag(text: "OPEN", color: .gkGranted)
                }
            } else if cooldown != nil {
                StatusTag(text: "WAIT", color: .gkWaiting)
            } else {
                Button("Make your case") { model.plead(for: app) }
                    .font(.system(size: 13, weight: .heavy).width(.condensed))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.gkInk)
                    .multilineTextAlignment(.trailing)
                    .wraps()
                    .disabled(!model.enabled)
            }
        }
        .padding(.vertical, Space.s)
    }
}

/// Total time this app has spent behind the gate, ticking while it's shut.
struct KeptOff: View {
    let appKey: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let seconds = BlockedTime.seconds(for: appKey, at: context.date)
            Text("\(seconds.tally) kept off")
                .font(TypeScale.wordsSmall.weight(.bold))
                .foregroundStyle(Color.gkInk)
                .monospacedDigit()
                .contentTransition(.numericText())
                .wraps()
        }
        .accessibilityLabel("Kept off for \(Duration.seconds(BlockedTime.seconds(for: appKey)).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide)))")
    }
}

/// The gate's master switch. Turning it on is instant; turning it off counts
/// down for 60 seconds first, so it's never an impulse. Taking apps out and
/// softening the judge wait the same way.
struct GateControl: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.loosening != nil {
                LooseningCountdown()
            } else if model.enabled, let pass = model.livePass {
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Everything is open")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.gkInk)
                            .wraps()
                        Text("Free pass \u{00B7} \(Text(pass.expires, style: .timer)) left")
                            .font(TypeScale.footnote)
                            .monospacedDigit()
                            .foregroundStyle(Color.gkInkSoft)
                            .wraps()
                    }
                    Spacer()
                    Button("Lock now") { model.endEverythingPass() }
                        .font(.system(size: 13, weight: .heavy).width(.condensed))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.gkInk)
                }
            } else {
                Toggle(isOn: Binding(
                    get: { model.enabled },
                    set: { on in on ? model.setEnabled(true) : model.requestTurnOff() }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.enabled ? "The gate is on" : "The gate is off")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.gkInk)
                            .wraps()
                        Text(model.enabled
                             ? "Turning it off takes a good reason. \(model.passSummary)"
                             : "Your apps open freely.")
                            .font(TypeScale.footnote)
                            .foregroundStyle(Color.gkInkSoft)
                            .wraps()
                    }
                }
                .tint(Color.gkGranted)
            }
        }
        .slip(padding: Space.m)
    }
}

/// The 60 seconds before anything that weakens the gate takes effect, with a way out.
struct LooseningCountdown: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let change = model.loosening, let at = model.looseningAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(at.timeIntervalSince(context.date).rounded()))
                    .countdown
                HStack(spacing: Space.m) {
                    Text(title(change, left))
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.gkInk)
                        .wraps()
                    Spacer()
                    Button(keep(change)) { model.cancelLoosening() }
                        .font(.system(size: 13, weight: .heavy).width(.condensed))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.gkInk)
                }
                .onChange(of: context.date) { _, now in model.settleLoosening(now: now) }
            }
        }
    }

    private func title(_ change: AppModel.Loosening, _ left: String) -> String {
        switch change {
        case .turnOff: return "Gate off in \(left)"
        case .apps: return "Apps leave the gate in \(left)"
        case .strictness(let s): return "\(s.title) in \(left)"
        case .reason: return "New reason in \(left)"
        case .rules: return "Rule change in \(left)"
        }
    }

    private func keep(_ change: AppModel.Loosening) -> String {
        switch change {
        case .turnOff: return "Keep it on"
        case .apps: return "Keep them"
        case .strictness: return "Keep \(model.strictness.title)"
        case .reason: return "Keep the old one"
        case .rules: return "Keep my rules"
        }
    }
}

private extension Int {
    /// "42s" under a minute, "9:05" above.
    var countdown: String {
        self < 60 ? "\(self)s" : "\(self / 60):\(String(format: "%02d", self % 60))"
    }
}

extension Ruling.Outcome {
    var label: String {
        switch self {
        case .granted: return "Granted"
        case .denied: return "Denied"
        case .walkedAway: return "Walked away"
        case .freePass: return "Free pass"
        }
    }
}
