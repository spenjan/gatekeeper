import StoreKit
import SwiftUI

/// Shown after setup until there's an active subscription. If the App Store has a free
/// trial on a plan and this Apple Account can still use it, the plan and the button say so.
struct PaywallView: View {
    @Environment(Store.self) private var store
    @Environment(AppModel.self) private var model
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
            OkieText(text: terms,
                     size: 14, lineHeight: 1.35, color: Palette.inkSoft, alignment: .center)
            OkieButton(store.busy ? "One moment" : buyTitle) { buy() }
                .disabled(price(for: choice) == nil || store.busy)
            HStack(spacing: 18) {
                Button("Restore") { Task { message = await store.restore() } }
                Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Link("Privacy", destination: URL(string: "https://okie.spencerjanis.work/privacy")!)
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
        "Okie holds any apps you pick",
        "Ask by talking or typing. It almost always says yes",
        "Everything stays on your phone",
        "Needs an iPhone with Apple Intelligence",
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
        return store.products.first { $0.id == id }?.displayPrice
    }

    /// "7 days", when the plan has a free trial this Apple Account can still use.
    private func trial(for id: String) -> String? {
        guard fixturePrices == nil, store.trialEligible,
              let offer = store.products.first(where: { $0.id == id })?.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        return Self.spoken(offer.period)
    }

    static func spoken(_ period: Product.SubscriptionPeriod) -> String {
        let n = period.value
        switch period.unit {
        case .day: return n == 1 ? "1 day" : "\(n) days"
        case .week: return n == 1 ? "7 days" : "\(n) weeks"
        case .month: return n == 1 ? "1 month" : "\(n) months"
        case .year: return n == 1 ? "1 year" : "\(n) years"
        @unknown default: return "\(n)"
        }
    }

    private var buyTitle: String {
        guard let price = price(for: choice) else { return "Start" }
        if let trial = trial(for: choice) { return "Try free for \(trial)" }
        return "Start for \(price) a \(choice == Store.yearly ? "year" : "month")"
    }

    private var terms: String {
        let renews = "Renews automatically until you cancel in Settings, at least a day before it renews."
        guard let trial = trial(for: choice), let price = price(for: choice) else { return renews }
        return "Free for \(trial), then \(price) a \(choice == Store.yearly ? "year" : "month"). " + renews
    }

    private func plan(id: String, price: String) -> some View {
        let picked = choice == id
        let yearly = id == Store.yearly
        return Button { choice = id } label: {
            HStack(spacing: 14) {
                CheckCircle(on: picked)
                VStack(alignment: .leading, spacing: 2) {
                    Text(yearly ? "Yearly" : "Monthly").sans(19, .heavy)
                    Text(trial(for: id).map { "\($0) free, then " + (yearly ? "billed once a year" : "billed every month") }
                         ?? (yearly ? "Billed once a year" : "Billed every month"))
                        .sans(15).foregroundStyle(Color.okInkSoft)
                        .fixedSize(horizontal: false, vertical: true)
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
