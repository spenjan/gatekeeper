import FamilyControls
import ManagedSettings
import SwiftUI

/// One app behind the gate. Normally a Screen Time token, whose icon and name only
/// Apple can draw. Screenshot mode uses stand-in apps with a symbol and a color.
struct GatedApp: Identifiable, Hashable {
    var key: String
    var token: ApplicationToken?
    var standInName: String?
    var standInSymbol: String?
    var standInColor: UInt32 = 0x1B2A44

    var id: String { key }

    init(token: ApplicationToken) {
        self.token = token
        self.key = SharedState.key(for: token) ?? ""
    }

    init(key: String, name: String, symbol: String, color: UInt32) {
        self.key = key
        self.standInName = name
        self.standInSymbol = symbol
        self.standInColor = color
    }

    /// The name Gatekeeper has seen for this app, for copy like "Why do you need X?".
    var knownName: String? {
        if let token { return SharedState.appName(for: token) }
        return standInName
    }
}

struct AppIcon: View {
    let app: GatedApp
    var side: CGFloat = 36

    var body: some View {
        if let token = app.token {
            Label(token).labelStyle(.iconOnly).scaleEffect(side / 28).frame(width: side, height: side)
        } else {
            RoundedRectangle(cornerRadius: side * 0.23, style: .continuous)
                .fill(Color(uiColor: UIColor(hex: app.standInColor)))
                .overlay {
                    Image(systemName: app.standInSymbol ?? "app.fill")
                        .font(.system(size: side * 0.46, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: side, height: side)
        }
    }
}

struct AppName: View {
    let app: GatedApp

    var body: some View {
        if let token = app.token {
            Label(token).labelStyle(.titleOnly)
        } else {
            Text(app.standInName ?? "App")
        }
    }
}
