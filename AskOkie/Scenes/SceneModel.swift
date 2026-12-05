import SwiftUI

#if DEBUG
extension View {
    /// The environment every scene needs: the shared model with scene fixtures applied.
    func withSceneModel() -> some View {
        environment(AppModel.shared).environment(Store.shared)
    }
}
#endif
