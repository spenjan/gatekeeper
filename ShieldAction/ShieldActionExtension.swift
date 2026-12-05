import Foundation
import ManagedSettings

/// The shield's two buttons. Each does what the face ShieldConfig drew says it does
/// (Shared/OkieShield.swift), so on "Okie said not now" the filled button walks away and
/// the plain one asks again.
///
/// iOS doesn't let a shield open an app, so "Ask Okie" and "Use a free pass" post one
/// notification that opens Okie when tapped, and close the shield. Free passes are only
/// spent inside the app (Court), never from here.
final class ShieldActionExtension: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        guard let key = SharedState.key(for: application) else { return completionHandler(.close) }
        let name = SharedState.appName(for: application)
        let face = SharedState.shieldFace(for: key).flatMap(OkieShield.Face.init(rawValue:))
            ?? OkieShield.face(key: key, rulings: SharedState.rulings, expiredAt: SharedState.expiredAt(key),
                               passesLeft: Rules.passesLeft(SharedState.passUses)).0

        switch OkieShield.act(face, action) {
        case .ask:
            // A nap can start between drawing and tapping: never post an ask Okie can't hear.
            guard Rules.cooldownEnds(for: key, rulings: SharedState.rulings) == nil else {
                return completionHandler(.close)
            }
            SharedState.pendingRequest = AccessRequest(token: application, createdAt: .now)
            PleadNotifications.registerCategories()
            PleadNotifications.postQuestion(token: application, key: key, appName: name) {
                completionHandler(.close)
            }
        case .freePass:
            SharedState.pendingRequest = AccessRequest(token: application, createdAt: .now)
            PleadNotifications.registerCategories()
            PleadNotifications.postFreePass(token: application, key: key, appName: name) {
                completionHandler(.close)
            }
        case .walkAway:
            SharedState.record(Ruling(appKey: key, appName: name, words: "", outcome: .walkedAway, reason: ""))
            completionHandler(.close)
        case .close:
            completionHandler(.close)
        }
    }

    /// The action only gets a token, so the domain comes from the last site shield drawn.
    /// Okie can't open a single website yet (only apps, and the free pass opens
    /// everything), so the ask opens Okie when tapped and goes no further.
    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        guard OkieShield.act(.website, action) == .ask else { return completionHandler(.close) }
        let domain = SharedState.shieldFace(for: OkieShield.lastSiteKey)
        PleadNotifications.registerCategories()
        PleadNotifications.postQuestion(token: nil, key: OkieShield.siteKey(domain ?? "site"),
                                        appName: domain ?? "this site") {
            completionHandler(.close)
        }
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(.close)
    }
}
