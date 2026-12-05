import SwiftUI

#if DEBUG
extension OkieScenes {
    static var firstRun: [String: () -> AnyView] {
        func setup(_ step: OnboardingView.Step, brain: OnboardingView.Brain = .ready,
                   items: [PickedItem]? = nil, why: String = "") -> () -> AnyView {
            { AnyView(OnboardingView(scene: step, brain: brain, items: items, why: why).withSceneModel()) }
        }
        let picked: [PickedItem] = [
            .standIn(name: "Instagram", color: 0xC2417A, kind: "App"),
            .standIn(name: "TikTok", color: 0x1F2A44, kind: "App"),
            .standIn(name: "YouTube", color: 0xC62828, kind: "App"),
            .standIn(name: "reddit.com", color: 0xD4561E, kind: "Website"),
        ]
        return [
            "Run-Welcome": { AnyView(OkieIntro(step: .welcome) {}.withSceneModel()) },
            "Run-Story": { AnyView(OkieIntro(step: .story) {}.withSceneModel()) },
            "Run-How-It-Goes": { AnyView(OkieIntro(step: .howItGoes) {}.withSceneModel()) },
            "Run-Paywall": {
                AnyView(PaywallView(scenePrices: [Store.yearly: "$9.99", Store.monthly: "$0.99"]).withSceneModel())
            },
            "Run-AI-Ready": setup(.intelligence),
            "Run-AI-Missing": setup(.intelligence, brain: .turnedOff),
            "Run-Screen-Time": setup(.screenTime),
            "Run-Screen-Time-Off": setup(.screenTimeOff),
            "Run-Notifications": setup(.notifications),
            "Run-Notifications-Off": setup(.notificationsOff),
            "Run-Pick-Apps": setup(.apps, items: picked),
            "Check-Pick-Apps-Empty": setup(.apps, items: []),
            "Run-Picker-Sheet": { AnyView(PickerSheetMock()) },
            "Run-Why": setup(.why, items: picked, why: "I lose an hour scrolling before bed and I want it back."),
        ]
    }
}

/// The board's drawing of Apple's activity picker. The real app shows Apple's own sheet
/// (`familyActivityPicker`); this exists only so the board can be compared.
private struct PickerSheetMock: View {
    private let apps: [(String, String, UInt32, Bool)] = [
        ("Instagram", "I", 0xC2417A, true), ("TikTok", "T", 0x1F2A44, true), ("YouTube", "Y", 0xC62828, true),
        ("Snapchat", "S", 0xE8C400, false), ("Threads", "@", 0x333333, false), ("X", "X", 0x111111, false),
    ]

    var body: some View {
        // Board padding exactly (the mock may sit under the status bar, as drawn).
        VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Cancel").foregroundStyle(Color.okBlue)
                    Spacer()
                    Text("Choose Activities")
                    Spacer()
                    Text("Done").foregroundStyle(Color.okBlue)
                }
                .sans(17, .heavy)
                ForEach(apps, id: \.0) { name, letter, color, on in
                    HStack(spacing: 12) {
                        CheckCircle(on: on)
                        Text(letter).sans(14, .heavy).foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Color(hex: color), in: RoundedRectangle(cornerRadius: 9))
                        Text(name).sans(17)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.okCard, in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.okLine, lineWidth: 2).padding(-1))
            OkieText(text: "This sheet is Apple's, so it keeps iOS styling. Okie's screens sit around it.",
                     size: 16, lineHeight: 1.4, color: Palette.inkSoft, alignment: .center)
        }
        .padding(EdgeInsets(top: 40, leading: 20, bottom: 30, trailing: 20))
        .foregroundStyle(Color.okInk)
        .background(Color.okPaper)
        .ignoresSafeArea()
    }
}
#endif
