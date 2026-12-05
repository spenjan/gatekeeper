import FamilyControls
import ManagedSettings
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var model = model
        Group {
            // Setup comes first, so the paywall is asked of someone who knows what Okie is
            // and whose phone can run it.
            if !model.onboarded {
                OnboardingView()
            } else if store.subscribed == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).paperBackground()
            } else if store.subscribed == false {
                PaywallView()
            } else {
                HomeView()
            }
        }
        .fullScreenCover(item: $model.pending) { request in
            AskView(app: GatedApp(token: request.token), transcript: request.transcript)
        }
        .fullScreenCover(item: $model.askingForPass) { app in
            AskView(app: app, step: .freePass)
        }
    }
}

extension AccessRequest: Identifiable {
    var id: Date { createdAt }
}
