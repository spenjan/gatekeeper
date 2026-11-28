import SwiftUI

/// Everything about one gated app, one tap from Home: how long it's been kept off,
/// why you blocked it, the last ruling, and what you can do.
struct AppDetailView: View {
    let app: GatedApp
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = AppStatus.of(app, model: model)
        let reason = model.blockReason(for: app.key)
        let last = model.rulings.last { $0.appKey == app.key && $0.outcome != .walkedAway }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    HStack(spacing: Space.m) {
                        AppIcon(app: app, side: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            AppName(app: app)
                                .font(TypeScale.title).textCase(.uppercase).foregroundStyle(Color.gkInk).wraps()
                            KeptOff(appKey: app.key)
                        }
                    }

                    VStack(alignment: .leading, spacing: Space.s) {
                        GroupLabel("Why you blocked it")
                        VStack(alignment: .leading, spacing: Space.s) {
                            if let reason {
                                TheirWords(reason)
                            } else {
                                Text("You haven\u{2019}t said yet. The judge holds you to it when you ask to get back in.")
                                    .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
                            }
                            Button(reason == nil ? "Say why" : "Change it") { editReason() }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.gkInk)
                                .disabled(app.token == nil)
                        }
                        .slip(padding: Space.m)
                    }

                    if let last {
                        VStack(alignment: .leading, spacing: Space.s) {
                            GroupLabel("Last ruling")
                            HStack(alignment: .top, spacing: Space.m) {
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text("\(last.outcome.label) \(last.at.formatted(.relative(presentation: .named)))")
                                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gkInk).wraps()
                                    if !last.words.isEmpty { TheirWords(last.words) }
                                    Text(last.reason).font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
                                }
                                Spacer(minLength: 0)
                                StampView(stamp: last.outcome == .denied ? .denied : .granted, width: 72)
                            }
                            .slip(padding: Space.m)
                        }
                    }

                    actions(status)
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.l)
            }
            .paperBackground()
            .toolbar {
                CloseButton { model.closeSheet() }
            }
        }
    }

    @ViewBuilder private func actions(_ status: AppStatus) -> some View {
        switch status {
        case .open(let until, _):
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Open \u{00B7} \(Text(until, style: .timer)) left")
                    .font(TypeScale.body).monospacedDigit().foregroundStyle(Color.gkGranted).wraps()
                if let grant = app.token.flatMap({ model.grant(for: $0) }) {
                    Button("Lock it now") {
                        model.relock(grant)
                        model.closeSheet()
                    }
                    .buttonStyle(.ink)
                }
            }
        case .waiting(let until):
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Three denials in a row. You can ask again at \(until.clockTime).")
                    .font(TypeScale.callout).foregroundStyle(Color.gkWaiting).wraps()
                pass
            }
        case .gated:
            VStack(alignment: .leading, spacing: Space.s) {
                Button("Ask to open \(app.knownName ?? "it")") { plead() }.buttonStyle(.ink)
                Text("Tell the judge why you need it. If it agrees, \(app.knownName ?? "the app") opens for 15 to 60 minutes.")
                    .font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).wraps()
                pass
            }
        case .gateOff:
            Text("The gate is off, so it opens freely.")
                .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
        }
    }

    @ViewBuilder private var pass: some View {
        if app.token != nil {
            FreePassButton(what: app.knownName ?? "this app") {
                try model.usePass(for: app)
                model.closeSheet()
            }
        }
    }

    private func editReason() {
        model.closeSheet()
        model.editReason(for: app)
    }

    /// The plead screen is its own sheet, so this one gets out of the way first.
    private func plead() {
        model.closeSheet()
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            model.plead(for: app)
        }
    }
}
