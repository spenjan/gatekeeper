import FamilyControls
import ManagedSettings
import SwiftUI

/// Today's record, then every gated app with its state.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false
    @State private var draft = FamilyActivitySelection()
    @State private var showSettings = false
    @State private var showRulings = false
    @AppStorage("homePeriod") private var period: AppModel.Period = .today

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    GateControl()
                    record
                    if let problem = Judge.availabilityProblem {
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
                let tokens = Array(model.selection.applicationTokens)
                if tokens.isEmpty {
                    Text("No apps yet. Tap Edit to pick some.")
                        .font(TypeScale.callout)
                        .foregroundStyle(Color.gkInkSoft)
                        .padding(.vertical, Space.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(tokens.enumerated()), id: \.element) { index, token in
                    if index > 0 { Divider().overlay(Color.gkRule) }
                    AppRow(token: token)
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
    let token: ApplicationToken
    @Environment(AppModel.self) private var model

    var body: some View {
        let key = SharedState.key(for: token) ?? ""
        let grant = model.grant(for: token)
        let cooldown = Rules.cooldownEnds(for: key, rulings: model.rulings)
        let last = model.rulings.last { $0.appKey == key && $0.outcome != .walkedAway }

        HStack(spacing: Space.m) {
            Label(token).labelStyle(.iconOnly).scaleEffect(1.3).frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Label(token).labelStyle(.titleOnly)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.gkInk)
                    .wraps()
                KeptOff(appKey: key)
                Group {
                    if let grant {
                        Text("Open \u{00B7} \(Text(grant.expires, style: .timer)) left")
                    } else if let cooldown {
                        Text("Again at \(cooldown.clockTime)")
                    } else if let last {
                        Text("\(last.outcome == .granted ? "Granted" : "Denied") \(last.at.formatted(.relative(presentation: .named)))")
                    } else {
                        Text("Gated")
                    }
                }
                .font(TypeScale.wordsSmall)
                .foregroundStyle(Color.gkInkSoft)
                .monospacedDigit()
                .wraps()
            }
            Spacer(minLength: Space.s)
            if let grant {
                Menu {
                    Button("Lock now", role: .destructive) { model.relock(grant) }
                } label: {
                    StatusTag(text: "OPEN", color: .gkGranted)
                }
            } else if cooldown != nil {
                StatusTag(text: "WAIT", color: .gkWaiting)
            } else {
                Button("Make your case") { model.plead(for: token) }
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
/// down for 60 seconds first, so it's never an impulse.
struct GateControl: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let at = model.turningOffAt, model.enabled {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: Space.m) {
                        Text("Gate off in \(max(0, Int(at.timeIntervalSince(context.date).rounded())))s")
                            .font(.system(size: 16, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.gkInk)
                            .wraps()
                        Spacer()
                        Button("Keep it on") { model.cancelTurnOff() }
                            .font(.system(size: 13, weight: .heavy).width(.condensed))
                            .textCase(.uppercase)
                            .foregroundStyle(Color.gkInk)
                    }
                    .onChange(of: context.date) { _, now in
                        if now >= at { model.setEnabled(false) }
                    }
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
                        Text(model.enabled ? "Turning it off takes 60 seconds." : "Your apps open freely.")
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
