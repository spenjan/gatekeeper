import SwiftUI

#if DEBUG
extension OkieScenes {
    /// Dark boards reuse the light ones; shoot them with the simulator in dark mode.
    static var dark: [String: () -> AnyView] {
        var map: [String: () -> AnyView] = [:]
        let pairs = ["Dark-Ask": "Ask-Typing", "Dark-No": "Ask-No", "Dark-Yes": "Ask-Yes",
                     "Dark-Home": "Home-On", "Dark-Shield": "Shield-Held"]
        for (dark, light) in pairs {
            map[dark] = {
                let pages = [okiePage, firstRun, home, asking, shields, settings]
                let make = pages.lazy.compactMap { $0[light] }.first
                return AnyView((make?() ?? AnyView(Text("No \(light)"))).preferredColorScheme(.dark))
            }
        }
        return map
    }
}
#endif
