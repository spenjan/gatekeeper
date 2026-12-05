import SwiftUI

#if DEBUG
extension OkieScenes {
    static let reddit = GatedApp(key: "demo.reddit", name: "Reddit", symbol: "", color: 0xD4561E)
    static let tiktok = GatedApp(key: "demo.tiktok", name: "TikTok", symbol: "", color: 0x1F2A44)
    static let youtube = GatedApp(key: "demo.youtube", name: "YouTube", symbol: "", color: 0xC62828)

    /// Today at this clock time.
    static func today(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
    }

    static var home: [String: () -> AnyView] {
        typealias Row = HomeState.Row
        func row(_ app: GatedApp, _ detail: String, _ tone: HomeState.Tone = .soft) -> Row {
            Row(id: app.key, kind: .app(app), detail: detail, tone: tone)
        }
        func home(_ state: HomeState) -> () -> AnyView {
            { AnyView(HomeView(scene: state).withSceneModel()) }
        }
        let holding = "Okie's holding it"
        let three = { (detail: String, tone: HomeState.Tone) in
            [row(instagram, detail, tone), row(tiktok, detail, tone), row(youtube, detail, tone)]
        }
        func app(_ board: AppDetailView.Board) -> () -> AnyView {
            { AnyView(NavigationStack { AppDetailView(scene: instagram, board: board) }.withSceneModel()) }
        }
        let yes = Ruling(appKey: instagram.key, appName: "Instagram", words: "Checking the soccer schedule.",
                         outcome: .granted, reason: "", minutes: 15, at: today(14, 14))

        func said(_ app: GatedApp, _ outcome: Ruling.Outcome, _ minutes: Int, _ words: String, _ h: Int, _ m: Int) -> Ruling {
            Ruling(appKey: app.key, appName: app.standInName, words: words, outcome: outcome, reason: "",
                   minutes: minutes, at: today(h, m))
        }
        let history = [
            said(reddit, .granted, 15, "Looking up the recipe thread Mom sent.", 9, 5),
            said(youtube, .granted, 30, "Watching the bike repair video for the flat tire.", 11, 40),
            said(tiktok, .denied, 0, "Just one more video.", 13, 2),
            said(instagram, .granted, 15, "Checking the soccer schedule for Saturday.", 14, 14),
        ].sorted { $0.at < $1.at }

        return [
            "Home-On": home(HomeState(mode: .on(walkedAway: 6), rows: [
                row(reddit, "Open \u{00B7} 9 min left", .grass),
                row(instagram, holding),
                row(tiktok, "Okie said not now \u{00B7} back at 7:15", .brick),
                row(youtube, holding),
                Row(id: "games", kind: .standIn(name: "Games", color: 0x6A4BC4), detail: "1 category \u{00B7} \(holding)"),
            ], passesLeft: 2, passLine: "2 free passes left this week")),
            "Home-Free-Pass": home(HomeState(mode: .pass(minutesLeft: 12), rows: three("Open on your free pass", .grass),
                                             passesLeft: 1, passLine: "1 free passes left this week")),
            "Home-Going-Off": home(HomeState(mode: .goingOff(secondsLeft: 42), rows: three(holding, .soft))),
            "Home-Off": home(HomeState(mode: .off, rows: three("Open", .soft))),
            "Home-Empty": home(HomeState(mode: .empty)),
            "App-Held": app(.init(status: .gated, reason: "I lose an hour scrolling before bed.", last: yes,
                                  keptOff: 52.4 * 3600, walkedAway: 2, asked: 1)),
            "App-Held-New": app(.init(status: .gated, reason: nil, last: nil)),
            "App-Open": app(.init(status: .open(until: .now.addingTimeInterval(552), pass: false), secondsLeft: 552, lockable: true)),
            "History": {
                AnyView(NavigationStack {
                    RulingsView(scene: history, apps: [instagram, tiktok, youtube, reddit], tally: (6, 4, 1))
                }.withSceneModel())
            },
            "History-Empty": { AnyView(NavigationStack { RulingsView(scene: [], apps: []) }.withSceneModel()) },
        ]
    }
}
#endif
