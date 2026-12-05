import FamilyControls
import SwiftUI

/// The bar under the app picker: how many are picked, and Done, always in reach.
struct PickedFooter: View {
    let count: String
    var tooMany = false
    var title = "Done"
    let done: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(count)
                .sans(17, .bold)
                .monospacedDigit()
                .foregroundStyle(tooMany ? Color.okBrick : Color.okInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            OkieButton(title, action: done)
                .frame(maxWidth: 160)
                .disabled(tooMany)
                .opacity(tooMany ? 0.4 : 1)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.okPaper)
        .overlay(alignment: .top) { Rectangle().fill(Color.okLine).frame(height: 2) }
    }
}

/// Apple's app picker inside our own sheet, so a count and Done are always showing,
/// even while searching. Close discards the changes; Done keeps them. Okie holds apps one
/// by one: picking a whole category picks the apps in it.
struct AppPickerSheet: View {
    @State private var draft: FamilyActivitySelection
    var doneTitle = "Done"
    let done: (FamilyActivitySelection) -> Void
    @Environment(\.dismiss) private var dismiss

    init(selection: FamilyActivitySelection, doneTitle: String = "Done",
         done: @escaping (FamilyActivitySelection) -> Void) {
        _draft = State(initialValue: SharedState.appsOnly(selection))
        self.doneTitle = doneTitle
        self.done = done
    }

    var body: some View {
        NavigationStack {
            FamilyActivityPicker(selection: $draft)
                .navigationTitle("Apps")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { CloseButton { dismiss() } }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    PickedFooter(count: Self.count(apps), tooMany: apps > Rules.appLimit, title: doneTitle) {
                        done(SharedState.appsOnly(draft))
                        dismiss()
                    }
                }
        }
    }

    private var apps: Int { draft.applicationTokens.count }

    static func count(_ apps: Int) -> String {
        if apps > Rules.appLimit { return "\(apps) apps. Okie can hold \(Rules.appLimit). Take some out." }
        return apps == 0 ? "None picked" : apps == 1 ? "1 app" : "\(apps) apps"
    }
}

/// A 30pt pick circle: filled crayon blue with a white check when on, a soft ring when off.
struct CheckCircle: View {
    var on: Bool
    var body: some View {
        ZStack {
            if on {
                Circle().fill(Color.okBlue)
                CheckShape()
                    .stroke(Color.okOnBlue, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
                    .frame(width: 16, height: 16)
            } else {
                Circle().strokeBorder(Color.okInkSoft, lineWidth: 2.5)
            }
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }
}

/// The 16-unit check: M3 8.5 L6.2 11.5 L13 4.5.
struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 16
        var p = Path()
        p.move(to: CGPoint(x: 3 * s, y: 8.5 * s))
        p.addLine(to: CGPoint(x: 6.2 * s, y: 11.5 * s))
        p.addLine(to: CGPoint(x: 13 * s, y: 4.5 * s))
        return p
    }
}
