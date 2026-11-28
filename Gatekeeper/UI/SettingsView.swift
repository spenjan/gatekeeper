import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    VStack(alignment: .leading, spacing: Space.s) {
                        GroupLabel("How strict")
                        VStack(spacing: 0) {
                            ForEach(Strictness.allCases) { s in
                                if s != .lenient { Divider().overlay(Color.gkRule) }
                                Button { model.setStrictness(s) } label: {
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(s.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.gkInk)
                                            Text(s.detail).font(TypeScale.callout).foregroundStyle(Color.gkInkSoft)
                                        }
                                        Spacer()
                                        if model.strictness == s {
                                            Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.gkInk)
                                        }
                                    }
                                    .padding(.vertical, Space.s)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .slip(padding: Space.m)
                        Text("Strictness changes only how the AI judges. The time limits and cooldowns stay the same.")
                            .font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft)
                    }

                    VStack(alignment: .leading, spacing: Space.s) {
                        GroupLabel("The gate")
                        gateControl.slip(padding: Space.m)
                    }

                    VStack(alignment: .leading, spacing: Space.s) {
                        GroupLabel("House rules")
                        VStack(alignment: .leading, spacing: Space.s) {
                            rule("Cases need at least \(Rules.minimumWords) words.")
                            rule("Grants last 15, 30, 45 or 60 minutes, then the gate closes on its own.")
                            rule("You get a heads-up \(Rules.warningMinutes) minutes before it closes.")
                            rule("Three denials in 10 minutes means a 5-minute wait.")
                            rule("The same words twice get the same ruling.")
                        }
                        .slip(padding: Space.m)
                    }
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.l)
            }
            .paperBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    @ViewBuilder private var gateControl: some View {
        if !model.enabled {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("The gate is off.").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.gkInk)
                Button("Turn the gate on") { model.setEnabled(true) }.buttonStyle(.ink)
            }
        } else if let at = model.turningOffAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Turning off in \(max(0, Int(at.timeIntervalSince(context.date).rounded()))) seconds")
                        .font(.system(size: 16, weight: .semibold)).monospacedDigit().foregroundStyle(Color.gkInk)
                    Button("Keep the gate on") { model.cancelTurnOff() }.buttonStyle(.ink)
                }
                .onChange(of: context.date) { _, now in
                    if now >= at { model.setEnabled(false) }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("The gate is on.").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.gkInk)
                Text("Turning it off takes 60 seconds, so it\u{2019}s never an impulse.")
                    .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft)
                Button("Turn the gate off") { model.requestTurnOff() }.buttonStyle(.quiet)
            }
        }
    }

    private func rule(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Rectangle().fill(Color.gkInk).frame(width: 5, height: 5).offset(y: -3)
            Text(text).font(TypeScale.callout).foregroundStyle(Color.gkInk)
        }
    }
}
