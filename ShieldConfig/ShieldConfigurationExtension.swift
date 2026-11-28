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
                          subtitle: "Open Gatekeeper to make your case.", primary: nil)
        }
        if let display { SharedState.setAppName(display, for: token) }

        let now = Date.now
        let rulings = SharedState.rulings

        if let until = Rules.cooldownEnds(for: key, rulings: rulings, now: now) {
            return shield(.wait, title: "Take 5",
                          subtitle: "You can make your case again at \(until.clockTime).", primary: nil)
        }

        // Ask right away, no button tap needed. Debounced per app.
        if SharedState.isEnabled, SharedState.shouldPrompt(for: key, now: now) {
            SharedState.pendingRequest = AccessRequest(token: token, createdAt: now)
            PleadNotifications.registerCategories()
            PleadNotifications.postQuestion(token: token, key: key, appName: display)
        }

        if let last = SharedState.lastRuling(for: key), last.outcome == .denied,
           now.timeIntervalSince(last.at) < 600 {
            return shield(.denied, title: "Denied",
                          subtitle: last.reason + "\nPull down the banner to appeal.", primary: "Appeal")
        }
        if let expired = SharedState.expiredAt(key), now.timeIntervalSince(expired) < 600 {
            return shield(.timesUp, title: "Time\u{2019}s up",
                          subtitle: "Your time on \(name) ended. Need more? Pull down the banner and make a new case.",
                          primary: "Show the banner again")
        }
        return shield(.gated, title: "\(name) is behind the gate",
                      subtitle: "Pull down the banner and make your case.", primary: "Show the banner again")
    }

    private func shield(_ stamp: Stamp, title: String, subtitle: String, primary: String?) -> ShieldConfiguration {
        ShieldConfiguration(
            backgroundBlurStyle: nil,
            backgroundColor: Palette.paper,
            icon: StampArt.image(stamp, width: 180),
            title: .init(text: title, color: Palette.ink),
            subtitle: .init(text: subtitle, color: Palette.inkSoft),
            primaryButtonLabel: .init(text: primary ?? "Never mind", color: Palette.onInk),
            primaryButtonBackgroundColor: Palette.ink,
            secondaryButtonLabel: primary == nil ? nil : .init(text: "Never mind", color: Palette.inkSoft)
        )
    }
}
