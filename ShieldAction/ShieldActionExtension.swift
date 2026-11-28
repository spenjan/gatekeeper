import Foundation
import ManagedSettings

/// The shield's buttons. iOS doesn't let a shield open another app, so "Make your case"
/// posts one notification that opens Gatekeeper's case screen when tapped, and closes the
/// blocked app. "Never mind" closes it and counts as walking away.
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
                completionHandler(.close)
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
