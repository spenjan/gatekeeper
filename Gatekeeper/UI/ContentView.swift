import FamilyControls
import ManagedSettings
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.onboarded {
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
