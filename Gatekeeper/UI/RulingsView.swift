import SwiftUI

/// Every case heard, newest first. Kept on this iPhone only.
struct RulingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    let cases = model.rulings.filter { $0.outcome != .walkedAway }.reversed()
                    if cases.isEmpty {
                        Text("No cases yet. When you make one, the ruling shows up here.")
                            .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft)
                    }
                    ForEach(Array(cases)) { ruling in
                        RulingCard(ruling: ruling)
                    }
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.l)
            }
            .paperBackground()
            .navigationTitle("Rulings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

private struct RulingCard: View {
    let ruling: Ruling

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.s) {
                    Text(ruling.appName ?? "App").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gkInk).wraps()
                    Text(ruling.at.formatted(date: .abbreviated, time: .shortened))
                        .font(TypeScale.wordsSmall).foregroundStyle(Color.gkInkSoft).wraps()
                }
                if !ruling.words.isEmpty { TheirWords(ruling.words) }
                Text(ruling.minutes > 0 ? "\(ruling.reason) \(ruling.minutes) min." : ruling.reason)
                    .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            StampView(stamp: ruling.outcome == .denied ? .denied : .granted, width: 84)
        }
        .slip(padding: Space.m)
    }
}
