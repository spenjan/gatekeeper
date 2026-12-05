import SwiftUI

#if DEBUG
extension OkieScenes {
    static var settings: [String: () -> AnyView] {
        let insta = GatedApp(key: "demo.instagram", name: "Instagram", symbol: "", color: 0xC2417A)
        let tiktok = GatedApp(key: "demo.tiktok", name: "TikTok", symbol: "", color: 0x1F2A44)
        let youtube = GatedApp(key: "demo.youtube", name: "YouTube", symbol: "", color: 0xC62828)
        let rules = ["No TikTok before school", "YouTube is fine for homework videos",
                     "Nothing after 10 PM unless it's an emergency"]
        func scene(_ v: some View) -> () -> AnyView { { AnyView(v.withSceneModel()) } }
        let homework = HouseRule(text: rules[1])
        return [
            "Settings": scene(SettingsView(scene: "4 apps, 1 website, 1 category")),
            "Rules-Okie": scene(OkieRulesView()),
            "Rules-Yours": scene(YourRulesView(scene: rules)),
            "Rule-Edit": scene(RuleEditor(target: .existing(homework)) { _ in }),
            "Rule-New": scene(RuleEditor(target: .new, text: rules[2]) { _ in }),
            "Sites": scene(SitePickerSheet(scene: ["reddit.com"],
                                           top: [("reddit.com", "2h 10m"), ("youtube.com", "48m"),
                                                 ("news.ycombinator.com", "31m")],
                                           popular: ["x.com", "instagram.com", "tiktok.com"])),
            "Off-Ask": scene(ReleaseView(scene: AppModel.Release(change: .turnOff, apps: [insta, tiktok, youtube]),
                                         words: "Road trip, I need maps and music all day", offersWait: true)),
            "Off-Remove-Apps": scene(RemoveAppsView(scene: [insta, tiktok, youtube], picked: [tiktok.key])),
            "Change-Why": scene(ReasonsView(scene: insta, old: "I scroll it in bed",
                                            words: "I want my evenings back for reading.")),
            "Change-Countdown": scene(ReasonsView(scene: insta, old: "I scroll it in bed",
                                                  words: "I want my evenings back for reading.", waiting: true)),
        ]
    }
}
#endif
