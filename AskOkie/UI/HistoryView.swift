import SwiftUI

/// "What Okie said": today's tally, then every yes and no, newest first, a day at a time.
/// Kept on this iPhone only.
struct HistoryView: View {
    var back = "Home"
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private var fixture: [HistoryEntry]?
    private var fixtureApps: [HeldApp] = []
    /// Design scenes: today's three numbers, when the board's don't follow from its list.
    private var fixtureTally: (Int, Int, Int)?

    init(back: String = "Home") {
        self.back = back
    }

    #if DEBUG
    /// Board fixtures: these entries, and the stand-in apps their tiles come from.
    init(scene entries: [HistoryEntry], apps: [HeldApp], tally: (Int, Int, Int)? = nil) {
        fixture = entries
        fixtureApps = apps
        fixtureTally = tally
    }
    #endif

    private var entries: [HistoryEntry] { fixture ?? model.entries }
    private var apps: [HeldApp] { fixture == nil ? model.heldApps : fixtureApps }

    var body: some View {
        let answered = entries.filter { $0.outcome.wasAnswered }.reversed()
        let days = Dictionary(grouping: answered) { Calendar.current.startOfDay(for: $0.at) }
        let today = Calendar.current.startOfDay(for: .now)
        let earlier = days.keys.filter { $0 != today }.sorted(by: >)

        HomeScreen(top: 52, spacing: answered.isEmpty ? 18 : 12) {
            BackLink(title: back) { dismiss() }
            OkieTitle(text: "What Okie said", size: 42, alignment: .natural)
                .frame(height: 42 * 1.05, alignment: .top)
            if answered.isEmpty {
                VStack(spacing: 16) {
                    OkieView(mood: .listening, width: 200)
                    OkieTitle(text: "Nothing yet", size: 36)
                    OkieLede(text: "When you ask Okie for an app, it shows up here.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Today").sans(16, .heavy)
                tally
                ForEach(days[today] ?? []) { HistoryRow(entry: $0, app: app(for: $0)) }
                ForEach(earlier, id: \.self) { day in
                    Text(Self.dayTitle(day)).sans(16, .heavy)
                    ForEach(days[day] ?? []) { HistoryRow(entry: $0, app: app(for: $0)) }
                }
            }
        }
    }

    private var tally: some View {
        let start = Calendar.current.startOfDay(for: .now)
        let todays = entries.filter { $0.at >= start }
        func count(_ outcome: HistoryEntry.Outcome) -> Int { todays.filter { $0.outcome == outcome }.count }
        let (walked, yes, no) = fixtureTally ?? (count(.walkedAway), count(.yes), count(.no))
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

    private func app(for entry: HistoryEntry) -> HeldApp? {
        apps.first { $0.key == entry.appKey }
    }

    static func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

/// One yes or no: the app, what Okie said, when, and your words.
private struct HistoryRow: View {
    let entry: HistoryEntry
    let app: HeldApp?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let app {
                    AppIcon(app: app, side: 40)
                } else {
                    AppTile(letter: String((entry.appName ?? "?").prefix(1)), color: .okInkSoft)
                        .scaleEffect(40 / 44)
                        .frame(width: 40, height: 40)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 8) {
                    OkieText(text: entry.said, size: 16, weight: .heavy,
                             color: entry.outcome == .no ? Palette.brick : Palette.grass)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(entry.at.clockTime).sans(14).foregroundStyle(Color.okInkSoft)
                        .fixedSize()
                }
                if !entry.words.isEmpty {
                    OkieText(text: "\"\(entry.words)\"", size: 16, lineHeight: 1.35, color: Palette.ink)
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
