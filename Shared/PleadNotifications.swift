import Foundation
import ManagedSettings
import UIKit
import UserNotifications

/// Okie's notifications. While you ask, three beats replace each other per app: the
/// question, "let me think", then the answer. While an app is open: two minutes left,
/// then time's up. Words are the boards' Notes-Asking and Notes-Timers.
enum PleadNotifications {
    static let askCategory = "gatekeeper.ask"
    static let appealCategory = "gatekeeper.appeal"
    static let replyAction = "gatekeeper.reply"
    static let tokenKey = "token"
    static let appKey = "app"
    static let practiceKey = "practice"
    /// Set on the free pass notification: the app should offer the free pass.
    static let freePassKey = "freePass"
    static let placeholder = "I need it to\u{2026}"

    /// The board Okie-Sounds' moments: pops up (hello), yes (granted), no (denied),
    /// two minutes left (ticks), time's up (knock). Deciding and napping are silent here.
    enum Sound: String, CaseIterable {
        case hello, knock, granted, denied, ticks
        var file: String { rawValue + ".wav" }
        var notificationSound: UNNotificationSound { UNNotificationSound(named: UNNotificationSoundName(file)) }
    }

    /// Every case is made in Okie itself, so the notifications carry no buttons or reply
    /// field: tapping one that carries an app opens the ask for that app.
    static func registerCategories() {
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: askCategory, actions: [], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: appealCategory, actions: [], intentIdentifiers: [], options: []),
        ])
    }

    static func identifier(for key: String) -> String { "gatekeeper.plead.\(key)" }

    // MARK: What each notification says (boards Notes-Asking and Notes-Timers)

    /// One notification: its words, the still Okie shown as its picture, and its sound.
    struct Note: Equatable {
        var title: String
        var body: String
        var mood: OkieStillArt.Mood
        var sound: Sound?
    }

    enum Notes {
        static func question(_ name: String?) -> Note {
            Note(title: "Okie", body: "Tell me why you need \(name ?? "this app"). Tap to talk.", mood: .hello, sound: .hello)
        }
        static let thinking = Note(title: "Okie", body: "Hmm, let me think about that\u{2026}", mood: .thinking, sound: nil)
        static func yes(_ name: String?, minutes: Int) -> Note {
            Note(title: "Okie!", body: "\(name ?? "The app")'s open for \(minutes) minutes. Have fun.", mood: .okay, sound: .granted)
        }
        static func no(_ reason: String) -> Note {
            let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            return Note(title: "Hmm, not this time", body: (reason.isEmpty ? "" : reason + " ") + "Tap to ask once more.",
                        mood: .hmm, sound: .denied)
        }
        /// Napping is silent.
        static func napping(until: Date) -> Note {
            Note(title: "Okie's napping", body: "Ask again at \(until.okieClock).", mood: .napping, sound: nil)
        }
        static func warning(_ name: String?, closes: Date) -> Note {
            Note(title: "\(Rules.warningMinutes) minutes left",
                 body: "\(name ?? "The app") closes at \(closes.okieClock). Wrap it up.", mood: .listening, sound: .ticks)
        }
        static func timesUp(_ name: String?) -> Note {
            Note(title: "Time's up", body: "\(name ?? "The app")'s back with Okie. Need more? Tap to ask.",
                 mood: .hello, sound: .knock)
        }
        static let passWarning = Note(title: "Free pass ends soon",
                                      body: "\(Rules.warningMinutes) minutes left on your free pass.",
                                      mood: .listening, sound: .ticks)
        static let passOver = Note(title: "Free pass is over", body: "Okie's holding your apps again.",
                                   mood: .hello, sound: .knock)
        /// From the napping shield's "Use a free pass" (words from the board Ask-Free-Pass).
        static let freePass = Note(title: "Use a free pass?",
                                   body: "Everything opens for \(Rules.passMinutes) minutes, no questions asked.",
                                   mood: .hello, sound: .hello)
    }

    // MARK: While you ask

    static func postQuestion(token: ApplicationToken?, key: String, appName: String?,
                             completion: (() -> Void)? = nil) {
        let content = base(key: key, token: token, appName: appName)
        fill(content, Notes.question(appName))
        content.categoryIdentifier = Rules.appealOpenUntil(for: key, rulings: SharedState.rulings) != nil
            ? appealCategory : askCategory
        add(content, key: key, completion: completion)
    }

    /// The napping shield's "Use a free pass": tapping opens the ask for that app,
    /// where the free pass is offered.
    static func postFreePass(token: ApplicationToken?, key: String, appName: String?,
                             completion: (() -> Void)? = nil) {
        let content = base(key: key, token: token, appName: appName)
        content.userInfo[freePassKey] = true
        fill(content, Notes.freePass)
        content.categoryIdentifier = askCategory
        add(content, key: key, completion: completion)
    }

    static func postWeighing(key: String, words: String) {
        let content = UNMutableNotificationContent()
        fill(content, Notes.thinking)
        content.threadIdentifier = key
        content.interruptionLevel = .active
        add(content, key: key)
    }

    static func postGranted(key: String, appName: String?, minutes: Int, reason: String) {
        let content = UNMutableNotificationContent()
        fill(content, Notes.yes(appName, minutes: minutes))
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        add(content, key: key)
    }

    static func postDenied(token: ApplicationToken?, key: String, appName: String?, reason: String) {
        let content = base(key: key, token: token, appName: appName)
        fill(content, Notes.no(reason))
        content.categoryIdentifier = appealCategory
        add(content, key: key)
    }

    static func postCooldown(key: String, appName: String?, until: Date) {
        let content = UNMutableNotificationContent()
        fill(content, Notes.napping(until: until))
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        add(content, key: key)
    }

    // MARK: While it's open

    static func postWarning(key: String, appName: String?, closes: Date) {
        let content = UNMutableNotificationContent()
        fill(content, Notes.warning(appName, closes: closes))
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        add(content, key: key)
    }

    /// Tapping opens the ask for the app again.
    static func postTimesUp(token: ApplicationToken?, key: String, appName: String?) {
        let content = base(key: key, token: token, appName: appName)
        fill(content, Notes.timesUp(appName))
        content.categoryIdentifier = askCategory
        content.interruptionLevel = .active
        add(content, key: key)
    }

    // MARK: Around a free pass for everything

    static let passKey = "everything"

    static func postPassWarning() {
        let content = UNMutableNotificationContent()
        fill(content, Notes.passWarning)
        content.threadIdentifier = passKey
        content.interruptionLevel = .timeSensitive
        add(content, key: passKey)
    }

    static func postPassOver() {
        let content = UNMutableNotificationContent()
        fill(content, Notes.passOver)
        content.threadIdentifier = passKey
        add(content, key: passKey)
    }

    /// Something needs the app to finish (the model couldn't run in the background).
    static func postFinishInApp(key: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        fill(content, Note(title: title, body: body, mood: .hmm, sound: .hello))
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        add(content, key: key)
    }

    // MARK: Helpers

    /// Words, picture and sound. Sounds stay off when Okie's sounds are off in Settings.
    static func fill(_ content: UNMutableNotificationContent, _ note: Note) {
        content.title = note.title
        content.body = note.body
        content.sound = SharedState.okieSounds ? note.sound?.notificationSound : nil
        if let attachment = attachment(note.mood) { content.attachments = [attachment] }
    }

    /// The notification's picture: still Okie on a paper tile, as the boards draw it.
    /// iOS always shows the app icon on the left; this shows on the right. (Putting Okie
    /// where the icon goes would take the communication-notifications entitlement.)
    static func picture(_ mood: OkieStillArt.Mood) -> UIImage {
        OkieStillArt.tile(mood, background: Palette.paper.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))
    }

    private static func attachment(_ mood: OkieStillArt.Mood) -> UNNotificationAttachment? {
        guard let data = picture(mood).pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("okie-\(mood.rawValue)-\(UUID().uuidString).png")
        do {
            try data.write(to: url)
            return try UNNotificationAttachment(identifier: mood.rawValue, url: url, options: nil)
        } catch {
            return nil
        }
    }

    private static func base(key: String, token: ApplicationToken?, appName: String?) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        var info: [String: Any] = [appKey: key]
        if let token, let string = SharedState.tokenString(token) { info[tokenKey] = string }
        if key == practiceKey { info[practiceKey] = true }
        if let appName { info["name"] = appName }
        content.userInfo = info
        return content
    }

    private static func add(_ content: UNMutableNotificationContent, key: String, completion: (() -> Void)? = nil) {
        let request = UNNotificationRequest(identifier: identifier(for: key), content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in completion?() }
    }

    /// Notification sounds are looked up in the App Group's Library/Sounds too, which
    /// lets the extensions play them. The app copies its bundled sounds there on launch.
    static func installSounds(from bundle: Bundle = .main) {
        guard let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Gate.appGroup) else { return }
        let dir = group.appendingPathComponent("Library/Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for sound in Sound.allCases {
            guard let src = bundle.url(forResource: sound.rawValue, withExtension: "wav") else { continue }
            let dst = dir.appendingPathComponent(sound.file)
            try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.copyItem(at: src, to: dst)
        }
    }
}
