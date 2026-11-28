import Foundation
import ManagedSettings

/// The shield's buttons. A shield action can't open an app or show UI, so the primary
/// button re-posts the banner and "Never mind" closes the app and counts as walking away.
final class ShieldActionExtension: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        guard let key = SharedState.key(for: application) else { return completionHandler(.close) }
        let name = SharedState.appName(for: application)
        let inCooldown = Rules.cooldownEnds(for: key, rulings: SharedState.rulings) != nil

        switch action {
        case .primaryButtonPressed where !inCooldown:
            SharedState.pendingRequest = AccessRequest(token: application, createdAt: .now)
            PleadNotifications.registerCategories()
            PleadNotifications.postQuestion(token: application, key: key, appName: name) {
                completionHandler(.defer) // keep the shield up and redraw it
            }
        default:
            // "Never mind" (or the only button during a cooldown): the best outcome.
            SharedState.record(Ruling(appKey: key, appName: name, words: "", outcome: .walkedAway, reason: ""))
            completionHandler(.close)
        }
    }

    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }
}
