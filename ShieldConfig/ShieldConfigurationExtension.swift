import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Draws the shield over a held app: the boards Shield-Held, Shield-Said-No,
/// Shield-Napping, Shield-Times-Up and Dark-Shield. What each face says lives in
/// Shared/OkieShield.swift; the face drawn is saved so ShieldAction's buttons do what
/// their labels said.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        make(for: application)
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        make(for: application)
    }

    private func make(for application: Application) -> ShieldConfiguration {
        let name = application.localizedDisplayName
        guard let token = application.token, let key = SharedState.key(for: token) else {
            return OkieShield.configuration(OkieShield.content(.held, name: name), dark: dark)
        }
        if let name { SharedState.setAppName(name, for: token) }
        let (face, until) = OkieShield.face(state: SharedState.shieldState(for: key),
                                            expiredAt: SharedState.expiredAt(key),
                                            passesLeft: Rules.passesLeft(SharedState.passUses))
        SharedState.setShieldFace(face.rawValue, for: key)
        return OkieShield.configuration(
            OkieShield.content(face, name: name ?? SharedState.appName(for: token), until: until), dark: dark)
    }

    /// The shield is encoded and drawn by iOS, so colours and Okie are picked for the
    /// appearance the extension sees now rather than left dynamic.
    private var dark: Bool { UITraitCollection.current.userInterfaceStyle == .dark }
}
