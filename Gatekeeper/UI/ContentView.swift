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
        .sheet(item: $model.pending) { request in
            PleadView(app: GatedApp(token: request.token), transcript: request.transcript)
                .interactiveDismissDisabled()
        }
        .sheet(item: $model.standInPlea) { plea in
            PleadView(app: plea.app, transcript: plea.transcript, startAt: plea.phase)
                .interactiveDismissDisabled()
        }
    }
}

extension AccessRequest: Identifiable {
    var id: Date { createdAt }
}
