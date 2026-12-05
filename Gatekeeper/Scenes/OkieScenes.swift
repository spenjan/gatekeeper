import SwiftUI

/// Design-check mode (DEBUG only). Launched with `-OkieScene <Board-Name>`, the app shows
/// that one board from the every-screen design, filled with the board's own text, so it
/// can be screenshotted next to the design. `-OkieFrozen YES` holds Okie still.
/// Each page of the design registers its boards in its own `Scenes+<Page>.swift`.
enum OkieScenes {
    static var current: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "OkieScene")
        #else
        nil
        #endif
    }

    #if DEBUG
    static var all: [String: () -> AnyView] {
        var map: [String: () -> AnyView] = [:]
        for page in [okiePage, firstRun, home, asking, shields, settings, dark] {
            map.merge(page) { a, _ in a }
        }
        return map
    }

    @ViewBuilder static func view(_ name: String) -> some View {
        if let make = all[name] {
            make()
        } else {
            VStack(spacing: 12) {
                Text("No scene called \(name)").sans(18, .heavy)
                Text(all.keys.sorted().joined(separator: ", ")).sans(13)
            }
            .padding(24)
        }
    }
    #endif
}
