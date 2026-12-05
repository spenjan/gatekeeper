import StoreKit
import SwiftUI

/// Shown until there's an active subscription. No trial. Someone new sees Okie say hi and
/// how it goes first (`OkieIntro`), then this; a lapsed subscriber comes straight here.
struct PaywallView: View {
    @Environment(Store.self) private var store
    @Environment(AppModel.self) private var model
    @AppStorage(OkieIntro.seenKey) private var introSeen = false
    @State private var choice = Store.yearly
    @State private var message: String?
    /// Design check only: prices without an App Store.
    private var fixturePrices: [String: String]?

    init() {}

    #if DEBUG
    init(scenePrices: [String: String]) {
        fixturePrices = scenePrices
    }
    #endif

    var body: some View {
        if !model.onboarded, !introSeen, !Screenshots.active, fixturePrices == nil {
            OkieIntro { introSeen = true }
        } else {
            paywall
        }
    }

    private var paywall: some View {
        OkieScreen(top: 44, side: 24, bottom: 26, spacing: 14) {
            OkieView(mood: .hello, width: 170)
                .frame(maxWidth: .infinity)
            OkieTitle(text: "Okie holds your apps", size: 40, alignment: .natural)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Self.features, id: \.self) { line in
                    HStack(alignment: .top, spacing: 10) {
                        CheckShape()
                            .stroke(Color.okGrass, style: StrokeStyle(lineWidth: 2.6 * 20 / 16, lineCap: .round, lineJoin: .round))
                            .frame(width: 20, height: 20)
                            .padding(.top, 2)
                        OkieText(text: line, size: 17, lineHeight: 1.35)
                    }
                }
            }
            plans
            Spacer(minLength: 0)
            if let message {
                OkieText(text: message, size: 15, lineHeight: 1.35, color: Palette.brick, alignment: .center)
            }
            // Not on the board: App Review wants the renewal terms next to the price.
            OkieText(text: "Renews automatically until you cancel in Settings, at least a day before it renews.",
                     size: 14, lineHeight: 1.35, color: Palette.inkSoft, alignment: .center)
            OkieButton(store.busy ? "One moment" : buyTitle) { buy() }
                .disabled(price(for: choice) == nil || store.busy)
            HStack(spacing: 18) {
                Button("Restore") { Task { message = await store.restore() } }
                Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Link("Privacy", destination: URL(string: "https://gatekeeper.spencerjanis.work/privacy")!)
            }
            .sans(15)
            .underline()
            .foregroundStyle(Color.okBlue)
            .frame(maxWidth: .infinity)
        }
        .disabled(store.busy)
    }

    /// What the subscription buys (App Review 3.1.2(c)).
    static let features = [
        "Okie holds any apps and sites you pick",
        "Ask by talking or typing. It almost always says yes",
        "Everything stays on your phone",
    ]

    // MARK: Plans

    @ViewBuilder private var plans: some View {
        if price(for: Store.yearly) != nil || price(for: Store.monthly) != nil {
            ForEach(Store.productIDs, id: \.self) { id in
                if let price = price(for: id) { plan(id: id, price: price) }
            }
        } else if store.loadFailed {
            VStack(spacing: 4) {
                OkieText(text: "Couldn't reach the App Store.", size: 17, lineHeight: 1.35, alignment: .center)
                OkieButton("Try again", kind: .text) { Task { await store.loadProducts() } }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 62)
        }
    }

    private func price(for id: String) -> String? {
        if let fixturePrices { return fixturePrices[id] }
        if Screenshots.active { return id == Store.yearly ? "$9.99" : "$0.99" }
        return store.products.first { $0.id == id }?.displayPrice
    }

    private var buyTitle: String {
        guard let price = price(for: choice) else { return "Start" }
        return "Start for \(price) a \(choice == Store.yearly ? "year" : "month")"
    }

    private func plan(id: String, price: String) -> some View {
        let picked = choice == id
        let yearly = id == Store.yearly
        return Button { choice = id } label: {
            HStack(spacing: 14) {
                RadioDot(on: picked)
                VStack(alignment: .leading, spacing: 2) {
                    Text(yearly ? "Yearly" : "Monthly").sans(19, .heavy)
                    Text(yearly ? "Billed once a year" : "Billed every month").sans(15).foregroundStyle(Color.okInkSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(price).sans(20, .heavy)
                    Text(yearly ? "per year" : "per month").sans(14).foregroundStyle(Color.okInkSoft)
                }
            }
            .foregroundStyle(Color.okInk)
            .padding(16)
            .background(picked ? Color.okSky : Color.okCard, in: CrayonShape())
            .overlay(CrayonShape().strokeBorder(picked ? Color.okBlue : Color.okLine, lineWidth: picked ? 3 : 2))
            .contentShape(CrayonShape())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private func buy() {
        guard let product = store.products.first(where: { $0.id == choice }) else { return }
        Task { message = await store.buy(product) }
    }
}

/// The design's 16-unit check mark: M3 8.5 l3.2 3 L13 4.5.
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

/// 30pt choice dot: blue with a white check when on, a soft ring when off.
struct RadioDot: View {
    var on: Bool
    var body: some View {
        Group {
            if on {
                Circle().fill(Color.okBlue)
                    .overlay {
                        CheckShape()
                            .stroke(Color.okOnBlue, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
                            .frame(width: 16, height: 16)
                    }
            } else {
                Circle().strokeBorder(Color.okInkSoft, lineWidth: 2.5)
            }
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }
}
