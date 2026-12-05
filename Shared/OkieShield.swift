import Foundation
import ManagedSettings
import ManagedSettingsUI
import UIKit

/// What the shield over a held app or site says, and what its two buttons do.
/// iOS draws the shield itself from a ShieldConfiguration (background, icon, title,
/// subtitle, two buttons), so the boards Shield-* and Dark-Shield are exactly those fields.
/// ShieldConfig draws a face; ShieldAction reads back the face that was drawn.
enum OkieShield {
    enum Face: String, CaseIterable {
        /// Shield-Held: Okie's holding the app.
        case held
        /// Shield-Said-No: one no, one more ask left.
        case saidNo
        /// Shield-Napping: two noes, Okie naps until the cooldown ends.
        case napping
        /// Napping with no free passes left: only the time to come back.
        case nappingNoPass
        /// Shield-Times-Up: a yes just ran out.
        case timesUp
        /// Shield-Website: a held website.
        case website
    }

    /// What a button does.
    enum Act: String {
        /// Post Okie's "Tell me why you need it" notification; tapping it opens the ask.
        case ask
        /// Close the shield and count it as walking away (the best outcome).
        case walkAway
        /// Post the free pass notification; tapping it opens the app to use one.
        case freePass
        /// Just close the shield.
        case close
    }

    struct Button: Equatable {
        var label: String
        var act: Act
    }

    struct Content: Equatable {
        var face: Face
        var mood: OkieStillArt.Mood
        var title: String
        var subtitle: String
        var primary: Button
        var secondary: Button?
    }

    // MARK: Which face

    /// The face for an app, from the same rules the app uses.
    static func face(key: String?, rulings: [Ruling], expiredAt: Date?, passesLeft: Int,
                     now: Date = .now) -> (Face, until: Date?) {
        guard let key else { return (.held, nil) }
        if let until = Rules.cooldownEnds(for: key, rulings: rulings, now: now) {
            return (passesLeft > 0 ? .napping : .nappingNoPass, until)
        }
        if Rules.appealOpenUntil(for: key, rulings: rulings, now: now) != nil { return (.saidNo, nil) }
        if let expiredAt, now.timeIntervalSince(expiredAt) < 600 { return (.timesUp, nil) }
        return (.held, nil)
    }

    // MARK: What it says

    /// `name` is the app's name or the site's domain; `until` is when a nap ends.
    static func content(_ face: Face, name: String?, until: Date? = nil) -> Content {
        let name = name ?? "this app"
        let back = until?.okieClock ?? ""
        switch face {
        case .held:
            return Content(face: face, mood: .hello, title: "Okie's holding \(name)",
                           subtitle: "Tell it why. It'll probably say yes.",
                           primary: Button(label: "Ask Okie", act: .ask),
                           secondary: Button(label: "Never mind", act: .walkAway))
        case .saidNo:
            return Content(face: face, mood: .hmm, title: "Okie said not now",
                           subtitle: "You can ask once more.",
                           primary: Button(label: "Okay, fine", act: .walkAway),
                           secondary: Button(label: "Ask once more", act: .ask))
        case .napping:
            return Content(face: face, mood: .napping, title: "Okie's napping",
                           subtitle: "Ask again at \(back), or use a free pass.",
                           primary: Button(label: "Use a free pass", act: .freePass),
                           secondary: Button(label: "Close", act: .close))
        case .nappingNoPass:
            return Content(face: face, mood: .napping, title: "Okie's napping",
                           subtitle: "Ask again at \(back).",
                           primary: Button(label: "Close", act: .close), secondary: nil)
        case .timesUp:
            return Content(face: face, mood: .listening, title: "Time's up on \(name)",
                           subtitle: "Need more? Ask Okie again.",
                           primary: Button(label: "Ask Okie", act: .ask),
                           secondary: Button(label: "Close", act: .close))
        case .website:
            return Content(face: face, mood: .hello, title: "Okie's holding \(name)",
                           subtitle: "Tell it why. It'll probably say yes.",
                           primary: Button(label: "Ask Okie", act: .ask),
                           secondary: Button(label: "Never mind", act: .close))
        }
    }

    /// The button that was pressed on a face.
    static func act(_ face: Face, _ action: ShieldAction) -> Act {
        let c = content(face, name: nil)
        switch action {
        case .primaryButtonPressed: return c.primary.act
        case .secondaryButtonPressed: return c.secondary?.act ?? .close
        @unknown default: return .close
        }
    }

    // MARK: How it looks

    /// The board colours, resolved for one appearance. The shield is drawn by iOS from
    /// encoded values, so nothing here is left dynamic.
    struct Colors {
        var background, title, subtitle, primaryFill, primaryLabel, secondaryLabel: UIColor

        init(dark: Bool) {
            let t = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
            background = Palette.paper.resolvedColor(with: t)        // #FFF8EC / #161C2B
            title = Palette.ink.resolvedColor(with: t)               // #1F2A44 / #F5EFE2
            subtitle = Palette.inkSoft.resolvedColor(with: t)        // #55607A / #B9C1D4
            primaryFill = Palette.crayonBlue.resolvedColor(with: t)  // #1F4E99 / #9DBBF0
            primaryLabel = Palette.onCrayonBlue.resolvedColor(with: t) // #FFFFFF / #10203F
            secondaryLabel = primaryFill
        }
    }

    /// The boards draw Okie 120pt wide above the title.
    static let iconWidth: CGFloat = 120

    static func configuration(_ c: Content, dark: Bool) -> ShieldConfiguration {
        let colors = Colors(dark: dark)
        return ShieldConfiguration(
            backgroundBlurStyle: nil,
            backgroundColor: colors.background,
            icon: OkieStillArt.image(c.mood, width: iconWidth, dark: dark),
            title: .init(text: c.title, color: colors.title),
            subtitle: .init(text: c.subtitle, color: colors.subtitle),
            primaryButtonLabel: .init(text: c.primary.label, color: colors.primaryLabel),
            primaryButtonBackgroundColor: colors.primaryFill,
            secondaryButtonLabel: c.secondary.map { .init(text: $0.label, color: colors.secondaryLabel) }
        )
    }

    /// A site's key for its notifications.
    static func siteKey(_ domain: String) -> String { "site.\(domain)" }
    /// Where ShieldConfig leaves the domain of the last site shield it drew, for
    /// ShieldAction, which only gets the site's token.
    static let lastSiteKey = "site.last"
}

extension Date {
    /// "7:15", as the boards write times: hour and minute, no AM/PM (24-hour where the
    /// phone uses it).
    var okieClock: String {
        let twelveHour = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") ?? true
        let f = DateFormatter()
        f.locale = .current
        f.dateFormat = twelveHour ? "h:mm" : "H:mm"
        return f.string(from: self)
    }
}
