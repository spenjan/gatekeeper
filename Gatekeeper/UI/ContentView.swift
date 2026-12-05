import FamilyControls
import ManagedSettings
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var model = model
        Group {
            if store.subscribed == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).paperBackground()
            } else if store.subscribed == false {
                PaywallView()
            } else if model.onboarded {
                HomeView()
            } else {
                OnboardingView()
            }
        }
        .fullScreenCover(item: $model.pending) { request in
            AskView(app: GatedApp(token: request.token), transcript: request.transcript)
        }
        .fullScreenCover(item: $model.standInPlea) { plea in
            AskView(app: plea.app, transcript: plea.transcript, step: plea.step)
        }
    }
}

extension AccessRequest: Identifiable {
    var id: Date { createdAt }
}
