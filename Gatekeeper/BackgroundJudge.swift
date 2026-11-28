import Foundation
import ManagedSettings
import UIKit

/// Hears a case sent from the banner while Gatekeeper stays in the background, then
/// answers with the next beat of the banner. If the model can't run in the background,
/// the words are saved and a banner offers to finish in the app.
@MainActor
enum BackgroundJudge {
    static func handle(reply: String, userInfo: [AnyHashable: Any]) async {
        let practice = userInfo[PleadNotifications.practiceKey] as? Bool ?? false
        let token = (userInfo[PleadNotifications.tokenKey] as? String).flatMap(SharedState.token(from:))
            ?? (practice ? nil : SharedState.pendingRequest?.token)
        let key = practice ? PleadNotifications.practiceKey
            : (userInfo[PleadNotifications.appKey] as? String) ?? token.flatMap(SharedState.key(for:))
        guard let key else {
            PleadNotifications.postFinishInApp(key: "lost", title: "Gatekeeper lost track of the app",
                                               body: "Open the blocked app again to get a new banner.")
            return
        }
        let name = practice ? "Practice" : (token.flatMap(SharedState.appName(for:)) ?? userInfo["name"] as? String)
        let words = reply.trimmingCharacters(in: .whitespacesAndNewlines)

        PleadNotifications.postWeighing(key: key, words: words)
        let task = UIApplication.shared.beginBackgroundTask(withName: "gatekeeper.judge")
        defer { UIApplication.shared.endBackgroundTask(task) }

        do {
            let outcome = try await Court.hear(.init(words: words, token: token, key: key, appName: name))
            announce(outcome, token: token, key: key, appName: name)
            if !practice { AppModel.shared.finishPleading() }
            AppModel.shared.refresh()
        } catch {
            if let token { SharedState.pendingRequest = AccessRequest(token: token, createdAt: .now, transcript: words) }
            PleadNotifications.postFinishInApp(key: key, title: "Tap to finish in Gatekeeper",
                                               body: "I couldn\u{2019}t rule from the banner this time. Your words are saved.")
        }
    }

    static func announce(_ outcome: Court.Outcome, token: ApplicationToken?, key: String, appName: String?) {
        switch outcome {
        case .granted(let minutes, let reason):
            PleadNotifications.postGranted(key: key, appName: appName, minutes: minutes, reason: reason)
        case .denied(let reason, let coaching, let until):
            if let until {
                PleadNotifications.postCooldown(key: key, appName: appName, until: until)
            } else {
                PleadNotifications.postDenied(token: token, key: key, appName: appName, reason: "\(reason) \(coaching)")
            }
            ShieldManager.apply() // nudge the shield to redraw with the denial
        case .cooldown(let until):
            PleadNotifications.postCooldown(key: key, appName: appName, until: until)
        }
    }
}
