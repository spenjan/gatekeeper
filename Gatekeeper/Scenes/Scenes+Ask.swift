import SwiftUI

#if DEBUG
extension OkieScenes {
    static let instagram = GatedApp(key: "demo.instagram", name: "Instagram", symbol: "", color: 0xC2417A)

    /// 7:15 today, for the nap boards.
    static var sevenFifteen: Date {
        Calendar.current.date(bySettingHour: 19, minute: 15, second: 0, of: .now) ?? .now
    }

    static var asking: [String: () -> AnyView] {
        let app = instagram
        func ask(_ step: AskView.Step, words: String = "", listening: Bool = false, micOff: Bool = false,
                 longer: Int = 30) -> () -> AnyView {
            { AnyView(AskView(scene: app, step: step, words: words, listening: listening, micOff: micOff,
                              longer: longer).withSceneModel()) }
        }
        return [
            "Ask-Empty": ask(.asking),
            "Ask-Typing": ask(.asking, words: "Checking the soccer schedule for Sat"),
            "Ask-Talking": ask(.asking, words: "I need to check the soccer schedule for Saturday and", listening: true),
            "Ask-Mic-Off": ask(.asking, micOff: true),
            "Ask-Thinking": ask(.thinking(words: "Checking the soccer schedule for Saturday.")),
            "Ask-Yes": ask(.yes(minutes: 15, reply: "Soccer schedule? Totally. Is 15 minutes good?")),
            "Ask-Longer": ask(.longer(offered: 15), words: "The game schedule and the team chat"),
            "Ask-Longer-Yes": ask(.longerYes(minutes: 30, reply: "Team chat too? Fine, 30. Go.")),
            "Ask-Longer-No": ask(.longerNo(minutes: 15, reply: "A schedule takes two minutes. 15 is plenty.")),
            "Ask-No": ask(.no(reply: "That's your ninth quick look today. Take a breather.",
                              tip: "Tip: tell Okie what you'll do and when you'll stop.")),
            "Ask-Napping": ask(.napping(until: sevenFifteen.addingTimeInterval(0))),
            "Ask-Free-Pass": ask(.freePass),
            "Ask-Free-Pass-On": ask(.freePassOn(minutes: 15)),
            "Ask-Error": ask(.error),
        ]
    }
}
#endif
