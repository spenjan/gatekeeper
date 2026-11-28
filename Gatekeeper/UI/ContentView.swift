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
            PleadView(request: request)
                .interactiveDismissDisabled()
        }
    }
}

extension AccessRequest: Identifiable {
    var id: Date { createdAt }
}
