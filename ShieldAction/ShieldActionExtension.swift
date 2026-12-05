import Foundation
import ManagedSettings

/// The shield's two buttons. Each does what the face ShieldConfig drew says it does
/// (Shared/OkieShield.swift), so on "Okie said not now" the filled button walks away and
/// the plain one asks again.
///
/// iOS doesn't let a shield open an app, so "Ask Okie" and "Use a free pass" post one
/// notification that opens Okie when tapped, and close the shield. Free passes are only
/// spent inside the app, never from here.
final class ShieldActionExtension: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        guard let key = SharedState.key(for: application) else { return completionHandler(.close) }
        let name = SharedState.appName(for: application)
        let state = SharedState.shieldState(for: key)
        let face = SharedState.shieldFace(for: key).flatMap(OkieShield.Face.init(rawValue:))
            ?? OkieShield.face(state: state, expiredAt: SharedState.expiredAt(key),
                               passesLeft: Rules.passesLeft(SharedState.passUses)).0

        switch OkieShield.act(face, action) {
        case .ask:
            // A nap can start between drawing and tapping: never post an ask Okie can't hear.
            if let nap = state.napUntil, nap > .now { return completionHandler(.close) }
            SharedState.pendingRequest = AccessRequest(token: application, createdAt: .now)
            PleadNotifications.postQuestion(token: application, key: key, appName: name) {
                completionHandler(.close)
            }
        case .freePass:
            SharedState.pendingRequest = AccessRequest(token: application, createdAt: .now)
            PleadNotifications.postFreePass(token: application, key: key, appName: name) {
                completionHandler(.close)
            }
        case .walkAway:
            SharedState.recordWalkAway(key: key, appName: name)
            completionHandler(.close)
        case .close:
            completionHandler(.close)
        }
    }

    // Okie holds apps only, so iOS never calls these two. They close the shield if it does.
    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }
}
