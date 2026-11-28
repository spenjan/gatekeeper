import Foundation
import ManagedSettings
import UserNotifications

/// The plead banner, in three beats that replace each other per app:
/// the question, "Weighing your case…", then the ruling.
/// Replying (keyboard mic or typing) wakes Gatekeeper in the background with the text.
enum PleadNotifications {
    static let askCategory = "gatekeeper.ask"
    static let appealCategory = "gatekeeper.appeal"
    static let replyAction = "gatekeeper.reply"
    static let tokenKey = "token"
    static let appKey = "app"
    static let practiceKey = "practice"
    static let placeholder = "I need it to\u{2026}"

    enum Sound: String, CaseIterable {
        case knock, granted, denied
        var file: String { rawValue + ".wav" }
        var notificationSound: UNNotificationSound { UNNotificationSound(named: UNNotificationSoundName(file)) }
    }

    static func registerCategories() {
        let ask = UNTextInputNotificationAction(identifier: replyAction, title: "Make your case", options: [],
                                                textInputButtonTitle: "Send", textInputPlaceholder: placeholder)
        let appeal = UNTextInputNotificationAction(identifier: replyAction, title: "Appeal", options: [],
                                                   textInputButtonTitle: "Send", textInputPlaceholder: placeholder)
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: askCategory, actions: [ask], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: appealCategory, actions: [appeal], intentIdentifiers: [], options: []),
        ])
    }

    static func identifier(for key: String) -> String { "gatekeeper.plead.\(key)" }

    // MARK: Beat 1: the question

    static func postQuestion(token: ApplicationToken?, key: String, appName: String?,
                             completion: (() -> Void)? = nil) {
        let content = base(key: key, token: token, appName: appName)
        content.title = "Why do you need \(appName ?? "this app")?"
        content.body = "Pull down and say it. One sentence is enough."
        content.categoryIdentifier = askCategory
        content.sound = Sound.knock.notificationSound
        attach(.ask, to: content)
        add(content, key: key, completion: completion)
    }

    // MARK: Beat 2: weighing

    static func postWeighing(key: String, words: String) {
        let content = UNMutableNotificationContent()
        content.title = "Weighing your case\u{2026}"
        content.body = "\u{201C}\(words)\u{201D}"
        content.threadIdentifier = key
        content.interruptionLevel = .active
        add(content, key: key)
    }

    // MARK: Beat 3: the ruling

    static func postGranted(key: String, appName: String?, minutes: Int, reason: String) {
        let content = UNMutableNotificationContent()
        content.title = "Granted \u{00B7} \(appName ?? "App"), \(minutes) min"
        content.body = reason
        content.sound = Sound.granted.notificationSound
        attach(.granted, to: content)
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        add(content, key: key)
    }

    static func postDenied(token: ApplicationToken?, key: String, appName: String?, reason: String) {
        let content = base(key: key, token: token, appName: appName)
        content.title = "Denied. Pull down to appeal."
        content.body = reason
        content.categoryIdentifier = appealCategory
        content.sound = Sound.denied.notificationSound
        attach(.denied, to: content)
        add(content, key: key)
    }

    static func postCooldown(key: String, appName: String?, until: Date) {
        let content = UNMutableNotificationContent()
        content.title = "Take 5"
        content.body = "Three denials in a row. You can make your case for \(appName ?? "this app") again at \(until.clockTime)."
        content.sound = Sound.denied.notificationSound
        attach(.wait, to: content)
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        add(content, key: key)
    }

    // MARK: Around a grant

    static func postWarning(key: String, appName: String?) {
        let content = UNMutableNotificationContent()
        content.title = "\(Rules.warningMinutes) minutes left on \(appName ?? "your app")"
        content.body = "Wrap up. The gate closes again after that."
        content.sound = .default
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        add(content, key: key)
    }

    static func postTimesUp(key: String, appName: String?) {
        let content = UNMutableNotificationContent()
        content.title = "Time\u{2019}s up"
        content.body = "\(appName ?? "The app") is back behind the gate. Need more? Make a new case."
        content.sound = Sound.knock.notificationSound
        content.threadIdentifier = key
        attach(.timesUp, to: content)
        add(content, key: key)
    }

    // MARK: Around a free pass for everything

    static let passKey = "everything"

    static func postPassWarning() {
        let content = UNMutableNotificationContent()
        content.title = "\(Rules.warningMinutes) minutes left on your free pass"
        content.body = "Wrap up. Everything goes back behind the gate after that."
        content.sound = .default
        content.threadIdentifier = passKey
        content.interruptionLevel = .timeSensitive
        add(content, key: passKey)
    }

    static func postPassOver() {
        let content = UNMutableNotificationContent()
        content.title = "Time\u{2019}s up"
        content.body = "Your free pass is over. Everything is back behind the gate."
        content.sound = Sound.knock.notificationSound
        content.threadIdentifier = passKey
        attach(.timesUp, to: content)
        add(content, key: passKey)
    }

    /// Something needs the app to finish (the model couldn't run in the background).
    static func postFinishInApp(key: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = key
        content.interruptionLevel = .timeSensitive
        add(content, key: key)
    }

    // MARK: Helpers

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

    private static func attach(_ kind: BannerArt.Kind, to content: UNMutableNotificationContent) {
        if let attachment = BannerArt.attachment(kind) { content.attachments = [attachment] }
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
