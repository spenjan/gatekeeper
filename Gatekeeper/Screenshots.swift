import Foundation

/// App Store screenshot mode. Launched with `-GKScene <name>` from the Screenshots
/// workflow on a simulator, it fills the app with stand-in apps and rulings, since
/// Screen Time can't hand real apps to a simulator. Compiled out of release builds.
enum Screenshots {
    static var scene: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "GKScene")
        #else
        nil
        #endif
    }

    static var active: Bool { scene != nil }

    static let apps: [GatedApp] = [
        GatedApp(key: "demo.photos", name: "Photo Feed", symbol: "camera.fill", color: 0xD6336C),
        GatedApp(key: "demo.video", name: "Short Video", symbol: "play.rectangle.fill", color: 0x222222),
        GatedApp(key: "demo.news", name: "Headlines", symbol: "newspaper.fill", color: 0xE8590C),
        GatedApp(key: "demo.games", name: "Puzzle Rush", symbol: "gamecontroller.fill", color: 0x6741D9),
    ]

    /// Before the model loads: write the shared state the scene shows.
    static func prepareStorage() {
        #if DEBUG
        guard let scene else { return }
        let now = Date.now
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let a = apps

        // Every ruling falls inside the last hour, so "Today" shows them all.
        UserDefaults.standard.set("Today", forKey: "homePeriod")
        SharedState.onboarded = scene != "welcome"
        SharedState.isEnabled = true
        SharedState.rulings = [
            Ruling(appKey: a[2].key, appName: a[2].standInName, words: "", outcome: .walkedAway, reason: "", at: ago(52)),
            Ruling(appKey: a[1].key, appName: a[1].standInName, words: "", outcome: .walkedAway, reason: "", at: ago(47)),
            Ruling(appKey: a[1].key, appName: a[1].standInName, words: "just checking", outcome: .denied,
                   reason: "Checking isn\u{2019}t a reason. Nothing here says what you need.", at: ago(41)),
            Ruling(appKey: a[3].key, appName: a[3].standInName, words: "", outcome: .walkedAway, reason: "", at: ago(35)),
            Ruling(appKey: a[2].key, appName: a[2].standInName,
                   words: "check the train strike news before I leave for the station", outcome: .granted,
                   reason: "A strike affects your trip today. Worth a look.", minutes: 15, at: ago(28)),
            Ruling(appKey: a[1].key, appName: a[1].standInName, words: "I\u{2019}m bored", outcome: .denied,
                   reason: "Boredom isn\u{2019}t a reason to open it.", at: ago(17)),
            Ruling(appKey: a[0].key, appName: a[0].standInName,
                   words: "post the photos from Maya\u{2019}s birthday, she asked me to", outcome: .granted,
                   reason: "Maya asked for the photos. A real errand.", minutes: 15, at: ago(6)),
        ]
        var entries: [String: BlockedTime.Entry] = [:]
        for (app, hours) in zip(a, [52.4, 131.9, 18.25, 76.6]) {
            entries[app.key] = BlockedTime.Entry(total: hours * 3600, since: nil)
        }
        BlockedTime.entries = entries
        SharedState.blockReasons = [
            a[0].key: "I scroll it in bed and lose an hour of sleep.",
            a[1].key: "It eats my evenings. I want them back for reading.",
        ]
        #endif
    }

    /// After the model loads: stand-in apps and, for plead scenes, the open sheet.
    @MainActor static func apply(to model: AppModel) {
        #if DEBUG
        guard let scene else { return }
        model.standIns = apps
        let maya = "reply to Maya about Saturday, she needs to know if I\u{2019}m bringing the cake"
        switch scene {
        case "listening":
            model.standInPlea = .init(app: apps[0], transcript: maya, phase: .listening)
        case "granted":
            model.standInPlea = .init(app: apps[0], transcript: maya, phase: .ruled(.granted(
                minutes: 15, reason: "Maya is waiting on an answer about Saturday. Fifteen minutes to reply.")))
        case "denied":
            model.standInPlea = .init(app: apps[1], transcript: "just checking", phase: .ruled(.denied(
                reason: "Checking what, exactly? You blocked this to stop the idle scroll, and that\u{2019}s all I hear. Nothing here needs it now.",
                coaching: "Something real, and why it can\u{2019}t wait.", cooldownUntil: nil)))
        default:
            break
        }
        #endif
    }
}
