import StoreKit
import SwiftUI

/// Shown until there's an active subscription. No trial: the gate starts once you subscribe.
struct PaywallView: View {
    @Environment(Store.self) private var store
    @State private var choice = Store.yearly
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    Headline("Every app you block becomes a case you have to make.")
                    VStack(alignment: .leading, spacing: Space.m) {
                        sample(words: "just let me in", stamp: .denied, ruling: "That\u{2019}s not a reason. Try one.")
                        DashedRule()
                        sample(words: "reply to Maya about Saturday", stamp: .granted, ruling: "Saturday plans it is. 15 minutes.")
                    }
                    .slip()
                    included
                    plans
                }
                .padding(.top, Space.xxl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            actions
                .padding(.bottom, Space.l)
        }
        .padding(.horizontal, Space.xl)
        .paperBackground()
        .disabled(store.busy)
    }

    /// What the subscription buys, stated plainly (App Review 3.1.2(c)).
    private var included: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Gatekeeper needs a subscription. It includes:")
                .font(TypeScale.label).textCase(.uppercase).tracking(1)
                .foregroundStyle(Color.gkInk)
            ForEach(Self.features, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: "checkmark").font(TypeScale.footnote.weight(.bold))
                    Text(line).font(TypeScale.body).wraps()
                }
                .foregroundStyle(Color.gkInk)
            }
        }
    }

    static let features = [
        "Block any apps and categories you choose.",
        "Unlimited cases: tell the Gatekeeper why, and get in for up to an hour.",
        "An appeal on every denied case.",
        "Everything runs on your iPhone. Your reasons never leave it.",
    ]

    @ViewBuilder private var plans: some View {
        if Screenshots.active {
            // Stand-in prices: a simulator has no App Store to load products from.
            VStack(spacing: Space.s) {
                plan(id: Store.yearly, price: "$9.99")
                plan(id: Store.monthly, price: "$0.99")
            }
        } else if store.products.isEmpty {
            if store.loadFailed {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Couldn\u{2019}t reach the App Store.")
                        .font(TypeScale.body).foregroundStyle(Color.gkInk).wraps()
                    Button("Try again") { Task { await store.loadProducts() } }
                        .font(TypeScale.callout.weight(.semibold)).foregroundStyle(Color.gkInk)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: Space.s) {
                ForEach(store.products, id: \.id) { product in
                    plan(id: product.id, price: product.displayPrice)
                }
            }
        }
    }

    private func plan(id: String, price: String) -> some View {
        let picked = choice == id
        let yearly = id == Store.yearly
        return Button {
            choice = id
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Image(systemName: picked ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(Color.gkInk)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(yearly ? "Yearly" : "Monthly")
                        .font(TypeScale.label).textCase(.uppercase).tracking(1)
                        .foregroundStyle(Color.gkInk)
                    Text("\(price) a \(yearly ? "year" : "month")")
                        .font(TypeScale.body).foregroundStyle(Color.gkInk).wraps()
                    Text("Full access for one \(yearly ? "year" : "month"), renews automatically.")
                        .font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft).wraps()
                }
                Spacer(minLength: 0)
            }
            .slip(padding: Space.m)
            .overlay(RoundedRectangle(cornerRadius: Space.slipRadius)
                .strokeBorder(picked ? Color.gkInk : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private var actions: some View {
        VStack(spacing: Space.s) {
            if let message {
                Text(message)
                    .font(TypeScale.footnote).foregroundStyle(Color.gkDenied)
                    .frame(maxWidth: .infinity, alignment: .leading).wraps()
            }
            Button(store.busy ? "One moment" : "Subscribe") {
                guard let product = store.products.first(where: { $0.id == choice }) else { return }
                Task { message = await store.buy(product) }
            }
            .buttonStyle(.ink)
            .disabled(store.products.isEmpty && !Screenshots.active)
            Text("Renews automatically until you cancel in Settings, at least 24 hours before it renews.")
                .font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity).wraps()
            HStack(spacing: Space.l) {
                Button("Restore") { Task { message = await store.restore() } }
                Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Link("Privacy", destination: URL(string: "https://gatekeeper.spencerjanis.work/privacy")!)
            }
            .font(TypeScale.callout.weight(.semibold))
            .foregroundStyle(Color.gkInkSoft)
            .padding(.top, Space.xs)
        }
    }

    private func sample(words: String, stamp: Stamp, ruling: String) -> some View {
        HStack(alignment: .center, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("\u{201C}\(words)\u{201D}").font(TypeScale.wordsSmall).foregroundStyle(Color.gkInk).wraps()
                Text(ruling).font(TypeScale.footnote).foregroundStyle(Color.gkInkSoft).wraps()
            }
            Spacer(minLength: 0)
            StampView(stamp: stamp, width: 96)
        }
    }
}
