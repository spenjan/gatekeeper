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
        func ask(_ step: AskView.Step, words: String = "", listening: Bool = false,
                 micOff: Bool = false) -> () -> AnyView {
            { AnyView(AskView(scene: app, step: step, words: words, listening: listening,
                              micOff: micOff).withSceneModel()) }
        }
        return [
            "Ask-Empty": ask(.asking),
            "Ask-Typing": ask(.asking, words: "Checking the soccer schedule for Sat"),
            "Ask-Talking": ask(.asking, words: "I need to check the soccer schedule for Saturday and", listening: true),
            "Ask-Mic-Off": ask(.asking, micOff: true),
            "Ask-Thinking": ask(.thinking(words: "Checking the soccer schedule for Saturday.")),
            "Ask-Yes": ask(.yes(minutes: 15, reply: "Soccer schedule? Totally. Is 15 minutes good?")),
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
