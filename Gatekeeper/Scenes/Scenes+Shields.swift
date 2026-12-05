import ManagedSettings
import ManagedSettingsUI
import SwiftUI
import UserNotifications

#if DEBUG
/// The design page "Shields and notes". Shields and notifications are drawn by iOS, which
/// the simulator can't show, so these scenes draw an iOS-shaped mock of each board from
/// the very values the extensions hand to iOS: the ShieldConfiguration from
/// OkieShield.configuration, and the notification content from PleadNotifications.fill.
/// "Check-Shields" checks those values against the boards' words.
extension OkieScenes {
    static var shields: [String: () -> AnyView] {
        func shield(_ face: OkieShield.Face, _ name: String, dark: Bool = false) -> () -> AnyView {
            { AnyView(ShieldMock(config: OkieShield.configuration(
                OkieShield.content(face, name: name, until: sevenFifteen), dark: dark))) }
        }
        let ig = "Instagram"
        let at = { (h: Int, m: Int) in Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: .now) ?? .now }
        typealias Notes = PleadNotifications.Notes
        return [
            "Shield-Held": shield(.held, ig),
            "Shield-Said-No": shield(.saidNo, ig),
            "Shield-Napping": shield(.napping, ig),
            "Shield-Times-Up": shield(.timesUp, ig),
            "Shield-Website": shield(.website, "reddit.com"),
            "Dark-Shield": shield(.held, ig, dark: true),
            "Notes-Asking": { AnyView(NotesMock(title: "While you ask", rows: [
                (Notes.question(ig), "now"),
                (Notes.thinking, "now"),
                (Notes.yes(ig, minutes: 15), "now"),
                (Notes.no("Your ninth quick look today."), "now"),
                (Notes.napping(until: sevenFifteen), "now"),
            ])) },
            "Notes-Timers": { AnyView(NotesMock(title: "While it's open", rows: [
                (Notes.warning(ig, closes: at(15, 29)), "3:27"),
                (Notes.timesUp(ig), "3:29"),
                (Notes.passWarning, "4:10"),
                (Notes.passOver, "4:12"),
            ])) },
            "Check-Shields": { AnyView(ShieldCheckView()) },
            // Posts the real notifications (Notes-Asking, then Notes-Timers) a few seconds
            // apart, under separate keys so they stack, for a look at iOS's own drawing.
            "Post-Notes": { AnyView(Text("Posting notes\u{2026}").task { await postNotes() }) },
        ]
    }
}

@MainActor private func postNotes() async {
    let center = UNUserNotificationCenter.current()
    _ = try? await center.requestAuthorization(options: [.alert, .sound])
    try? await Task.sleep(for: .seconds(4))
    let at = { (h: Int, m: Int) in Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: .now) ?? .now }
    typealias N = PleadNotifications.Notes
    let notes = [N.question("Instagram"), N.thinking, N.yes("Instagram", minutes: 15),
                 N.no("Your ninth quick look today."), N.napping(until: OkieScenes.sevenFifteen),
                 N.warning("Instagram", closes: at(15, 29)), N.timesUp("Instagram"), N.passWarning, N.passOver]
    for (i, note) in notes.enumerated() {
        let content = UNMutableNotificationContent()
        PleadNotifications.fill(content, note)
        try? await center.add(UNNotificationRequest(identifier: "demo.\(i)", content: content, trigger: nil))
        try? await Task.sleep(for: .seconds(1))
    }
}

/// iOS's shield, laid out as the boards draw it: Okie, title and subtitle centred in the
/// space above two full-width buttons.
private struct ShieldMock: View {
    let config: ShieldConfiguration

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 14) {
                if let icon = config.icon {
                    Image(uiImage: icon).resizable().frame(width: icon.size.width, height: icon.size.height)
                }
                if let title = config.title {
                    CSSText(text: title.text, font: .systemFont(ofSize: 24, weight: .bold), lineHeight: 28.8,
                            color: title.color, alignment: .center)
                }
                if let subtitle = config.subtitle {
                    CSSText(text: subtitle.text, font: .systemFont(ofSize: 16), lineHeight: 22.4,
                            color: subtitle.color, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let primary = config.primaryButtonLabel {
                button(primary, fill: config.primaryButtonBackgroundColor ?? .clear)
            }
            if let secondary = config.secondaryButtonLabel {
                button(secondary, fill: .clear)
            }
        }
        .padding(EdgeInsets(top: 64, leading: 32, bottom: 40, trailing: 32))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: config.backgroundColor ?? .systemBackground))
        .ignoresSafeArea()
    }

    private func button(_ label: ShieldConfiguration.Label, fill: UIColor) -> some View {
        Text(label.text)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color(uiColor: label.color))
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color(uiColor: fill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Notifications as the boards list them: Okie's picture in the icon slot, title, time,
/// body. On a phone iOS puts the app icon (Okie) on the left and this picture on the right.
private struct NotesMock: View {
    let title: String
    let rows: [(PleadNotifications.Note, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Not OkieTitle: its CSSText canvas clips the top of Patrick Hand's apostrophe.
            Text(title).hand(36, 1.05).foregroundStyle(Color.okInk)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                NoteCard(content: Self.content(row.0), time: row.1)
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 56, leading: 16, bottom: 26, trailing: 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.okPaper)
        .ignoresSafeArea()
        .environment(\.colorScheme, .light)
    }

    /// The content exactly as it would be posted.
    static func content(_ note: PleadNotifications.Note) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        PleadNotifications.fill(content, note)
        return content
    }
}

private struct NoteCard: View {
    let content: UNNotificationContent
    let time: String

    var body: some View {
        let light = UITraitCollection(userInterfaceStyle: .light)
        HStack(alignment: .top, spacing: 12) {
            picture
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(uiColor: Palette.line.resolvedColor(with: light)), lineWidth: 1))
            // spacing 1 (CSS: 2): CSSText's line box sits ~1pt lower
            // than the browser's for SF.
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .top, spacing: 8) {
                    Text(content.title).font(.system(size: 16, weight: .semibold))
                    Spacer(minLength: 0)
                    Text(time).font(.system(size: 13)).foregroundStyle(Color(uiColor: Palette.inkSoft.resolvedColor(with: light)))
                }
                .frame(height: 19, alignment: .top)
                CSSText(text: content.body, font: .systemFont(ofSize: 15), lineHeight: 20.25,
                        color: Palette.ink.resolvedColor(with: light))
            }
            .foregroundStyle(Color(uiColor: Palette.ink.resolvedColor(with: light)))
        }
        .padding(.top, 12)
        .padding(.bottom, 12)
        .padding(.horizontal, 14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(Color(uiColor: Palette.line.resolvedColor(with: light)), lineWidth: 2))
    }

    /// The attachment the notification carries.
    @ViewBuilder private var picture: some View {
        if let url = content.attachments.first?.url, let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image).resizable()
        } else {
            Color.red
        }
    }
}

/// Checks the values the extensions hand iOS against the boards.
enum ShieldCheck {
    static func run() -> [(String, Bool)] {
        var results: [(String, Bool)] = []
        func expect(_ name: String, _ ok: Bool) { results.append((name, ok)) }
        func hex(_ c: UIColor?) -> UInt32 {
            guard let c else { return 0xDEAD }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            return UInt32((r * 255).rounded()) << 16 | UInt32((g * 255).rounded()) << 8 | UInt32((b * 255).rounded())
        }
        let seven = OkieScenes.sevenFifteen

        // Each board's words, mood and buttons, as configured.
        typealias B = (face: OkieShield.Face, name: String, mood: OkieStillArt.Mood, title: String, sub: String,
                       primary: String, secondary: String?, acts: (OkieShield.Act, OkieShield.Act))
        let boards: [(String, B)] = [
            ("Shield-Held", (.held, "Instagram", .hello, "Okie's holding Instagram",
                             "Tell it why. It'll probably say yes.", "Ask Okie", "Never mind", (.ask, .walkAway))),
            ("Shield-Said-No", (.saidNo, "Instagram", .hmm, "Okie said not now", "You can ask once more.",
                                "Okay, fine", "Ask once more", (.walkAway, .ask))),
            ("Shield-Napping", (.napping, "Instagram", .napping, "Okie's napping",
                                "Ask again at \(seven.okieClock), or use a free pass.", "Use a free pass", "Close",
                                (.freePass, .close))),
            ("Shield-Times-Up", (.timesUp, "Instagram", .listening, "Time's up on Instagram",
                                 "Need more? Ask Okie again.", "Ask Okie", "Close", (.ask, .close))),
            ("Shield-Website", (.website, "reddit.com", .hello, "Okie's holding reddit.com",
                                "Tell it why. It'll probably say yes.", "Ask Okie", "Never mind", (.ask, .close))),
        ]
        for (board, b) in boards {
            let content = OkieShield.content(b.face, name: b.name, until: seven)
            for dark in [false, true] {
                let c = OkieShield.configuration(content, dark: dark)
                let tag = "\(board)\(dark ? " dark" : "")"
                expect("\(tag) title", c.title?.text == b.title)
                expect("\(tag) subtitle", c.subtitle?.text == b.sub)
                expect("\(tag) primary", c.primaryButtonLabel?.text == b.primary)
                expect("\(tag) secondary", c.secondaryButtonLabel?.text == b.secondary)
                expect("\(tag) mood", content.mood == b.mood)
                expect("\(tag) icon 120 wide", c.icon.map { abs($0.size.width - 120) < 0.01 } ?? false)
                let want: [UInt32] = dark ? [0x161C2B, 0xF5EFE2, 0xB9C1D4, 0x9DBBF0, 0x10203F, 0x9DBBF0]
                                          : [0xFFF8EC, 0x1F2A44, 0x55607A, 0x1F4E99, 0xFFFFFF, 0x1F4E99]
                let got = [hex(c.backgroundColor), hex(c.title?.color), hex(c.subtitle?.color),
                           hex(c.primaryButtonBackgroundColor), hex(c.primaryButtonLabel?.color),
                           hex(c.secondaryButtonLabel?.color)]
                expect("\(tag) colours", got == want)
            }
            expect("\(board) primary does", OkieShield.act(b.face, .primaryButtonPressed) == b.acts.0)
            expect("\(board) secondary does", OkieShield.act(b.face, .secondaryButtonPressed) == b.acts.1)
        }
        let noPass = OkieShield.content(.nappingNoPass, name: "Instagram", until: seven)
        expect("Napping, no passes: one Close button",
               noPass.primary == .init(label: "Close", act: .close) && noPass.secondary == nil)

        for mood in OkieStillArt.Mood.allCases {
            expect("still \(mood.rawValue) blue and cream load",
                   OkieStillArt.source(mood, dark: false) != nil && OkieStillArt.source(mood, dark: true) != nil)
        }

        // Which face the rules pick.
        let now = Date.now
        func denied(_ ago: TimeInterval) -> Ruling {
            Ruling(appKey: "k", words: "x", outcome: .denied, reason: "", at: now.addingTimeInterval(-ago))
        }
        func face(_ rulings: [Ruling], expired: Date? = nil, passes: Int = 3) -> OkieShield.Face {
            OkieShield.face(key: "k", rulings: rulings, expiredAt: expired, passesLeft: passes, now: now).0
        }
        expect("No rulings: held", face([]) == .held)
        expect("One no: said no", face([denied(60)]) == .saidNo)
        expect("Two noes: napping", face([denied(120), denied(60)]) == .napping)
        expect("Two noes, no passes: napping, no pass", face([denied(120), denied(60)], passes: 0) == .nappingNoPass)
        expect("Just expired: time's up", face([], expired: now.addingTimeInterval(-60)) == .timesUp)
        expect("Expired long ago: held", face([], expired: now.addingTimeInterval(-3600)) == .held)
        expect("Unknown app: held", OkieShield.face(key: nil, rulings: [], expiredAt: nil, passesLeft: 3).0 == .held)
        expect("Unknown name", OkieShield.content(.held, name: nil).title == "Okie's holding this app")

        // Notifications.
        typealias N = PleadNotifications.Notes
        let three29 = Calendar.current.date(bySettingHour: 15, minute: 29, second: 0, of: now)!
        let notes: [(String, PleadNotifications.Note, String, String, OkieStillArt.Mood)] = [
            ("ask", N.question("Instagram"), "Okie", "Tell me why you need Instagram. Tap to talk.", .hello),
            ("think", N.thinking, "Okie", "Hmm, let me think about that\u{2026}", .thinking),
            ("yes", N.yes("Instagram", minutes: 15), "Okie!", "Instagram's open for 15 minutes. Have fun.", .okay),
            ("no", N.no("Your ninth quick look today."), "Hmm, not this time",
             "Your ninth quick look today. Tap to ask once more.", .hmm),
            ("nap", N.napping(until: seven), "Okie's napping", "Ask again at \(seven.okieClock).", .napping),
            ("2 min", N.warning("Instagram", closes: three29), "2 minutes left",
             "Instagram closes at \(three29.okieClock). Wrap it up.", .listening),
            ("time's up", N.timesUp("Instagram"), "Time's up", "Instagram's back with Okie. Need more? Tap to ask.", .hello),
            ("pass 2 min", N.passWarning, "Free pass ends soon", "2 minutes left on your free pass.", .listening),
            ("pass over", N.passOver, "Free pass is over", "Okie's holding your apps again.", .hello),
        ]
        for (name, note, title, body, mood) in notes {
            let content = UNMutableNotificationContent()
            PleadNotifications.fill(content, note)
            expect("note \(name)", content.title == title && content.body == body && note.mood == mood
                   && content.attachments.count == 1)
        }
        expect("nap is silent", N.napping(until: seven).sound == nil)
        let sounds = SharedState.okieSounds
        SharedState.okieSounds = false
        let quiet = UNMutableNotificationContent()
        PleadNotifications.fill(quiet, N.question("Instagram"))
        SharedState.okieSounds = true
        let loud = UNMutableNotificationContent()
        PleadNotifications.fill(loud, N.question("Instagram"))
        SharedState.okieSounds = sounds
        expect("Okie's sounds off: no sound", quiet.sound == nil && loud.sound != nil)
        expect("Times read like the boards", Calendar.current.date(bySettingHour: 15, minute: 29, second: 0, of: now)!
            .okieClock.hasSuffix("29") && !seven.okieClock.contains("M"))
        return results
    }
}

private struct ShieldCheckView: View {
    let results = ShieldCheck.run()

    var body: some View {
        let failed = results.filter { !$0.1 }
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text(failed.isEmpty ? "ALL \(results.count) PASS" : "\(failed.count) FAIL of \(results.count)")
                    .font(.system(size: 20, weight: .bold))
                ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                    Text("\(r.1 ? "pass" : "FAIL")  \(r.0)").font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(r.1 ? Color.primary : Color.red)
                }
            }
            .padding(.top, 60).padding(.horizontal, 16)
        }
        .onAppear {
            for r in results { print("ShieldCheck \(r.1 ? "pass" : "FAIL") \(r.0)") }
            print("ShieldCheck \(failed.isEmpty ? "ALL PASS" : "\(failed.count) FAILED") (\(results.count))")
        }
    }
}
#endif
