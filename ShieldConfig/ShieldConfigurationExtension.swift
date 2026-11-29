import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Draws the shield over a blocked app. iOS allows an icon, a title, a subtitle and two
/// buttons, so each state is a different stamp and title, and the subtitle always points
/// up at the banner. Drawing the shield also posts the "Why do you need it?" banner.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        make(for: application)
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        make(for: application)
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        shield(.gated, title: "This site is behind the gate",
               subtitle: "Websites can't be argued open yet.", primary: nil)
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        configuration(shielding: webDomain)
    }

    private func make(for application: Application) -> ShieldConfiguration {
        let display = application.localizedDisplayName
        let name = display ?? "This app"
        guard let token = application.token, let key = SharedState.key(for: token) else {
            return shield(.gated, title: "\(name) is behind the gate",
                          subtitle: "Open Gatekeeper to ask for it.", primary: nil)
        }
        if let display { SharedState.setAppName(display, for: token) }

        let now = Date.now
        if let until = Rules.cooldownEnds(for: key, rulings: SharedState.rulings, now: now) {
            return shield(.wait, title: "Take 15",
                          subtitle: "You can ask again at \(until.clockTime).", primary: nil)
        }
        if let until = Rules.appealOpenUntil(for: key, rulings: SharedState.rulings, now: now) {
            return shield(.denied, title: "Denied",
                          subtitle: "You get one appeal, until \(until.clockTime).", primary: "Appeal")
        }
        if let expired = SharedState.expiredAt(key), now.timeIntervalSince(expired) < 600 {
            return shield(.timesUp, title: "Time\u{2019}s up",
                          subtitle: "Your time on \(name) ended. Need more? Ask again.",
                          primary: "Ask to open")
        }
        return shield(.gated, title: "\(name) is behind the gate",
                      subtitle: "Tell the Gatekeeper why you need it. If it agrees, you can cross.",
                      primary: "Ask to open")
    }

    /// The shield draws outside the app, where dynamic colours don't always resolve to
    /// the system appearance, so it uses the night palette in both appearances.
    private enum Night {
        static let paper = UIColor(hex: 0x10172A)
        static let ink = UIColor(hex: 0xE6EBF0)
        static let inkSoft = UIColor(hex: 0x9AA8BF)
        static let onInk = UIColor(hex: 0x10172A)
    }

    private func shield(_ stamp: Stamp, title: String, subtitle: String, primary: String?) -> ShieldConfiguration {
        ShieldConfiguration(
            backgroundBlurStyle: nil,
            backgroundColor: Night.paper,
            icon: StampArt.image(stamp, width: 180, style: .dark),
            title: .init(text: title, color: Night.ink),
            subtitle: .init(text: subtitle, color: Night.inkSoft),
            primaryButtonLabel: .init(text: primary ?? "Close", color: Night.onInk),
            primaryButtonBackgroundColor: Night.ink,
            secondaryButtonLabel: primary == nil ? nil : .init(text: "Never mind", color: Night.inkSoft)
        )
    }
}
