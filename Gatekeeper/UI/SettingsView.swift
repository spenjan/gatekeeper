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
                                            Text(s.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.gkInk).wraps()
                                            Text(s.detail).font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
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
                        if case .strictness = model.loosening {
                            LooseningCountdown().slip(padding: Space.m)
                        }
                        Text("Strictness changes only how the AI judges. The time limits and cooldowns stay the same. Going softer takes 60 seconds.")
                            .font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft)
                    }

                    VStack(alignment: .leading, spacing: Space.s) {
                        GroupLabel("House rules")
                        VStack(alignment: .leading, spacing: Space.s) {
                            rule("Cases need at least \(Rules.minimumWords) words.")
                            rule("Grants last 15, 30, 45 or 60 minutes, then the gate closes on its own.")
                            rule("You get a heads-up \(Rules.warningMinutes) minutes before it closes.")
                            rule("Three denials in 10 minutes means a 5-minute wait.")
                            rule("The same words twice get the same ruling.")
                            rule("Turning the gate off or taking apps out takes a case the judge accepts, weighed against why you blocked them. Then it waits 60 seconds.")
                            rule("You get \(Rules.passesPerWindow) free passes. Each opens one app or everything for \(Rules.passMinutes) minutes, no case needed, and comes back 7 days after you use it. \(model.passSummary)")
                        }
                        .slip(padding: Space.m)
                    }

                    VStack(alignment: .leading, spacing: Space.s) {
                        GroupLabel("About")
                        VStack(alignment: .leading, spacing: Space.s) {
                            Link("Privacy policy", destination: URL(string: "https://gatekeeper.spencerjanis.work/privacy")!)
                            Link("Support", destination: URL(string: "https://gatekeeper.spencerjanis.work/support")!)
                        }
                        .font(TypeScale.callout)
                        .foregroundStyle(Color.gkInk)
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

    private func rule(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Rectangle().fill(Color.gkInk).frame(width: 5, height: 5).offset(y: -3)
            Text(text).font(TypeScale.callout).foregroundStyle(Color.gkInk).wraps()
        }
    }
}
