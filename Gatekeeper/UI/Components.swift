import SwiftUI

/// The system close button, for sheets Apple draws (the app picker).
struct CloseButton: ToolbarContent {
    var disabled = false
    let action: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(role: .close, action: action)
                .disabled(disabled)
        }
    }
}

extension View {
    /// The paper background every screen sits on.
    func paperBackground() -> some View {
        background(Color.okPaper.ignoresSafeArea())
    }

    /// House rule: text never truncates. It takes the height it needs and wraps.
    func wraps() -> some View { fixedSize(horizontal: false, vertical: true) }
}
