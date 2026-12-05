import SwiftUI

/// "What Okie said": today's tally, then every yes and no, newest first, a day at a time.
/// Kept on this iPhone only.
struct RulingsView: View {
    var back = "Home"
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private var fixture: [Ruling]?
    private var fixtureApps: [GatedApp] = []
    /// Design scenes: today's three numbers, when the board's don't follow from its list.
    private var fixtureTally: (Int, Int, Int)?

    init(back: String = "Home") {
        self.back = back
    }

    #if DEBUG
    /// Board fixtures: these rulings, and the stand-in apps their tiles come from.
    init(scene rulings: [Ruling], apps: [GatedApp], tally: (Int, Int, Int)? = nil) {
        fixture = rulings
        fixtureApps = apps
        fixtureTally = tally
    }
    #endif

    private var rulings: [Ruling] { fixture ?? model.rulings }
    private var apps: [GatedApp] { fixture == nil ? model.gatedApps : fixtureApps }

    var body: some View {
        let hearings = rulings.filter { $0.outcome.isHearing }.reversed()
        let days = Dictionary(grouping: hearings) { Calendar.current.startOfDay(for: $0.at) }
        let today = Calendar.current.startOfDay(for: .now)
        let earlier = days.keys.filter { $0 != today }.sorted(by: >)

        HomeScreen(top: 52, spacing: hearings.isEmpty ? 18 : 12) {
            BackLink(title: back) { dismiss() }
            OkieTitle(text: "What Okie said", size: 42, alignment: .natural)
                .frame(height: 42 * 1.05, alignment: .top)
            if hearings.isEmpty {
                VStack(spacing: 16) {
                    OkieView(mood: .listening, width: 200)
                    OkieTitle(text: "Nothing yet", size: 36)
                    OkieLede(text: "When you ask Okie for an app, it shows up here.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Today").sans(16, .heavy)
                tally
                ForEach(days[today] ?? []) { RulingRow(ruling: $0, app: app(for: $0)) }
                ForEach(earlier, id: \.self) { day in
                    Text(Self.dayTitle(day)).sans(16, .heavy)
                    ForEach(days[day] ?? []) { RulingRow(ruling: $0, app: app(for: $0)) }
                }
            }
        }
    }

    private var tally: some View {
        let start = Calendar.current.startOfDay(for: .now)
        let todays = rulings.filter { $0.at >= start }
        func count(_ outcome: Ruling.Outcome) -> Int { todays.filter { $0.outcome == outcome }.count }
        let (walked, yes, no) = fixtureTally ?? (count(.walkedAway), count(.granted), count(.denied))
        return HStack(alignment: .top, spacing: 8) {
            number(walked, "walked away")
            number(yes, "Okie said yes")
            number(no, "Okie said no")
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
    }

    private func number(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").sans(24, .heavy, 32.0 / 24)
            OkieText(text: label, size: 14, lineHeight: 19.0 / 14, color: Palette.inkSoft, alignment: .center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func app(for ruling: Ruling) -> GatedApp? {
        apps.first { $0.key == ruling.appKey }
    }

    static func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

/// One yes or no: the app, what Okie said, when, and your words.
private struct RulingRow: View {
    let ruling: Ruling
    let app: GatedApp?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let app {
                    AppIcon(app: app, side: 40)
                } else {
                    AppTile(letter: String((ruling.appName ?? "?").prefix(1)), color: .okInkSoft)
                        .scaleEffect(40 / 44)
                        .frame(width: 40, height: 40)
                }
            }
            // 3 in the design; CSSText rounds each block up to a whole point, which this gives back.
            VStack(alignment: .leading, spacing: 2.4) {
                HStack(alignment: .top, spacing: 8) {
                    OkieText(text: ruling.verdict, size: 16, weight: .heavy,
                             color: ruling.outcome == .denied ? Palette.brick : Palette.grass)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(ruling.at.clockTime).sans(14).foregroundStyle(Color.okInkSoft)
                        .fixedSize()
                }
                if !ruling.words.isEmpty {
                    OkieText(text: "\"\(ruling.words)\"", size: 16, lineHeight: 1.35, color: Palette.ink)
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.okCard, in: CrayonShape())
        .overlay(CrayonShape().strokeBorder(Color.okLine, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }
}
