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
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(spacing: Space.m) {
                        AppIcon(app: app, side: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            AppName(app: app)
                                .font(TypeScale.title).textCase(.uppercase).foregroundStyle(Color.gkInk).wraps()
                            KeptOff(appKey: app.key)
                        }
                    }

                    why(reason)

                    if let last {
                        HStack(alignment: .top, spacing: Space.m) {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("\(last.outcome.label) \(last.at.formatted(.relative(presentation: .named)))")
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gkInk).wraps()
                                Text(last.reason).font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
                            }
                            Spacer(minLength: 0)
                            StampView(stamp: last.outcome == .denied ? .denied : .granted, width: 64)
                        }
                    }

                    actions(status)
                }
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.s)
                .padding(.bottom, Space.l)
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
                pass
            }
        case .gateOff:
            Text("The gate is off, so it opens freely.")
                .font(TypeScale.callout).foregroundStyle(Color.gkInkSoft).wraps()
        }
    }

    /// Why you blocked it: your words with a quiet "Change", or one line asking for them.
    @ViewBuilder private func why(_ reason: String?) -> some View {
        if let reason {
            VStack(alignment: .leading, spacing: Space.xs) {
                TheirWords(reason)
                Button("Change why") { editReason() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.gkInkSoft)
                    .disabled(app.token == nil)
            }
        } else {
            Button { editReason() } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: "plus")
                    Text("Say why you blocked it").wraps()
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.gkInk)
            }
            .disabled(app.token == nil)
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
